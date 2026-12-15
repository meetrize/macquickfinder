import CoreServices
import Foundation

enum MeoFindDocumentOpenerConstants {
    static let bundleIdentifier = "com.explorer.document-opener"
    static let helperAppName = "MeoFindDocumentOpener.app"
    static let previewOpenNotification = Notification.Name("com.explorer.app.external-preview-open")
    static let previewOpenPathsKey = "paths"
    /// 与 DocumentOpener 共享的口令键；任意本机进程伪造通知时须带上正确 token。
    static let previewOpenTokenKey = "token"
    /// 编译期共享口令（须与 DocumentOpener/OpenerConstants 保持一致）。非强认证，仅挡误发/低成本伪造。
    static let previewOpenSharedToken = "meofind.preview-open.v1.7f3c9a2e-b8d1-4e60-9c5f-1a2b3c4d5e6f"
    static let mainAppBundleIdentifier = "com.explorer.app"
}

enum MeoFindDocumentOpenerBundle {
    static var bundleURL: URL {
        Bundle.main.bundleURL
            .appendingPathComponent("Contents/Library/Helpers/\(MeoFindDocumentOpenerConstants.helperAppName)")
    }

    static var isAvailable: Bool {
        FileManager.default.fileExists(atPath: bundleURL.path)
    }

    static func registerWithLaunchServicesIfNeeded() {
        guard isAvailable else { return }
        LSRegisterURL(bundleURL as CFURL, true)
    }
}
