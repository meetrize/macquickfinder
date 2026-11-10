import Combine
import FileList
import Foundation

@MainActor
final class InterfaceLanguageSettings: ObservableObject {
    static let shared = InterfaceLanguageSettings()

    @Published private(set) var revision = ModuleLocalization.revision
    @Published var language: InterfaceLanguage {
        didSet {
            guard !isApplyingExternalUpdate else { return }
            if ModuleLocalization.setLanguage(language) {
                scheduleRevisionRefresh()
            } else if language != ModuleLocalization.currentLanguage {
                language = ModuleLocalization.currentLanguage
            }
        }
    }

    var locale: Locale { ModuleLocalization.effectiveLocale }

    private var cancellable: AnyCancellable?
    private var isApplyingExternalUpdate = false
    private var revisionRefreshTask: Task<Void, Never>?

    private init() {
        language = ModuleLocalization.currentLanguage
        cancellable = NotificationCenter.default.publisher(for: ModuleLocalization.languageDidChange)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in
                guard let self else { return }
                isApplyingExternalUpdate = true
                language = ModuleLocalization.currentLanguage
                isApplyingExternalUpdate = false
                scheduleRevisionRefresh()
            }
    }

    /// 等 Picker 菜单收起后再 bump revision，避免拆树；设置窗不再整页 rebuild。
    private func scheduleRevisionRefresh() {
        revisionRefreshTask?.cancel()
        revisionRefreshTask = Task { @MainActor in
            await Task.yield()
            // 等弹出菜单 / 手势彻底结束（比一帧更稳）。
            try? await Task.sleep(nanoseconds: 120_000_000)
            guard !Task.isCancelled else { return }

            let latest = ModuleLocalization.revision
            if revision != latest {
                revision = latest
            }
            SettingsWindowPresenter.shared.updateTitleAfterLanguageChange()
        }
    }
}
