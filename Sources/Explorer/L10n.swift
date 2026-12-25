import Foundation
import FileList

/// 类型安全的本地化字符串访问层。
enum L10n {
    enum Sidebar {
        static var favorites: String { ModuleLocalization.localized("sidebar.favorites", bundle: .module) }
        static var devices: String { ModuleLocalization.localized("sidebar.devices", bundle: .module) }
        static var locations: String { ModuleLocalization.localized("sidebar.locations", bundle: .module) }
        static var trash: String { ModuleLocalization.localized("sidebar.trash", bundle: .module) }
        static var noDevices: String { ModuleLocalization.localized("sidebar.no_devices", bundle: .module) }

        static func ejectDevice(_ name: String) -> String {
            ModuleLocalization.localized("sidebar.eject_device \(name)", bundle: .module)
        }

        static func disconnectDevice(_ name: String) -> String {
            ModuleLocalization.localized("sidebar.disconnect_device \(name)", bundle: .module)
        }

        static func ejectFailed(_ name: String) -> String {
            ModuleLocalization.localized("sidebar.eject_failed \(name)", bundle: .module)
        }
    }

    enum SystemFolder {
        static var home: String { ModuleLocalization.localized("folder.home", bundle: .module) }
        static var desktop: String { ModuleLocalization.localized("folder.desktop", bundle: .module) }
        static var documents: String { ModuleLocalization.localized("folder.documents", bundle: .module) }
        static var downloads: String { ModuleLocalization.localized("folder.downloads", bundle: .module) }
    }

    enum ContextMenu {
        static var confirmTitle: String {
            ModuleLocalization.localized("context_menu.confirm_title", bundle: .module)
        }
        static func confirmMessage(_ title: String) -> String {
            String(
                format: ModuleLocalization.localizedFromTable(
                    "context_menu.confirm_message %@",
                    bundle: .module
                ),
                title
            )
        }
        static var errorTitle: String {
            ModuleLocalization.localized("context_menu.error_title", bundle: .module)
        }
        static var errorNoApp: String {
            ModuleLocalization.localized("context_menu.error_no_app", bundle: .module)
        }
        static var errorNeedsSelection: String {
            ModuleLocalization.localized("context_menu.error_needs_selection", bundle: .module)
        }
        static var errorNoShell: String {
            ModuleLocalization.localized("context_menu.error_no_shell", bundle: .module)
        }
        static var errorNoSnippet: String {
            ModuleLocalization.localized("context_menu.error_no_snippet", bundle: .module)
        }
        static var errorSnippetMissing: String {
            ModuleLocalization.localized("context_menu.error_snippet_missing", bundle: .module)
        }
        static var errorNoDestination: String {
            ModuleLocalization.localized("context_menu.error_no_destination", bundle: .module)
        }
        static var chooseDestination: String {
            ModuleLocalization.localized("context_menu.choose_destination", bundle: .module)
        }
    }

    enum Action {
        static var open: String { ModuleLocalization.localized("action.open", bundle: .module) }
        static var openInNewWindow: String { ModuleLocalization.localized("action.open_in_new_window", bundle: .module) }
        static var preview: String { ModuleLocalization.localized("action.preview", bundle: .module) }
        static var openInDetachedPreview: String { ModuleLocalization.localized("action.open_in_detached_preview", bundle: .module) }
        static var openWith: String { ModuleLocalization.localized("action.open_with", bundle: .module) }
        static var openWithNone: String { ModuleLocalization.localized("action.open_with_none", bundle: .module) }
        static var openWithOther: String { ModuleLocalization.localized("action.open_with_other", bundle: .module) }
        static var cut: String { ModuleLocalization.localized("action.cut", bundle: .module) }
        static var copy: String { ModuleLocalization.localized("action.copy", bundle: .module) }
        static var paste: String { ModuleLocalization.localized("action.paste", bundle: .module) }
        static var selectAll: String { ModuleLocalization.localized("action.select_all", bundle: .module) }
        static var delete: String { ModuleLocalization.localized("action.delete", bundle: .module) }
        static var rename: String { ModuleLocalization.localized("action.rename", bundle: .module) }
        static var refresh: String { ModuleLocalization.localized("action.refresh", bundle: .module) }
        static var cancel: String { ModuleLocalization.localized("action.cancel", bundle: .module) }
        static var save: String { ModuleLocalization.localized("action.save", bundle: .module) }
        static var ok: String { ModuleLocalization.localized("action.ok", bundle: .module) }
        static var edit: String { ModuleLocalization.localized("action.edit", bundle: .module) }
        static var removeFavorite: String { ModuleLocalization.localized("action.remove_favorite", bundle: .module) }
        static var addFavorite: String { ModuleLocalization.localized("action.add_favorite", bundle: .module) }
        static var emptyTrash: String { ModuleLocalization.localized("action.empty_trash", bundle: .module) }
        static var putBack: String { ModuleLocalization.localized("action.put_back", bundle: .module) }
        static var deleteImmediately: String { ModuleLocalization.localized("action.delete_immediately", bundle: .module) }
        static var copyFilename: String { ModuleLocalization.localized("action.copy_filename", bundle: .module) }
        static var copyDirectoryName: String { ModuleLocalization.localized("action.copy_directory_name", bundle: .module) }
        static var copyPaths: String { ModuleLocalization.localized("action.copy_paths", bundle: .module) }
        static var calculateFolderSize: String { ModuleLocalization.localized("action.calculate_folder_size", bundle: .module) }
        static var showInfo: String { ModuleLocalization.localized("action.show_info", bundle: .module) }
        static var showFinderInfo: String { ModuleLocalization.localized("action.show_finder_info", bundle: .module) }
        static var manageStorage: String { ModuleLocalization.localized("action.manage_storage", bundle: .module) }
        static var services: String { ModuleLocalization.localized("action.services", bundle: .module) }
        static var openTerminalHere: String { ModuleLocalization.localized("action.open_terminal_here", bundle: .module) }
        static var addToAIChat: String { ModuleLocalization.localized("action.add_to_ai_chat", bundle: .module) }
        static var openClipboardPath: String { ModuleLocalization.localized("action.open_clipboard_path", bundle: .module) }
        static var revealInFinder: String { ModuleLocalization.localized("action.reveal_in_finder", bundle: .module) }
        static var extract: String { ModuleLocalization.localized("action.extract", bundle: .module) }
        static var extractHere: String { ModuleLocalization.localized("action.extract_here", bundle: .module) }
        static var extractTo: String { ModuleLocalization.localized("action.extract_to", bundle: .module) }
        static var extractDownloads: String { ModuleLocalization.localized("action.extract_downloads", bundle: .module) }

        static func compressOne(_ name: String) -> String {
            ModuleLocalization.localized("action.compress_one \(name)", bundle: .module)
        }

        static func compressMany(_ count: Int) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("action.compress_many %lld", bundle: .module),
                Int64(count)
            )
        }

        static func openWithDefault(_ appName: String) -> String {
            ModuleLocalization.localized("action.open_with_default \(appName)", bundle: .module)
        }
    }

    enum Menu {
        static var toggleLeftPanel: String { ModuleLocalization.localized("menu.toggle_left_panel", bundle: .module) }
        static var toggleRightPanel: String { ModuleLocalization.localized("menu.toggle_right_panel", bundle: .module) }
        static var hidePreview: String { ModuleLocalization.localized("menu.hide_preview", bundle: .module) }
        static var showPreview: String { ModuleLocalization.localized("menu.show_preview", bundle: .module) }
        static var hideSnippets: String { ModuleLocalization.localized("menu.hide_snippets", bundle: .module) }
        static var showSnippets: String { ModuleLocalization.localized("menu.show_snippets", bundle: .module) }
        static var hideGit: String { ModuleLocalization.localized("menu.hide_git", bundle: .module) }
        static var showGit: String { ModuleLocalization.localized("menu.show_git", bundle: .module) }
        static var hideOutputPanel: String { ModuleLocalization.localized("menu.hide_output", bundle: .module) }
        static var showOutputPanel: String { ModuleLocalization.localized("menu.show_output", bundle: .module) }
        static var hideAI: String { ModuleLocalization.localized("menu.hide_ai", bundle: .module) }
        static var showAI: String { ModuleLocalization.localized("menu.show_ai", bundle: .module) }
        static var importSnippets: String { ModuleLocalization.localized("menu.import_snippets", bundle: .module) }
        static var exportSnippets: String { ModuleLocalization.localized("menu.export_snippets", bundle: .module) }
        static var openPreviewDetached: String { ModuleLocalization.localized("menu.open_preview_detached", bundle: .module) }
        static var reattachPreview: String { ModuleLocalization.localized("menu.reattach_preview", bundle: .module) }
        static var previousPreview: String { ModuleLocalization.localized("menu.previous_preview", bundle: .module) }
        static var nextPreview: String { ModuleLocalization.localized("menu.next_preview", bundle: .module) }
        static var collapseStrip: String { ModuleLocalization.localized("menu.collapse_strip", bundle: .module) }
        static var expandStrip: String { ModuleLocalization.localized("menu.expand_strip", bundle: .module) }
        static var go: String { ModuleLocalization.localized("menu.go", bundle: .module) }
    }

    enum Git {
        enum Panel {
            static var title: String { ModuleLocalization.localized("git.panel.title", bundle: .module) }
            static var close: String { ModuleLocalization.localized("git.panel.close", bundle: .module) }
            static var collapse: String { ModuleLocalization.localized("git.panel.collapse", bundle: .module) }
            static var expand: String { ModuleLocalization.localized("git.panel.expand", bundle: .module) }
            static var placeholder: String { ModuleLocalization.localized("git.panel.placeholder", bundle: .module) }
            static var refresh: String { ModuleLocalization.localized("git.panel.refresh", bundle: .module) }
            static var configureGit: String { ModuleLocalization.localized("git.panel.configure_git", bundle: .module) }
            static var configureGitHint: String { ModuleLocalization.localized("git.panel.configure_git_hint", bundle: .module) }
        }

        enum Status {
            static var clean: String { ModuleLocalization.localized("git.status.clean", bundle: .module) }
            static var conflict: String { ModuleLocalization.localized("git.status.conflict", bundle: .module) }
            static var pendingCommit: String { ModuleLocalization.localized("git.status.pending_commit", bundle: .module) }

            static func dirty(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("git.status.dirty %lld", bundle: .module),
                    Int64(count)
                )
            }

            static func ahead(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("git.status.ahead %lld", bundle: .module),
                    Int64(count)
                )
            }

            static func behind(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("git.status.behind %lld", bundle: .module),
                    Int64(count)
                )
            }

            static func changes(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("git.status.changes %lld", bundle: .module),
                    Int64(count)
                )
            }

            static func moreChanges(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("git.status.more_changes %lld", bundle: .module),
                    Int64(count)
                )
            }
        }

        enum Chip {
            static func ahead(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("git.chip.ahead %lld", bundle: .module),
                    Int64(count)
                )
            }

            static func behind(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("git.chip.behind %lld", bundle: .module),
                    Int64(count)
                )
            }
        }

        enum Empty {
            static var notRepo: String { ModuleLocalization.localized("git.empty.not_repo", bundle: .module) }
            static var initRepository: String { ModuleLocalization.localized("git.empty.init_repo", bundle: .module) }
        }

        enum Action {
            static var sync: String { ModuleLocalization.localized("git.action.sync", bundle: .module) }
            static var commitAndSync: String { ModuleLocalization.localized("git.action.commit_and_sync", bundle: .module) }
            static var push: String { ModuleLocalization.localized("git.action.push", bundle: .module) }
            static var pull: String { ModuleLocalization.localized("git.action.pull", bundle: .module) }
            static var commitOnly: String { ModuleLocalization.localized("git.action.commit_only", bundle: .module) }
            static var resolveConflict: String { ModuleLocalization.localized("git.action.resolve_conflict", bundle: .module) }
            static var working: String { ModuleLocalization.localized("git.action.working", bundle: .module) }
        }

        enum Commit {
            static var placeholder: String { ModuleLocalization.localized("git.commit.placeholder", bundle: .module) }
            static var scopeAll: String { ModuleLocalization.localized("git.commit.scope_all", bundle: .module) }

            static func generatedFiles(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("git.commit.generated_files %lld", bundle: .module),
                    Int64(count)
                )
            }

            static func generatedDirectory(_ directory: String, _ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("git.commit.generated_directory %@ %lld", bundle: .module),
                    directory,
                    Int64(count)
                )
            }

            static func largeCommitTitle(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("git.commit.large_title %lld", bundle: .module),
                    Int64(count)
                )
            }

            static var largeCommitMessage: String {
                ModuleLocalization.localized("git.commit.large_message", bundle: .module)
            }

            static var aiTooltip: String { ModuleLocalization.localized("git.commit.ai_tooltip", bundle: .module) }
        }

        enum Job {
            static var initRepository: String { ModuleLocalization.localized("git.job.init", bundle: .module) }
            static var pull: String { ModuleLocalization.localized("git.job.pull", bundle: .module) }
            static var commit: String { ModuleLocalization.localized("git.job.commit", bundle: .module) }
            static var push: String { ModuleLocalization.localized("git.job.push", bundle: .module) }
            static var sync: String { ModuleLocalization.localized("git.job.sync", bundle: .module) }
            static var stage: String { ModuleLocalization.localized("git.job.stage", bundle: .module) }
        }

        enum Error {
            static var pullWithDirty: String { ModuleLocalization.localized("git.error.pull_with_dirty", bundle: .module) }
            static var noUpstream: String { ModuleLocalization.localized("git.error.no_upstream", bundle: .module) }
            static var conflict: String { ModuleLocalization.localized("git.error.conflict", bundle: .module) }
            static var emptyCommitMessage: String { ModuleLocalization.localized("git.error.empty_commit_message", bundle: .module) }
            static var cancelled: String { ModuleLocalization.localized("git.error.cancelled", bundle: .module) }
            static var executableNotFound: String { ModuleLocalization.localized("git.error.executable_not_found", bundle: .module) }
        }

        enum History {
            static var title: String { ModuleLocalization.localized("git.history.title", bundle: .module) }
            static var empty: String { ModuleLocalization.localized("git.history.empty", bundle: .module) }
        }
    }

    enum RemoteServer {
        static var connectServerMenu: String { ModuleLocalization.localized("remote_server.connect_server_menu", bundle: .module) }
        static var sheetTitle: String { ModuleLocalization.localized("remote_server.sheet.title", bundle: .module) }
        static var addressPrompt: String { ModuleLocalization.localized("remote_server.address_prompt", bundle: .module) }
        static var addressPlaceholder: String { ModuleLocalization.localized("remote_server.address_placeholder", bundle: .module) }
        static var supportedProtocols: String { ModuleLocalization.localized("remote_server.supported_protocols", bundle: .module) }
        static var ftpSecurityNotice: String { ModuleLocalization.localized("remote_server.ftp_security_notice", bundle: .module) }
        static var recentTitle: String { ModuleLocalization.localized("remote_server.recent_title", bundle: .module) }
        static var removeFromRecent: String { ModuleLocalization.localized("remote_server.remove_from_recent", bundle: .module) }
        static var connecting: String { ModuleLocalization.localized("remote_server.connecting", bundle: .module) }
        static var connect: String { ModuleLocalization.localized("remote_server.connect", bundle: .module) }
        static var disconnectedFromServer: String {
            ModuleLocalization.localized("remote_server.disconnected_from_server", bundle: .module)
        }

        enum Error {
            static var invalidURL: String { ModuleLocalization.localized("remote_server.error.invalid_url", bundle: .module) }
            static var timeout: String { ModuleLocalization.localized("remote_server.error.timeout", bundle: .module) }
            static var ambiguousNewVolumes: String { ModuleLocalization.localized("remote_server.error.ambiguous_new_volumes", bundle: .module) }
            static var sftpDeferred: String { ModuleLocalization.localized("remote_server.error.sftp_deferred", bundle: .module) }

            static func mountFailed(_ detail: String) -> String {
                ModuleLocalization.localized("remote_server.error.mount_failed \(detail)", bundle: .module)
            }

            static func unsupportedProtocol(_ scheme: String) -> String {
                ModuleLocalization.localized("remote_server.error.unsupported_protocol \(scheme)", bundle: .module)
            }
        }
    }

    enum Settings {
        static var windowTitle: String { ModuleLocalization.localized("settings.window_title", bundle: .module) }
        static var menuItem: String { ModuleLocalization.localized("settings.menu_item", bundle: .module) }

        enum Tab {
            static var general: String { ModuleLocalization.localized("settings.tab.general", bundle: .module) }
            static var snippets: String { ModuleLocalization.localized("settings.tab.snippets", bundle: .module) }
            static var contextMenu: String {
                ModuleLocalization.localized("settings.tab.context_menu", bundle: .module)
            }
            static var preview: String { ModuleLocalization.localized("settings.tab.preview", bundle: .module) }
            static var shortcuts: String { ModuleLocalization.localized("settings.tab.shortcuts", bundle: .module) }
            static var ai: String { ModuleLocalization.localized("settings.tab.ai", bundle: .module) }
        }

        enum ContextMenu {
            static var listHeader: String {
                ModuleLocalization.localized("settings.context_menu.list_header", bundle: .module)
            }
            static var add: String {
                ModuleLocalization.localized("settings.context_menu.add", bundle: .module)
            }
            static var delete: String {
                ModuleLocalization.localized("settings.context_menu.delete", bundle: .module)
            }
            static var templates: String {
                ModuleLocalization.localized("settings.context_menu.templates", bundle: .module)
            }
            static var untitled: String {
                ModuleLocalization.localized("settings.context_menu.untitled", bundle: .module)
            }
            static var enabled: String {
                ModuleLocalization.localized("settings.context_menu.enabled", bundle: .module)
            }
            static var title: String {
                ModuleLocalization.localized("settings.context_menu.title", bundle: .module)
            }
            static var iconSFSymbol: String {
                ModuleLocalization.localized("settings.context_menu.icon_sf_symbol", bundle: .module)
            }
            static var sectionBasics: String {
                ModuleLocalization.localized("settings.context_menu.section_basics", bundle: .module)
            }
            static var sectionVisibility: String {
                ModuleLocalization.localized("settings.context_menu.section_visibility", bundle: .module)
            }
            static var sectionAction: String {
                ModuleLocalization.localized("settings.context_menu.section_action", bundle: .module)
            }
            static var targets: String {
                ModuleLocalization.localized("settings.context_menu.targets", bundle: .module)
            }
            static var targetFile: String {
                ModuleLocalization.localized("settings.context_menu.target_file", bundle: .module)
            }
            static var targetFolder: String {
                ModuleLocalization.localized("settings.context_menu.target_folder", bundle: .module)
            }
            static var targetBlank: String {
                ModuleLocalization.localized("settings.context_menu.target_blank", bundle: .module)
            }
            static var placement: String {
                ModuleLocalization.localized("settings.context_menu.placement", bundle: .module)
            }
            static var placementTop: String {
                ModuleLocalization.localized("settings.context_menu.placement_top", bundle: .module)
            }
            static var placementAfterOpen: String {
                ModuleLocalization.localized("settings.context_menu.placement_after_open", bundle: .module)
            }
            static var placementBeforeSnippets: String {
                ModuleLocalization.localized("settings.context_menu.placement_before_snippets", bundle: .module)
            }
            static var placementBeforeServices: String {
                ModuleLocalization.localized("settings.context_menu.placement_before_services", bundle: .module)
            }
            static var placementBottom: String {
                ModuleLocalization.localized("settings.context_menu.placement_bottom", bundle: .module)
            }
            static var selectionCount: String {
                ModuleLocalization.localized("settings.context_menu.selection_count", bundle: .module)
            }
            static var selectionOneOrMore: String {
                ModuleLocalization.localized("settings.context_menu.selection_one_or_more", bundle: .module)
            }
            static var selectionExactlyOne: String {
                ModuleLocalization.localized("settings.context_menu.selection_exactly_one", bundle: .module)
            }
            static var selectionTwoOrMore: String {
                ModuleLocalization.localized("settings.context_menu.selection_two_or_more", bundle: .module)
            }
            static var extensions: String {
                ModuleLocalization.localized("settings.context_menu.extensions", bundle: .module)
            }
            static var extensionsFooter: String {
                ModuleLocalization.localized("settings.context_menu.extensions_footer", bundle: .module)
            }
            static var actionKind: String {
                ModuleLocalization.localized("settings.context_menu.action_kind", bundle: .module)
            }
            static var confirm: String {
                ModuleLocalization.localized("settings.context_menu.confirm", bundle: .module)
            }
            static var confirmNever: String {
                ModuleLocalization.localized("settings.context_menu.confirm_never", bundle: .module)
            }
            static var confirmDestructive: String {
                ModuleLocalization.localized("settings.context_menu.confirm_destructive", bundle: .module)
            }
            static var confirmAlways: String {
                ModuleLocalization.localized("settings.context_menu.confirm_always", bundle: .module)
            }
            static var kindSeparator: String {
                ModuleLocalization.localized("settings.context_menu.kind_separator", bundle: .module)
            }
            static var kindOpenWithApp: String {
                ModuleLocalization.localized("settings.context_menu.kind_open_with_app", bundle: .module)
            }
            static var kindRunShell: String {
                ModuleLocalization.localized("settings.context_menu.kind_run_shell", bundle: .module)
            }
            static var kindRunSnippet: String {
                ModuleLocalization.localized("settings.context_menu.kind_run_snippet", bundle: .module)
            }
            static var kindReveal: String {
                ModuleLocalization.localized("settings.context_menu.kind_reveal", bundle: .module)
            }
            static var kindCopyToPath: String {
                ModuleLocalization.localized("settings.context_menu.kind_copy_to_path", bundle: .module)
            }
            static var kindMoveToPath: String {
                ModuleLocalization.localized("settings.context_menu.kind_move_to_path", bundle: .module)
            }
            static var separatorHint: String {
                ModuleLocalization.localized("settings.context_menu.separator_hint", bundle: .module)
            }
            static var appPath: String {
                ModuleLocalization.localized("settings.context_menu.app_path", bundle: .module)
            }
            static var chooseApp: String {
                ModuleLocalization.localized("settings.context_menu.choose_app", bundle: .module)
            }
            static var openAppMode: String {
                ModuleLocalization.localized("settings.context_menu.open_app_mode", bundle: .module)
            }
            static var openAppOpenSelection: String {
                ModuleLocalization.localized("settings.context_menu.open_app_open_selection", bundle: .module)
            }
            static var openAppLaunchOnly: String {
                ModuleLocalization.localized("settings.context_menu.open_app_launch_only", bundle: .module)
            }
            static var openAppOpenCwd: String {
                ModuleLocalization.localized("settings.context_menu.open_app_open_cwd", bundle: .module)
            }
            static var shellCommand: String {
                ModuleLocalization.localized("settings.context_menu.shell_command", bundle: .module)
            }
            static var shellWorkingDirectory: String {
                ModuleLocalization.localized("settings.context_menu.shell_working_directory", bundle: .module)
            }
            static var shellCwd: String {
                ModuleLocalization.localized("settings.context_menu.shell_cwd", bundle: .module)
            }
            static var shellSelectionParent: String {
                ModuleLocalization.localized("settings.context_menu.shell_selection_parent", bundle: .module)
            }
            static var shellFixed: String {
                ModuleLocalization.localized("settings.context_menu.shell_fixed", bundle: .module)
            }
            static var shellFixedPath: String {
                ModuleLocalization.localized("settings.context_menu.shell_fixed_path", bundle: .module)
            }
            static var shellVariablesHint: String {
                ModuleLocalization.localized("settings.context_menu.shell_variables_hint", bundle: .module)
            }
            static var snippet: String {
                ModuleLocalization.localized("settings.context_menu.snippet", bundle: .module)
            }
            static var snippetNone: String {
                ModuleLocalization.localized("settings.context_menu.snippet_none", bundle: .module)
            }
            static var revealHint: String {
                ModuleLocalization.localized("settings.context_menu.reveal_hint", bundle: .module)
            }
            static var pickDestination: String {
                ModuleLocalization.localized("settings.context_menu.pick_destination", bundle: .module)
            }
            static var destinationPath: String {
                ModuleLocalization.localized("settings.context_menu.destination_path", bundle: .module)
            }
            static var emptyTitle: String {
                ModuleLocalization.localized("settings.context_menu.empty_title", bundle: .module)
            }
            static var emptySubtitle: String {
                ModuleLocalization.localized("settings.context_menu.empty_subtitle", bundle: .module)
            }
            static var newItemTitle: String {
                ModuleLocalization.localized("settings.context_menu.new_item_title", bundle: .module)
            }
            static var templateVSCode: String {
                ModuleLocalization.localized("settings.context_menu.template_vscode", bundle: .module)
            }
            static var templateEchoPath: String {
                ModuleLocalization.localized("settings.context_menu.template_echo_path", bundle: .module)
            }
            static var templateReveal: String {
                ModuleLocalization.localized("settings.context_menu.template_reveal", bundle: .module)
            }
            static var templateSeparator: String {
                ModuleLocalization.localized("settings.context_menu.template_separator", bundle: .module)
            }
        }

        enum AI {
            enum Section {
                static var sidebarTitle: String { ModuleLocalization.localized("settings.ai.section.sidebar_title", bundle: .module) }
                static var providers: String { ModuleLocalization.localized("settings.ai.section.providers", bundle: .module) }
                static var conversation: String { ModuleLocalization.localized("settings.ai.section.conversation", bundle: .module) }
                static var workflowRules: String {
                    ModuleLocalization.localized("settings.ai.section.workflow_rules", bundle: .module)
                }
                static var localActions: String { ModuleLocalization.localized("settings.ai.section.local_actions", bundle: .module) }
                static var skills: String { ModuleLocalization.localized("settings.ai.section.skills", bundle: .module) }
                static var webResearch: String { ModuleLocalization.localized("settings.ai.section.web_research", bundle: .module) }
                static var usageTools: String { ModuleLocalization.localized("settings.ai.section.usage_tools", bundle: .module) }
            }

            enum WebResearch {
                static var section: String {
                    ModuleLocalization.localized("settings.ai.web_research.section", bundle: .module)
                }
                static var footer: String {
                    ModuleLocalization.localized("settings.ai.web_research.footer", bundle: .module)
                }
                static var gate: String {
                    ModuleLocalization.localized("settings.ai.web_research.gate", bundle: .module)
                }
                static var gateOff: String {
                    ModuleLocalization.localized("settings.ai.web_research.gate_off", bundle: .module)
                }
                static var gateSuggest: String {
                    ModuleLocalization.localized("settings.ai.web_research.gate_suggest", bundle: .module)
                }
                static var gateAuto: String {
                    ModuleLocalization.localized("settings.ai.web_research.gate_auto", bundle: .module)
                }
                static var defaultMode: String {
                    ModuleLocalization.localized("settings.ai.web_research.default_mode", bundle: .module)
                }
                static var modeOff: String {
                    ModuleLocalization.localized("settings.ai.web_research.mode_off", bundle: .module)
                }
                static var modeLight: String {
                    ModuleLocalization.localized("settings.ai.web_research.mode_light", bundle: .module)
                }
                static var modeDeep: String {
                    ModuleLocalization.localized("settings.ai.web_research.mode_deep", bundle: .module)
                }
                static var lightBackend: String {
                    ModuleLocalization.localized("settings.ai.web_research.light_backend", bundle: .module)
                }
                static var deepBackend: String {
                    ModuleLocalization.localized("settings.ai.web_research.deep_backend", bundle: .module)
                }
                static var backendNone: String {
                    ModuleLocalization.localized("settings.ai.web_research.backend_none", bundle: .module)
                }
                static var backendTinysearchMCP: String {
                    ModuleLocalization.localized("settings.ai.web_research.backend_tinysearch_mcp", bundle: .module)
                }
                static var backendTinysearchHTTP: String {
                    ModuleLocalization.localized("settings.ai.web_research.backend_tinysearch_http", bundle: .module)
                }
                static var backendDeepMCP: String {
                    ModuleLocalization.localized("settings.ai.web_research.backend_deep_mcp", bundle: .module)
                }
                static var backendDeepHTTP: String {
                    ModuleLocalization.localized("settings.ai.web_research.backend_deep_http", bundle: .module)
                }
                static var lightBaseURL: String {
                    ModuleLocalization.localized("settings.ai.web_research.light_base_url", bundle: .module)
                }
                static var lightExecutable: String {
                    ModuleLocalization.localized("settings.ai.web_research.light_executable", bundle: .module)
                }
                static var localQueryLog: String {
                    ModuleLocalization.localized("settings.ai.web_research.local_query_log", bundle: .module)
                }
                static var localQueryLogFooter: String {
                    ModuleLocalization.localized("settings.ai.web_research.local_query_log_footer", bundle: .module)
                }
                static var refreshDoctor: String {
                    ModuleLocalization.localized("settings.ai.web_research.refresh_doctor", bundle: .module)
                }
                static var resetRuntime: String {
                    ModuleLocalization.localized("settings.ai.web_research.reset_runtime", bundle: .module)
                }
                static var doctorStatus: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_status", bundle: .module)
                }
                static var doctorGateOff: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_gate_off", bundle: .module)
                }
                static var doctorGateOffDetail: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_gate_off_detail", bundle: .module)
                }
                static var doctorNoBackend: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_no_backend", bundle: .module)
                }
                static var doctorNoBackendDetail: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_no_backend_detail", bundle: .module)
                }
                static var doctorMissingUVX: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_missing_uvx", bundle: .module)
                }
                static var doctorMissingUVXDetail: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_missing_uvx_detail", bundle: .module)
                }
                static var doctorTimeout: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_timeout", bundle: .module)
                }
                static var doctorTimeoutDetail: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_timeout_detail", bundle: .module)
                }
                static var doctorOK: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_ok", bundle: .module)
                }
                static var doctorNeedsSetup: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_needs_setup", bundle: .module)
                }
                static var doctorNeedsSetupDetail: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_needs_setup_detail", bundle: .module)
                }
                static var doctorBadURL: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_bad_url", bundle: .module)
                }
                static var doctorHTTPOK: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_http_ok", bundle: .module)
                }
                static var doctorHTTPFail: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_http_fail", bundle: .module)
                }
                static var installHint: String {
                    ModuleLocalization.localized("settings.ai.web_research.install_hint", bundle: .module)
                }
                static var deepBaseURL: String {
                    ModuleLocalization.localized("settings.ai.web_research.deep_base_url", bundle: .module)
                }
                static var deepExecutable: String {
                    ModuleLocalization.localized("settings.ai.web_research.deep_executable", bundle: .module)
                }
                static var deepInstallHint: String {
                    ModuleLocalization.localized("settings.ai.web_research.deep_install_hint", bundle: .module)
                }
                static var resetMemory: String {
                    ModuleLocalization.localized("settings.ai.web_research.reset_memory", bundle: .module)
                }
                static var resetMemoryDone: String {
                    ModuleLocalization.localized("settings.ai.web_research.reset_memory_done", bundle: .module)
                }
                static var coveFooter: String {
                    ModuleLocalization.localized("settings.ai.web_research.cove_footer", bundle: .module)
                }
                static var proxyEnabled: String {
                    ModuleLocalization.localized("settings.ai.web_research.proxy_enabled", bundle: .module)
                }
                static var proxyHost: String {
                    ModuleLocalization.localized("settings.ai.web_research.proxy_host", bundle: .module)
                }
                static var proxyPort: String {
                    ModuleLocalization.localized("settings.ai.web_research.proxy_port", bundle: .module)
                }
                static func proxyPreview(_ url: String) -> String {
                    String(
                        format: ModuleLocalization.localizedFromTable(
                            "settings.ai.web_research.proxy_preview %@",
                            bundle: .module
                        ),
                        url
                    )
                }
                static var proxyFooter: String {
                    ModuleLocalization.localized("settings.ai.web_research.proxy_footer", bundle: .module)
                }
                static var previewProxyEnabled: String {
                    ModuleLocalization.localized("settings.ai.web_research.preview_proxy_enabled", bundle: .module)
                }
                static var previewProxyHelp: String {
                    ModuleLocalization.localized("settings.ai.web_research.preview_proxy_help", bundle: .module)
                }
                static var yuanbaoEnabled: String {
                    ModuleLocalization.localized("settings.ai.web_research.yuanbao_enabled", bundle: .module)
                }
                static var yuanbaoSecretID: String {
                    ModuleLocalization.localized("settings.ai.web_research.yuanbao_secret_id", bundle: .module)
                }
                static var yuanbaoSecretKey: String {
                    ModuleLocalization.localized("settings.ai.web_research.yuanbao_secret_key", bundle: .module)
                }
                static var yuanbaoSave: String {
                    ModuleLocalization.localized("settings.ai.web_research.yuanbao_save", bundle: .module)
                }
                static var yuanbaoTest: String {
                    ModuleLocalization.localized("settings.ai.web_research.yuanbao_test", bundle: .module)
                }
                static var yuanbaoMissing: String {
                    ModuleLocalization.localized("settings.ai.web_research.yuanbao_missing", bundle: .module)
                }
                static var yuanbaoSaved: String {
                    ModuleLocalization.localized("settings.ai.web_research.yuanbao_saved", bundle: .module)
                }
                static var yuanbaoOpenSummary: String {
                    ModuleLocalization.localized("settings.ai.web_research.yuanbao_open_summary", bundle: .module)
                }
                static var openWebSearchEnabled: String {
                    ModuleLocalization.localized("settings.ai.web_research.open_web_search_enabled", bundle: .module)
                }
                static var openWebSearchEngines: String {
                    ModuleLocalization.localized("settings.ai.web_research.open_web_search_engines", bundle: .module)
                }
                static var openWebSearchHelp: String {
                    ModuleLocalization.localized("settings.ai.web_research.open_web_search_help", bundle: .module)
                }
                static var cascadeFooter: String {
                    ModuleLocalization.localized("settings.ai.web_research.cascade_footer", bundle: .module)
                }
                static var doctorCascadeOK: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_cascade_ok", bundle: .module)
                }
                static var doctorYuanbaoReady: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_yuanbao_ready", bundle: .module)
                }
                static var doctorYuanbaoMissing: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_yuanbao_missing", bundle: .module)
                }
                static var doctorOpenWebReady: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_open_web_ready", bundle: .module)
                }
                static var doctorOpenWebMissing: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_open_web_missing", bundle: .module)
                }
                static var doctorTinySkipped: String {
                    ModuleLocalization.localized("settings.ai.web_research.doctor_tiny_skipped", bundle: .module)
                }
            }

            static var providersSection: String { ModuleLocalization.localized("settings.ai.providers_section", bundle: .module) }
            static var providersFooter: String { ModuleLocalization.localized("settings.ai.providers_footer", bundle: .module) }
            static var emptyProviders: String { ModuleLocalization.localized("settings.ai.empty_providers", bundle: .module) }
            static var addProvider: String { ModuleLocalization.localized("settings.ai.add_provider", bundle: .module) }
            static var removeProvider: String { ModuleLocalization.localized("settings.ai.remove_provider", bundle: .module) }
            static var disabledBadge: String { ModuleLocalization.localized("settings.ai.disabled_badge", bundle: .module) }
            static var providersColumn: String { ModuleLocalization.localized("settings.ai.providers_column", bundle: .module) }
            static var modelsColumn: String { ModuleLocalization.localized("settings.ai.models_column", bundle: .module) }
            static var selectProviderHint: String { ModuleLocalization.localized("settings.ai.select_provider_hint", bundle: .module) }
            static var protocolKind: String { ModuleLocalization.localized("settings.ai.protocol_kind", bundle: .module) }
            static var setAsDefault: String { ModuleLocalization.localized("settings.ai.set_as_default", bundle: .module) }
            static var defaultBadge: String { ModuleLocalization.localized("settings.ai.default_badge", bundle: .module) }
            static var addProviderSheetTitle: String { ModuleLocalization.localized("settings.ai.add_provider_sheet_title", bundle: .module) }
            static var editProviderSheetTitle: String { ModuleLocalization.localized("settings.ai.edit_provider_sheet_title", bundle: .module) }
            static var editProvider: String { ModuleLocalization.localized("settings.ai.edit_provider", bundle: .module) }
            static var reorderProvidersHint: String { ModuleLocalization.localized("settings.ai.reorder_providers_hint", bundle: .module) }
            static var addModelSheetTitle: String { ModuleLocalization.localized("settings.ai.add_model_sheet_title", bundle: .module) }
            static var fetchModelsSheetTitle: String { ModuleLocalization.localized("settings.ai.fetch_models_sheet_title", bundle: .module) }
            static var providerDetailSection: String { ModuleLocalization.localized("settings.ai.provider_detail_section", bundle: .module) }
            static var displayName: String { ModuleLocalization.localized("settings.ai.display_name", bundle: .module) }
            static var baseURL: String { ModuleLocalization.localized("settings.ai.base_url", bundle: .module) }
            static var apiKey: String { ModuleLocalization.localized("settings.ai.api_key", bundle: .module) }
            static var saveAPIKey: String { ModuleLocalization.localized("settings.ai.save_api_key", bundle: .module) }
            static var apiKeySaved: String { ModuleLocalization.localized("settings.ai.api_key_saved", bundle: .module) }
            static var showAPIKey: String { ModuleLocalization.localized("settings.ai.show_api_key", bundle: .module) }
            static var hideAPIKey: String { ModuleLocalization.localized("settings.ai.hide_api_key", bundle: .module) }
            static var noAPIKeyNeeded: String { ModuleLocalization.localized("settings.ai.no_api_key_needed", bundle: .module) }
            static var testConnection: String { ModuleLocalization.localized("settings.ai.test_connection", bundle: .module) }
            static var modelsSection: String { ModuleLocalization.localized("settings.ai.models_section", bundle: .module) }
            static var modelsEmpty: String { ModuleLocalization.localized("settings.ai.models_empty", bundle: .module) }
            static var modelsFooter: String { ModuleLocalization.localized("settings.ai.models_footer", bundle: .module) }
            static var removeModel: String { ModuleLocalization.localized("settings.ai.remove_model", bundle: .module) }
            static var customModelID: String { ModuleLocalization.localized("settings.ai.custom_model_id", bundle: .module) }
            static var customModelName: String { ModuleLocalization.localized("settings.ai.custom_model_name", bundle: .module) }
            static var addModel: String { ModuleLocalization.localized("settings.ai.add_model", bundle: .module) }
            static var manualAddSection: String { ModuleLocalization.localized("settings.ai.manual_add_section", bundle: .module) }
            static var manualAddFooter: String { ModuleLocalization.localized("settings.ai.manual_add_footer", bundle: .module) }
            static var fetchModels: String { ModuleLocalization.localized("settings.ai.fetch_models", bundle: .module) }
            static var addSelectedModels: String { ModuleLocalization.localized("settings.ai.add_selected_models", bundle: .module) }
            static var selectAllDiscovered: String { ModuleLocalization.localized("settings.ai.select_all_discovered", bundle: .module) }
            static var clearDiscoveredSelection: String {
                ModuleLocalization.localized("settings.ai.clear_discovered_selection", bundle: .module)
            }
            static var modelAlreadyAdded: String { ModuleLocalization.localized("settings.ai.model_already_added", bundle: .module) }
            static var discoveredModelsHeader: String { ModuleLocalization.localized("settings.ai.discovered_models_header", bundle: .module) }
            static var fetchModelsFooter: String { ModuleLocalization.localized("settings.ai.fetch_models_footer", bundle: .module) }
            static var fetchModelsEmpty: String { ModuleLocalization.localized("settings.ai.fetch_models_empty", bundle: .module) }
            static var fetchModelsDecodeFailed: String {
                ModuleLocalization.localized("settings.ai.fetch_models_decode_failed", bundle: .module)
            }

            static func fetchModelsSuccess(_ total: Int, _ available: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "settings.ai.fetch_models_success %lld %lld",
                        bundle: .module
                    ),
                    Int64(total),
                    Int64(available)
                )
            }

            static func discoveredAllAdded(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "settings.ai.discovered_all_added %lld",
                        bundle: .module
                    ),
                    Int64(count)
                )
            }

            static func discoveredSkippedAdded(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "settings.ai.discovered_skipped_added %lld",
                        bundle: .module
                    ),
                    Int64(count)
                )
            }

            static var defaultsSection: String { ModuleLocalization.localized("settings.ai.defaults_section", bundle: .module) }
            static var defaultsFooter: String { ModuleLocalization.localized("settings.ai.defaults_footer", bundle: .module) }
            static var chatModeSection: String { ModuleLocalization.localized("settings.ai.chat_mode_section", bundle: .module) }
            static var chatModeSwitchStyle: String {
                ModuleLocalization.localized("settings.ai.chat_mode_switch_style", bundle: .module)
            }
            static var chatModeManual: String {
                ModuleLocalization.localized("settings.ai.chat_mode_manual", bundle: .module)
            }
            static var chatModeAuto: String {
                ModuleLocalization.localized("settings.ai.chat_mode_auto", bundle: .module)
            }
            static var autoSwitchChatMode: String {
                ModuleLocalization.localized("settings.ai.auto_switch_chat_mode", bundle: .module)
            }
            static var autoSwitchChatModeFooter: String {
                ModuleLocalization.localized("settings.ai.auto_switch_chat_mode_footer", bundle: .module)
            }
            static var actionApprovalSection: String {
                ModuleLocalization.localized("settings.ai.action_approval_section", bundle: .module)
            }
            static var requireActionApproval: String {
                ModuleLocalization.localized("settings.ai.require_action_approval", bundle: .module)
            }
            static var requireActionApprovalFooter: String {
                ModuleLocalization.localized("settings.ai.require_action_approval_footer", bundle: .module)
            }
            static var requireFileOpApproval: String {
                ModuleLocalization.localized("settings.ai.require_file_op_approval", bundle: .module)
            }
            static var requireFileOpApprovalFooter: String {
                ModuleLocalization.localized("settings.ai.require_file_op_approval_footer", bundle: .module)
            }
            static var taskAcceptanceSection: String {
                ModuleLocalization.localized("settings.ai.task_acceptance_section", bundle: .module)
            }
            static var taskAcceptanceEnabled: String {
                ModuleLocalization.localized("settings.ai.task_acceptance_enabled", bundle: .module)
            }
            static var taskAcceptanceEnabledFooter: String {
                ModuleLocalization.localized("settings.ai.task_acceptance_enabled_footer", bundle: .module)
            }
            static var taskAcceptanceWorkflowFooter: String {
                ModuleLocalization.localized("settings.ai.task_acceptance_workflow_footer", bundle: .module)
            }
            static var workflowAutoStartAfterPlan: String {
                ModuleLocalization.localized("settings.ai.workflow_auto_start_after_plan", bundle: .module)
            }
            static var workflowAutoStartAfterPlanFooter: String {
                ModuleLocalization.localized(
                    "settings.ai.workflow_auto_start_after_plan_footer",
                    bundle: .module
                )
            }
            static var workflowDefaultAdvanceMode: String {
                ModuleLocalization.localized("settings.ai.workflow_default_advance_mode", bundle: .module)
            }
            static var workflowDefaultAdvanceModeFooter: String {
                ModuleLocalization.localized(
                    "settings.ai.workflow_default_advance_mode_footer",
                    bundle: .module
                )
            }
            static var workflowAdvanceAutomatic: String {
                ModuleLocalization.localized("settings.ai.workflow_advance_automatic", bundle: .module)
            }
            static var workflowAdvanceManual: String {
                ModuleLocalization.localized("settings.ai.workflow_advance_manual", bundle: .module)
            }
            static var workflowPreferRuleLibrary: String {
                ModuleLocalization.localized("settings.ai.workflow_prefer_rule_library", bundle: .module)
            }
            static var workflowAutoSaveOnSuccess: String {
                ModuleLocalization.localized("settings.ai.workflow_auto_save_on_success", bundle: .module)
            }
            static var workflowRuleMatchThreshold: String {
                ModuleLocalization.localized("settings.ai.workflow_rule_match_threshold", bundle: .module)
            }
            static var workflowRulesPrefsHeader: String {
                ModuleLocalization.localized("settings.ai.workflow_rules_prefs_header", bundle: .module)
            }
            static var workflowRulesPrefsFooter: String {
                ModuleLocalization.localized("settings.ai.workflow_rules_prefs_footer", bundle: .module)
            }
            static var workflowRulesListHeader: String {
                ModuleLocalization.localized("settings.ai.workflow_rules_list_header", bundle: .module)
            }
            static var workflowRulesEmpty: String {
                ModuleLocalization.localized("settings.ai.workflow_rules_empty", bundle: .module)
            }
            static var workflowRuleEnabled: String {
                ModuleLocalization.localized("settings.ai.workflow_rule_enabled", bundle: .module)
            }
            static var workflowRuleShowDetail: String {
                ModuleLocalization.localized("settings.ai.workflow_rule_show_detail", bundle: .module)
            }
            static var workflowRuleDuplicate: String {
                ModuleLocalization.localized("settings.ai.workflow_rule_duplicate", bundle: .module)
            }
            static var workflowRuleDelete: String {
                ModuleLocalization.localized("settings.ai.workflow_rule_delete", bundle: .module)
            }
            static var workflowMatchProbeHeader: String {
                ModuleLocalization.localized("settings.ai.workflow_match_probe_header", bundle: .module)
            }
            static var workflowMatchProbeFooter: String {
                ModuleLocalization.localized("settings.ai.workflow_match_probe_footer", bundle: .module)
            }
            static var workflowMatchProbePlaceholder: String {
                ModuleLocalization.localized("settings.ai.workflow_match_probe_placeholder", bundle: .module)
            }
            static var workflowMatchProbeAction: String {
                ModuleLocalization.localized("settings.ai.workflow_match_probe_action", bundle: .module)
            }
            static var workflowMatchProbeEmpty: String {
                ModuleLocalization.localized("settings.ai.workflow_match_probe_empty", bundle: .module)
            }
            static var workflowSnapshotsHeader: String {
                ModuleLocalization.localized("settings.ai.workflow_snapshots_header", bundle: .module)
            }
            static var workflowSnapshotsFooter: String {
                ModuleLocalization.localized("settings.ai.workflow_snapshots_footer", bundle: .module)
            }
            static var workflowSnapshotsEmpty: String {
                ModuleLocalization.localized("settings.ai.workflow_snapshots_empty", bundle: .module)
            }
            static var workflowSnapshotImport: String {
                ModuleLocalization.localized("settings.ai.workflow_snapshot_import", bundle: .module)
            }
            static var taskAcceptanceMaxRounds: String {
                ModuleLocalization.localized("settings.ai.task_acceptance_max_rounds", bundle: .module)
            }
            static var taskAcceptanceMaxRoundsFooter: String {
                ModuleLocalization.localized("settings.ai.task_acceptance_max_rounds_footer", bundle: .module)
            }
            static var taskAcceptanceVisionEnabled: String {
                ModuleLocalization.localized("settings.ai.task_acceptance_vision_enabled", bundle: .module)
            }
            static var taskAcceptanceVisionEnabledFooter: String {
                ModuleLocalization.localized("settings.ai.task_acceptance_vision_enabled_footer", bundle: .module)
            }
            static var taskAcceptanceChecksHeader: String {
                ModuleLocalization.localized("settings.ai.task_acceptance_checks_header", bundle: .module)
            }
            static var taskAcceptanceTemplatesHeader: String {
                ModuleLocalization.localized("settings.ai.task_acceptance_templates_header", bundle: .module)
            }
            static var localActionsSection: String {
                ModuleLocalization.localized("settings.ai.local_actions_section", bundle: .module)
            }
            static var localActionsFooter: String {
                ModuleLocalization.localized("settings.ai.local_actions_footer", bundle: .module)
            }
            static var localActionsDestructive: String {
                ModuleLocalization.localized("settings.ai.local_actions_destructive", bundle: .module)
            }
            static func localActionsFields(_ fields: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "settings.ai.local_actions_fields %@",
                        bundle: .module
                    ),
                    fields
                )
            }
            static var skillsSection: String {
                ModuleLocalization.localized("settings.ai.skills_section", bundle: .module)
            }
            static var skillsFooter: String {
                ModuleLocalization.localized("settings.ai.skills_footer", bundle: .module)
            }
            static var skillMatchMode: String {
                ModuleLocalization.localized("settings.ai.skill_match_mode", bundle: .module)
            }
            static var skillMatchOff: String {
                ModuleLocalization.localized("settings.ai.skill_match_off", bundle: .module)
            }
            static var skillMatchSuggest: String {
                ModuleLocalization.localized("settings.ai.skill_match_suggest", bundle: .module)
            }
            static var skillMatchAuto: String {
                ModuleLocalization.localized("settings.ai.skill_match_auto", bundle: .module)
            }
            static var skillAutoConfidence: String {
                ModuleLocalization.localized("settings.ai.skill_auto_confidence", bundle: .module)
            }
            static var skillInstalledEmpty: String {
                ModuleLocalization.localized("settings.ai.skill_installed_empty", bundle: .module)
            }
            static var skillUninstall: String {
                ModuleLocalization.localized("settings.ai.skill_uninstall", bundle: .module)
            }
            static var skillBlacklist: String {
                ModuleLocalization.localized("settings.ai.skill_blacklist", bundle: .module)
            }
            static var skillHubSearch: String {
                ModuleLocalization.localized("settings.ai.skill_hub_search", bundle: .module)
            }
            static var skillHubInstall: String {
                ModuleLocalization.localized("settings.ai.skill_hub_install", bundle: .module)
            }
            static var skillHubInstallSuccess: String {
                ModuleLocalization.localized("settings.ai.skill_hub_install_success", bundle: .module)
            }
            static var skillSourceBuiltin: String {
                ModuleLocalization.localized("settings.ai.skill_source_builtin", bundle: .module)
            }
            static var skillSourceInstalled: String {
                ModuleLocalization.localized("settings.ai.skill_source_installed", bundle: .module)
            }
            static var skillSourceCatalog: String {
                ModuleLocalization.localized("settings.ai.skill_source_catalog", bundle: .module)
            }
            static var defaultGlobal: String { ModuleLocalization.localized("settings.ai.default_global", bundle: .module) }
            static var defaultVision: String { ModuleLocalization.localized("settings.ai.default_vision", bundle: .module) }
            static var defaultCode: String { ModuleLocalization.localized("settings.ai.default_code", bundle: .module) }
            static var defaultLongContext: String { ModuleLocalization.localized("settings.ai.default_long_context", bundle: .module) }
            static var defaultNone: String { ModuleLocalization.localized("settings.ai.default_none", bundle: .module) }
            static var toolsSection: String { ModuleLocalization.localized("settings.ai.tools_section", bundle: .module) }
            static var installCLI: String { ModuleLocalization.localized("settings.ai.install_cli", bundle: .module) }
            static var installCLIFooter: String { ModuleLocalization.localized("settings.ai.install_cli_footer", bundle: .module) }
            static var usageSection: String { ModuleLocalization.localized("settings.ai.usage_section", bundle: .module) }
            static var usageEmpty: String { ModuleLocalization.localized("settings.ai.usage_empty", bundle: .module) }
            static var usageReset: String { ModuleLocalization.localized("settings.ai.usage_reset", bundle: .module) }
            static var usageFooter: String { ModuleLocalization.localized("settings.ai.usage_footer", bundle: .module) }

            static func usageSummary(_ requests: Int, _ tokens: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "settings.ai.usage_summary %lld %lld",
                        bundle: .module
                    ),
                    Int64(requests),
                    Int64(tokens)
                )
            }

            static func usageRow(_ requests: Int, _ tokens: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "settings.ai.usage_row %lld %lld",
                        bundle: .module
                    ),
                    Int64(requests),
                    Int64(tokens)
                )
            }
            static var installCLIMissingBinary: String {
                ModuleLocalization.localized("settings.ai.install_cli_missing_binary", bundle: .module)
            }
            static var installCLISuccess: String {
                ModuleLocalization.localized("settings.ai.install_cli_success", bundle: .module)
            }
            static func installCLIFailed(_ path: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("settings.ai.install_cli_failed %@", bundle: .module),
                    path
                )
            }
            static var testInvalidURL: String { ModuleLocalization.localized("settings.ai.test_invalid_url", bundle: .module) }
            static var testMissingKey: String { ModuleLocalization.localized("settings.ai.test_missing_key", bundle: .module) }
            static var testNoHTTPResponse: String { ModuleLocalization.localized("settings.ai.test_no_http_response", bundle: .module) }

            static func testSuccess(_ status: Int, _ bytes: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "settings.ai.test_success %lld %lld",
                        bundle: .module
                    ),
                    Int64(status),
                    Int64(bytes)
                )
            }

            static func testHTTPError(_ status: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "settings.ai.test_http_error %lld",
                        bundle: .module
                    ),
                    Int64(status)
                )
            }
        }

        enum Shortcuts {
            static var globalToggle: String { ModuleLocalization.localized("settings.shortcut.global_toggle", bundle: .module) }
            static var globalToggleEnabled: String { ModuleLocalization.localized("settings.shortcut.global_toggle_enabled", bundle: .module) }
            static var globalToggleFooter: String { ModuleLocalization.localized("settings.shortcut.global_toggle_footer", bundle: .module) }
            static var reset: String { ModuleLocalization.localized("settings.shortcut.reset", bundle: .module) }
            static var clickToRecord: String { ModuleLocalization.localized("settings.shortcut.click_to_record", bundle: .module) }
            static var recordingHint: String { ModuleLocalization.localized("settings.shortcut.recording_hint", bundle: .module) }
            static var recordingPlaceholder: String { ModuleLocalization.localized("settings.shortcut.recording_placeholder", bundle: .module) }
            static var cheatSheet: String { ModuleLocalization.localized("settings.shortcut.cheat_sheet", bundle: .module) }
            static var closeDetachedPreview: String { ModuleLocalization.localized("settings.shortcut.close_detached_preview", bundle: .module) }
            static var copyPath: String { ModuleLocalization.localized("settings.shortcut.copy_path", bundle: .module) }
            static var previewTextEdit: String { ModuleLocalization.localized("settings.shortcut.preview_text_edit", bundle: .module) }

            static func category(_ id: String) -> String {
                ModuleLocalization.localizedFromTable("settings.shortcuts.category.\(id)", bundle: .module)
            }
        }

        enum General {
            static var blankDoubleClick: String { ModuleLocalization.localized("settings.blank_double_click", bundle: .module) }
            static var blankActionParent: String { ModuleLocalization.localized("settings.blank_action.parent", bundle: .module) }
            static var blankActionTerminal: String { ModuleLocalization.localized("settings.blank_action.terminal", bundle: .module) }
            static var windowSnap: String { ModuleLocalization.localized("settings.window_snap", bundle: .module) }
            static var fileListRowHover: String { ModuleLocalization.localized("settings.file_list.row_hover_highlight", bundle: .module) }
            static var singleWindowMode: String { ModuleLocalization.localized("settings.general.single_window_mode", bundle: .module) }
            static var singleWindowModeFooter: String { ModuleLocalization.localized("settings.general.single_window_mode_footer", bundle: .module) }
            static var rightPanelMode: String { ModuleLocalization.localized("settings.general.right_panel_mode", bundle: .module) }
            static var rightPanelPinned: String { ModuleLocalization.localized("settings.general.right_panel_pinned", bundle: .module) }
            static var rightPanelAuto: String { ModuleLocalization.localized("settings.general.right_panel_auto", bundle: .module) }
            static var rightPanelModeFooter: String { ModuleLocalization.localized("settings.general.right_panel_mode_footer", bundle: .module) }
            static var rightPanelAutoHiddenNotice: String { ModuleLocalization.localized("settings.general.right_panel_auto_hidden_notice", bundle: .module) }
            static var rightPanelLayout: String { ModuleLocalization.localized("settings.general.right_panel_layout", bundle: .module) }
            static var rightPanelLayoutStack: String { ModuleLocalization.localized("settings.general.right_panel_layout.stack", bundle: .module) }
            static var rightPanelLayoutTabs: String { ModuleLocalization.localized("settings.general.right_panel_layout.tabs", bundle: .module) }
            static var rightPanelLayoutFooter: String { ModuleLocalization.localized("settings.general.right_panel_layout_footer", bundle: .module) }
            static var maxBottomColumns: String { ModuleLocalization.localized("settings.general.max_bottom_columns", bundle: .module) }
            static var maxBottomColumnsFooter: String { ModuleLocalization.localized("settings.general.max_bottom_columns_footer", bundle: .module) }
            static var interfaceLanguage: String { ModuleLocalization.localized("settings.general.interface_language", bundle: .module) }
            static var interfaceLanguageFooter: String { ModuleLocalization.localized("settings.general.interface_language_footer", bundle: .module) }
            static var browseSection: String { ModuleLocalization.localized("settings.general.browse_section", bundle: .module) }
            static var browseSectionFooter: String { ModuleLocalization.localized("settings.general.browse_section_footer", bundle: .module) }
            static var autoFolderSize: String { ModuleLocalization.localized("settings.general.auto_folder_size", bundle: .module) }
            static var useIconPreview: String { ModuleLocalization.localized("settings.general.use_icon_preview", bundle: .module) }
            static var hoverPreview: String { ModuleLocalization.localized("settings.general.hover_preview", bundle: .module) }
        }

        enum DefaultViewer {
            static var title: String { ModuleLocalization.localized("settings.default_viewer.title", bundle: .module) }
            static var current: String { ModuleLocalization.localized("settings.default_viewer.current", bundle: .module) }
            static var set: String { ModuleLocalization.localized("settings.default_viewer.set", bundle: .module) }
            static var restoreFinder: String { ModuleLocalization.localized("settings.default_viewer.restore_finder", bundle: .module) }
            static var restartHint: String { ModuleLocalization.localized("settings.default_viewer.restart_hint", bundle: .module) }
            static var setSuccess: String { ModuleLocalization.localized("settings.default_viewer.set_success", bundle: .module) }
            static var restoreSuccess: String { ModuleLocalization.localized("settings.default_viewer.restore_success", bundle: .module) }
        }

        enum Git {
            static var title: String { ModuleLocalization.localized("settings.git.title", bundle: .module) }
            static var executable: String { ModuleLocalization.localized("settings.git.executable", bundle: .module) }
            static var version: String { ModuleLocalization.localized("settings.git.version", bundle: .module) }
            static var choose: String { ModuleLocalization.localized("settings.git.choose", bundle: .module) }
            static var reset: String { ModuleLocalization.localized("settings.git.reset", bundle: .module) }
            static var footer: String { ModuleLocalization.localized("settings.git.footer", bundle: .module) }
            static var notFound: String { ModuleLocalization.localized("settings.git.not_found", bundle: .module) }
            static var invalidExecutable: String { ModuleLocalization.localized("settings.git.invalid_executable", bundle: .module) }
            static var choosePanelTitle: String { ModuleLocalization.localized("settings.git.choose_panel_title", bundle: .module) }
        }

        enum Snippets {
            static var displayMode: String { ModuleLocalization.localized("settings.snippets.display_mode", bundle: .module) }
            static var displayStandard: String { ModuleLocalization.localized("settings.snippets.display.standard", bundle: .module) }
            static var displayMinimal: String { ModuleLocalization.localized("settings.snippets.display.minimal", bundle: .module) }
            static var outputColorScheme: String { ModuleLocalization.localized("settings.snippets.output_color_scheme", bundle: .module) }
            static var outputColorDark: String { ModuleLocalization.localized("settings.snippets.output_color.dark", bundle: .module) }
            static var outputColorLight: String { ModuleLocalization.localized("settings.snippets.output_color.light", bundle: .module) }
            static var outputColorGray: String { ModuleLocalization.localized("settings.snippets.output_color.gray", bundle: .module) }
            static var outputAppearanceSection: String {
                ModuleLocalization.localized("settings.snippets.output_appearance_section", bundle: .module)
            }
            static var outputAppearanceFooter: String {
                ModuleLocalization.localized("settings.snippets.output_appearance_footer", bundle: .module)
            }
            static var pinRecent: String { ModuleLocalization.localized("settings.pin_recent_snippets", bundle: .module) }
            static var autoShowOutput: String { ModuleLocalization.localized("settings.auto_show_output", bundle: .module) }
            static var confirmDestructive: String { ModuleLocalization.localized("settings.confirm_destructive", bundle: .module) }
            static var recordingSection: String { ModuleLocalization.localized("settings.snippets.recording_section", bundle: .module) }
            static var recordingSectionFooter: String {
                ModuleLocalization.localized("settings.snippets.recording_section_footer", bundle: .module)
            }
            static var recordingGeneralizePaths: String {
                ModuleLocalization.localized("settings.snippets.recording_generalize_paths", bundle: .module)
            }
            static var recordingShowBanner: String {
                ModuleLocalization.localized("settings.snippets.recording_show_banner", bundle: .module)
            }

            static func jobConcurrencyLimit(_ count: Int) -> String {
                ModuleLocalization.localized("settings.job_concurrency_limit \(count)", bundle: .module)
            }
        }

        enum Preview {
            static var detachedBrowse: String { ModuleLocalization.localized("settings.preview.detached_browse", bundle: .module) }
            static var detachedBrowseFooter: String { ModuleLocalization.localized("settings.preview.detached_browse.footer", bundle: .module) }
            static var detachedBrowseToggle: String { ModuleLocalization.localized("settings.preview.detached_browse.toggle", bundle: .module) }
            static var codeLineNumbers: String { ModuleLocalization.localized("settings.preview.code_line_numbers", bundle: .module) }
            static var codeLineNumbersFooter: String { ModuleLocalization.localized("settings.preview.code_line_numbers.footer", bundle: .module) }
            static var codeLineNumbersToggle: String { ModuleLocalization.localized("settings.preview.code_line_numbers.toggle", bundle: .module) }
            static var folderContents: String { ModuleLocalization.localized("settings.preview.folder_contents", bundle: .module) }
            static var folderContentsFooter: String { ModuleLocalization.localized("settings.preview.folder_contents.footer", bundle: .module) }
            static var folderContentsToggle: String { ModuleLocalization.localized("settings.preview.folder_contents.toggle", bundle: .module) }
            static var noRulesHint: String { ModuleLocalization.localized("settings.preview.no_rules_hint", bundle: .module) }
            static var customTypes: String { ModuleLocalization.localized("settings.preview.custom_types", bundle: .module) }
            static var addRule: String { ModuleLocalization.localized("settings.preview.add_rule", bundle: .module) }
            static var exportRules: String { ModuleLocalization.localized("settings.preview.export_rules", bundle: .module) }
            static var importRules: String { ModuleLocalization.localized("settings.preview.import_rules", bundle: .module) }
            static var builtinCatalog: String { ModuleLocalization.localized("settings.preview.builtin_catalog", bundle: .module) }
            static var overrideBuiltin: String { ModuleLocalization.localized("settings.preview.override_builtin", bundle: .module) }
            static var disabled: String { ModuleLocalization.localized("settings.preview.disabled", bundle: .module) }
            static var addRuleTitle: String { ModuleLocalization.localized("settings.preview.add_rule_title", bundle: .module) }
            static var editRuleTitle: String { ModuleLocalization.localized("settings.preview.edit_rule_title", bundle: .module) }
            static var extensionsField: String { ModuleLocalization.localized("settings.preview.extensions_field", bundle: .module) }
            static var previewMode: String { ModuleLocalization.localized("settings.preview.preview_mode", bundle: .module) }
            static var overrideBuiltinToggle: String { ModuleLocalization.localized("settings.preview.override_builtin_toggle", bundle: .module) }
            static var enabledToggle: String { ModuleLocalization.localized("settings.preview.enabled_toggle", bundle: .module) }
            static var extensionlessLabel: String { ModuleLocalization.localized("settings.preview.extensionless_label", bundle: .module) }
            static var validationExtensions: String { ModuleLocalization.localized("settings.preview.validation_extensions", bundle: .module) }
            static var importExportTitle: String { ModuleLocalization.localized("settings.preview.import_export_title", bundle: .module) }
            static var exportPanelTitle: String { ModuleLocalization.localized("settings.preview.export_panel_title", bundle: .module) }
            static var importPanelTitle: String { ModuleLocalization.localized("settings.preview.import_panel_title", bundle: .module) }
            static var importMethodTitle: String { ModuleLocalization.localized("settings.preview.import_method_title", bundle: .module) }
            static var importMethodMessage: String { ModuleLocalization.localized("settings.preview.import_method_message", bundle: .module) }
            static var importMerge: String { ModuleLocalization.localized("settings.preview.import.merge", bundle: .module) }
            static var importReplace: String { ModuleLocalization.localized("settings.preview.import.replace", bundle: .module) }
            static var importComplete: String { ModuleLocalization.localized("settings.preview.import_complete", bundle: .module) }

            static func exportSuccess(_ count: Int) -> String {
                ModuleLocalization.localized("settings.preview.export_success \(count)", bundle: .module)
            }

            static func unavailableTitle(_ displayExtension: String) -> String {
                ModuleLocalization.localized("settings.preview.unavailable_title \(displayExtension)", bundle: .module)
            }

            static var unavailableHint: String { ModuleLocalization.localized("settings.preview.unavailable_hint", bundle: .module) }
            static var previewAsText: String { ModuleLocalization.localized("settings.preview.preview_as_text", bundle: .module) }
            static var previewQuickLook: String { ModuleLocalization.localized("settings.preview.preview_quicklook", bundle: .module) }
            static var openInSettings: String { ModuleLocalization.localized("settings.preview.open_in_settings", bundle: .module) }
            static var customize: String { ModuleLocalization.localized("settings.preview.customize", bundle: .module) }
            static var openBehavior: String { ModuleLocalization.localized("settings.preview.open_behavior", bundle: .module) }
            static var openBehaviorFooter: String { ModuleLocalization.localized("settings.preview.open_behavior.footer", bundle: .module) }
            static var doubleClick: String { ModuleLocalization.localized("settings.preview.double_click", bundle: .module) }
            static var archiveDoubleClick: String { ModuleLocalization.localized("settings.preview.archive_double_click", bundle: .module) }
            static var externalOpen: String { ModuleLocalization.localized("settings.preview.external_open", bundle: .module) }
            static var externalMultiImage: String { ModuleLocalization.localized("settings.preview.external_multi_image", bundle: .module) }

            enum DoubleClick {
                static var defaultApp: String { ModuleLocalization.localized("settings.preview.double_click.default_app", bundle: .module) }
                static var standalonePreview: String { ModuleLocalization.localized("settings.preview.double_click.standalone_preview", bundle: .module) }
                static var sidebarPreview: String { ModuleLocalization.localized("settings.preview.double_click.sidebar_preview", bundle: .module) }
            }

            enum ArchiveDoubleClick {
                static var extract: String { ModuleLocalization.localized("settings.preview.archive_double_click.extract", bundle: .module) }
                static var preview: String { ModuleLocalization.localized("settings.preview.archive_double_click.preview", bundle: .module) }
            }

            enum ExternalOpen {
                static var standaloneOnly: String { ModuleLocalization.localized("settings.preview.external_open.standalone_only", bundle: .module) }
                static var browserAndSelect: String { ModuleLocalization.localized("settings.preview.external_open.browser_and_select", bundle: .module) }
            }

            enum ExternalMultiImage {
                static var singleWindowWithStrip: String { ModuleLocalization.localized("settings.preview.external_multi_image.single_window_with_strip", bundle: .module) }
                static var oneWindowPerFile: String { ModuleLocalization.localized("settings.preview.external_multi_image.one_window_per_file", bundle: .module) }
            }

            enum HandlerGroup {
                static var title: String { ModuleLocalization.localized("settings.preview.handler_group.title", bundle: .module) }
                static var footer: String { ModuleLocalization.localized("settings.preview.handler_group.footer", bundle: .module) }
                static var restartHint: String { ModuleLocalization.localized("settings.preview.handler_group.restart_hint", bundle: .module) }
                static var image: String { ModuleLocalization.localized("settings.preview.handler_group.image", bundle: .module) }
                static var imageHint: String { ModuleLocalization.localized("settings.preview.handler_group.image.hint", bundle: .module) }
                static var pdf: String { ModuleLocalization.localized("settings.preview.handler_group.pdf", bundle: .module) }
                static var textAndCode: String { ModuleLocalization.localized("settings.preview.handler_group.text_and_code", bundle: .module) }
                static var media: String { ModuleLocalization.localized("settings.preview.handler_group.media", bundle: .module) }
                static var office: String { ModuleLocalization.localized("settings.preview.handler_group.office", bundle: .module) }

                static func currentHandler(_ name: String) -> String {
                    ModuleLocalization.localized("settings.preview.handler_group.current_handler \(name)", bundle: .module)
                }

                static func setSuccess(_ groupName: String) -> String {
                    ModuleLocalization.localized("settings.preview.handler_group.set_success \(groupName)", bundle: .module)
                }

                static func restoreSuccess(_ groupName: String) -> String {
                    ModuleLocalization.localized("settings.preview.handler_group.restore_success \(groupName)", bundle: .module)
                }
            }

            enum Mode {
                static var text: String { ModuleLocalization.localized("settings.preview.mode.text", bundle: .module) }
                static var markdown: String { ModuleLocalization.localized("settings.preview.mode.markdown", bundle: .module) }
                static var html: String { ModuleLocalization.localized("settings.preview.mode.html", bundle: .module) }
                static var quickLook: String { ModuleLocalization.localized("settings.preview.mode.quicklook", bundle: .module) }
                static var image: String { ModuleLocalization.localized("settings.preview.mode.image", bundle: .module) }
                static var pdf: String { ModuleLocalization.localized("settings.preview.mode.pdf", bundle: .module) }
                static var media: String { ModuleLocalization.localized("settings.preview.mode.media", bundle: .module) }
                static var archive: String { ModuleLocalization.localized("settings.preview.mode.archive", bundle: .module) }

                static var textDetail: String { ModuleLocalization.localized("settings.preview.mode.text.detail", bundle: .module) }
                static var markdownDetail: String { ModuleLocalization.localized("settings.preview.mode.markdown.detail", bundle: .module) }
                static var htmlDetail: String { ModuleLocalization.localized("settings.preview.mode.html.detail", bundle: .module) }
                static var quickLookDetail: String { ModuleLocalization.localized("settings.preview.mode.quicklook.detail", bundle: .module) }
                static var imageDetail: String { ModuleLocalization.localized("settings.preview.mode.image.detail", bundle: .module) }
                static var pdfDetail: String { ModuleLocalization.localized("settings.preview.mode.pdf.detail", bundle: .module) }
                static var mediaDetail: String { ModuleLocalization.localized("settings.preview.mode.media.detail", bundle: .module) }
                static var archiveDetail: String { ModuleLocalization.localized("settings.preview.mode.archive.detail", bundle: .module) }
            }
        }
    }

    enum Archive {
        static var jobCompress: String { ModuleLocalization.localized("archive.job.compress", bundle: .module) }
        static var jobExtract: String { ModuleLocalization.localized("archive.job.extract", bundle: .module) }
        static var hintNetworkSlow: String { ModuleLocalization.localized("archive.hint.network_slow", bundle: .module) }
        static var errorEncrypted: String { ModuleLocalization.localized("archive.error.encrypted", bundle: .module) }
        static var errorUnsupported: String { ModuleLocalization.localized("archive.error.unsupported", bundle: .module) }
        static var passwordTitle: String { ModuleLocalization.localized("archive.password.title", bundle: .module) }
        static var passwordPlaceholder: String { ModuleLocalization.localized("archive.password.placeholder", bundle: .module) }

        static func passwordMessage(_ archiveName: String) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("archive.password.message %@", bundle: .module),
                archiveName
            )
        }

        static func statusExtractingPartial(_ count: Int, _ archiveName: String, _ destinationName: String) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("archive.status.extracting_partial %lld %@ %@", bundle: .module),
                Int64(count),
                archiveName,
                destinationName
            )
        }

        static func statusCompressingItem(_ name: String) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("archive.status.compressing_item %@", bundle: .module),
                name
            )
        }

        static func statusCompressingCount(_ count: Int) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("archive.status.compressing_count %lld", bundle: .module),
                Int64(count)
            )
        }

        static func statusExtractingItem(_ archiveName: String, _ destinationName: String) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("archive.status.extracting_item %@ %@", bundle: .module),
                archiveName,
                destinationName
            )
        }

        static func statusExtractingCount(_ count: Int) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("archive.status.extracting_count %lld", bundle: .module),
                Int64(count)
            )
        }
    }

    enum Dock {
        enum Panel {
            static var output: String { ModuleLocalization.localized("dock.panel.output", bundle: .module) }
            /// 右侧标签栏标题：停靠到 trailing 时显示为「终端」，不再套一层「输出」。
            static var terminal: String { ModuleLocalization.localized("dock.panel.terminal", bundle: .module) }
            static var ai: String { ModuleLocalization.localized("dock.panel.ai", bundle: .module) }
        }

        enum Trailing {
            static var layoutMenu: String { ModuleLocalization.localized("dock.trailing.layout_menu", bundle: .module) }
            static var layoutStack: String { ModuleLocalization.localized("dock.trailing.layout_stack", bundle: .module) }
            static var layoutTabs: String { ModuleLocalization.localized("dock.trailing.layout_tabs", bundle: .module) }
            static var moveLeft: String { ModuleLocalization.localized("dock.trailing.move_left", bundle: .module) }
            static var moveRight: String { ModuleLocalization.localized("dock.trailing.move_right", bundle: .module) }
            static var moveUp: String { ModuleLocalization.localized("dock.trailing.move_up", bundle: .module) }
            static var moveDown: String { ModuleLocalization.localized("dock.trailing.move_down", bundle: .module) }
            static var closeTab: String { ModuleLocalization.localized("dock.trailing.close_tab", bundle: .module) }
        }

        enum Move {
            static var menu: String { ModuleLocalization.localized("dock.move.menu", bundle: .module) }
            static var toTrailing: String { ModuleLocalization.localized("dock.move.to_trailing", bundle: .module) }
            static var toBottom: String { ModuleLocalization.localized("dock.move.to_bottom", bundle: .module) }
        }

        enum Output {
            /// 显示/聚焦终端（单实例；原「新建底部输出」）。
            static var showTerminal: String { ModuleLocalization.localized("dock.output.new_bottom_panel", bundle: .module) }
        }

        enum Bottom {
            static var layoutMenu: String { ModuleLocalization.localized("dock.bottom.layout_menu", bundle: .module) }
            static var splitColumns: String { ModuleLocalization.localized("dock.bottom.split_columns", bundle: .module) }
            static var mergeTabs: String { ModuleLocalization.localized("dock.bottom.merge_tabs", bundle: .module) }
            static var moveToNewColumn: String { ModuleLocalization.localized("dock.bottom.move_to_new_column", bundle: .module) }
            static var splitNeedTwoTabs: String { ModuleLocalization.localized("dock.bottom.split_need_two_tabs", bundle: .module) }
        }
    }

    enum AI {
        enum Panel {
            static var placeholderTitle: String {
                ModuleLocalization.localized("ai.panel.placeholder_title", bundle: .module)
            }
            static var placeholderSubtitle: String {
                ModuleLocalization.localized("ai.panel.placeholder_subtitle", bundle: .module)
            }
            static var collapse: String {
                ModuleLocalization.localized("ai.panel.collapse", bundle: .module)
            }
            static var expand: String {
                ModuleLocalization.localized("ai.panel.expand", bundle: .module)
            }
            static var enterFullscreen: String {
                ModuleLocalization.localized("ai.panel.enter_fullscreen", bundle: .module)
            }
            static var exitFullscreen: String {
                ModuleLocalization.localized("ai.panel.exit_fullscreen", bundle: .module)
            }
            static var openSettings: String {
                ModuleLocalization.localized("ai.panel.open_settings", bundle: .module)
            }
        }

        enum WebResearch {
            static var disabled: String {
                ModuleLocalization.localized("ai.web_research.disabled", bundle: .module)
            }
            static var runtimeNotReady: String {
                ModuleLocalization.localized("ai.web_research.runtime_not_ready", bundle: .module)
            }
            static var deepRequiresMode: String {
                ModuleLocalization.localized("ai.web_research.deep_requires_mode", bundle: .module)
            }
            static var noAdapter: String {
                ModuleLocalization.localized("ai.web_research.no_adapter", bundle: .module)
            }
            static var invalidURL: String {
                ModuleLocalization.localized("ai.web_research.invalid_url", bundle: .module)
            }
            static var onlyHTTP: String {
                ModuleLocalization.localized("ai.web_research.only_http", bundle: .module)
            }
            static var privateHostBlocked: String {
                ModuleLocalization.localized("ai.web_research.private_host_blocked", bundle: .module)
            }
            static var invalidArgs: String {
                ModuleLocalization.localized("ai.web_research.invalid_args", bundle: .module)
            }
            static var searching: String {
                ModuleLocalization.localized("ai.web_research.searching", bundle: .module)
            }
            static var fetching: String {
                ModuleLocalization.localized("ai.web_research.fetching", bundle: .module)
            }
            static var sources: String {
                ModuleLocalization.localized("ai.web_research.sources", bundle: .module)
            }
            static var pathTitle: String {
                ModuleLocalization.localized("ai.web_research.path_title", bundle: .module)
            }
            static var pathHit: String {
                ModuleLocalization.localized("ai.web_research.path_hit", bundle: .module)
            }
            static var pathDirectURL: String {
                ModuleLocalization.localized("ai.web_research.path_direct_url", bundle: .module)
            }
            /// 兼容旧键名访问（测试/外部若仍引用）。
            static var pathFastPath: String { pathDirectURL }
            static var pathYuanbao: String {
                ModuleLocalization.localized("ai.web_research.path_yuanbao", bundle: .module)
            }
            static var pathOpenWebSearch: String {
                ModuleLocalization.localized("ai.web_research.path_open_web_search", bundle: .module)
            }
            static var pathTinySearch: String {
                ModuleLocalization.localized("ai.web_research.path_tiny_search", bundle: .module)
            }
            static var pathAppRecovery: String {
                ModuleLocalization.localized("ai.web_research.path_app_recovery", bundle: .module)
            }
            static var pathMiss: String {
                ModuleLocalization.localized("ai.web_research.path_miss", bundle: .module)
            }
            static var pathDisabled: String {
                ModuleLocalization.localized("ai.web_research.path_disabled", bundle: .module)
            }
            static var pathNpxMissing: String {
                ModuleLocalization.localized("ai.web_research.path_npx_missing", bundle: .module)
            }
            static var pathFetchSkipYuanbao: String {
                ModuleLocalization.localized("ai.web_research.path_fetch_skip_yuanbao", bundle: .module)
            }
            static var pathToolSearch: String {
                ModuleLocalization.localized("ai.web_research.path_tool_search", bundle: .module)
            }
            static var pathToolFetch: String {
                ModuleLocalization.localized("ai.web_research.path_tool_fetch", bundle: .module)
            }
            static var chipOff: String {
                ModuleLocalization.localized("ai.web_research.chip_off", bundle: .module)
            }
            static var chipLight: String {
                ModuleLocalization.localized("ai.web_research.chip_light", bundle: .module)
            }
            static var chipDeep: String {
                ModuleLocalization.localized("ai.web_research.chip_deep", bundle: .module)
            }
            static var coveDisclaimer: String {
                ModuleLocalization.localized("ai.web_research.cove_disclaimer", bundle: .module)
            }
            static var deepBackendMissing: String {
                ModuleLocalization.localized("ai.web_research.deep_backend_missing", bundle: .module)
            }
            static var deepBusy: String {
                ModuleLocalization.localized("ai.web_research.deep_busy", bundle: .module)
            }
            static var deepRunning: String {
                ModuleLocalization.localized("ai.web_research.deep_running", bundle: .module)
            }
            static var deepResultTitle: String {
                ModuleLocalization.localized("ai.web_research.deep_result_title", bundle: .module)
            }
            static var deepResultEmpty: String {
                ModuleLocalization.localized("ai.web_research.deep_result_empty", bundle: .module)
            }
            static var deepVerified: String {
                ModuleLocalization.localized("ai.web_research.deep_verified", bundle: .module)
            }
            static var deepUnverified: String {
                ModuleLocalization.localized("ai.web_research.deep_unverified", bundle: .module)
            }
            static var deepTrace: String {
                ModuleLocalization.localized("ai.web_research.deep_trace", bundle: .module)
            }
            static var deepContinue: String {
                ModuleLocalization.localized("ai.web_research.deep_continue", bundle: .module)
            }
            static var deepContinuePrefix: String {
                ModuleLocalization.localized("ai.web_research.deep_continue_prefix", bundle: .module)
            }
            static var deepSuggestTitle: String {
                ModuleLocalization.localized("ai.web_research.deep_suggest_title", bundle: .module)
            }
            static var deepSuggestAccept: String {
                ModuleLocalization.localized("ai.web_research.deep_suggest_accept", bundle: .module)
            }
            static var deepSuggestDismiss: String {
                ModuleLocalization.localized("ai.web_research.deep_suggest_dismiss", bundle: .module)
            }
            static var deepSuggestReasonGeneric: String {
                ModuleLocalization.localized("ai.web_research.deep_suggest_reason_generic", bundle: .module)
            }
            static func deepSuggestReason(_ signals: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.web_research.deep_suggest_reason %@",
                        bundle: .module
                    ),
                    signals
                )
            }
        }

        enum Chat {
            static var newSession: String { ModuleLocalization.localized("ai.chat.new_session", bundle: .module) }
            static var deleteSession: String { ModuleLocalization.localized("ai.chat.delete_session", bundle: .module) }
            static var send: String { ModuleLocalization.localized("ai.chat.send", bundle: .module) }
            static var stop: String { ModuleLocalization.localized("ai.chat.stop", bundle: .module) }
            static var inputPlaceholder: String { ModuleLocalization.localized("ai.chat.input_placeholder", bundle: .module) }
            static var inputHint: String { ModuleLocalization.localized("ai.chat.input_hint", bundle: .module) }
            static var emptyHint: String { ModuleLocalization.localized("ai.chat.empty_hint", bundle: .module) }
            static var thinkingWaiting: String {
                ModuleLocalization.localized("ai.chat.thinking_waiting", bundle: .module)
            }
            static var thinkingLive: String {
                ModuleLocalization.localized("ai.chat.thinking_live", bundle: .module)
            }
            static var thinkingDone: String {
                ModuleLocalization.localized("ai.chat.thinking_done", bundle: .module)
            }
            static func thinkingElapsed(_ seconds: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.chat.thinking_elapsed %lld", bundle: .module),
                    Int64(seconds)
                )
            }
            static var roleUser: String { ModuleLocalization.localized("ai.chat.role_user", bundle: .module) }
            static var roleAssistant: String { ModuleLocalization.localized("ai.chat.role_assistant", bundle: .module) }
            static var roleLocal: String { ModuleLocalization.localized("ai.chat.role_local", bundle: .module) }
            static var streamingActionsGenerating: String {
                ModuleLocalization.localized("ai.chat.streaming_actions_generating", bundle: .module)
            }
            static var streamingActionsReady: String {
                ModuleLocalization.localized("ai.chat.streaming_actions_ready", bundle: .module)
            }
            static var streamingActionsWaitingJSON: String {
                ModuleLocalization.localized("ai.chat.streaming_actions_waiting_json", bundle: .module)
            }
            static var streamingCodeBlock: String {
                ModuleLocalization.localized("ai.chat.streaming_code_block", bundle: .module)
            }
            static func streamingCodeBlockNamed(_ language: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.chat.streaming_code_block_named %@",
                        bundle: .module
                    ),
                    language
                )
            }
            static var streamingToolsGenerating: String {
                ModuleLocalization.localized("ai.chat.streaming_tools_generating", bundle: .module)
            }
            static var streamingToolsReady: String {
                ModuleLocalization.localized("ai.chat.streaming_tools_ready", bundle: .module)
            }
            static var streamingToolsWaiting: String {
                ModuleLocalization.localized("ai.chat.streaming_tools_waiting", bundle: .module)
            }
            static func streamingToolsSearch(_ query: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.chat.streaming_tools_search %@",
                        bundle: .module
                    ),
                    query
                )
            }
            static var streamingToolsSearchFallback: String {
                ModuleLocalization.localized("ai.chat.streaming_tools_search_fallback", bundle: .module)
            }
            static func streamingToolsFetch(_ target: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.chat.streaming_tools_fetch %@",
                        bundle: .module
                    ),
                    target
                )
            }
            static var streamingToolsFetchFallback: String {
                ModuleLocalization.localized("ai.chat.streaming_tools_fetch_fallback", bundle: .module)
            }
            static func streamingToolsDeep(_ query: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.chat.streaming_tools_deep %@",
                        bundle: .module
                    ),
                    query
                )
            }
            static var streamingToolsDeepFallback: String {
                ModuleLocalization.localized("ai.chat.streaming_tools_deep_fallback", bundle: .module)
            }
            static var copyRaw: String { ModuleLocalization.localized("ai.chat.copy_raw", bundle: .module) }
            static var copiedRaw: String { ModuleLocalization.localized("ai.chat.copied_raw", bundle: .module) }
            static var copyRawHelp: String { ModuleLocalization.localized("ai.chat.copy_raw_help", bundle: .module) }
            static var noModel: String { ModuleLocalization.localized("ai.chat.no_model", bundle: .module) }
            static var defaultAttachmentPrompt: String {
                ModuleLocalization.localized("ai.chat.default_attachment_prompt", bundle: .module)
            }

            static var workspaceNoSelection: String {
                ModuleLocalization.localized("ai.chat.workspace_no_selection", bundle: .module)
            }

            static var sendContext: String {
                ModuleLocalization.localized("ai.chat.send_context", bundle: .module)
            }

            static func metaCWD(_ folderName: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.chat.meta_cwd %@", bundle: .module),
                    folderName
                )
            }

            static func metaMode(_ modeTitle: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.chat.meta_mode %@", bundle: .module),
                    modeTitle
                )
            }

            static func metaSelected(_ summary: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.chat.meta_selected %@", bundle: .module),
                    summary
                )
            }

            static func workspaceContext(cwd: String, selectedSummary: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.chat.workspace_context %@ %@",
                        bundle: .module
                    ),
                    cwd.isEmpty ? "(unknown)" : cwd,
                    selectedSummary
                )
            }
            static var errorNoProvider: String { ModuleLocalization.localized("ai.chat.error_no_provider", bundle: .module) }
            static var errorMissingKey: String { ModuleLocalization.localized("ai.chat.error_missing_key", bundle: .module) }
            static var errorInvalidURL: String { ModuleLocalization.localized("ai.chat.error_invalid_url", bundle: .module) }
            static var errorEmptyResponse: String { ModuleLocalization.localized("ai.chat.error_empty_response", bundle: .module) }
            static var errorCancelled: String { ModuleLocalization.localized("ai.chat.error_cancelled", bundle: .module) }

            static func errorHTTP(_ status: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.chat.error_http %lld", bundle: .module),
                    Int64(status)
                )
            }

            static func errorDecoding(_ detail: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.chat.error_decoding %@", bundle: .module),
                    detail
                )
            }

            static var errorModelDisabledGeneric: String {
                ModuleLocalization.localized("ai.chat.error_model_disabled_generic", bundle: .module)
            }

            static func errorModelDisabled(_ model: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.chat.error_model_disabled %@", bundle: .module),
                    model
                )
            }

            static var errorRateLimitFree: String {
                ModuleLocalization.localized("ai.chat.error_rate_limit_free", bundle: .module)
            }

            static var errorRateLimit: String {
                ModuleLocalization.localized("ai.chat.error_rate_limit", bundle: .module)
            }

            static var errorAuth: String {
                ModuleLocalization.localized("ai.chat.error_auth", bundle: .module)
            }

            static var errorQuota: String {
                ModuleLocalization.localized("ai.chat.error_quota", bundle: .module)
            }

            static var errorModelNotFoundGeneric: String {
                ModuleLocalization.localized("ai.chat.error_model_not_found_generic", bundle: .module)
            }

            static func errorModelNotFound(_ model: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.chat.error_model_not_found %@", bundle: .module),
                    model
                )
            }

            static func errorModelRetired(_ model: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.chat.error_model_retired %@", bundle: .module),
                    model
                )
            }

            static var errorServer: String {
                ModuleLocalization.localized("ai.chat.error_server", bundle: .module)
            }

            static func errorProvider(_ detail: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.chat.error_provider %@", bundle: .module),
                    detail
                )
            }
        }

        enum ModelPicker {
            static var searchPlaceholder: String {
                ModuleLocalization.localized("ai.model_picker.search_placeholder", bundle: .module)
            }
            static var empty: String {
                ModuleLocalization.localized("ai.model_picker.empty", bundle: .module)
            }
        }

        enum Mode {
            static var ask: String { ModuleLocalization.localized("ai.mode.ask", bundle: .module) }
            static var analyze: String { ModuleLocalization.localized("ai.mode.analyze", bundle: .module) }
            static var vision: String { ModuleLocalization.localized("ai.mode.vision", bundle: .module) }
            static var code: String { ModuleLocalization.localized("ai.mode.code", bundle: .module) }
            static var longContext: String { ModuleLocalization.localized("ai.mode.long_context", bundle: .module) }
            static var workflow: String { ModuleLocalization.localized("ai.mode.workflow", bundle: .module) }
            static var askSubtitle: String { ModuleLocalization.localized("ai.mode.ask_subtitle", bundle: .module) }
            static var analyzeSubtitle: String {
                ModuleLocalization.localized("ai.mode.analyze_subtitle", bundle: .module)
            }
            static var visionSubtitle: String {
                ModuleLocalization.localized("ai.mode.vision_subtitle", bundle: .module)
            }
            static var codeSubtitle: String { ModuleLocalization.localized("ai.mode.code_subtitle", bundle: .module) }
            static var longContextSubtitle: String {
                ModuleLocalization.localized("ai.mode.long_context_subtitle", bundle: .module)
            }
            static var workflowSubtitle: String {
                ModuleLocalization.localized("ai.mode.workflow_subtitle", bundle: .module)
            }
            static var switchAndSend: String {
                ModuleLocalization.localized("ai.mode.switch_and_send", bundle: .module)
            }
            static var keepAndSend: String { ModuleLocalization.localized("ai.mode.keep_and_send", bundle: .module) }
            static var allowAutoSwitch: String {
                ModuleLocalization.localized("ai.mode.allow_auto_switch", bundle: .module)
            }
            static var allowAutoSwitchHelp: String {
                ModuleLocalization.localized("ai.mode.allow_auto_switch_help", bundle: .module)
            }
            static var reasonVision: String { ModuleLocalization.localized("ai.mode.reason_vision", bundle: .module) }
            static var reasonCode: String { ModuleLocalization.localized("ai.mode.reason_code", bundle: .module) }
            static var reasonSpreadsheet: String {
                ModuleLocalization.localized("ai.mode.reason_spreadsheet", bundle: .module)
            }
            static var reasonPDF: String { ModuleLocalization.localized("ai.mode.reason_pdf", bundle: .module) }
            static var reasonAnalyze: String {
                ModuleLocalization.localized("ai.mode.reason_analyze", bundle: .module)
            }
            static var reasonLong: String { ModuleLocalization.localized("ai.mode.reason_long", bundle: .module) }
            static var reasonWorkflow: String {
                ModuleLocalization.localized("ai.mode.reason_workflow", bundle: .module)
            }
            static var reasonAsk: String { ModuleLocalization.localized("ai.mode.reason_ask", bundle: .module) }

            static func suggestTitle(_ mode: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.mode.suggest_title %@", bundle: .module),
                    mode
                )
            }

            static func autoSwitched(_ mode: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.mode.auto_switched %@", bundle: .module),
                    mode
                )
            }

            static func systemHint(_ mode: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.mode.system_hint %@", bundle: .module),
                    mode
                )
            }
        }

        enum History {
            static var title: String { ModuleLocalization.localized("ai.history.title", bundle: .module) }
            static var open: String { ModuleLocalization.localized("ai.history.open", bundle: .module) }
            static var searchPlaceholder: String {
                ModuleLocalization.localized("ai.history.search_placeholder", bundle: .module)
            }
            static var empty: String { ModuleLocalization.localized("ai.history.empty", bundle: .module) }
            static var rename: String { ModuleLocalization.localized("ai.history.rename", bundle: .module) }
            static var renamePrompt: String {
                ModuleLocalization.localized("ai.history.rename_prompt", bundle: .module)
            }
            static var pin: String { ModuleLocalization.localized("ai.history.pin", bundle: .module) }
            static var unpin: String { ModuleLocalization.localized("ai.history.unpin", bundle: .module) }
            static var delete: String { ModuleLocalization.localized("ai.history.delete", bundle: .module) }
            static var sourceInteractive: String {
                ModuleLocalization.localized("ai.history.source_interactive", bundle: .module)
            }
            static var sourceCLI: String { ModuleLocalization.localized("ai.history.source_cli", bundle: .module) }
            static var sourceCLIFallback: String {
                ModuleLocalization.localized("ai.history.source_cli_fallback", bundle: .module)
            }
            static var sourceSnippetGeneric: String {
                ModuleLocalization.localized("ai.history.source_snippet_generic", bundle: .module)
            }

            static func sourceSnippet(_ name: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.history.source_snippet %@", bundle: .module),
                    name
                )
            }
        }

        enum Actions {
            static var title: String { ModuleLocalization.localized("ai.actions.title", bundle: .module) }
            static var applySelected: String {
                ModuleLocalization.localized("ai.actions.apply_selected", bundle: .module)
            }
            static var allowWithoutApproval: String {
                ModuleLocalization.localized("ai.actions.allow_without_approval", bundle: .module)
            }
            static var allowWithoutApprovalHelp: String {
                ModuleLocalization.localized("ai.actions.allow_without_approval_help", bundle: .module)
            }
            static var allowFileOpsWithoutApproval: String {
                ModuleLocalization.localized("ai.actions.allow_file_ops_without_approval", bundle: .module)
            }
            static var allowFileOpsWithoutApprovalHelp: String {
                ModuleLocalization.localized("ai.actions.allow_file_ops_without_approval_help", bundle: .module)
            }
            static var appliedHint: String {
                ModuleLocalization.localized("ai.actions.applied_hint", bundle: .module)
            }
            static var confirmTitle: String {
                ModuleLocalization.localized("ai.actions.confirm_title", bundle: .module)
            }
            static var confirmProceed: String {
                ModuleLocalization.localized("ai.actions.confirm_proceed", bundle: .module)
            }
            static var invalidPaths: String {
                ModuleLocalization.localized("ai.actions.invalid_paths", bundle: .module)
            }
            static var unsupportedOp: String {
                ModuleLocalization.localized("ai.actions.unsupported_op", bundle: .module)
            }
            static var overwriteTitle: String {
                ModuleLocalization.localized("ai.actions.overwrite_title", bundle: .module)
            }
            static var overwriteConfirm: String {
                ModuleLocalization.localized("ai.actions.overwrite_confirm", bundle: .module)
            }

            static func overwriteMessage(_ name: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.actions.overwrite_message %@",
                        bundle: .module
                    ),
                    name
                )
            }
            static var statusApplied: String {
                ModuleLocalization.localized("ai.actions.status_applied", bundle: .module)
            }
            static var statusSkipped: String {
                ModuleLocalization.localized("ai.actions.status_skipped", bundle: .module)
            }

            static func confirmMessage(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.actions.confirm_message %lld", bundle: .module),
                    Int64(count)
                )
            }

            static func statusFailed(_ detail: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.actions.status_failed %@", bundle: .module),
                    detail
                )
            }

            static func bytesLabel(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.actions.bytes %lld", bundle: .module),
                    Int64(count)
                )
            }

            static var openFailed: String {
                ModuleLocalization.localized("ai.actions.open_failed", bundle: .module)
            }
            static var openTimedOut: String {
                ModuleLocalization.localized("ai.actions.open_timed_out", bundle: .module)
            }
            static var openTimedOutProxyHint: String {
                ModuleLocalization.localized("ai.actions.open_timed_out_proxy_hint", bundle: .module)
            }
            static var openTimedOutProxyHintLegacy: String {
                ModuleLocalization.localized("ai.actions.open_timed_out_proxy_hint_legacy", bundle: .module)
            }
            static func openPreviewProxyBadge(_ endpoint: String) -> String {
                String(
                    format: ModuleLocalization.localized(
                        "ai.actions.open_preview_proxy_badge %@",
                        bundle: .module
                    ),
                    endpoint
                )
            }
            static var openDismissed: String {
                ModuleLocalization.localized("ai.actions.open_dismissed", bundle: .module)
            }
            static var openSuperseded: String {
                ModuleLocalization.localized("ai.actions.open_superseded", bundle: .module)
            }
            static var openPreviewClose: String {
                ModuleLocalization.localized("ai.actions.open_preview_close", bundle: .module)
            }
            static var openAddressPlaceholder: String {
                ModuleLocalization.localized("ai.actions.open_address_placeholder", bundle: .module)
            }
            static var openReload: String {
                ModuleLocalization.localized("ai.actions.open_reload", bundle: .module)
            }
            static var openInvalidURL: String {
                ModuleLocalization.localized("ai.actions.open_invalid_url", bundle: .module)
            }
            static var shellFailed: String {
                ModuleLocalization.localized("ai.actions.shell_failed", bundle: .module)
            }
            static var resultSummaryPrefix: String {
                ModuleLocalization.localized("ai.actions.result_summary_prefix", bundle: .module)
            }
            static var localResultTitle: String {
                ModuleLocalization.localized("ai.actions.local_result_title", bundle: .module)
            }
            static var localResultExpand: String {
                ModuleLocalization.localized("ai.actions.local_result_expand", bundle: .module)
            }
            static var localResultCollapse: String {
                ModuleLocalization.localized("ai.actions.local_result_collapse", bundle: .module)
            }
            static var askAIContinue: String {
                ModuleLocalization.localized("ai.actions.ask_ai_continue", bundle: .module)
            }
            static var askAIContinuePrompt: String {
                ModuleLocalization.localized("ai.actions.ask_ai_continue_prompt", bundle: .module)
            }
            static var askAIContinueHelpRepair: String {
                ModuleLocalization.localized("ai.actions.ask_ai_continue_help_repair", bundle: .module)
            }
            static var askAIContinueHelpSynthesize: String {
                ModuleLocalization.localized("ai.actions.ask_ai_continue_help_synthesize", bundle: .module)
            }
            static var askAIContinueHelpAdvance: String {
                ModuleLocalization.localized("ai.actions.ask_ai_continue_help_advance", bundle: .module)
            }
            static var askAISynthesize: String {
                ModuleLocalization.localized("ai.actions.ask_ai_synthesize", bundle: .module)
            }
            static var askAISynthesizePrompt: String {
                ModuleLocalization.localized("ai.actions.ask_ai_synthesize_prompt", bundle: .module)
            }
            /// TAP 已通过：只收尾，禁止再写 actions / 修历史 bug。
            static var askAISynthesizeAcceptedPrompt: String {
                ModuleLocalization.localized("ai.actions.ask_ai_synthesize_accepted_prompt", bundle: .module)
            }
            static var askAISynthesizeDisplay: String {
                ModuleLocalization.localized("ai.actions.ask_ai_synthesize_display", bundle: .module)
            }
            static var askAIAdvance: String {
                ModuleLocalization.localized("ai.actions.ask_ai_advance", bundle: .module)
            }
            static var askAIAdvancePrompt: String {
                ModuleLocalization.localized("ai.actions.ask_ai_advance_prompt", bundle: .module)
            }
            static var askAIAdvanceDisplay: String {
                ModuleLocalization.localized("ai.actions.ask_ai_advance_display", bundle: .module)
            }
            static var localStatusOK: String {
                ModuleLocalization.localized("ai.actions.local_status_ok", bundle: .module)
            }
            static var localStatusFailed: String {
                ModuleLocalization.localized("ai.actions.local_status_failed", bundle: .module)
            }
            static var localStatusSkipped: String {
                ModuleLocalization.localized("ai.actions.local_status_skipped", bundle: .module)
            }
            static var localStatusMixed: String {
                ModuleLocalization.localized("ai.actions.local_status_mixed", bundle: .module)
            }
            static var localStatusNeedsAttention: String {
                ModuleLocalization.localized("ai.actions.local_status_needs_attention", bundle: .module)
            }
            static var localStatusUnknown: String {
                ModuleLocalization.localized("ai.actions.local_status_unknown", bundle: .module)
            }
            static var localKindWrite: String {
                ModuleLocalization.localized("ai.actions.local_kind_write", bundle: .module)
            }
            static var localKindShell: String {
                ModuleLocalization.localized("ai.actions.local_kind_shell", bundle: .module)
            }
            static var localKindOpen: String {
                ModuleLocalization.localized("ai.actions.local_kind_open", bundle: .module)
            }
            static var localKindOther: String {
                ModuleLocalization.localized("ai.actions.local_kind_other", bundle: .module)
            }
            static var localShellStillRunning: String {
                ModuleLocalization.localized("ai.actions.local_shell_still_running", bundle: .module)
            }
            static var localCopyCommand: String {
                ModuleLocalization.localized("ai.actions.local_copy_command", bundle: .module)
            }
            static var localOpenPathHelp: String {
                ModuleLocalization.localized("ai.actions.local_open_path_help", bundle: .module)
            }
            static var localOpenURLHelp: String {
                ModuleLocalization.localized("ai.actions.local_open_url_help", bundle: .module)
            }
            static var localOutputExpand: String {
                ModuleLocalization.localized("ai.actions.local_output_expand", bundle: .module)
            }
            static var localPageExpand: String {
                ModuleLocalization.localized("ai.actions.local_page_expand", bundle: .module)
            }
            static var localPageUnavailable: String {
                ModuleLocalization.localized("ai.actions.local_page_unavailable", bundle: .module)
            }

            static func localShellExit(_ code: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.actions.local_shell_exit %lld",
                        bundle: .module
                    ),
                    Int64(code)
                )
            }

            static func localOpenTitle(_ title: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.actions.local_open_title %@",
                        bundle: .module
                    ),
                    title
                )
            }

            static func localAttentionHint(_ reason: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.actions.local_attention_hint %@",
                        bundle: .module
                    ),
                    reason
                )
            }

            static func localAutoRetryProgress(_ current: Int, _ max: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.actions.local_auto_retry_progress %lld %lld",
                        bundle: .module
                    ),
                    Int64(current),
                    Int64(max)
                )
            }

            static func localAutoRetryExhausted(_ max: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.actions.local_auto_retry_exhausted %lld",
                        bundle: .module
                    ),
                    Int64(max)
                )
            }

            static func opLabel(_ op: AIFileActionSuggestion.Op, done: Bool) -> String {
                let suffix = done ? "_done" : ""
                let key = "ai.actions.op.\(op.rawValue)\(suffix)"
                return ModuleLocalization.localizedFromTable(key, bundle: .module)
            }

            static var noExplorerWindow: String {
                ModuleLocalization.localized("ai.actions.no_explorer_window", bundle: .module)
            }

            static func targetExists(_ name: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.actions.target_exists %@",
                        bundle: .module
                    ),
                    name
                )
            }

            static var tagFailed: String {
                ModuleLocalization.localized("ai.actions.tag_failed", bundle: .module)
            }
        }

        enum Acceptance {
            static var progressTitle: String {
                ModuleLocalization.localized("ai.acceptance.progress_title", bundle: .module)
            }
            static var dismissProgress: String {
                ModuleLocalization.localized("ai.acceptance.dismiss_progress", bundle: .module)
            }
            static var defaultGoal: String {
                ModuleLocalization.localized("ai.acceptance.default_goal", bundle: .module)
            }
            static var statusComplete: String {
                ModuleLocalization.localized("ai.acceptance.status_complete", bundle: .module)
            }
            static var statusNeedsFix: String {
                ModuleLocalization.localized("ai.acceptance.status_needs_fix", bundle: .module)
            }
            static var statusExhausted: String {
                ModuleLocalization.localized("ai.acceptance.status_exhausted", bundle: .module)
            }
            static var detailWeakDataSignal: String {
                ModuleLocalization.localized("ai.acceptance.detail_weak_data_signal", bundle: .module)
            }
            static var detailVerifyOptional: String {
                ModuleLocalization.localized("ai.acceptance.detail_verify_optional", bundle: .module)
            }
            static func roundLabel(_ current: Int, _ max: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.acceptance.round %lld %lld",
                        bundle: .module
                    ),
                    Int64(current),
                    Int64(max)
                )
            }
            static var stepProduceHTML: String {
                ModuleLocalization.localized("ai.acceptance.step.produce_html", bundle: .module)
            }
            static var stepOpenPreview: String {
                ModuleLocalization.localized("ai.acceptance.step.open_preview", bundle: .module)
            }
            static var stepNoErrorUI: String {
                ModuleLocalization.localized("ai.acceptance.step.no_error_ui", bundle: .module)
            }
            static var stepHasData: String {
                ModuleLocalization.localized("ai.acceptance.step.has_data", bundle: .module)
            }
            static var stepAllowDone: String {
                ModuleLocalization.localized("ai.acceptance.step.allow_done", bundle: .module)
            }
            static var stepRunProbe: String {
                ModuleLocalization.localized("ai.acceptance.step.run_probe", bundle: .module)
            }
            static var stepFriendlyAnswer: String {
                ModuleLocalization.localized("ai.acceptance.step.friendly_answer", bundle: .module)
            }
            static var stepOpenURL: String {
                ModuleLocalization.localized("ai.acceptance.step.open_url", bundle: .module)
            }
            static var stepMutateOK: String {
                ModuleLocalization.localized("ai.acceptance.step.mutate_ok", bundle: .module)
            }
            static var stepOptionalVerify: String {
                ModuleLocalization.localized("ai.acceptance.step.optional_verify", bundle: .module)
            }
            static var stepProduceScript: String {
                ModuleLocalization.localized("ai.acceptance.step.produce_script", bundle: .module)
            }
            static var stepRunScript: String {
                ModuleLocalization.localized("ai.acceptance.step.run_script", bundle: .module)
            }
            static var stepRunActions: String {
                ModuleLocalization.localized("ai.acceptance.step.run_actions", bundle: .module)
            }
            static var stepNeedEvidence: String {
                ModuleLocalization.localized("ai.acceptance.step.need_evidence", bundle: .module)
            }
            static var kindHTMLDataViz: String {
                ModuleLocalization.localized("ai.acceptance.kind.html_data_viz", bundle: .module)
            }
            static var kindLocalQuery: String {
                ModuleLocalization.localized("ai.acceptance.kind.local_query", bundle: .module)
            }
            static var kindWebPreview: String {
                ModuleLocalization.localized("ai.acceptance.kind.web_preview", bundle: .module)
            }
            static var kindFileMutate: String {
                ModuleLocalization.localized("ai.acceptance.kind.file_mutate", bundle: .module)
            }
            static var kindScriptTool: String {
                ModuleLocalization.localized("ai.acceptance.kind.script_tool", bundle: .module)
            }
            static var kindGeneric: String {
                ModuleLocalization.localized("ai.acceptance.kind.generic", bundle: .module)
            }
            static var kindHTMLDataVizSummary: String {
                ModuleLocalization.localized("ai.acceptance.kind.html_data_viz_summary", bundle: .module)
            }
            static var kindLocalQuerySummary: String {
                ModuleLocalization.localized("ai.acceptance.kind.local_query_summary", bundle: .module)
            }
            static var kindWebPreviewSummary: String {
                ModuleLocalization.localized("ai.acceptance.kind.web_preview_summary", bundle: .module)
            }
            static var kindFileMutateSummary: String {
                ModuleLocalization.localized("ai.acceptance.kind.file_mutate_summary", bundle: .module)
            }
            static var kindScriptToolSummary: String {
                ModuleLocalization.localized("ai.acceptance.kind.script_tool_summary", bundle: .module)
            }
            static var kindGenericSummary: String {
                ModuleLocalization.localized("ai.acceptance.kind.generic_summary", bundle: .module)
            }
        }

        enum GuidanceSidebar {
            static var collapse: String {
                ModuleLocalization.localized("ai.guidance_sidebar.collapse", bundle: .module)
            }
            static var expand: String {
                ModuleLocalization.localized("ai.guidance_sidebar.expand", bundle: .module)
            }
            static var resizeHelp: String {
                ModuleLocalization.localized("ai.guidance_sidebar.resize_help", bundle: .module)
            }
            static var toolbarToggle: String {
                ModuleLocalization.localized("ai.guidance_sidebar.toolbar_toggle", bundle: .module)
            }
            static var toolbarToggleShow: String {
                ModuleLocalization.localized("ai.guidance_sidebar.toolbar_toggle_show", bundle: .module)
            }
            static var toolbarToggleHide: String {
                ModuleLocalization.localized("ai.guidance_sidebar.toolbar_toggle_hide", bundle: .module)
            }
            static var emptyTitle: String {
                ModuleLocalization.localized("ai.guidance_sidebar.empty_title", bundle: .module)
            }
            static var emptyBody: String {
                ModuleLocalization.localized("ai.guidance_sidebar.empty_body", bundle: .module)
            }
        }

        enum Workflow {
            static var progressTitle: String {
                ModuleLocalization.localized("ai.workflow.progress_title", bundle: .module)
            }
            static var planningInProgress: String {
                ModuleLocalization.localized("ai.workflow.planning_in_progress", bundle: .module)
            }
            static var confirmExecute: String {
                ModuleLocalization.localized("ai.workflow.confirm_execute", bundle: .module)
            }
            static var replanOnline: String {
                ModuleLocalization.localized("ai.workflow.replan_online", bundle: .module)
            }
            static var confirmHumanGate: String {
                ModuleLocalization.localized("ai.workflow.confirm_human_gate", bundle: .module)
            }
            static var startingExecution: String {
                ModuleLocalization.localized("ai.workflow.starting_execution", bundle: .module)
            }
            static var continuingNode: String {
                ModuleLocalization.localized("ai.workflow.continuing_node", bundle: .module)
            }
            static var fallbackToast: String {
                ModuleLocalization.localized("ai.workflow.fallback_toast", bundle: .module)
            }
            static var sourceOnline: String {
                ModuleLocalization.localized("ai.workflow.source_online", bundle: .module)
            }
            static var sourceBuiltin: String {
                ModuleLocalization.localized("ai.workflow.source_builtin", bundle: .module)
            }
            static var sourceRule: String {
                ModuleLocalization.localized("ai.workflow.source_rule", bundle: .module)
            }
            static var sourceLearned: String {
                ModuleLocalization.localized("ai.workflow.source_learned", bundle: .module)
            }
            static var sourceUser: String {
                ModuleLocalization.localized("ai.workflow.source_user", bundle: .module)
            }
            static var ruleCandidates: String {
                ModuleLocalization.localized("ai.workflow.rule_candidates", bundle: .module)
            }
            static var saveRulePrompt: String {
                ModuleLocalization.localized("ai.workflow.save_rule_prompt", bundle: .module)
            }
            static var saveRuleAction: String {
                ModuleLocalization.localized("ai.workflow.save_rule_action", bundle: .module)
            }
            static var dismissSaveRule: String {
                ModuleLocalization.localized("ai.workflow.dismiss_save_rule", bundle: .module)
            }
            static var ruleSavedToast: String {
                ModuleLocalization.localized("ai.workflow.rule_saved_toast", bundle: .module)
            }
            static var statusCompleted: String {
                ModuleLocalization.localized("ai.workflow.status_completed", bundle: .module)
            }
            static var statusExhausted: String {
                ModuleLocalization.localized("ai.workflow.status_exhausted", bundle: .module)
            }
            static var executionSystemPreamble: String {
                ModuleLocalization.localized("ai.workflow.execution_system_preamble", bundle: .module)
            }
            static var detailTabAbout: String {
                ModuleLocalization.localized("ai.workflow.detail_tab_about", bundle: .module)
            }
            static var detailTabStatus: String {
                ModuleLocalization.localized("ai.workflow.detail_tab_status", bundle: .module)
            }
            static var detailTabResult: String {
                ModuleLocalization.localized("ai.workflow.detail_tab_result", bundle: .module)
            }
            static var detailVerifyType: String {
                ModuleLocalization.localized("ai.workflow.detail_verify_type", bundle: .module)
            }
            static var detailRubric: String {
                ModuleLocalization.localized("ai.workflow.detail_rubric", bundle: .module)
            }
            static var detailCheckIds: String {
                ModuleLocalization.localized("ai.workflow.detail_check_ids", bundle: .module)
            }
            static var detailActionsHint: String {
                ModuleLocalization.localized("ai.workflow.detail_actions_hint", bundle: .module)
            }
            static var detailDependsOn: String {
                ModuleLocalization.localized("ai.workflow.detail_depends_on", bundle: .module)
            }
            static var detailWirePrompt: String {
                ModuleLocalization.localized("ai.workflow.detail_wire_prompt", bundle: .module)
            }
            static var detailAssistantReply: String {
                ModuleLocalization.localized("ai.workflow.detail_assistant_reply", bundle: .module)
            }
            static var detailEvidence: String {
                ModuleLocalization.localized("ai.workflow.detail_evidence", bundle: .module)
            }
            static var detailJudge: String {
                ModuleLocalization.localized("ai.workflow.detail_judge", bundle: .module)
            }
            static var detailChecks: String {
                ModuleLocalization.localized("ai.workflow.detail_checks", bundle: .module)
            }
            static var detailCopyEvidence: String {
                ModuleLocalization.localized("ai.workflow.detail_copy_evidence", bundle: .module)
            }
            static var detailNone: String {
                ModuleLocalization.localized("ai.workflow.detail_none", bundle: .module)
            }
            static var verifyTypeNone: String {
                ModuleLocalization.localized("ai.workflow.verify_type_none", bundle: .module)
            }
            static var verifyTypeCheck: String {
                ModuleLocalization.localized("ai.workflow.verify_type_check", bundle: .module)
            }
            static var verifyTypeJudge: String {
                ModuleLocalization.localized("ai.workflow.verify_type_judge", bundle: .module)
            }
            static var verifyTypeJudgeVision: String {
                ModuleLocalization.localized("ai.workflow.verify_type_judge_vision", bundle: .module)
            }
            static var verifyTypeHuman: String {
                ModuleLocalization.localized("ai.workflow.verify_type_human", bundle: .module)
            }
            static var forcePass: String {
                ModuleLocalization.localized("ai.workflow.force_pass", bundle: .module)
            }
            static var pauseAuto: String {
                ModuleLocalization.localized("ai.workflow.pause_auto", bundle: .module)
            }
            static var resumeAuto: String {
                ModuleLocalization.localized("ai.workflow.resume_auto", bundle: .module)
            }
            static var rerunNode: String {
                ModuleLocalization.localized("ai.workflow.rerun_node", bundle: .module)
            }
            static func failureBanner(_ reason: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.workflow.failure_banner",
                        bundle: .module
                    ),
                    reason
                )
            }
            static var saveRuleForcePassWarning: String {
                ModuleLocalization.localized("ai.workflow.save_rule_force_pass_warning", bundle: .module)
            }
            static var nodeKindLabel: String {
                ModuleLocalization.localized("ai.workflow.node_kind_label", bundle: .module)
            }
            static var phaseLabel: String {
                ModuleLocalization.localized("ai.workflow.phase_label", bundle: .module)
            }
            static var pausedBanner: String {
                ModuleLocalization.localized("ai.workflow.paused_banner", bundle: .module)
            }
            static var advanceModeAutomatic: String {
                ModuleLocalization.localized("ai.workflow.advance_mode_automatic", bundle: .module)
            }
            static var advanceModeManual: String {
                ModuleLocalization.localized("ai.workflow.advance_mode_manual", bundle: .module)
            }
            static var awaitingAdvanceTitle: String {
                ModuleLocalization.localized("ai.workflow.awaiting_advance_title", bundle: .module)
            }
            static var amendmentLabel: String {
                ModuleLocalization.localized("ai.workflow.amendment_label", bundle: .module)
            }
            static var advanceNext: String {
                ModuleLocalization.localized("ai.workflow.advance_next", bundle: .module)
            }
            static var deliverablePickerLabel: String {
                ModuleLocalization.localized("ai.workflow.deliverable_picker_label", bundle: .module)
            }
            static var deliverableContentLabel: String {
                ModuleLocalization.localized("ai.workflow.deliverable_content_label", bundle: .module)
            }
            static var deliverableOutcomeText: String {
                ModuleLocalization.localized("ai.workflow.deliverable_outcome_text", bundle: .module)
            }
            static var saveDeliverable: String {
                ModuleLocalization.localized("ai.workflow.save_deliverable", bundle: .module)
            }
            static var deliverableUnsaved: String {
                ModuleLocalization.localized("ai.workflow.deliverable_unsaved", bundle: .module)
            }
            static var deliverableNotEditable: String {
                ModuleLocalization.localized("ai.workflow.deliverable_not_editable", bundle: .module)
            }
            static var deliverableSaveFailed: String {
                ModuleLocalization.localized("ai.workflow.deliverable_save_failed", bundle: .module)
            }
            static var deliverableBinaryHint: String {
                ModuleLocalization.localized("ai.workflow.deliverable_binary_hint", bundle: .module)
            }
            static var openDeliverables: String {
                ModuleLocalization.localized("ai.workflow.open_deliverables", bundle: .module)
            }
            static var refreshEvidence: String {
                ModuleLocalization.localized("ai.workflow.refresh_evidence", bundle: .module)
            }
            static var refreshEvidenceHint: String {
                ModuleLocalization.localized("ai.workflow.refresh_evidence_hint", bundle: .module)
            }
            static var noDeliverables: String {
                ModuleLocalization.localized("ai.workflow.no_deliverables", bundle: .module)
            }
            static func nextNodeHint(_ title: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.workflow.next_node_hint",
                        bundle: .module
                    ),
                    title
                )
            }

            static func verifyTypeLabel(_ type: AIWorkflowVerifyType) -> String {
                switch type {
                case .none: return verifyTypeNone
                case .check: return verifyTypeCheck
                case .judge: return verifyTypeJudge
                case .judgeVisionOptional: return verifyTypeJudgeVision
                case .human: return verifyTypeHuman
                }
            }
        }

        enum Processes {
            static var title: String {
                ModuleLocalization.localized("ai.processes.title", bundle: .module)
            }
            static var openHelp: String {
                ModuleLocalization.localized("ai.processes.open_help", bundle: .module)
            }
            static var empty: String {
                ModuleLocalization.localized("ai.processes.empty", bundle: .module)
            }
            static var scopeThisWindow: String {
                ModuleLocalization.localized("ai.processes.scope_this_window", bundle: .module)
            }
            static var scopeAllWindows: String {
                ModuleLocalization.localized("ai.processes.scope_all_windows", bundle: .module)
            }
            static var terminate: String {
                ModuleLocalization.localized("ai.processes.terminate", bundle: .module)
            }
            static var terminateAll: String {
                ModuleLocalization.localized("ai.processes.terminate_all", bundle: .module)
            }
            static var viewOutput: String {
                ModuleLocalization.localized("ai.processes.view_output", bundle: .module)
            }
            static var showInManager: String {
                ModuleLocalization.localized("ai.processes.show_in_manager", bundle: .module)
            }
            static var detachWarning: String {
                ModuleLocalization.localized("ai.processes.detach_warning", bundle: .module)
            }
            static var jumpToPromptHelp: String {
                ModuleLocalization.localized("ai.processes.jump_to_prompt_help", bundle: .module)
            }
            static var statusCancelled: String {
                ModuleLocalization.localized("ai.processes.status_cancelled", bundle: .module)
            }
            static var detachConfirmTitle: String {
                ModuleLocalization.localized("ai.processes.detach_confirm_title", bundle: .module)
            }
            static var detachConfirmMessage: String {
                ModuleLocalization.localized("ai.processes.detach_confirm_message", bundle: .module)
            }
            static var detachConfirmProceed: String {
                ModuleLocalization.localized("ai.processes.detach_confirm_proceed", bundle: .module)
            }
            static var detachAfterTerminateTitle: String {
                ModuleLocalization.localized("ai.processes.detach_after_terminate_title", bundle: .module)
            }
            static var detachAfterTerminateMessage: String {
                ModuleLocalization.localized("ai.processes.detach_after_terminate_message", bundle: .module)
            }
            static var closeWindowTitle: String {
                ModuleLocalization.localized("ai.processes.close_window_title", bundle: .module)
            }
            static var closeWindowTerminate: String {
                ModuleLocalization.localized("ai.processes.close_window_terminate", bundle: .module)
            }
            static var closeWindowKeep: String {
                ModuleLocalization.localized("ai.processes.close_window_keep", bundle: .module)
            }
            static var outputCloseTitle: String {
                ModuleLocalization.localized("ai.processes.output_close_title", bundle: .module)
            }
            static var outputCloseTerminate: String {
                ModuleLocalization.localized("ai.processes.output_close_terminate", bundle: .module)
            }
            static var outputCloseKeep: String {
                ModuleLocalization.localized("ai.processes.output_close_keep", bundle: .module)
            }

            static func runningElapsed(_ elapsed: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.processes.running_elapsed %@",
                        bundle: .module
                    ),
                    elapsed
                )
            }

            static func statusExit(_ code: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.processes.status_exit %lld",
                        bundle: .module
                    ),
                    Int64(code)
                )
            }

            static func finishedSection(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.processes.finished_section %lld",
                        bundle: .module
                    ),
                    Int64(count)
                )
            }

            static func fromPrompt(_ excerpt: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.processes.from_prompt %@",
                        bundle: .module
                    ),
                    excerpt
                )
            }

            static func pid(_ pid: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.processes.pid %lld",
                        bundle: .module
                    ),
                    Int64(pid)
                )
            }

            static func closeWindowMessage(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.processes.close_window_message %lld",
                        bundle: .module
                    ),
                    Int64(count)
                )
            }

            static func outputCloseMessage(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.processes.output_close_message %lld",
                        bundle: .module
                    ),
                    Int64(count)
                )
            }

            static func outputTabTitle(_ title: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.processes.output_tab_title %@",
                        bundle: .module
                    ),
                    title
                )
            }
        }

        enum Slash {
            static var summarize: String { ModuleLocalization.localized("ai.slash.summarize", bundle: .module) }
            static var rename: String { ModuleLocalization.localized("ai.slash.rename", bundle: .module) }
            static var translate: String { ModuleLocalization.localized("ai.slash.translate", bundle: .module) }
            static var findDuplicates: String {
                ModuleLocalization.localized("ai.slash.find_duplicates", bundle: .module)
            }
            static var readme: String { ModuleLocalization.localized("ai.slash.readme", bundle: .module) }

            static func noSelectionHint(_ cwd: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.slash.no_selection %@", bundle: .module),
                    cwd
                )
            }

            static func promptSummarize(_ files: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.slash.prompt_summarize %@", bundle: .module),
                    files
                )
            }

            static func promptRename(_ files: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.slash.prompt_rename %@", bundle: .module),
                    files
                )
            }

            static func promptTranslate(_ files: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.slash.prompt_translate %@", bundle: .module),
                    files
                )
            }

            static func promptFindDuplicates(_ files: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.slash.prompt_find_duplicates %@",
                        bundle: .module
                    ),
                    files
                )
            }

            static func promptReadme(_ cwd: String, _ files: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.slash.prompt_readme %@ %@",
                        bundle: .module
                    ),
                    cwd,
                    files
                )
            }
        }

        enum Skills {
            static var matching: String {
                ModuleLocalization.localized("ai.skills.matching", bundle: .module)
            }
            static func suggestTitle(_ name: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.skills.suggest_title %@", bundle: .module),
                    name
                )
            }
            static var useAndSend: String {
                ModuleLocalization.localized("ai.skills.use_and_send", bundle: .module)
            }
            static var skipAndSend: String {
                ModuleLocalization.localized("ai.skills.skip_and_send", bundle: .module)
            }
            static var enableAuto: String {
                ModuleLocalization.localized("ai.skills.enable_auto", bundle: .module)
            }
            static var enableAutoHelp: String {
                ModuleLocalization.localized("ai.skills.enable_auto_help", bundle: .module)
            }
            static var installAndSend: String {
                ModuleLocalization.localized("ai.skills.install_and_send", bundle: .module)
            }
            static func attached(_ name: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.skills.attached %@", bundle: .module),
                    name
                )
            }
            static func autoAttached(_ name: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.skills.auto_attached %@", bundle: .module),
                    name
                )
            }
            static func reasonTrigger(_ name: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.skills.reason_trigger %@", bundle: .module),
                    name
                )
            }
            static func reasonRelated(_ name: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.skills.reason_related %@", bundle: .module),
                    name
                )
            }
            static var catalogHint: String {
                ModuleLocalization.localized("ai.skills.catalog_hint", bundle: .module)
            }
            static var viewOnHub: String {
                ModuleLocalization.localized("ai.skills.view_on_hub", bundle: .module)
            }
            static var chooseOne: String {
                ModuleLocalization.localized("ai.skills.choose_one", bundle: .module)
            }
            static var installStatusInstalled: String {
                ModuleLocalization.localized("ai.skills.install_status_installed", bundle: .module)
            }
            static var installStatusNotInstalled: String {
                ModuleLocalization.localized("ai.skills.install_status_not_installed", bundle: .module)
            }
            static var pagePrevious: String {
                ModuleLocalization.localized("ai.skills.page_previous", bundle: .module)
            }
            static var pageNext: String {
                ModuleLocalization.localized("ai.skills.page_next", bundle: .module)
            }
            static func pageIndicator(_ page: Int, _ pageCount: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.skills.page_indicator %lld %lld",
                        bundle: .module
                    ),
                    Int64(page),
                    Int64(pageCount)
                )
            }
            static var multipleFound: String {
                ModuleLocalization.localized("ai.skills.multiple_found", bundle: .module)
            }
            static var matchIntent: String {
                ModuleLocalization.localized("ai.skills.match_intent", bundle: .module)
            }
            static var matchIntentHelp: String {
                ModuleLocalization.localized("ai.skills.match_intent_help", bundle: .module)
            }
            static var chipNoDescription: String {
                ModuleLocalization.localized("ai.skills.chip_no_description", bundle: .module)
            }
        }

        enum Preview {
            static var sendToAI: String { ModuleLocalization.localized("ai.preview.send_to_ai", bundle: .module) }

            static func sendPrompt(_ text: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.preview.send_prompt %@", bundle: .module),
                    text
                )
            }

            static func sendPromptWithPath(_ path: String, _ text: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.preview.send_prompt_path %@ %@",
                        bundle: .module
                    ),
                    path,
                    text
                )
            }
        }

        enum Snippet {
            static func saveBlock(_ index: Int, _ language: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.snippet.save_block %lld %@",
                        bundle: .module
                    ),
                    Int64(index),
                    language
                )
            }

            static func defaultName(_ index: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.snippet.default_name %lld", bundle: .module),
                    Int64(index)
                )
            }
        }

        enum Privacy {
            static var title: String { ModuleLocalization.localized("ai.privacy.title", bundle: .module) }
            static var message: String { ModuleLocalization.localized("ai.privacy.message", bundle: .module) }
            static var continueAnyway: String {
                ModuleLocalization.localized("ai.privacy.continue", bundle: .module)
            }
        }

        enum Compare {
            static var menu: String { ModuleLocalization.localized("ai.compare.menu", bundle: .module) }

            static func prompt(_ a: String, _ b: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.compare.prompt %@ %@", bundle: .module),
                    a,
                    b
                )
            }
        }

        enum Organize {
            static var menu: String { ModuleLocalization.localized("ai.organize.menu", bundle: .module) }

            static func prompt(_ path: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.organize.prompt %@", bundle: .module),
                    path
                )
            }
        }

        enum Directory {
            static var askMenu: String { ModuleLocalization.localized("ai.directory.ask_menu", bundle: .module) }

            static func askPrompt(_ path: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.directory.ask_prompt %@", bundle: .module),
                    path
                )
            }
        }

        enum Recording {
            static var optimize: String { ModuleLocalization.localized("ai.recording.optimize", bundle: .module) }

            static func optimizePrompt(_ script: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.recording.optimize_prompt %@", bundle: .module),
                    script
                )
            }
        }

        enum Explain {
            static var button: String { ModuleLocalization.localized("ai.explain.button", bundle: .module) }

            static func prompt(
                cwd: String,
                command: String,
                exitCode: Int,
                stderr: String,
                stdout: String
            ) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "ai.explain.prompt %@ %@ %lld %@ %@",
                        bundle: .module
                    ),
                    cwd,
                    command,
                    Int64(exitCode),
                    stderr,
                    stdout
                )
            }
        }

        enum Attachment {
            static var binaryOnly: String { ModuleLocalization.localized("ai.attachment.binary_only", bundle: .module) }
            static var spreadsheetExtracted: String {
                ModuleLocalization.localized("ai.attachment.spreadsheet_extracted", bundle: .module)
            }
            static var spreadsheetFailed: String {
                ModuleLocalization.localized("ai.attachment.spreadsheet_failed", bundle: .module)
            }
            static var visionUnavailable: String {
                ModuleLocalization.localized("ai.attachment.vision_unavailable", bundle: .module)
            }
            static var imageTooLarge: String { ModuleLocalization.localized("ai.attachment.image_too_large", bundle: .module) }
            static var fileTooLarge: String { ModuleLocalization.localized("ai.attachment.file_too_large", bundle: .module) }
            static var readFailed: String { ModuleLocalization.localized("ai.attachment.read_failed", bundle: .module) }
            static var pdfNoText: String { ModuleLocalization.localized("ai.attachment.pdf_no_text", bundle: .module) }
            static var emptyDirectory: String { ModuleLocalization.localized("ai.attachment.empty_directory", bundle: .module) }
            static var directoryTruncated: String {
                ModuleLocalization.localized("ai.attachment.directory_truncated", bundle: .module)
            }
            static var truncated: String { ModuleLocalization.localized("ai.attachment.truncated", bundle: .module) }

            static func attachedList(_ names: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("ai.attachment.attached_list %@", bundle: .module),
                    names
                )
            }
        }
    }

    enum DualPane {
        static var openInOtherPane: String { ModuleLocalization.localized("dual_pane.open_in_other", bundle: .module) }
        static var swapPanes: String { ModuleLocalization.localized("dual_pane.swap_panes", bundle: .module) }
        static var equalize: String { ModuleLocalization.localized("dual_pane.equalize", bundle: .module) }
        static var openOtherPath: String { ModuleLocalization.localized("dual_pane.open_other_path", bundle: .module) }
    }

    enum Toolbar {
        enum DirectoryTitle {
            static var accessibilityHint: String {
                ModuleLocalization.localized("toolbar.directory_title.accessibility_hint", bundle: .module)
            }
            static var pathCopied: String {
                ModuleLocalization.localized("toolbar.directory_title.path_copied", bundle: .module)
            }
        }

        static var showLeftPanel: String { ModuleLocalization.localized("toolbar.show_left_panel", bundle: .module) }
        static var hideLeftPanel: String { ModuleLocalization.localized("toolbar.hide_left_panel", bundle: .module) }
        static var showRightPanel: String { ModuleLocalization.localized("toolbar.show_right_panel", bundle: .module) }
        static var hideRightPanel: String { ModuleLocalization.localized("toolbar.hide_right_panel", bundle: .module) }
        static var newWindow: String { ModuleLocalization.localized("toolbar.new_window", bundle: .module) }
        static var newFolder: String { ModuleLocalization.localized("toolbar.new_folder", bundle: .module) }
        static var newFile: String { ModuleLocalization.localized("toolbar.new_file", bundle: .module) }
        static var recordOperations: String { ModuleLocalization.localized("toolbar.record_operations", bundle: .module) }
        static var recordOperationsActive: String { ModuleLocalization.localized("toolbar.record_operations_active", bundle: .module) }
        static var delete: String { ModuleLocalization.localized("toolbar.delete", bundle: .module) }
        static var showHiddenFiles: String { ModuleLocalization.localized("toolbar.show_hidden_files", bundle: .module) }
        static var hideHiddenFiles: String { ModuleLocalization.localized("toolbar.hide_hidden_files", bundle: .module) }
        static var listView: String { ModuleLocalization.localized("toolbar.list_view", bundle: .module) }
        static var thumbnailView: String { ModuleLocalization.localized("toolbar.thumbnail_view", bundle: .module) }
        static var dualPaneOn: String { ModuleLocalization.localized("toolbar.dual_pane_on", bundle: .module) }
        static var dualPaneOff: String { ModuleLocalization.localized("toolbar.dual_pane_off", bundle: .module) }
        static var thumbnailSize: String { ModuleLocalization.localized("toolbar.thumbnail_size", bundle: .module) }
        static var browseSettings: String { ModuleLocalization.localized("toolbar.browse_settings", bundle: .module) }
        static var sort: String { ModuleLocalization.localized("toolbar.sort", bundle: .module) }
        static var viewPicker: String { ModuleLocalization.localized("toolbar.view_picker", bundle: .module) }
        static var autoHideRightPanel: String { ModuleLocalization.localized("toolbar.auto_hide_right_panel", bundle: .module) }
        /// 与设置 › 通用共用同一键，保证工具栏与设置窗文案一致。
        static var autoFolderSize: String { Settings.General.autoFolderSize }
        static var useIconPreview: String { Settings.General.useIconPreview }
        static var hoverPreview: String { Settings.General.hoverPreview }
        static var overflow: String { ModuleLocalization.localized("toolbar.overflow", bundle: .module) }
        static var customize: String { ModuleLocalization.localized("toolbar.customize", bundle: .module) }
        static var customizeTitle: String { ModuleLocalization.localized("toolbar.customize.title", bundle: .module) }
        static var customizeHint: String { ModuleLocalization.localized("toolbar.customize.hint", bundle: .module) }
        static var customizeDone: String { ModuleLocalization.localized("toolbar.customize.done", bundle: .module) }
        static var customizeCancel: String { ModuleLocalization.localized("toolbar.customize.cancel", bundle: .module) }
        static var customizeReset: String { ModuleLocalization.localized("toolbar.customize.reset", bundle: .module) }
        static var addOpenApp: String { ModuleLocalization.localized("toolbar.customize.add_open_app", bundle: .module) }
        static var shortcutRemove: String { ModuleLocalization.localized("toolbar.shortcut.remove", bundle: .module) }
        static var openAppTitle: String { ModuleLocalization.localized("toolbar.open_app.title", bundle: .module) }
        static var openAppName: String { ModuleLocalization.localized("toolbar.open_app.name", bundle: .module) }
        static var openAppChoose: String { ModuleLocalization.localized("toolbar.open_app.choose", bundle: .module) }
        static var openAppChoosePrompt: String { ModuleLocalization.localized("toolbar.open_app.choose_prompt", bundle: .module) }
        static var openAppUseAppIcon: String { ModuleLocalization.localized("toolbar.open_app.use_app_icon", bundle: .module) }
        static var openAppAdd: String { ModuleLocalization.localized("toolbar.open_app.add", bundle: .module) }
        static var openAppSave: String { ModuleLocalization.localized("toolbar.open_app.save", bundle: .module) }
        static var openAppEdit: String { ModuleLocalization.localized("toolbar.open_app.edit", bundle: .module) }
        static var openAppEditTitle: String { ModuleLocalization.localized("toolbar.open_app.edit_title", bundle: .module) }
        static var changeIcon: String { ModuleLocalization.localized("toolbar.change_icon", bundle: .module) }
        static var changeIconChoose: String { ModuleLocalization.localized("toolbar.change_icon.choose", bundle: .module) }
        static var changeIconPrompt: String { ModuleLocalization.localized("toolbar.change_icon.prompt", bundle: .module) }
        static var resetIcon: String { ModuleLocalization.localized("toolbar.reset_icon", bundle: .module) }
        static var openAppSelectionPolicy: String { ModuleLocalization.localized("toolbar.open_app.selection_policy", bundle: .module) }
        static var openAppSelectionRequire: String { ModuleLocalization.localized("toolbar.open_app.selection_require", bundle: .module) }
        static var openAppSelectionOptional: String { ModuleLocalization.localized("toolbar.open_app.selection_optional", bundle: .module) }
        static var openAppSelectionCurrentFolder: String { ModuleLocalization.localized("toolbar.open_app.selection_current_folder", bundle: .module) }
        static var openAppSelectionPolicyHelp: String { ModuleLocalization.localized("toolbar.open_app.selection_policy_help", bundle: .module) }

        static func openAppTooltip(_ appName: String) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("toolbar.open_app.tooltip", bundle: .module),
                appName
            )
        }

        enum Error {
            static var noSelection: String { ModuleLocalization.localized("toolbar.error.no_selection", bundle: .module) }
            static var appMissingTitle: String { ModuleLocalization.localized("toolbar.error.app_missing_title", bundle: .module) }
            static var shortcutMissingTitle: String {
                ModuleLocalization.localized("toolbar.error.shortcut_missing_title", bundle: .module)
            }

            static func appMissing(_ name: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("toolbar.error.app_missing", bundle: .module),
                    name
                )
            }

            static func shortcutMissing(_ name: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("toolbar.error.shortcut_missing", bundle: .module),
                    name
                )
            }
        }
    }

    enum OperationRecording {
        static var noSteps: String { ModuleLocalization.localized("operation_recording.no_steps", bundle: .module) }
        static var reviewTitle: String { ModuleLocalization.localized("operation_recording.review_title", bundle: .module) }
        static var generalizePaths: String { ModuleLocalization.localized("operation_recording.generalize_paths", bundle: .module) }
        static var previewLabel: String { ModuleLocalization.localized("operation_recording.preview_label", bundle: .module) }
        static var copyScript: String { ModuleLocalization.localized("operation_recording.copy_script", bundle: .module) }
        static var createSnippet: String { ModuleLocalization.localized("operation_recording.create_snippet", bundle: .module) }
        static var defaultSnippetName: String { ModuleLocalization.localized("operation_recording.default_snippet_name", bundle: .module) }
        static var shortClipboard: String { ModuleLocalization.localized("operation_recording.short.clipboard", bundle: .module) }
        static var shortCopy: String { ModuleLocalization.localized("operation_recording.short.copy", bundle: .module) }
        static var shortMove: String { ModuleLocalization.localized("operation_recording.short.move", bundle: .module) }
        static var shortDelete: String { ModuleLocalization.localized("operation_recording.short.delete", bundle: .module) }
        static var shortRename: String { ModuleLocalization.localized("operation_recording.short.rename", bundle: .module) }
        static var shortNewFolder: String { ModuleLocalization.localized("operation_recording.short.new_folder", bundle: .module) }
        static var shortNewFile: String { ModuleLocalization.localized("operation_recording.short.new_file", bundle: .module) }
        static var shortCompress: String { ModuleLocalization.localized("operation_recording.short.compress", bundle: .module) }
        static var shortExtract: String { ModuleLocalization.localized("operation_recording.short.extract", bundle: .module) }
        static var bannerStop: String { ModuleLocalization.localized("operation_recording.banner.stop", bundle: .module) }
        static var bannerDiscard: String { ModuleLocalization.localized("operation_recording.banner.discard", bundle: .module) }
        static var discardConfirmTitle: String { ModuleLocalization.localized("operation_recording.discard_confirm.title", bundle: .module) }
        static var discardConfirmMessage: String { ModuleLocalization.localized("operation_recording.discard_confirm.message", bundle: .module) }
        static var discarded: String { ModuleLocalization.localized("operation_recording.discarded", bundle: .module) }
        static var closeWhileRecordingTitle: String {
            ModuleLocalization.localized("operation_recording.close_while_recording.title", bundle: .module)
        }
        static var closeWhileRecordingMessage: String {
            ModuleLocalization.localized("operation_recording.close_while_recording.message", bundle: .module)
        }
        static var closeStopAndGenerate: String {
            ModuleLocalization.localized("operation_recording.close_while_recording.stop", bundle: .module)
        }
        static var closeDiscard: String {
            ModuleLocalization.localized("operation_recording.close_while_recording.discard", bundle: .module)
        }
        static var trashWarning: String {
            ModuleLocalization.localized("operation_recording.trash_warning", bundle: .module)
        }
        static var variablesTitle: String {
            ModuleLocalization.localized("operation_recording.variables_title", bundle: .module)
        }
        static var variablesFooter: String {
            ModuleLocalization.localized("operation_recording.variables_footer", bundle: .module)
        }
        static var testScript: String {
            ModuleLocalization.localized("operation_recording.test_script", bundle: .module)
        }

        enum Validation {
            static var passed: String { ModuleLocalization.localized("operation_recording.validation.passed", bundle: .module) }
            static var emptyScript: String { ModuleLocalization.localized("operation_recording.validation.empty", bundle: .module) }
            static var invalidShell: String { ModuleLocalization.localized("operation_recording.validation.invalid_shell", bundle: .module) }

            static func unsupportedVariable(_ token: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("operation_recording.validation.unsupported_variable", bundle: .module),
                    token
                )
            }

            static func variableExpansion(_ message: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("operation_recording.validation.variable_expansion", bundle: .module),
                    message
                )
            }

            static func shellSyntax(_ message: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("operation_recording.validation.shell_syntax", bundle: .module),
                    message
                )
            }
        }

        enum Security {
            static var rmRf: String { ModuleLocalization.localized("operation_recording.security.rm_rf", bundle: .module) }
            static var rmR: String { ModuleLocalization.localized("operation_recording.security.rm_r", bundle: .module) }
            static var rm: String { ModuleLocalization.localized("operation_recording.security.rm", bundle: .module) }
            static var mv: String { ModuleLocalization.localized("operation_recording.security.mv", bundle: .module) }
            static var mkfs: String { ModuleLocalization.localized("operation_recording.security.mkfs", bundle: .module) }
            static var dd: String { ModuleLocalization.localized("operation_recording.security.dd", bundle: .module) }
            static var sudo: String { ModuleLocalization.localized("operation_recording.security.sudo", bundle: .module) }
            static var eval: String { ModuleLocalization.localized("operation_recording.security.eval", bundle: .module) }
            static var chmod777: String { ModuleLocalization.localized("operation_recording.security.chmod_777", bundle: .module) }
            static var chmod777Recursive: String {
                ModuleLocalization.localized("operation_recording.security.chmod_777_recursive", bundle: .module)
            }
            static var writeDev: String { ModuleLocalization.localized("operation_recording.security.write_dev", bundle: .module) }
            static var curlPipe: String { ModuleLocalization.localized("operation_recording.security.curl_pipe", bundle: .module) }
            static var wgetPipe: String { ModuleLocalization.localized("operation_recording.security.wget_pipe", bundle: .module) }
        }

        static func scopeSuggestion(_ scopeLabel: String) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("operation_recording.scope_suggestion", bundle: .module),
                scopeLabel
            )
        }

        static func reviewSubtitle(_ stepCount: Int, recordedAt: Date) -> String {
            let formatter = DateFormatter()
            formatter.timeStyle = .short
            formatter.dateStyle = .none
            return String(
                format: ModuleLocalization.localizedFromTable("operation_recording.review_subtitle", bundle: .module),
                stepCount,
                formatter.string(from: recordedAt)
            )
        }

        static func scriptCopied(_ stepCount: Int) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("operation_recording.script_copied", bundle: .module),
                stepCount
            )
        }

        static func snippetSaved(_ name: String) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("operation_recording.snippet_saved", bundle: .module),
                name
            )
        }

        static func recordingName(_ summary: String) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("operation_recording.recording_name", bundle: .module),
                summary
            )
        }

        static func stepCopy(_ count: Int) -> String {
            String(format: ModuleLocalization.localizedFromTable("operation_recording.step.copy", bundle: .module), count)
        }

        static func stepCut(_ count: Int) -> String {
            String(format: ModuleLocalization.localizedFromTable("operation_recording.step.cut", bundle: .module), count)
        }

        static func stepPasteCopy(_ count: Int, _ destination: String) -> String {
            String(format: ModuleLocalization.localizedFromTable("operation_recording.step.paste_copy", bundle: .module), count, destination)
        }

        static func stepPasteMove(_ count: Int, _ destination: String) -> String {
            String(format: ModuleLocalization.localizedFromTable("operation_recording.step.paste_move", bundle: .module), count, destination)
        }

        static func stepDragCopy(_ count: Int, _ destination: String) -> String {
            String(format: ModuleLocalization.localizedFromTable("operation_recording.step.drag_copy", bundle: .module), count, destination)
        }

        static func stepDragMove(_ count: Int, _ destination: String) -> String {
            String(format: ModuleLocalization.localizedFromTable("operation_recording.step.drag_move", bundle: .module), count, destination)
        }

        static func stepTrash(_ count: Int) -> String {
            String(format: ModuleLocalization.localizedFromTable("operation_recording.step.trash", bundle: .module), count)
        }

        static func stepDeleteImmediately(_ count: Int) -> String {
            String(format: ModuleLocalization.localizedFromTable("operation_recording.step.delete_immediately", bundle: .module), count)
        }

        static func stepRename(_ newName: String) -> String {
            String(format: ModuleLocalization.localizedFromTable("operation_recording.step.rename", bundle: .module), newName)
        }

        static func stepCreateDirectory(_ name: String) -> String {
            String(format: ModuleLocalization.localizedFromTable("operation_recording.step.create_directory", bundle: .module), name)
        }

        static func stepCreateFile(_ name: String) -> String {
            String(format: ModuleLocalization.localizedFromTable("operation_recording.step.create_file", bundle: .module), name)
        }

        static func stepCompress(_ count: Int, _ archiveName: String) -> String {
            String(format: ModuleLocalization.localizedFromTable("operation_recording.step.compress", bundle: .module), count, archiveName)
        }

        static func stepExtract(_ archiveName: String, _ destinationName: String) -> String {
            String(format: ModuleLocalization.localizedFromTable("operation_recording.step.extract", bundle: .module), archiveName, destinationName)
        }

        static func bannerMessage(_ stepCount: Int) -> String {
            String(format: ModuleLocalization.localizedFromTable("operation_recording.banner.message", bundle: .module), stepCount)
        }
    }

    enum Search {
        static var prompt: String { ModuleLocalization.localized("search.prompt", bundle: .module) }
        static var focus: String { ModuleLocalization.localized("search.focus", bundle: .module) }
        static var quickSearch: String { ModuleLocalization.localized("search.quick_search", bundle: .module) }
        static var closeQuickSearch: String { ModuleLocalization.localized("search.close_quick_search", bundle: .module) }
        static var modeFilename: String { ModuleLocalization.localized("search.mode.filename", bundle: .module) }
        static var modeFile: String { ModuleLocalization.localized("search.mode.file", bundle: .module) }
        static var modeContent: String { ModuleLocalization.localized("search.mode.content", bundle: .module) }
        static var modeToggleAccessibility: String {
            ModuleLocalization.localized("search.mode.toggle_accessibility", bundle: .module)
        }
        static var contentPrompt: String { ModuleLocalization.localized("search.content_prompt", bundle: .module) }
        static var contentNoResults: String { ModuleLocalization.localized("search.content_no_results", bundle: .module) }
        static var contentTruncated: String { ModuleLocalization.localized("search.content_truncated", bundle: .module) }
        static var contentCancelled: String { ModuleLocalization.localized("search.content_cancelled", bundle: .module) }
        static var contentNextMatch: String { ModuleLocalization.localized("search.content_next_match", bundle: .module) }
        static var findInFolder: String { ModuleLocalization.localized("search.content_find_in_folder", bundle: .module) }
        static var filterTitle: String { ModuleLocalization.localized("search.filter.title", bundle: .module) }
        static var filterInclude: String { ModuleLocalization.localized("search.filter.include", bundle: .module) }
        static var filterExclude: String { ModuleLocalization.localized("search.filter.exclude", bundle: .module) }
        static var filterSubdirectories: String { ModuleLocalization.localized("search.filter.subdirectories", bundle: .module) }
        static var filterCaseSensitive: String { ModuleLocalization.localized("search.filter.case_sensitive", bundle: .module) }
        static var filterReset: String { ModuleLocalization.localized("search.filter.reset", bundle: .module) }
        static var filterIncludePlaceholder: String { ModuleLocalization.localized("search.filter.include_placeholder", bundle: .module) }
        static var filterExcludePlaceholder: String { ModuleLocalization.localized("search.filter.exclude_placeholder", bundle: .module) }

        static func contentSummaryFiles(_ count: Int) -> String {
            String(format: ModuleLocalization.localized("search.content_summary.files", bundle: .module), count)
        }

        static func contentSummaryMatches(_ count: Int) -> String {
            String(format: ModuleLocalization.localized("search.content_summary.matches", bundle: .module), count)
        }

        static func contentSummaryElapsed(_ seconds: TimeInterval) -> String {
            String(format: ModuleLocalization.localized("search.content_summary.elapsed", bundle: .module), seconds)
        }

        static func contentSummaryPosition(_ current: Int, _ total: Int) -> String {
            String(format: ModuleLocalization.localized("search.content_summary.position", bundle: .module), current, total)
        }

        static func contentProgress(scanned: Int, total: Int, matches: Int) -> String {
            String(format: ModuleLocalization.localized("search.content_progress", bundle: .module), scanned, total, matches)
        }

        static func contentSearchingMatches(_ matches: Int) -> String {
            String(format: ModuleLocalization.localized("search.content_searching", bundle: .module), matches)
        }
    }

    enum Pathbar {
        static var clear: String { ModuleLocalization.localized("pathbar.clear", bundle: .module) }
        static var selectAll: String { ModuleLocalization.localized("pathbar.select_all", bundle: .module) }
        static var commit: String { ModuleLocalization.localized("pathbar.commit", bundle: .module) }
        static var edit: String { ModuleLocalization.localized("pathbar.edit", bundle: .module) }
        static var subdirs: String { ModuleLocalization.localized("pathbar.subdirs", bundle: .module) }
        static var noSubdirs: String { ModuleLocalization.localized("pathbar.no_subdirs", bundle: .module) }
        static var parent: String { ModuleLocalization.localized("pathbar.parent", bundle: .module) }
        static var back: String { ModuleLocalization.localized("pathbar.back", bundle: .module) }
        static var forward: String { ModuleLocalization.localized("pathbar.forward", bundle: .module) }
        static var history: String { ModuleLocalization.localized("pathbar.history", bundle: .module) }
    }

    enum Dialog {
        static var create: String { ModuleLocalization.localized("dialog.create", bundle: .module) }
        static var newFolderTitle: String { ModuleLocalization.localized("dialog.new_folder_title", bundle: .module) }
        static var newFolderMessage: String { ModuleLocalization.localized("dialog.new_folder_message", bundle: .module) }
        static var newFileTitle: String { ModuleLocalization.localized("dialog.new_file_title", bundle: .module) }
        static var newFileMessage: String { ModuleLocalization.localized("dialog.new_file_message", bundle: .module) }
        static var folderNamePlaceholder: String { ModuleLocalization.localized("dialog.folder_name_placeholder", bundle: .module) }
        static var fileNamePlaceholder: String { ModuleLocalization.localized("dialog.file_name_placeholder", bundle: .module) }
        static var cannotCreateFile: String { ModuleLocalization.localized("dialog.cannot_create_file", bundle: .module) }
        static var cannotCreateFileMessage: String { ModuleLocalization.localized("dialog.cannot_create_file_message", bundle: .module) }
    }

    enum File {
        static var defaultNewFileName: String { ModuleLocalization.localized("file.default_new_name", bundle: .module) }
        static var pastedImageBaseName: String { ModuleLocalization.localized("file.pasted_image_base", bundle: .module) }
        static var pastedImageFileName: String { ModuleLocalization.localized("file.pasted_image_name", bundle: .module) }
        static var pastedTextFileName: String { ModuleLocalization.localized("file.pasted_text_name", bundle: .module) }
        static var pastedMarkdownFileName: String { ModuleLocalization.localized("file.pasted_markdown_name", bundle: .module) }
        static var pasteCreatingFromClipboard: String {
            ModuleLocalization.localized("file.paste_creating_from_clipboard", bundle: .module)
        }
        static func pasteProgress(_ completed: Int, _ total: Int) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("file.paste_progress", bundle: .module),
                completed,
                total
            )
        }
        static func pasteProgressWithName(_ completed: Int, _ total: Int, _ name: String) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("file.paste_progress_with_name", bundle: .module),
                completed,
                total,
                name
            )
        }

        static func transferCopyProgress(_ completed: Int, _ total: Int) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("file.transfer_copy_progress", bundle: .module),
                completed,
                total
            )
        }

        static func transferCopyProgressWithName(_ completed: Int, _ total: Int, _ name: String) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("file.transfer_copy_progress_with_name", bundle: .module),
                completed,
                total,
                name
            )
        }

        static func transferMoveProgress(_ completed: Int, _ total: Int) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("file.transfer_move_progress", bundle: .module),
                completed,
                total
            )
        }

        static func transferMoveProgressWithName(_ completed: Int, _ total: Int, _ name: String) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("file.transfer_move_progress_with_name", bundle: .module),
                completed,
                total,
                name
            )
        }
    }

    enum Sort {
        static var nameAscending: String { ModuleLocalization.localized("sort.name_ascending", bundle: .module) }
        static var nameDescending: String { ModuleLocalization.localized("sort.name_descending", bundle: .module) }
        static var dateNewest: String { ModuleLocalization.localized("sort.date_newest", bundle: .module) }
        static var dateOldest: String { ModuleLocalization.localized("sort.date_oldest", bundle: .module) }
        static var dateAddedNewest: String { ModuleLocalization.localized("sort.date_added_newest", bundle: .module) }
        static var dateAddedOldest: String { ModuleLocalization.localized("sort.date_added_oldest", bundle: .module) }
        static var sizeSmallest: String { ModuleLocalization.localized("sort.size_smallest", bundle: .module) }
        static var sizeLargest: String { ModuleLocalization.localized("sort.size_largest", bundle: .module) }
    }

    enum Permission {
        enum FullDiskAccess {
            static var title: String { ModuleLocalization.localized("permission.fda.title", bundle: .module) }
            static var message: String { ModuleLocalization.localized("permission.fda.message", bundle: .module) }
            static var step1: String { ModuleLocalization.localized("permission.fda.step1", bundle: .module) }
            static var step3: String { ModuleLocalization.localized("permission.fda.step3", bundle: .module) }
            static var detected: String { ModuleLocalization.localized("permission.fda.detected", bundle: .module) }
            static var notDetected: String { ModuleLocalization.localized("permission.fda.not_detected", bundle: .module) }
            static var later: String { ModuleLocalization.localized("permission.fda.later", bundle: .module) }
            static var openSettings: String { ModuleLocalization.localized("permission.fda.open_settings", bundle: .module) }
            static var restartApp: String { ModuleLocalization.localized("permission.fda.restart_app", bundle: .module) }

            static func step2(_ appName: String) -> String {
                ModuleLocalization.localized("permission.fda.step2 \(appName)", bundle: .module)
            }
        }

        enum Automation {
            static var title: String { ModuleLocalization.localized("permission.automation.title", bundle: .module) }
            static var message: String { ModuleLocalization.localized("permission.automation.message", bundle: .module) }
            static var openSettings: String { ModuleLocalization.localized("permission.automation.open_settings", bundle: .module) }
        }
    }

    enum Alert {
        static var operationFailed: String { ModuleLocalization.localized("alert.operation_failed", bundle: .module) }
        static var moveBlockedTitle: String { ModuleLocalization.localized("alert.move_blocked.title", bundle: .module) }
        static var emptyTrashTitle: String { ModuleLocalization.localized("alert.empty_trash.title", bundle: .module) }
        static var emptyTrashMessage: String { ModuleLocalization.localized("alert.empty_trash.message", bundle: .module) }
        static var putBackFailedTitle: String { ModuleLocalization.localized("alert.put_back_failed.title", bundle: .module) }
        static var deleteToTrashMessage: String { ModuleLocalization.localized("alert.delete_to_trash.message", bundle: .module) }
        static var deleteImmediatelyMessage: String { ModuleLocalization.localized("alert.delete_immediately.message", bundle: .module) }
        static func openWithChooseApp(_ name: String) -> String {
            ModuleLocalization.localized("alert.open_with.choose_app \(name)", bundle: .module)
        }

        static var openWithPrompt: String { ModuleLocalization.localized("alert.open_with.prompt", bundle: .module) }

        static func putBackFailedSingle(_ name: String) -> String {
            ModuleLocalization.localized("alert.put_back_failed.single \(name)", bundle: .module)
        }

        static func putBackFailedMultiple(_ count: Int) -> String {
            ModuleLocalization.localized("alert.put_back_failed.multiple \(count)", bundle: .module)
        }

        static func deleteImmediatelySingle(_ name: String) -> String {
            ModuleLocalization.localized("alert.delete_immediately.single \(name)", bundle: .module)
        }

        static func deleteImmediatelyMultiple(_ count: Int) -> String {
            ModuleLocalization.localized("alert.delete_immediately.multiple \(count)", bundle: .module)
        }

        static func confirmDeleteSingle(_ name: String) -> String {
            ModuleLocalization.localized("alert.confirm_delete.single \(name)", bundle: .module)
        }

        static func confirmDeleteMultiple(_ count: Int) -> String {
            ModuleLocalization.localized("alert.confirm_delete.multiple \(count)", bundle: .module)
        }

        static func selectedItems(_ count: Int) -> String {
            ModuleLocalization.localized("alert.selected_items \(count)", bundle: .module)
        }

        static func moveBlockedMessage(_ reason: FavoritePathNormalization.MoveBlockReason) -> String {
            switch reason {
            case .sourceMissing:
                return ModuleLocalization.localized("alert.move_blocked.source_missing", bundle: .module)
            case .destinationUnavailable:
                return ModuleLocalization.localized("alert.move_blocked.destination_unavailable", bundle: .module)
            case .destinationNotDirectory:
                return ModuleLocalization.localized("alert.move_blocked.destination_not_directory", bundle: .module)
            case .sameLocation:
                return ModuleLocalization.localized("alert.move_blocked.same_location", bundle: .module)
            case .destinationInsideSource:
                return ModuleLocalization.localized("alert.move_blocked.destination_inside_source", bundle: .module)
            case .alreadyInDestination:
                return ModuleLocalization.localized("alert.move_blocked.already_in_destination", bundle: .module)
            }
        }
    }

    enum Preview {
        static var title: String { ModuleLocalization.localized("preview.title", bundle: .module) }
        static var emptyState: String { ModuleLocalization.localized("preview.empty_state", bundle: .module) }
        static var expand: String { ModuleLocalization.localized("preview.expand", bundle: .module) }
        static var collapse: String { ModuleLocalization.localized("preview.collapse", bundle: .module) }
        static var close: String { ModuleLocalization.localized("preview.close", bundle: .module) }
        static var focusWindow: String { ModuleLocalization.localized("preview.focus_window", bundle: .module) }
        static var dockBack: String { ModuleLocalization.localized("preview.dock_back", bundle: .module) }
        static var reattachTitle: String { ModuleLocalization.localized("preview.reattach.title", bundle: .module) }
        static var reattachMessage: String { ModuleLocalization.localized("preview.reattach.message", bundle: .module) }
        static var reattachConfirm: String { ModuleLocalization.localized("preview.reattach.confirm", bundle: .module) }
        static var previous: String { ModuleLocalization.localized("preview.previous", bundle: .module) }
        static var next: String { ModuleLocalization.localized("preview.next", bundle: .module) }
        static var loading: String { ModuleLocalization.localized("preview.loading", bundle: .module) }
        static var errorLoading: String { ModuleLocalization.localized("preview.error_loading", bundle: .module) }
        static var notAvailable: String { ModuleLocalization.localized("preview.not_available", bundle: .module) }
        static var sessionClosed: String { ModuleLocalization.localized("preview.session_closed", bundle: .module) }
        static var saveFailedTitle: String { ModuleLocalization.localized("preview.save_failed_title", bundle: .module) }
        static var archiveTruncated: String { ModuleLocalization.localized("preview.archive_truncated", bundle: .module) }

        enum Save {
            static func overwriteConfirm(_ fileName: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("preview.save.overwrite_confirm", bundle: .module),
                    fileName
                )
            }
        }

        enum TextEdit {
            static var edit: String { ModuleLocalization.localized("preview.text_edit.edit", bundle: .module) }
            static var preview: String { ModuleLocalization.localized("preview.text_edit.preview", bundle: .module) }
            static var save: String { ModuleLocalization.localized("preview.text_edit.save", bundle: .module) }
            static var revert: String { ModuleLocalization.localized("preview.text_edit.discard", bundle: .module) }
            static var saveConfirmTitle: String {
                ModuleLocalization.localized("preview.text_edit.save_confirm_title", bundle: .module)
            }
            static var discardConfirmTitle: String {
                ModuleLocalization.localized("preview.text_edit.discard_confirm_title", bundle: .module)
            }
            static var unsavedTitle: String {
                ModuleLocalization.localized("preview.text_edit.unsaved_title", bundle: .module)
            }
            static var tooLarge: String { ModuleLocalization.localized("preview.text_edit.too_large", bundle: .module) }
            static var notWritable: String {
                ModuleLocalization.localized("preview.text_edit.not_writable", bundle: .module)
            }
            static var saveButton: String { ModuleLocalization.localized("preview.text_edit.save", bundle: .module) }
            static var cancelButton: String { ModuleLocalization.localized("preview.text_edit.cancel", bundle: .module) }
            static var discardButton: String { ModuleLocalization.localized("preview.text_edit.discard", bundle: .module) }
            static var dontSaveButton: String { ModuleLocalization.localized("preview.text_edit.dont_save", bundle: .module) }

            static func saveConfirmMessage(_ fileName: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "preview.text_edit.save_confirm_message %@",
                        bundle: .module
                    ),
                    fileName
                )
            }

            static func discardConfirmMessage(_ fileName: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "preview.text_edit.discard_confirm_message %@",
                        bundle: .module
                    ),
                    fileName
                )
            }

            static func unsavedMessage(_ fileName: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "preview.text_edit.unsaved_message %@",
                        bundle: .module
                    ),
                    fileName
                )
            }

            static func denialTooltip(for reason: PreviewTextEditDenialReason) -> String? {
                switch reason {
                case .contentTruncated:
                    return tooLarge
                case .notWritable:
                    return notWritable
                default:
                    return nil
                }
            }
        }

        enum Markdown {
            static var mermaidRendering: String {
                ModuleLocalization.localized("preview.markdown.mermaid_rendering", bundle: .module)
            }
            static var mermaidRenderFailed: String {
                ModuleLocalization.localized("preview.markdown.mermaid_render_failed", bundle: .module)
            }
            static var outlineTitle: String {
                ModuleLocalization.localized("preview.markdown.outline_title", bundle: .module)
            }
            static var outlineEmpty: String {
                ModuleLocalization.localized("preview.markdown.outline_empty", bundle: .module)
            }
        }

        enum FolderInlineChild {
            static var openDirectory: String {
                ModuleLocalization.localized("preview.folder_inline.open_directory", bundle: .module)
            }
            static var previewFile: String {
                ModuleLocalization.localized("preview.folder_inline.preview_file", bundle: .module)
            }
        }

        enum Folder {
            static var applicationKind: String {
                ModuleLocalization.localized("preview.folder.application_kind", bundle: .module)
            }
            static var countingItems: String {
                ModuleLocalization.localized("preview.folder.counting_items", bundle: .module)
            }
            static func itemCount(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("preview.folder.item_count %lld", bundle: .module),
                    Int64(count)
                )
            }
            static func appVersion(_ version: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("preview.folder.app_version %@", bundle: .module),
                    version
                )
            }
            static func modified(_ date: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("preview.folder.modified %@", bundle: .module),
                    date
                )
            }
            static func size(_ text: String) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("preview.folder.size %@", bundle: .module),
                    text
                )
            }
            static var sizeCalculating: String {
                ModuleLocalization.localized("preview.folder.size_calculating", bundle: .module)
            }
            static var open: String {
                ModuleLocalization.localized("preview.folder.open", bundle: .module)
            }
            static var openTerminal: String {
                ModuleLocalization.localized("preview.folder.open_terminal", bundle: .module)
            }
            static var copyPath: String {
                ModuleLocalization.localized("preview.folder.copy_path", bundle: .module)
            }
            static var loadingContents: String {
                ModuleLocalization.localized("preview.folder.loading_contents", bundle: .module)
            }
            static var empty: String {
                ModuleLocalization.localized("preview.folder.empty", bundle: .module)
            }
            static var contents: String {
                ModuleLocalization.localized("preview.folder.contents", bundle: .module)
            }
            static var trashUnsupported: String {
                ModuleLocalization.localized("preview.folder.trash_unsupported", bundle: .module)
            }
        }

        enum Archive {
            static var loadingMore: String {
                ModuleLocalization.localized("preview.archive.loading_more", bundle: .module)
            }

            static func selectionCount(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("preview.archive.selection_count %lld", bundle: .module),
                    Int64(count)
                )
            }
        }

        enum Epub {
            static var noChapters: String { ModuleLocalization.localized("preview.epub.no_chapters", bundle: .module) }

            static func chapterProgress(_ current: Int, _ total: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable(
                        "preview.epub.chapter_progress %lld %lld",
                        bundle: .module
                    ),
                    Int64(current),
                    Int64(total)
                )
            }
        }

        enum Eml {
            static var from: String { ModuleLocalization.localized("preview.eml.from", bundle: .module) }
            static var to: String { ModuleLocalization.localized("preview.eml.to", bundle: .module) }
            static var cc: String { ModuleLocalization.localized("preview.eml.cc", bundle: .module) }
            static var subject: String { ModuleLocalization.localized("preview.eml.subject", bundle: .module) }
            static var date: String { ModuleLocalization.localized("preview.eml.date", bundle: .module) }
            static var attachments: String { ModuleLocalization.localized("preview.eml.attachments", bundle: .module) }
            static var emptyBody: String { ModuleLocalization.localized("preview.eml.empty_body", bundle: .module) }

            static func attachmentSize(_ bytes: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("preview.eml.attachment_size %lld", bundle: .module),
                    Int64(bytes)
                )
            }
        }

        enum Font {
            static var family: String { ModuleLocalization.localized("preview.font.family", bundle: .module) }
            static var style: String { ModuleLocalization.localized("preview.font.style", bundle: .module) }
            static var postScriptName: String { ModuleLocalization.localized("preview.font.post_script_name", bundle: .module) }
            static var version: String { ModuleLocalization.localized("preview.font.version", bundle: .module) }
            static var glyphs: String { ModuleLocalization.localized("preview.font.glyphs", bundle: .module) }
            static var copyright: String { ModuleLocalization.localized("preview.font.copyright", bundle: .module) }
            static var samples: String { ModuleLocalization.localized("preview.font.samples", bundle: .module) }
            static var registrationFailed: String { ModuleLocalization.localized("preview.font.registration_failed", bundle: .module) }

            static func pointSize(_ value: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("preview.font.point_size %lld", bundle: .module),
                    Int64(value)
                )
            }
        }

        enum Model3D {
            static var unitHintSTL: String { ModuleLocalization.localized("preview.model3d.unit_hint", bundle: .module) }
            static var unitHintGLTF: String { ModuleLocalization.localized("preview.model3d.unit_hint_gltf", bundle: .module) }

            static func triangles(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("preview.model3d.triangles %lld", bundle: .module),
                    Int64(count)
                )
            }

            static func dimensions(_ width: Float, _ height: Float, _ depth: Float) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("preview.model3d.dimensions %.1f %.1f %.1f", bundle: .module),
                    width, height, depth
                )
            }
        }

        static func previewingInDetachedWindow(_ fileName: String) -> String {
            ModuleLocalization.localized("preview.detached_placeholder \(fileName)", bundle: .module)
        }

        enum Toolbar {
            static var zoomOut: String { ModuleLocalization.localized("preview.toolbar.zoom_out", bundle: .module) }
            static var zoomIn: String { ModuleLocalization.localized("preview.toolbar.zoom_in", bundle: .module) }
            static var zoomScale: String { ModuleLocalization.localized("preview.toolbar.zoom_scale", bundle: .module) }
            static var fitWindow: String { ModuleLocalization.localized("preview.toolbar.fit_window", bundle: .module) }
            static var actualSize: String { ModuleLocalization.localized("preview.toolbar.actual_size", bundle: .module) }
            static var moreActions: String { ModuleLocalization.localized("preview.toolbar.more_actions", bundle: .module) }
            static var previousPage: String { ModuleLocalization.localized("preview.toolbar.previous_page", bundle: .module) }
            static var nextPage: String { ModuleLocalization.localized("preview.toolbar.next_page", bundle: .module) }
            static var nextMatch: String { ModuleLocalization.localized("preview.toolbar.next_match", bundle: .module) }
            static var previousMatch: String { ModuleLocalization.localized("preview.toolbar.previous_match", bundle: .module) }
            static var clearSearch: String { ModuleLocalization.localized("preview.toolbar.clear_search", bundle: .module) }
            static var searchNoResults: String { ModuleLocalization.localized("preview.toolbar.search_no_results", bundle: .module) }
            static var searchTruncated: String { ModuleLocalization.localized("preview.toolbar.search_truncated", bundle: .module) }
            static var searchTruncatedHint: String { ModuleLocalization.localized("preview.toolbar.search_truncated_hint", bundle: .module) }
            static var reset: String { ModuleLocalization.localized("preview.toolbar.reset", bundle: .module) }
            static var pageNumber: String { ModuleLocalization.localized("preview.toolbar.page_number", bundle: .module) }
            static var jumpToPage: String { ModuleLocalization.localized("preview.toolbar.jump_to_page", bundle: .module) }
            static var searchInPreview: String { ModuleLocalization.localized("preview.toolbar.search_in_preview", bundle: .module) }
            static var searchPrompt: String { ModuleLocalization.localized("preview.toolbar.search_prompt", bundle: .module) }
            static var colorPicker: String { ModuleLocalization.localized("preview.toolbar.color_picker", bundle: .module) }
            static var copiedToClipboard: String { ModuleLocalization.localized("preview.toolbar.copied_to_clipboard", bundle: .module) }
            static var fitWidth: String { ModuleLocalization.localized("preview.toolbar.fit_width", bundle: .module) }
            static var fitPage: String { ModuleLocalization.localized("preview.toolbar.fit_page", bundle: .module) }
            static var zoomInOverall: String { ModuleLocalization.localized("preview.toolbar.zoom_in_overall", bundle: .module) }
            static var zoomOutOverall: String { ModuleLocalization.localized("preview.toolbar.zoom_out_overall", bundle: .module) }
            static var zoomInFont: String { ModuleLocalization.localized("preview.toolbar.zoom_in_font", bundle: .module) }
            static var zoomOutFont: String { ModuleLocalization.localized("preview.toolbar.zoom_out_font", bundle: .module) }
            static var fontSize: String { ModuleLocalization.localized("preview.toolbar.font_size", bundle: .module) }
            static var htmlPreview: String { ModuleLocalization.localized("preview.toolbar.html_preview", bundle: .module) }
            static var sourceMode: String { ModuleLocalization.localized("preview.toolbar.source_mode", bundle: .module) }
            static var copyAll: String { ModuleLocalization.localized("preview.toolbar.copy_all", bundle: .module) }
            static var jumpTop: String { ModuleLocalization.localized("preview.toolbar.jump_top", bundle: .module) }
            static var jumpBottom: String { ModuleLocalization.localized("preview.toolbar.jump_bottom", bundle: .module) }
            static var rotateCCW: String { ModuleLocalization.localized("preview.toolbar.rotate_ccw", bundle: .module) }
            static var rotateCW: String { ModuleLocalization.localized("preview.toolbar.rotate_cw", bundle: .module) }
            static var flipHorizontal: String { ModuleLocalization.localized("preview.toolbar.flip_horizontal", bundle: .module) }
            static var flipVertical: String { ModuleLocalization.localized("preview.toolbar.flip_vertical", bundle: .module) }
            static var undo: String { ModuleLocalization.localized("preview.toolbar.undo", bundle: .module) }
            static var resetView: String { ModuleLocalization.localized("preview.toolbar.reset_view", bundle: .module) }
            static var resize: String { ModuleLocalization.localized("preview.toolbar.resize", bundle: .module) }
            static var crop: String { ModuleLocalization.localized("preview.toolbar.crop", bundle: .module) }
            static var applyCrop: String { ModuleLocalization.localized("preview.toolbar.apply_crop", bundle: .module) }
            static var saveEdits: String { ModuleLocalization.localized("preview.toolbar.save_edits", bundle: .module) }
            static var copyModelInfo: String { ModuleLocalization.localized("preview.toolbar.copy_model_info", bundle: .module) }
            static var model3dWireframe: String { ModuleLocalization.localized("preview.toolbar.model3d_wireframe", bundle: .module) }
            static var model3dSolid: String { ModuleLocalization.localized("preview.toolbar.model3d_solid", bundle: .module) }
            static var model3dRotateUp: String { ModuleLocalization.localized("preview.toolbar.model3d_rotate_up", bundle: .module) }
            static var model3dRotateDown: String { ModuleLocalization.localized("preview.toolbar.model3d_rotate_down", bundle: .module) }
            static var copyImage: String { ModuleLocalization.localized("preview.toolbar.copy_image", bundle: .module) }
            static var openDefaultApp: String { ModuleLocalization.localized("preview.toolbar.open_default_app", bundle: .module) }
            static var play: String { ModuleLocalization.localized("preview.toolbar.play", bundle: .module) }
            static var runScript: String { ModuleLocalization.localized("preview.toolbar.run_script", bundle: .module) }
            static var pause: String { ModuleLocalization.localized("preview.toolbar.pause", bundle: .module) }
            static var mute: String { ModuleLocalization.localized("preview.toolbar.mute", bundle: .module) }
            static var unmute: String { ModuleLocalization.localized("preview.toolbar.unmute", bundle: .module) }
            static var refreshListing: String { ModuleLocalization.localized("preview.toolbar.refresh_listing", bundle: .module) }
            static var copyManifest: String { ModuleLocalization.localized("preview.toolbar.copy_manifest", bundle: .module) }
            static var archiveCollapse: String { ModuleLocalization.localized("preview.toolbar.archive_collapse", bundle: .module) }
            static var archiveExpand: String { ModuleLocalization.localized("preview.toolbar.archive_expand", bundle: .module) }
            static var extract: String { ModuleLocalization.localized("preview.toolbar.extract", bundle: .module) }
            static var extractTo: String { ModuleLocalization.localized("preview.toolbar.extract_to", bundle: .module) }
            static var extractSelected: String { ModuleLocalization.localized("preview.toolbar.extract_selected", bundle: .module) }
            static var extractSelectedTo: String { ModuleLocalization.localized("preview.toolbar.extract_selected_to", bundle: .module) }
            static var wrapDisable: String { ModuleLocalization.localized("preview.toolbar.wrap_disable", bundle: .module) }
            static var wrapEnable: String { ModuleLocalization.localized("preview.toolbar.wrap_enable", bundle: .module) }
            static var markdownToSource: String { ModuleLocalization.localized("preview.toolbar.markdown_to_source", bundle: .module) }
            static var markdownToPreview: String { ModuleLocalization.localized("preview.toolbar.markdown_to_preview", bundle: .module) }
            static var markdownOutlineShow: String {
                ModuleLocalization.localized("preview.toolbar.markdown_outline_show", bundle: .module)
            }
            static var markdownOutlineHide: String {
                ModuleLocalization.localized("preview.toolbar.markdown_outline_hide", bundle: .module)
            }
            static var spreadsheetToQuickLook: String { ModuleLocalization.localized("preview.toolbar.spreadsheet_to_quicklook", bundle: .module) }
            static var spreadsheetToText: String { ModuleLocalization.localized("preview.toolbar.spreadsheet_to_text", bundle: .module) }
            static var wordDocumentToFormatted: String { ModuleLocalization.localized("preview.toolbar.word_document_to_formatted", bundle: .module) }
            static var wordDocumentToText: String { ModuleLocalization.localized("preview.toolbar.word_document_to_text", bundle: .module) }
            static var zoom: String { ModuleLocalization.localized("preview.toolbar.zoom", bundle: .module) }
            static var eyedropper: String { ModuleLocalization.localized("preview.toolbar.eyedropper", bundle: .module) }
            static var epubChapters: String { ModuleLocalization.localized("preview.toolbar.epub_chapters", bundle: .module) }
            static var epubPreviousChapter: String { ModuleLocalization.localized("preview.toolbar.epub_previous_chapter", bundle: .module) }
            static var epubNextChapter: String { ModuleLocalization.localized("preview.toolbar.epub_next_chapter", bundle: .module) }

            static func colorHex(_ hex: String) -> String {
                ModuleLocalization.localized("preview.toolbar.color_hex \(hex)", bundle: .module)
            }
        }

        enum Chrome {
            static var expand: String { ModuleLocalization.localized("preview.chrome.expand", bundle: .module) }
            static var collapse: String { ModuleLocalization.localized("preview.chrome.collapse", bundle: .module) }
            static var backToFolder: String { ModuleLocalization.localized("preview.chrome.back_to_folder", bundle: .module) }
            static var detach: String { ModuleLocalization.localized("preview.chrome.detach", bundle: .module) }
            static var dockBack: String { ModuleLocalization.localized("preview.chrome.dock_back", bundle: .module) }
            static var revealInFileList: String { ModuleLocalization.localized("preview.chrome.reveal_in_file_list", bundle: .module) }
            static var closeWindow: String { ModuleLocalization.localized("preview.chrome.close_window", bundle: .module) }
            static var closePreview: String { ModuleLocalization.localized("preview.chrome.close_preview", bundle: .module) }
        }

        enum Image {
            static var resizeTitle: String { ModuleLocalization.localized("preview.image.resize_title", bundle: .module) }
            static var resizeHint: String { ModuleLocalization.localized("preview.image.resize_hint", bundle: .module) }
            static var maintainAspect: String { ModuleLocalization.localized("preview.image.maintain_aspect", bundle: .module) }
            static var width: String { ModuleLocalization.localized("preview.image.width", bundle: .module) }
            static var height: String { ModuleLocalization.localized("preview.image.height", bundle: .module) }
            static var confirm: String { ModuleLocalization.localized("preview.image.confirm", bundle: .module) }
            static var validationEmpty: String { ModuleLocalization.localized("preview.image.validation.empty", bundle: .module) }
            static var validationInvalid: String { ModuleLocalization.localized("preview.image.validation.invalid", bundle: .module) }
            static var validationPositive: String { ModuleLocalization.localized("preview.image.validation.positive", bundle: .module) }
            static var validationMax: String { ModuleLocalization.localized("preview.image.validation.max", bundle: .module) }
        }
    }

    enum Snippets {
        static var title: String { ModuleLocalization.localized("snippets.title", bundle: .module) }

        enum Panel {
            static var expand: String { ModuleLocalization.localized("snippets.panel.expand", bundle: .module) }
            static var collapse: String { ModuleLocalization.localized("snippets.panel.collapse", bundle: .module) }
            static var new: String { ModuleLocalization.localized("snippets.panel.new", bundle: .module) }
            static var importExport: String { ModuleLocalization.localized("snippets.panel.import_export", bundle: .module) }
            static var close: String { ModuleLocalization.localized("snippets.panel.close", bundle: .module) }
            static var noMatch: String { ModuleLocalization.localized("snippets.panel.no_match", bundle: .module) }
            static var noResults: String { ModuleLocalization.localized("snippets.panel.no_results", bundle: .module) }
            static var searchPrompt: String { ModuleLocalization.localized("snippets.panel.search_prompt", bundle: .module) }
            static var executeInTerminal: String { ModuleLocalization.localized("snippets.panel.execute_in_terminal", bundle: .module) }
            static var exportSingle: String { ModuleLocalization.localized("snippets.panel.export_single", bundle: .module) }
            static var execute: String { ModuleLocalization.localized("snippets.panel.execute", bundle: .module) }
            static var importButton: String { ModuleLocalization.localized("snippets.panel.import_button", bundle: .module) }
            static var importAction: String { ModuleLocalization.localized("snippets.panel.import", bundle: .module) }
            static var exportAll: String { ModuleLocalization.localized("snippets.panel.export_all", bundle: .module) }
            static var importConflictTitle: String { ModuleLocalization.localized("snippets.panel.import_conflict_title", bundle: .module) }
            static var importStrategyLabel: String { ModuleLocalization.localized("snippets.panel.import_strategy_label", bundle: .module) }
            static var importDoneTitle: String { ModuleLocalization.localized("snippets.panel.import_done_title", bundle: .module) }
            static var importFailedTitle: String { ModuleLocalization.localized("snippets.panel.import_failed_title", bundle: .module) }

            static func importConflictMessage(_ count: Int) -> String {
                ModuleLocalization.localized("snippets.panel.import_conflict_message \(count)", bundle: .module)
            }

            static func importDoneMessage(imported: Int, skipped: Int) -> String {
                ModuleLocalization.localized("snippets.panel.import_done_message \(imported) \(skipped)", bundle: .module)
            }
        }

        enum Editor {
            static var newTitle: String { ModuleLocalization.localized("snippets.editor.new_title", bundle: .module) }
            static var editTitle: String { ModuleLocalization.localized("snippets.editor.edit_title", bundle: .module) }
            static var name: String { ModuleLocalization.localized("snippets.editor.name", bundle: .module) }
            static var scope: String { ModuleLocalization.localized("snippets.editor.scope", bundle: .module) }
            static var extensionsPlaceholder: String { ModuleLocalization.localized("snippets.editor.extensions_placeholder", bundle: .module) }
            static var pathsPlaceholder: String { ModuleLocalization.localized("snippets.editor.paths_placeholder", bundle: .module) }
            static var scriptType: String { ModuleLocalization.localized("snippets.editor.script_type", bundle: .module) }
            static var interpreter: String { ModuleLocalization.localized("snippets.editor.interpreter", bundle: .module) }
            static var useSystemTerminal: String { ModuleLocalization.localized("snippets.editor.use_system_terminal", bundle: .module) }
            static var terminalHint: String { ModuleLocalization.localized("snippets.editor.terminal_hint", bundle: .module) }
            static var content: String { ModuleLocalization.localized("snippets.editor.content", bundle: .module) }
            static var subtitle: String { ModuleLocalization.localized("snippets.editor.subtitle", bundle: .module) }
            static var sectionGeneral: String { ModuleLocalization.localized("snippets.editor.section_general", bundle: .module) }
            static var sectionScope: String { ModuleLocalization.localized("snippets.editor.section_scope", bundle: .module) }
            static var sectionExecution: String { ModuleLocalization.localized("snippets.editor.section_execution", bundle: .module) }
            static var sectionScript: String { ModuleLocalization.localized("snippets.editor.section_script", bundle: .module) }
            static var insertVariable: String { ModuleLocalization.localized("snippets.editor.insert_variable", bundle: .module) }
        }

        enum Variable {
            static var p: String { ModuleLocalization.localized("snippets.variable.p", bundle: .module) }
            static var d: String { ModuleLocalization.localized("snippets.variable.d", bundle: .module) }
            static var capitalP: String { ModuleLocalization.localized("snippets.variable.capital_p", bundle: .module) }
            static var f: String { ModuleLocalization.localized("snippets.variable.f", bundle: .module) }
            static var capitalF: String { ModuleLocalization.localized("snippets.variable.capital_f", bundle: .module) }
            static var n: String { ModuleLocalization.localized("snippets.variable.n", bundle: .module) }
            static var b: String { ModuleLocalization.localized("snippets.variable.b", bundle: .module) }
            static var e: String { ModuleLocalization.localized("snippets.variable.e", bundle: .module) }
            static var capitalN: String { ModuleLocalization.localized("snippets.variable.capital_n", bundle: .module) }
            static var q: String { ModuleLocalization.localized("snippets.variable.q", bundle: .module) }
            static var capitalQ: String { ModuleLocalization.localized("snippets.variable.capital_q", bundle: .module) }
            static var h: String { ModuleLocalization.localized("snippets.variable.h", bundle: .module) }
            static var u: String { ModuleLocalization.localized("snippets.variable.u", bundle: .module) }
            static var w: String { ModuleLocalization.localized("snippets.variable.w", bundle: .module) }
            static var date: String { ModuleLocalization.localized("snippets.variable.date", bundle: .module) }
            static var uuid: String { ModuleLocalization.localized("snippets.variable.uuid", bundle: .module) }
            static var ask: String { ModuleLocalization.localized("snippets.variable.ask", bundle: .module) }
            static var askNamed: String { ModuleLocalization.localized("snippets.variable.ask_named", bundle: .module) }
        }

        enum Ask {
            static var formTitle: String { ModuleLocalization.localized("snippets.ask.form_title", bundle: .module) }
            static var continueButton: String { ModuleLocalization.localized("snippets.ask.continue", bundle: .module) }

            static func forSnippet(_ name: String) -> String {
                ModuleLocalization.localized("snippets.ask.for_snippet \(name)", bundle: .module)
            }
        }

        enum VariableHelp {
            static var showReference: String { ModuleLocalization.localized("snippets.variable_help.show_reference", bundle: .module) }
            static var columnToken: String { ModuleLocalization.localized("snippets.variable_help.column_token", bundle: .module) }
            static var columnDescription: String {
                ModuleLocalization.localized("snippets.variable_help.column_description", bundle: .module)
            }
            static var footer: String { ModuleLocalization.localized("snippets.variable_help.footer", bundle: .module) }
        }

        enum Confirm {
            static var destructiveTitle: String { ModuleLocalization.localized("snippets.confirm.destructive_title", bundle: .module) }
            static var destructiveMessage: String { ModuleLocalization.localized("snippets.confirm.destructive_message", bundle: .module) }
            static var proceed: String { ModuleLocalization.localized("snippets.confirm.proceed", bundle: .module) }
        }

        enum Output {
            static var emptyHint: String { ModuleLocalization.localized("snippets.output.empty_hint", bundle: .module) }
            static var closeCurrent: String { ModuleLocalization.localized("snippets.output.close_current", bundle: .module) }
            static var closeOthers: String { ModuleLocalization.localized("snippets.output.close_others", bundle: .module) }
            static var closeAll: String { ModuleLocalization.localized("snippets.output.close_all", bundle: .module) }
            static var expand: String { ModuleLocalization.localized("snippets.output.expand", bundle: .module) }
            static var collapse: String { ModuleLocalization.localized("snippets.output.collapse", bundle: .module) }
            static var closePanel: String { ModuleLocalization.localized("snippets.output.close_panel", bundle: .module) }
            static var queued: String { ModuleLocalization.localized("snippets.output.queued", bundle: .module) }
            static var running: String { ModuleLocalization.localized("snippets.output.running", bundle: .module) }
            static var cancelled: String { ModuleLocalization.localized("snippets.output.cancelled", bundle: .module) }
            static var clear: String { ModuleLocalization.localized("snippets.output.clear", bundle: .module) }
            static var copy: String { ModuleLocalization.localized("snippets.output.copy", bundle: .module) }
            static var stop: String { ModuleLocalization.localized("snippets.output.stop", bundle: .module) }
            static var commandPlaceholder: String { ModuleLocalization.localized("snippets.output.command_placeholder", bundle: .module) }
            static var find: String { ModuleLocalization.localized("snippets.output.find", bundle: .module) }
            static var runHistoryCommand: String { ModuleLocalization.localized("snippets.output.run_history_command", bundle: .module) }
            static var noOutput: String { ModuleLocalization.localized("snippets.output.no_output", bundle: .module) }
            static var truncated: String { ModuleLocalization.localized("snippets.output.truncated", bundle: .module) }

            static func exitCode(_ code: Int) -> String {
                ModuleLocalization.localized("snippets.output.exit_code \(code)", bundle: .module)
            }

            static func commandFailed(_ code: Int) -> String {
                ModuleLocalization.localized("snippets.output.command_failed \(code)", bundle: .module)
            }

            static func completedWithExitCode(_ code: Int) -> String {
                ModuleLocalization.localized("snippets.output.completed_with_exit_code \(code)", bundle: .module)
            }

            static var statusBannerDismiss: String { ModuleLocalization.localized("snippets.output.status_banner.dismiss", bundle: .module) }
            static var statusBannerShowDetails: String { ModuleLocalization.localized("snippets.output.status_banner.show_details", bundle: .module) }
            static var statusBannerHideDetails: String { ModuleLocalization.localized("snippets.output.status_banner.hide_details", bundle: .module) }
            static var fullCommandTitle: String { ModuleLocalization.localized("snippets.output.full_command_title", bundle: .module) }
            static var expandCommand: String { ModuleLocalization.localized("snippets.output.expand_command", bundle: .module) }
            static var collapseCommand: String { ModuleLocalization.localized("snippets.output.collapse_command", bundle: .module) }
            static var runCommand: String { ModuleLocalization.localized("snippets.output.run_command", bundle: .module) }
        }

        enum Scope {
            static var anytime: String { ModuleLocalization.localized("snippets.scope.anytime", bundle: .module) }
            static var global: String { ModuleLocalization.localized("snippets.scope.global", bundle: .module) }
            static var filesOnly: String { ModuleLocalization.localized("snippets.scope.files_only", bundle: .module) }
            static var directoriesOnly: String { ModuleLocalization.localized("snippets.scope.directories_only", bundle: .module) }
            static var singleSelection: String { ModuleLocalization.localized("snippets.scope.single_selection", bundle: .module) }
            static var fileExtensions: String { ModuleLocalization.localized("snippets.scope.file_extensions", bundle: .module) }
            static var specificFiles: String { ModuleLocalization.localized("snippets.scope.specific_files", bundle: .module) }
        }

        enum ScopeDesc {
            static var anytime: String { ModuleLocalization.localized("snippets.scope.anytime.desc", bundle: .module) }
            static var global: String { ModuleLocalization.localized("snippets.scope.global.desc", bundle: .module) }
            static var filesOnly: String { ModuleLocalization.localized("snippets.scope.files_only.desc", bundle: .module) }
            static var directoriesOnly: String { ModuleLocalization.localized("snippets.scope.directories_only.desc", bundle: .module) }
            static var singleSelection: String { ModuleLocalization.localized("snippets.scope.single_selection.desc", bundle: .module) }
            static var fileExtensions: String { ModuleLocalization.localized("snippets.scope.file_extensions.desc", bundle: .module) }
            static var specificFiles: String { ModuleLocalization.localized("snippets.scope.specific_files.desc", bundle: .module) }
        }

        enum Strategy {
            static var skip: String { ModuleLocalization.localized("snippets.strategy.skip", bundle: .module) }
            static var overwrite: String { ModuleLocalization.localized("snippets.strategy.overwrite", bundle: .module) }
            static var rename: String { ModuleLocalization.localized("snippets.strategy.rename", bundle: .module) }
        }

        enum Badge {
            static var file: String { ModuleLocalization.localized("snippets.badge.file", bundle: .module) }
            static var directory: String { ModuleLocalization.localized("snippets.badge.directory", bundle: .module) }
            static var single: String { ModuleLocalization.localized("snippets.badge.single", bundle: .module) }
            static var path: String { ModuleLocalization.localized("snippets.badge.path", bundle: .module) }
        }

        enum Builtin {
            static var listDirectory: String { ModuleLocalization.localized("snippets.builtin.list_directory", bundle: .module) }
            static var showAttributes: String { ModuleLocalization.localized("snippets.builtin.show_attributes", bundle: .module) }
            static var openTerminal: String { ModuleLocalization.localized("snippets.builtin.open_terminal", bundle: .module) }
            static var copyPath: String { ModuleLocalization.localized("snippets.builtin.copy_path", bundle: .module) }
            static var openDefault: String { ModuleLocalization.localized("snippets.builtin.open_default", bundle: .module) }
            static var finderInfo: String { ModuleLocalization.localized("snippets.builtin.finder_info", bundle: .module) }
            static var openPDF: String { ModuleLocalization.localized("snippets.builtin.open_pdf", bundle: .module) }
        }

        enum Import {
            static var renameSuffix: String { ModuleLocalization.localized("snippets.import.rename_suffix", bundle: .module) }

            static func renameSuffix(counter: Int) -> String {
                ModuleLocalization.localized("snippets.import.rename_suffix \(counter)", bundle: .module)
            }
        }
    }

    enum Error {
        static var symlinkLoop: String { ModuleLocalization.localized("error.symlink_loop", bundle: .module) }
        static var noPermission: String { ModuleLocalization.localized("error.no_permission", bundle: .module) }
        static var directoryNotFound: String { ModuleLocalization.localized("error.directory_not_found", bundle: .module) }
        static var emptyName: String { ModuleLocalization.localized("error.empty_name", bundle: .module) }

        enum DefaultViewer {
            static var preferencesSync: String { ModuleLocalization.localized("error.default_viewer.preferences_sync", bundle: .module) }
            static var finderNotFound: String { ModuleLocalization.localized("error.default_viewer.finder_not_found", bundle: .module) }

            static func defaultsCommand(_ code: Int32) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("error.default_viewer.defaults_command %lld", bundle: .module),
                    Int64(code)
                )
            }

            static func launchServices(_ status: OSStatus) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("error.default_viewer.launch_services %lld", bundle: .module),
                    Int64(status)
                )
            }
        }

        enum DefaultPreviewHandler {
            static var preferencesSync: String { ModuleLocalization.localized("error.default_preview_handler.preferences_sync", bundle: .module) }

            static func defaultsCommand(_ code: Int32) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("error.default_preview_handler.defaults_command %lld", bundle: .module),
                    Int64(code)
                )
            }

            static func fallbackNotFound(_ bundleID: String) -> String {
                ModuleLocalization.localized("error.default_preview_handler.fallback_not_found \(bundleID)", bundle: .module)
            }

            static func launchServices(_ status: OSStatus) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("error.default_preview_handler.launch_services %lld", bundle: .module),
                    Int64(status)
                )
            }
        }

        enum SnippetImport {
            static var invalidFormat: String { ModuleLocalization.localized("error.snippet_import.invalid_format", bundle: .module) }
            static var unsupportedSchema: String { ModuleLocalization.localized("error.snippet_import.unsupported_schema", bundle: .module) }
            static var tooMany: String { ModuleLocalization.localized("error.snippet_import.too_many", bundle: .module) }
            static var emptyName: String { ModuleLocalization.localized("error.snippet_import.empty_name", bundle: .module) }
            static var emptyContent: String { ModuleLocalization.localized("error.snippet_import.empty_content", bundle: .module) }

            static func invalid(_ detail: String) -> String {
                ModuleLocalization.localized("error.snippet_import.invalid \(detail)", bundle: .module)
            }
        }

        enum SnippetExpansion {
            static var singleSelection: String { ModuleLocalization.localized("error.snippet_expansion.single_selection", bundle: .module) }
            static var requiresSelection: String { ModuleLocalization.localized("error.snippet_expansion.requires_selection", bundle: .module) }
            static var fileSelection: String { ModuleLocalization.localized("error.snippet_expansion.file_selection", bundle: .module) }
            static var filesInSelection: String { ModuleLocalization.localized("error.snippet_expansion.files_in_selection", bundle: .module) }
            static var noFiles: String { ModuleLocalization.localized("error.snippet_expansion.no_files", bundle: .module) }
        }

        enum SnippetAsk {
            static var emptyPrompt: String { ModuleLocalization.localized("error.snippet_ask.empty_prompt", bundle: .module) }
            static var unclosedBrace: String { ModuleLocalization.localized("error.snippet_ask.unclosed_brace", bundle: .module) }

            static func invalidId(_ id: String) -> String {
                ModuleLocalization.localized("error.snippet_ask.invalid_id \(id)", bundle: .module)
            }
        }

        enum Shell {
            static var timedOut: String { ModuleLocalization.localized("error.shell.timed_out", bundle: .module) }
        }

        enum Archive {
            static var emptyListing: String { ModuleLocalization.localized("error.archive.empty_listing", bundle: .module) }
            static var timedOut: String { ModuleLocalization.localized("error.archive.timed_out", bundle: .module) }
        }

        enum Epub {
            static var unzipFailed: String { ModuleLocalization.localized("error.epub.unzip_failed", bundle: .module) }
            static var containerNotFound: String { ModuleLocalization.localized("error.epub.container_not_found", bundle: .module) }
            static var opfNotFound: String { ModuleLocalization.localized("error.epub.opf_not_found", bundle: .module) }
            static var invalidOPF: String { ModuleLocalization.localized("error.epub.invalid_opf", bundle: .module) }
            static var emptySpine: String { ModuleLocalization.localized("error.epub.empty_spine", bundle: .module) }
        }

        enum Eml {
            static var emptyMessage: String { ModuleLocalization.localized("error.eml.empty_message", bundle: .module) }
            static var unreadableEncoding: String { ModuleLocalization.localized("error.eml.unreadable_encoding", bundle: .module) }
            static var invalidFormat: String { ModuleLocalization.localized("error.eml.invalid_format", bundle: .module) }
            static var emptyBody: String { ModuleLocalization.localized("error.eml.empty_body", bundle: .module) }
        }

        enum Font {
            static var unableToLoad: String { ModuleLocalization.localized("error.font.unable_to_load", bundle: .module) }
        }

        enum Model3D {
            static var unableToLoad: String { ModuleLocalization.localized("error.model3d.unable_to_load", bundle: .module) }
            static var emptyModel: String { ModuleLocalization.localized("error.model3d.empty_model", bundle: .module) }
            static var fileTooLarge: String { ModuleLocalization.localized("error.model3d.file_too_large", bundle: .module) }

            static func tooManyTriangles(_ count: Int) -> String {
                String(
                    format: ModuleLocalization.localizedFromTable("error.model3d.too_many_triangles %lld", bundle: .module),
                    Int64(count)
                )
            }
        }

        enum Image {
            static var unableToEncode: String { ModuleLocalization.localized("error.image.unable_to_encode", bundle: .module) }
            static var unableToWrite: String { ModuleLocalization.localized("error.image.unable_to_write", bundle: .module) }
        }
    }

    enum Info {
        static var kindFolder: String { ModuleLocalization.localized("info.kind.folder", bundle: .module) }
        static var kindFile: String { ModuleLocalization.localized("info.kind.file", bundle: .module) }
        static var yes: String { ModuleLocalization.localized("info.yes", bundle: .module) }
        static var no: String { ModuleLocalization.localized("info.no", bundle: .module) }
        static var kindFolderShort: String { ModuleLocalization.localized("info.kind.folder_short", bundle: .module) }
        static var kindFileShort: String { ModuleLocalization.localized("info.kind.file_short", bundle: .module) }
        static var accessReadable: String { ModuleLocalization.localized("info.access.readable", bundle: .module) }
        static var accessWritable: String { ModuleLocalization.localized("info.access.writable", bundle: .module) }
        static var accessExecutable: String { ModuleLocalization.localized("info.access.executable", bundle: .module) }
        static var accessLabel: String { ModuleLocalization.localized("info.access.label", bundle: .module) }
        static var hiddenLabel: String { ModuleLocalization.localized("info.hidden.label", bundle: .module) }
        static var pathLabel: String { ModuleLocalization.localized("info.path.label", bundle: .module) }
        static var ellipsis: String { ModuleLocalization.localized("info.ellipsis", bundle: .module) }

        static func kindExtensionFile(_ ext: String) -> String {
            ModuleLocalization.localized("info.kind.extension_file \(ext)", bundle: .module)
        }

        static func size(_ value: String) -> String {
            ModuleLocalization.localized("info.size \(value)", bundle: .module)
        }

        static func location(_ value: String) -> String {
            ModuleLocalization.localized("info.location \(value)", bundle: .module)
        }

        static func created(_ value: String) -> String {
            ModuleLocalization.localized("info.created \(value)", bundle: .module)
        }

        static func modified(_ value: String) -> String {
            ModuleLocalization.localized("info.modified \(value)", bundle: .module)
        }

        static func hidden(_ isHidden: Bool) -> String {
            ModuleLocalization.localized("info.hidden \(isHidden ? yes : no)", bundle: .module)
        }

        static func permissions(_ symbolic: String, _ octal: String) -> String {
            ModuleLocalization.localized("info.permissions \(symbolic) \(octal)", bundle: .module)
        }

        static func typeIdentifier(_ value: String) -> String {
            ModuleLocalization.localized("info.type_identifier \(value)", bundle: .module)
        }

        static func path(_ value: String) -> String {
            ModuleLocalization.localized("info.path \(value)", bundle: .module)
        }

        static func bulletItem(_ name: String, _ kind: String, _ size: String) -> String {
            ModuleLocalization.localized("info.bullet_item \(name) \(kind) \(size)", bundle: .module)
        }
    }

    enum Properties {
        static var windowTitle: String { ModuleLocalization.localized("properties.window_title", bundle: .module) }
        static var copyPath: String { ModuleLocalization.localized("properties.copy_path", bundle: .module) }
        static var mixedValues: String { ModuleLocalization.localized("properties.mixed_values", bundle: .module) }
        static var multiSelectHint: String { ModuleLocalization.localized("properties.multi_select_hint", bundle: .module) }
        static var tagPlaceholder: String { ModuleLocalization.localized("properties.tag_placeholder", bundle: .module) }
        static var tagEmptyHint: String { ModuleLocalization.localized("properties.tag_empty_hint", bundle: .module) }
        static var commentPlaceholder: String { ModuleLocalization.localized("properties.comment_placeholder", bundle: .module) }
        static var renameTagHint: String { ModuleLocalization.localized("properties.rename_tag_hint", bundle: .module) }
        static var empty: String { ModuleLocalization.localized("properties.empty", bundle: .module) }

        static func selectedCount(_ count: Int) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("properties.selected_count %lld", bundle: .module),
                Int64(count)
            )
        }

        static func removeTag(_ name: String) -> String {
            String(
                format: ModuleLocalization.localizedFromTable("properties.remove_tag %@", bundle: .module),
                name
            )
        }

        enum Section {
            static var tags: String { ModuleLocalization.localized("properties.section.tags", bundle: .module) }
            static var comment: String { ModuleLocalization.localized("properties.section.comment", bundle: .module) }
            static var info: String { ModuleLocalization.localized("properties.section.info", bundle: .module) }
        }

        enum Info {
            static var type: String { ModuleLocalization.localized("properties.info.type", bundle: .module) }
            static var size: String { ModuleLocalization.localized("properties.info.size", bundle: .module) }
            static var created: String { ModuleLocalization.localized("properties.info.created", bundle: .module) }
            static var modified: String { ModuleLocalization.localized("properties.info.modified", bundle: .module) }
            static var location: String { ModuleLocalization.localized("properties.info.location", bundle: .module) }
            static var path: String { ModuleLocalization.localized("properties.info.path", bundle: .module) }
            static var folder: String { ModuleLocalization.localized("properties.info.folder", bundle: .module) }
            static var file: String { ModuleLocalization.localized("properties.info.file", bundle: .module) }
        }

        enum Status {
            static var autoSaveHint: String { ModuleLocalization.localized("properties.status.auto_save_hint", bundle: .module) }
            static var pending: String { ModuleLocalization.localized("properties.status.pending", bundle: .module) }
            static var saving: String { ModuleLocalization.localized("properties.status.saving", bundle: .module) }
            static var saved: String { ModuleLocalization.localized("properties.status.saved", bundle: .module) }
            static var commentCleared: String { ModuleLocalization.localized("properties.status.comment_cleared", bundle: .module) }
            static var saveFailed: String { ModuleLocalization.localized("properties.status.save_failed", bundle: .module) }
            static var retry: String { ModuleLocalization.localized("properties.status.retry", bundle: .module) }
        }
    }

    enum Help {
        static var windowTitle: String { localizedFromTable("help.window_title") }
        static var cheatSheetMenu: String { localizedFromTable("help.cheat_sheet_menu") }
        static var subtitle: String { localizedFromTable("help.subtitle") }
        static var columnFeature: String { localizedFromTable("help.column.feature") }
        static var columnDescription: String { localizedFromTable("help.column.description") }
        static var columnShortcut: String { localizedFromTable("help.column.shortcut") }
        static var noShortcut: String { localizedFromTable("help.no_shortcut") }

        static func sectionTitle(_ sectionID: String) -> String {
            localizedFromTable("help.section.\(sectionID)")
        }

        static func entryName(_ entryID: String) -> String {
            localizedFromTable("help.entry.\(entryID).name")
        }

        static func entryDescription(_ entryID: String) -> String {
            localizedFromTable("help.entry.\(entryID).desc")
        }

        static func entryShortcut(_ entryID: String) -> String {
            localizedFromTable("help.entry.\(entryID).shortcut")
        }

        private static func localizedFromTable(_ key: String) -> String {
            ModuleLocalization.localizedFromTable(key, bundle: .module)
        }
    }

    enum CommandPalette {
        static var placeholder: String { localizedFromTable("command_palette.placeholder") }
        static var noResults: String { localizedFromTable("command_palette.no_results") }
        static var recentsSection: String { localizedFromTable("command_palette.recents_section") }
        static var commonSection: String { localizedFromTable("command_palette.common_section") }
        static var menuTitle: String { localizedFromTable("command_palette.menu_title") }
        static var snippetsSection: String { localizedFromTable("command_palette.snippets_section") }

        private static func localizedFromTable(_ key: String) -> String {
            ModuleLocalization.localizedFromTable(key, bundle: .module)
        }
    }
}
