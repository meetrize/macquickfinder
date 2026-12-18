import AppKit
import Foundation

/// TAP 阶段 D：预览截图编码与 Vision 采证辅助。
enum AITaskAcceptanceVision {
    /// 从本机 open 结果解析本地 HTML 文件 URL。
    static func htmlFileURL(from parsed: AILocalActionResultParser.Parsed) -> URL? {
        guard let open = parsed.blocks.last(where: { $0.kind == .open }) else { return nil }
        let candidates = [open.url, open.path].compactMap { $0 }
        for raw in candidates {
            let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { continue }
            let url: URL?
            if trimmed.hasPrefix("file:") {
                url = URL(string: trimmed)
            } else if trimmed.hasPrefix("/") {
                url = URL(fileURLWithPath: trimmed)
            } else if trimmed.lowercased().hasPrefix("http") {
                continue
            } else {
                url = URL(fileURLWithPath: trimmed)
            }
            guard let fileURL = url else { continue }
            let ext = fileURL.pathExtension.lowercased()
            guard ["html", "htm", "xhtml"].contains(ext) else { continue }
            if FileManager.default.fileExists(atPath: fileURL.path) {
                return fileURL
            }
        }
        return nil
    }

    /// 离屏截图 → 多模态附件（失败返回 nil）。
    @MainActor
    static func capturePreviewImage(fileURL: URL) async -> AIChatImagePayload? {
        let result = await AILocalHTMLPageProbe.capture(
            fileURL: fileURL,
            includeSnapshot: true
        )
        guard let data = result.imageData,
              let mime = result.imageMIMEType,
              !data.isEmpty
        else { return nil }
        return AIChatImagePayload(
            mimeType: mime,
            base64: data.base64EncodedString(),
            fileName: "tap-preview.\(mime.contains("jpeg") ? "jpg" : "png")"
        )
    }

    /// 将 `NSImage` 压成 JPEG（优先）或 PNG，限制在附件字节上限内。
    static func encodeSnapshot(
        _ image: NSImage,
        maxBytes: Int = AIAttachmentLimits.maxImageBytes
    ) -> (data: Data, mimeType: String)? {
        guard let cgImage = image.cgImage(forProposedRect: nil, context: nil, hints: nil) else {
            return nil
        }
        var width = cgImage.width
        var height = cgImage.height
        // 过大图先缩小，降低 Vision 请求体积。
        let maxEdge = 1280
        if max(width, height) > maxEdge {
            let scale = CGFloat(maxEdge) / CGFloat(max(width, height))
            width = max(1, Int(CGFloat(width) * scale))
            height = max(1, Int(CGFloat(height) * scale))
        }

        for quality in [0.72, 0.55, 0.4] as [CGFloat] {
            if let jpeg = jpegData(cgImage: cgImage, width: width, height: height, quality: quality),
               jpeg.count <= maxBytes {
                return (jpeg, "image/jpeg")
            }
            // 再缩小一档
            width = max(1, width * 3 / 4)
            height = max(1, height * 3 / 4)
        }

        if let png = pngData(cgImage: cgImage, width: width, height: height),
           png.count <= maxBytes {
            return (png, "image/png")
        }
        return nil
    }

    private static func jpegData(
        cgImage: CGImage,
        width: Int,
        height: Int,
        quality: CGFloat
    ) -> Data? {
        let rep = NSBitmapImageRep(cgImage: resized(cgImage, width: width, height: height) ?? cgImage)
        return rep.representation(
            using: .jpeg,
            properties: [.compressionFactor: quality]
        )
    }

    private static func pngData(cgImage: CGImage, width: Int, height: Int) -> Data? {
        let rep = NSBitmapImageRep(cgImage: resized(cgImage, width: width, height: height) ?? cgImage)
        return rep.representation(using: .png, properties: [:])
    }

    private static func resized(_ image: CGImage, width: Int, height: Int) -> CGImage? {
        guard width > 0, height > 0 else { return nil }
        if image.width == width, image.height == height { return image }
        let colorSpace = image.colorSpace ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil,
            width: width,
            height: height,
            bitsPerComponent: 8,
            bytesPerRow: 0,
            space: colorSpace,
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
        ) else { return nil }
        ctx.interpolationQuality = .medium
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return ctx.makeImage()
    }
}
