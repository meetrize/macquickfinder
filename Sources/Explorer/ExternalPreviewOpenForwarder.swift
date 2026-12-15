import AppKit
import Foundation

@MainActor
enum ExternalPreviewOpenForwarder {
    private static var isInstalled = false

    static func installIfNeeded() {
        guard !isInstalled else { return }
        isInstalled = true

        DistributedNotificationCenter.default().addObserver(
            forName: MeoFindDocumentOpenerConstants.previewOpenNotification,
            object: MeoFindDocumentOpenerConstants.mainAppBundleIdentifier,
            queue: .main
        ) { notification in
            Task { @MainActor in
                guard isAuthorized(notification) else {
                    ExternalOpenDiagnostic.logRaw("external-preview-open rejected: bad token")
                    return
                }
                guard let paths = notification.userInfo?[MeoFindDocumentOpenerConstants.previewOpenPathsKey] as? [String],
                      !paths.isEmpty else {
                    return
                }
                let urls = paths
                    .map { URL(fileURLWithPath: $0) }
                    .filter { FileManager.default.fileExists(atPath: $0.path) }
                guard !urls.isEmpty else { return }
                _ = ExternalPreviewOpenCenter.shared.tryOpen(urls: urls)
            }
        }
    }

    private static func isAuthorized(_ notification: Notification) -> Bool {
        guard let token = notification.userInfo?[MeoFindDocumentOpenerConstants.previewOpenTokenKey] as? String else {
            return false
        }
        return token == MeoFindDocumentOpenerConstants.previewOpenSharedToken
    }
}
