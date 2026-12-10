import Foundation

/// 内置预览加载路径（与 `PreviewSession+LoadingPipeline` 执行顺序一致）。
enum PreviewLoadRoute: Equatable {
    case customOverride(CustomPreviewMode)
    case builtInImage
    case builtInQuickLookImage
    case builtInMedia
    case docx
    case doc
    case xlsx
    case xls
    case csv
    case rtf
    case epub
    case eml
    case font
    case model3D
    case builtInOffice
    case builtInPDF
    case archive
    case builtInText(deferSourceLoad: Bool)
    case customSupplement(CustomPreviewMode)
    case unavailable
}

struct PreviewLoadDispatchInput: Equatable {
    let pathExtension: String
    let fileName: String
    let isHtmlFile: Bool
    let htmlPreviewMode: HtmlDisplayMode
    let overridingMode: CustomPreviewMode?
    let supplementalMode: CustomPreviewMode?
}

enum PreviewLoadDispatch {
    /// 按当前自定义规则与扩展名解析路由（内联预览热路径可同步调用）。
    @MainActor
    static func resolve(
        file: FileItem,
        htmlPreviewMode: HtmlDisplayMode = .preview
    ) -> PreviewLoadRoute {
        let ext = file.url.pathExtension.lowercased()
        let store = CustomPreviewRuleStore.shared
        return resolve(
            PreviewLoadDispatchInput(
                pathExtension: ext,
                fileName: file.name,
                isHtmlFile: PreviewTypeClassifier.isHtmlFile(ext),
                htmlPreviewMode: htmlPreviewMode,
                overridingMode: store.overridingRule(for: ext)?.mode,
                supplementalMode: store.activeMode(for: ext)
            )
        )
    }

    @MainActor
    static func isUnavailablePreview(
        file: FileItem,
        htmlPreviewMode: HtmlDisplayMode = .preview
    ) -> Bool {
        resolve(file: file, htmlPreviewMode: htmlPreviewMode) == .unavailable
    }

    static func resolve(_ input: PreviewLoadDispatchInput) -> PreviewLoadRoute {
        let ext = input.pathExtension.lowercased()

        if let overridingMode = input.overridingMode {
            return .customOverride(overridingMode)
        }
        if BuiltinPreviewExtensions.image.contains(ext) {
            return .builtInImage
        }
        if BuiltinPreviewExtensions.quickLookImage.contains(ext) {
            return .builtInQuickLookImage
        }
        if BuiltinPreviewExtensions.media.contains(ext) {
            return .builtInMedia
        }
        if ext == "docx" {
            return .docx
        }
        if ext == "doc" {
            return .doc
        }
        if ext == "xlsx" {
            return .xlsx
        }
        if ext == "xls" {
            return .xls
        }
        if ext == "csv" {
            return .csv
        }
        if ext == "rtf" {
            return .rtf
        }
        if ext == "epub" {
            return .epub
        }
        if ext == "eml" {
            return .eml
        }
        if BuiltinPreviewExtensions.font.contains(ext) {
            return .font
        }
        if BuiltinPreviewExtensions.model3D.contains(ext) {
            return .model3D
        }
        if BuiltinPreviewExtensions.office.contains(ext) {
            return .builtInOffice
        }
        if BuiltinPreviewExtensions.pdf.contains(ext) {
            return .builtInPDF
        }
        if ArchivePreviewLoader.isArchiveFileName(input.fileName.lowercased()) {
            return .archive
        }
        if BuiltinPreviewExtensions.text.contains(ext) {
            let deferSource = input.isHtmlFile && input.htmlPreviewMode == .preview
            return .builtInText(deferSourceLoad: deferSource)
        }
        if let supplementalMode = input.supplementalMode {
            return .customSupplement(supplementalMode)
        }
        return .unavailable
    }
}
