import AppKit

/// 统一窗口关闭确认：先 AI 后台进程，再操作录制。
@MainActor
final class ExplorerWindowCloseGuard: NSObject, NSWindowDelegate {
    private weak var recorder: OperationRecorder?
    private weak var attachedWindow: NSWindow?
    private var ownerLayoutID: UUID?
    private var onStopAndGenerate: (([RecordedOperationStep], String) -> Void)?

    func attach(
        to window: NSWindow?,
        ownerLayoutID: UUID,
        recorder: OperationRecorder,
        onStopAndGenerate: @escaping ([RecordedOperationStep], String) -> Void
    ) {
        if attachedWindow !== window {
            attachedWindow?.delegate = nil
            attachedWindow = window
            window?.delegate = self
        }
        self.ownerLayoutID = ownerLayoutID
        self.recorder = recorder
        self.onStopAndGenerate = onStopAndGenerate
    }

    func detach() {
        attachedWindow?.delegate = nil
        attachedWindow = nil
        ownerLayoutID = nil
        recorder = nil
        onStopAndGenerate = nil
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        if let ownerLayoutID {
            let running = JobStore.shared.runningAIJobs(ownerLayoutID: ownerLayoutID)
            if !running.isEmpty {
                let alert = NSAlert()
                alert.messageText = L10n.AI.Processes.closeWindowTitle
                alert.informativeText = L10n.AI.Processes.closeWindowMessage(running.count)
                alert.alertStyle = .warning
                alert.addButton(withTitle: L10n.AI.Processes.closeWindowTerminate)
                alert.addButton(withTitle: L10n.AI.Processes.closeWindowKeep)
                alert.addButton(withTitle: L10n.Action.cancel)
                switch alert.runModal() {
                case .alertFirstButtonReturn:
                    _ = JobStore.shared.cancelAIJobs(ownerLayoutID: ownerLayoutID)
                case .alertSecondButtonReturn:
                    break
                default:
                    return false
                }
            }
        }

        guard let recorder, recorder.isRecording else { return true }

        let alert = NSAlert()
        alert.messageText = L10n.OperationRecording.closeWhileRecordingTitle
        alert.informativeText = L10n.OperationRecording.closeWhileRecordingMessage
        alert.alertStyle = .warning
        alert.addButton(withTitle: L10n.OperationRecording.closeStopAndGenerate)
        alert.addButton(withTitle: L10n.OperationRecording.closeDiscard)
        alert.addButton(withTitle: L10n.Action.cancel)

        switch alert.runModal() {
        case .alertFirstButtonReturn:
            let cwd = recorder.recordingStartCWD ?? ""
            let steps = recorder.stop()
            onStopAndGenerate?(steps, cwd)
            return true
        case .alertSecondButtonReturn:
            recorder.discard()
            return true
        default:
            return false
        }
    }
}
