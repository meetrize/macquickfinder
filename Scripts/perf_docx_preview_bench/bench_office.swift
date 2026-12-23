#!/usr/bin/env swift
import AppKit
import Foundation

/// 复现 MeoFind `OfficeDocumentPreviewLoader` 热路径成本：
/// 1) OOXML → NSAttributedString
/// 2) 导出 RTF Data（跨 actor 传递）
/// 3) 主线程侧 RTF → NSAttributedString 重建
/// 4) textutil 回退（可选）

struct Timing {
    let label: String
    let seconds: Double
    let extra: String
}

func measure(_ label: String, _ body: () throws -> String) -> Timing {
    let start = CFAbsoluteTimeGetCurrent()
    do {
        let extra = try body()
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        return Timing(label: label, seconds: elapsed, extra: extra)
    } catch {
        let elapsed = CFAbsoluteTimeGetCurrent() - start
        return Timing(label: label, seconds: elapsed, extra: "ERROR: \(error)")
    }
}

func loadOfficeOpenXML(from url: URL) throws -> NSAttributedString {
    let data = try Data(contentsOf: url, options: [.mappedIfSafe])
    var documentAttributes: NSDictionary?
    let attributed = try NSAttributedString(
        data: data,
        options: [.documentType: NSAttributedString.DocumentType.officeOpenXML],
        documentAttributes: &documentAttributes
    )
    guard attributed.length > 0 else { throw NSError(domain: "bench", code: 1) }
    return attributed
}

func exportRTF(_ attributed: NSAttributedString) throws -> Data {
    try attributed.data(
        from: NSRange(location: 0, length: attributed.length),
        documentAttributes: [.documentType: NSAttributedString.DocumentType.rtf]
    )
}

func loadViaTextUtil(from url: URL) throws -> NSAttributedString {
    let rtfURL = FileManager.default.temporaryDirectory
        .appendingPathComponent("mqf-bench-\(UUID().uuidString).rtf")
    defer { try? FileManager.default.removeItem(at: rtfURL) }
    let process = Process()
    process.executableURL = URL(fileURLWithPath: "/usr/bin/textutil")
    process.arguments = ["-convert", "rtf", "-output", rtfURL.path, url.path]
    try process.run()
    process.waitUntilExit()
    guard process.terminationStatus == 0 else {
        throw NSError(domain: "bench", code: Int(process.terminationStatus))
    }
    let data = try Data(contentsOf: rtfURL)
    return try NSAttributedString(
        data: data,
        options: [.documentType: NSAttributedString.DocumentType.rtf],
        documentAttributes: nil
    )
}

func listDirectory(at path: String) throws -> Int {
    let url = URL(fileURLWithPath: path)
    let keys: [URLResourceKey] = [
        .isDirectoryKey, .isSymbolicLinkKey, .nameKey,
        .fileSizeKey, .contentModificationDateKey, .creationDateKey,
        .isHiddenKey, .isPackageKey,
    ]
    let values = try FileManager.default.contentsOfDirectory(
        at: url,
        includingPropertiesForKeys: keys,
        options: [.skipsHiddenFiles]
    )
    var count = 0
    for item in values {
        _ = try? item.resourceValues(forKeys: Set(keys))
        count += 1
    }
    return count
}

func benchFile(_ url: URL) {
    print("\n==== \(url.lastPathComponent) (\(url.path)) ====")
    let size = (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? -1
    print("size=\(size) bytes")

    var attributedHolder: NSAttributedString?
    let t1 = measure("1_ooxml_parse") {
        let a = try loadOfficeOpenXML(from: url)
        attributedHolder = a
        return "chars=\(a.length)"
    }
    func report(_ t: Timing) {
        let ms = String(format: "%7.1f", t.seconds * 1000)
        print("  \(t.label.padding(toLength: 28, withPad: " ", startingAt: 0)) \(ms) ms  \(t.extra)")
    }
    report(t1)

    var rtfData: Data?
    let t2 = measure("2_export_rtf") {
        guard let a = attributedHolder else { return "skip" }
        let d = try exportRTF(a)
        rtfData = d
        return "rtfBytes=\(d.count)"
    }
    report(t2)

    let t3 = measure("3_rtf_reparse_mainlike") {
        guard let d = rtfData else { return "skip" }
        guard let a = NSAttributedString(rtf: d, documentAttributes: nil) else {
            return "nil"
        }
        return "chars=\(a.length)"
    }
    report(t3)

    let t4 = measure("4_pipeline_total_like_app") {
        let a = try loadOfficeOpenXML(from: url)
        let d = try exportRTF(a)
        guard let rebuilt = NSAttributedString(rtf: d, documentAttributes: nil) else {
            return "nil"
        }
        // 模拟默认 text mode：仍持有 richText，并取 string
        let plain = rebuilt.string
        return "chars=\(rebuilt.length) plainChars=\(plain.count)"
    }
    report(t4)

    let t5 = measure("5_textutil_fallback") {
        let a = try loadViaTextUtil(from: url)
        return "chars=\(a.length)"
    }
    report(t5)
}

let args = Array(CommandLine.arguments.dropFirst())
let paths: [String]
if args.isEmpty {
    let base = "/Volumes/SSD4T/pro/macquickfinder/tmp/perf-docx-bench/fixtures"
    paths = [
        "\(base)/simple-50p.docx",
        "\(base)/medium-500p.docx",
        "\(base)/complex-structure-like-xinchuang.docx",
        "\(base)/complex-2000p.docx",
    ]
} else {
    paths = args
}

print("MeoFind DOCX preview microbench")
print("pid=\(ProcessInfo.processInfo.processIdentifier) cores=\(ProcessInfo.processInfo.activeProcessorCount)")

for path in paths {
    let url = URL(fileURLWithPath: path)
    guard FileManager.default.fileExists(atPath: path) else {
        print("MISSING: \(path)")
        continue
    }
    // warm + measure (run twice, report second)
    _ = try? loadOfficeOpenXML(from: url)
    benchFile(url)
}

let sibling = "/Volumes/SSD4T/pro/macquickfinder/tmp/perf-docx-bench/fixtures/sibling-dir"
if FileManager.default.fileExists(atPath: sibling) {
    print("\n==== directory listing (MainActor-like sync) ====")
    let t = measure("list_sibling_dir") {
        let n = try listDirectory(at: sibling)
        return "items=\(n)"
    }
    let ms = String(format: "%7.1f", t.seconds * 1000)
    print("  \(t.label.padding(toLength: 28, withPad: " ", startingAt: 0)) \(ms) ms  \(t.extra)")
}

func reportTiming(_ t: Timing) {
    let ms = String(format: "%7.1f", t.seconds * 1000)
    print("  \(t.label.padding(toLength: 28, withPad: " ", startingAt: 0)) \(ms) ms  \(t.extra)")
}

// WeChat container probe (may fail under TCC for this CLI)
let wechat = "/Users/meetrice/Library/Containers/com.tencent.xinWeChat/Data/Documents/xwechat_files/meetrice_7c29/msg/file/2026-12"
print("\n==== WeChat container probe ====")
let tw = measure("list_wechat_month_dir") {
    let n = try listDirectory(at: wechat)
    return "items=\(n)"
}
reportTiming(tw)

let wechatDoc = "\(wechat)/信创改造与功能扩展建设方案.docx"
if FileManager.default.fileExists(atPath: wechatDoc) {
    print("wechat doc metadata exists; attempting content open…")
    benchFile(URL(fileURLWithPath: wechatDoc))
} else {
    print("wechat doc not visible to this process (TCC/sandbox)")
}
