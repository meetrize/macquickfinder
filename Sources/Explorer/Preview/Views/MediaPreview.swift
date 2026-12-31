import SwiftUI
import AVKit
import AppKit

struct MediaPreview: NSViewRepresentable {
    let player: AVPlayer
    @Binding var controlAction: MediaControlAction?
    var onStateChanged: (_ isPlaying: Bool, _ isMuted: Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator() }

    func makeNSView(context: Context) -> AVPlayerView {
        let view = AVPlayerView()
        view.player = player
        view.controlsStyle = .floating

        let overlay = VideoClickOverlayView()
        overlay.onTogglePlayPause = { [weak player, weak coordinator = context.coordinator] in
            guard let player else { return }
            Self.togglePlayback(player)
            coordinator?.emitState(from: player)
        }
        context.coordinator.clickOverlay = overlay
        context.coordinator.onStateChanged = onStateChanged
        Self.installClickOverlay(overlay, in: view)
        context.coordinator.emitState(from: player)
        return view
    }

    func updateNSView(_ nsView: AVPlayerView, context: Context) {
        context.coordinator.onStateChanged = onStateChanged
        context.coordinator.clickOverlay?.onTogglePlayPause = { [weak player, weak coordinator = context.coordinator] in
            guard let player else { return }
            Self.togglePlayback(player)
            coordinator?.emitState(from: player)
        }

        if context.coordinator.clickOverlay?.superview == nil {
            if let overlay = context.coordinator.clickOverlay {
                Self.installClickOverlay(overlay, in: nsView)
            }
        }

        if nsView.player !== player {
            nsView.player = player
        }

        if let action = controlAction {
            switch action {
            case .togglePlayPause:
                Self.togglePlayback(player)
            case .toggleMute:
                player.isMuted.toggle()
            }
            DispatchQueue.main.async { controlAction = nil }
        }
        context.coordinator.emitState(from: player)
    }

    private static func installClickOverlay(_ overlay: VideoClickOverlayView, in playerView: AVPlayerView) {
        guard let contentOverlay = playerView.contentOverlayView else { return }
        overlay.translatesAutoresizingMaskIntoConstraints = false
        guard overlay.superview !== contentOverlay else { return }
        overlay.removeFromSuperview()
        contentOverlay.addSubview(overlay)
        NSLayoutConstraint.activate([
            overlay.leadingAnchor.constraint(equalTo: contentOverlay.leadingAnchor),
            overlay.trailingAnchor.constraint(equalTo: contentOverlay.trailingAnchor),
            overlay.topAnchor.constraint(equalTo: contentOverlay.topAnchor),
            overlay.bottomAnchor.constraint(equalTo: contentOverlay.bottomAnchor),
        ])
    }

    private static func togglePlayback(_ player: AVPlayer) {
        if player.rate != 0 {
            player.pause()
        } else {
            player.play()
        }
    }

    final class Coordinator {
        var onStateChanged: ((_ isPlaying: Bool, _ isMuted: Bool) -> Void)?
        fileprivate var clickOverlay: VideoClickOverlayView?
        private var lastIsPlaying: Bool?
        private var lastIsMuted: Bool?

        func emitState(from player: AVPlayer) {
            let isPlaying = player.rate != 0
            let isMuted = player.isMuted
            guard isPlaying != lastIsPlaying || isMuted != lastIsMuted else { return }
            lastIsPlaying = isPlaying
            lastIsMuted = isMuted
            onStateChanged?(isPlaying, isMuted)
        }
    }
}

/// Sits in `AVPlayerView.contentOverlayView` (below transport controls) so scrubbing still works.
fileprivate final class VideoClickOverlayView: NSView {
    var onTogglePlayPause: (() -> Void)?

    override var isOpaque: Bool { false }
    override var acceptsFirstResponder: Bool { false }

    override func hitTest(_ point: NSPoint) -> NSView? {
        // `point` is in the superview’s coordinate system.
        let local = convert(point, from: superview)
        guard bounds.contains(local) else { return nil }
        return self
    }

    override func mouseDown(with event: NSEvent) {
        guard event.clickCount == 1 else { return }
        onTogglePlayPause?()
    }
}
