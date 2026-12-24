import AppKit
import Foundation

/// 路径显示缩略：优先保留根段与末段，中间按可用宽度插入 `…` 并丢弃。
enum PathDisplayAbbreviation {
    static let ellipsis = "…"

    static func basename(for path: String) -> String {
        let standardized = (path as NSString).standardizingPath
        if standardized == "/" { return "/" }
        let name = (standardized as NSString).lastPathComponent
        return name.isEmpty ? standardized : name
    }

    /// 在 `maxWidth` 内尽量完整；否则 `/Root/…/Leaf`，再不够则尾部截断。
    static func fit(
        _ path: String,
        maxWidth: CGFloat,
        font: NSFont = .systemFont(ofSize: NSFont.systemFontSize, weight: .semibold)
    ) -> String {
        let standardized = (path as NSString).standardizingPath
        guard maxWidth > 8 else { return basename(for: standardized) }

        let attributes: [NSAttributedString.Key: Any] = [.font: font]
        if textWidth(standardized, attributes: attributes) <= maxWidth {
            return standardized
        }

        let components = (standardized as NSString).pathComponents
        // "/", "Users", "me", "Documents" …
        guard components.count >= 3 else {
            return truncateEnd(standardized, maxWidth: maxWidth, attributes: attributes)
        }

        let root = Array(components.prefix(2)) // ["/", "Volumes"] 或 ["/", "Users"]
        let leaf = components[components.count - 1]
        var middle = Array(components.dropFirst(2).dropLast())

        while true {
            let candidateComponents: [String]
            if middle.isEmpty {
                candidateComponents = root + [ellipsis, leaf]
            } else {
                candidateComponents = root + middle + [ellipsis, leaf]
            }
            let candidate = NSString.path(withComponents: candidateComponents)
            if textWidth(candidate, attributes: attributes) <= maxWidth {
                return candidate
            }
            if middle.isEmpty {
                return truncateEnd(candidate, maxWidth: maxWidth, attributes: attributes)
            }
            // 从靠近末段一侧缩短中间，尽量保留靠近根的上下文。
            middle.removeLast()
        }
    }

    static func textWidth(_ string: String, attributes: [NSAttributedString.Key: Any]) -> CGFloat {
        ceil((string as NSString).size(withAttributes: attributes).width)
    }

    private static func truncateEnd(
        _ string: String,
        maxWidth: CGFloat,
        attributes: [NSAttributedString.Key: Any]
    ) -> String {
        if textWidth(string, attributes: attributes) <= maxWidth {
            return string
        }
        let ellipsisWidth = textWidth(ellipsis, attributes: attributes)
        guard maxWidth > ellipsisWidth + 4 else { return ellipsis }

        var low = 0
        var high = string.count
        var best = ellipsis
        while low <= high {
            let mid = (low + high) / 2
            let prefix = String(string.prefix(mid)) + ellipsis
            if textWidth(prefix, attributes: attributes) <= maxWidth {
                best = prefix
                low = mid + 1
            } else {
                high = mid - 1
            }
        }
        return best
    }
}
