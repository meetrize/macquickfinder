import XCTest
import FileList
@testable import Explorer

final class ExplorerL10nTests: XCTestCase {
    func testExplorerResourceBundleContainsCompiledStrings() throws {
        let bundle = Bundle.module
        // Catalog 在源码树；bundle 内应有编译后的 .lproj（SPM 不能同时打包 xcstrings + lproj）。
        let enPath = bundle.path(forResource: "Localizable", ofType: "strings", inDirectory: nil, forLocalization: "en")
            ?? bundle.path(forResource: "Localizable", ofType: "strings")
        XCTAssertNotNil(enPath, "Explorer en Localizable.strings should exist in resource bundle")
    }

    func testExplorerLocalizedStringsResolve() {
        XCTAssertFalse(L10n.Sidebar.favorites.isEmpty)
        XCTAssertFalse(L10n.Sidebar.trash.isEmpty)
        XCTAssertFalse(L10n.Settings.Tab.general.isEmpty)
        XCTAssertNotEqual(L10n.Sidebar.favorites, "sidebar.favorites")
        XCTAssertNotEqual(L10n.Sidebar.trash, "sidebar.trash")
        XCTAssertNotEqual(L10n.Sidebar.disconnectDevice("remote"), "sidebar.disconnect_device remote")
        XCTAssertNotEqual(L10n.Toolbar.overflow, "toolbar.overflow")
        XCTAssertNotEqual(L10n.Toolbar.customize, "toolbar.customize")
        XCTAssertNotEqual(L10n.Toolbar.customizeTitle, "toolbar.customize.title")
        XCTAssertNotEqual(L10n.Toolbar.customizeDone, "toolbar.customize.done")
        XCTAssertNotEqual(L10n.Toolbar.shortcutRemove, "toolbar.shortcut.remove")
        XCTAssertNotEqual(L10n.Toolbar.Error.shortcutMissingTitle, "toolbar.error.shortcut_missing_title")
        XCTAssertNotEqual(L10n.Toolbar.Error.shortcutMissing("Demo"), "toolbar.error.shortcut_missing")
        XCTAssertNotEqual(L10n.Preview.Toolbar.crop, "preview.toolbar.crop")
        XCTAssertNotEqual(L10n.Preview.Toolbar.applyCrop, "preview.toolbar.apply_crop")
        XCTAssertNotEqual(L10n.Preview.Save.overwriteConfirm("demo.png"), "preview.save.overwrite_confirm")
        XCTAssertNotEqual(L10n.Preview.Folder.applicationKind, "preview.folder.application_kind")
        XCTAssertNotEqual(L10n.Preview.Folder.appVersion("1.0"), "preview.folder.app_version %@")
        XCTAssertNotEqual(L10n.Preview.Folder.itemCount(3), "preview.folder.item_count %lld")
        XCTAssertNotEqual(L10n.Preview.Folder.open, "preview.folder.open")
        XCTAssertNotEqual(L10n.Preview.Folder.loadingContents, "preview.folder.loading_contents")
        XCTAssertNotEqual(L10n.Toolbar.openAppSelectionPolicy, "toolbar.open_app.selection_policy")
        XCTAssertNotEqual(L10n.Toolbar.openAppSelectionCurrentFolder, "toolbar.open_app.selection_current_folder")
        XCTAssertNotEqual(L10n.Toolbar.openAppEdit, "toolbar.open_app.edit")
        XCTAssertNotEqual(L10n.Toolbar.changeIcon, "toolbar.change_icon")
        XCTAssertNotEqual(L10n.Toolbar.resetIcon, "toolbar.reset_icon")
        XCTAssertNotEqual(L10n.Toolbar.newWindow, "toolbar.new_window")
        XCTAssertNotEqual(L10n.Toolbar.newFile, "toolbar.new_file")
        XCTAssertNotEqual(
            L10n.Toolbar.DirectoryTitle.accessibilityHint,
            "toolbar.directory_title.accessibility_hint"
        )
        XCTAssertNotEqual(
            L10n.Toolbar.DirectoryTitle.pathCopied,
            "toolbar.directory_title.path_copied"
        )
        XCTAssertNotEqual(L10n.Toolbar.showLeftPanel, "toolbar.show_left_panel")
        XCTAssertNotEqual(L10n.Toolbar.hideLeftPanel, "toolbar.hide_left_panel")
        XCTAssertNotEqual(L10n.Toolbar.showRightPanel, "toolbar.show_right_panel")
        XCTAssertNotEqual(L10n.Toolbar.hideRightPanel, "toolbar.hide_right_panel")
        XCTAssertNotEqual(L10n.Toolbar.dualPaneOn, "toolbar.dual_pane_on")
        XCTAssertNotEqual(L10n.Toolbar.dualPaneOff, "toolbar.dual_pane_off")
        XCTAssertNotEqual(L10n.DualPane.swapPanes, "dual_pane.swap_panes")
        XCTAssertNotEqual(L10n.DualPane.openInOtherPane, "dual_pane.open_in_other")
        XCTAssertNotEqual(L10n.DualPane.equalize, "dual_pane.equalize")
        XCTAssertNotEqual(L10n.DualPane.openOtherPath, "dual_pane.open_other_path")
        XCTAssertNotEqual(L10n.File.defaultNewFileName, "file.default_new_name")
        XCTAssertNotEqual(L10n.File.pastedImageBaseName, "file.pasted_image_base")
        XCTAssertNotEqual(L10n.File.pastedImageFileName, "file.pasted_image_name")
        XCTAssertNotEqual(L10n.File.pastedTextFileName, "file.pasted_text_name")
        XCTAssertNotEqual(L10n.File.pastedMarkdownFileName, "file.pasted_markdown_name")
        XCTAssertNotEqual(L10n.File.pasteCreatingFromClipboard, "file.paste_creating_from_clipboard")
        XCTAssertNotEqual(L10n.File.pasteProgress(2, 5), "file.paste_progress")
        XCTAssertNotEqual(L10n.File.pasteProgressWithName(2, 5, "demo.txt"), "file.paste_progress_with_name")
        XCTAssertNotEqual(L10n.File.transferCopyProgress(2, 5), "file.transfer_copy_progress")
        XCTAssertNotEqual(L10n.File.transferCopyProgressWithName(2, 5, "demo.txt"), "file.transfer_copy_progress_with_name")
        XCTAssertNotEqual(L10n.File.transferMoveProgress(2, 5), "file.transfer_move_progress")
        XCTAssertNotEqual(L10n.File.transferMoveProgressWithName(2, 5, "demo.txt"), "file.transfer_move_progress_with_name")
        XCTAssertNotEqual(L10n.Toolbar.sort, "toolbar.sort")
        XCTAssertNotEqual(L10n.Sort.dateAddedNewest, "sort.date_added_newest")
        XCTAssertNotEqual(L10n.Sort.dateAddedOldest, "sort.date_added_oldest")
        XCTAssertNotEqual(L10n.Toolbar.showHiddenFiles, "toolbar.show_hidden_files")
        XCTAssertNotEqual(L10n.Toolbar.hideHiddenFiles, "toolbar.hide_hidden_files")
        XCTAssertNotEqual(L10n.Toolbar.dualPaneOn, "toolbar.dual_pane_on")
        XCTAssertNotEqual(L10n.Toolbar.dualPaneOff, "toolbar.dual_pane_off")
        XCTAssertNotEqual(L10n.DualPane.openInOtherPane, "dual_pane.open_in_other")
        XCTAssertNotEqual(L10n.DualPane.swapPanes, "dual_pane.swap_panes")
        XCTAssertNotEqual(L10n.DualPane.equalize, "dual_pane.equalize")
        XCTAssertNotEqual(L10n.DualPane.openOtherPath, "dual_pane.open_other_path")
        XCTAssertNotEqual(L10n.Toolbar.recordOperationsActive, "toolbar.record_operations_active")
        XCTAssertNotEqual(L10n.OperationRecording.noSteps, "operation_recording.no_steps")
        XCTAssertNotEqual(L10n.OperationRecording.reviewTitle, "operation_recording.review_title")
        XCTAssertNotEqual(L10n.OperationRecording.createSnippet, "operation_recording.create_snippet")
        XCTAssertNotEqual(L10n.OperationRecording.bannerStop, "operation_recording.banner.stop")
        XCTAssertNotEqual(L10n.OperationRecording.shortCompress, "operation_recording.short.compress")
        XCTAssertNotEqual(L10n.OperationRecording.scopeSuggestion("test"), "operation_recording.scope_suggestion")
        XCTAssertNotEqual(L10n.OperationRecording.trashWarning, "operation_recording.trash_warning")
        XCTAssertNotEqual(L10n.Settings.Snippets.recordingSection, "settings.snippets.recording_section")
        XCTAssertNotEqual(L10n.Settings.Snippets.outputColorScheme, "settings.snippets.output_color_scheme")
        XCTAssertNotEqual(L10n.Settings.Snippets.outputColorDark, "settings.snippets.output_color.dark")
        XCTAssertNotEqual(L10n.Settings.Snippets.outputColorLight, "settings.snippets.output_color.light")
        XCTAssertNotEqual(L10n.Settings.Snippets.outputColorGray, "settings.snippets.output_color.gray")
        XCTAssertNotEqual(L10n.Settings.Snippets.outputAppearanceSection, "settings.snippets.output_appearance_section")
        XCTAssertNotEqual(L10n.Settings.Snippets.outputAppearanceFooter, "settings.snippets.output_appearance_footer")
        XCTAssertNotEqual(L10n.Settings.General.rightPanelLayout, "settings.general.right_panel_layout")
        XCTAssertNotEqual(L10n.Dock.Trailing.layoutTabs, "dock.trailing.layout_tabs")
        XCTAssertNotEqual(L10n.Dock.Move.toBottom, "dock.move.to_bottom")
        XCTAssertNotEqual(L10n.Dock.Panel.output, "dock.panel.output")
        XCTAssertNotEqual(L10n.Dock.Panel.terminal, "dock.panel.terminal")
        XCTAssertNotEqual(L10n.Dock.Panel.ai, "dock.panel.ai")
        XCTAssertNotEqual(L10n.Menu.showAI, "menu.show_ai")
        XCTAssertNotEqual(L10n.Menu.hideAI, "menu.hide_ai")
        XCTAssertNotEqual(L10n.AI.Panel.placeholderTitle, "ai.panel.placeholder_title")
        XCTAssertNotEqual(L10n.AI.Panel.placeholderSubtitle, "ai.panel.placeholder_subtitle")
        XCTAssertNotEqual(L10n.AI.Panel.collapse, "ai.panel.collapse")
        XCTAssertNotEqual(L10n.AI.Panel.expand, "ai.panel.expand")
        XCTAssertNotEqual(L10n.AI.Panel.enterFullscreen, "ai.panel.enter_fullscreen")
        XCTAssertNotEqual(L10n.AI.Panel.exitFullscreen, "ai.panel.exit_fullscreen")
        XCTAssertNotEqual(L10n.AI.Panel.openSettings, "ai.panel.open_settings")
        XCTAssertNotEqual(L10n.Settings.Tab.ai, "settings.tab.ai")
        XCTAssertNotEqual(L10n.Settings.AI.addProvider, "settings.ai.add_provider")
        XCTAssertNotEqual(L10n.Settings.AI.testConnection, "settings.ai.test_connection")
        XCTAssertNotEqual(L10n.Settings.AI.defaultGlobal, "settings.ai.default_global")
        XCTAssertNotEqual(L10n.Settings.AI.providersColumn, "settings.ai.providers_column")
        XCTAssertNotEqual(L10n.Settings.AI.modelsColumn, "settings.ai.models_column")
        XCTAssertNotEqual(L10n.Settings.AI.protocolKind, "settings.ai.protocol_kind")
        XCTAssertNotEqual(L10n.Settings.AI.setAsDefault, "settings.ai.set_as_default")
        XCTAssertNotEqual(L10n.Settings.AI.addProviderSheetTitle, "settings.ai.add_provider_sheet_title")
        XCTAssertNotEqual(L10n.Settings.AI.addModelSheetTitle, "settings.ai.add_model_sheet_title")
        XCTAssertNotEqual(L10n.Settings.AI.fetchModelsSheetTitle, "settings.ai.fetch_models_sheet_title")
        XCTAssertNotEqual(L10n.Settings.AI.selectProviderHint, "settings.ai.select_provider_hint")
        XCTAssertNotEqual(L10n.Settings.AI.defaultBadge, "settings.ai.default_badge")
        XCTAssertNotEqual(L10n.Settings.AI.editProvider, "settings.ai.edit_provider")
        XCTAssertNotEqual(L10n.Settings.AI.reorderProvidersHint, "settings.ai.reorder_providers_hint")
        XCTAssertNotEqual(L10n.Settings.AI.Section.sidebarTitle, "settings.ai.section.sidebar_title")
        XCTAssertNotEqual(L10n.Settings.AI.Section.providers, "settings.ai.section.providers")
        XCTAssertNotEqual(L10n.Settings.AI.Section.conversation, "settings.ai.section.conversation")
        XCTAssertNotEqual(L10n.Settings.AI.Section.localActions, "settings.ai.section.local_actions")
        XCTAssertNotEqual(L10n.Settings.AI.Section.skills, "settings.ai.section.skills")
        XCTAssertNotEqual(L10n.Settings.AI.Section.usageTools, "settings.ai.section.usage_tools")
        XCTAssertNotEqual(L10n.Settings.AI.testSuccess(200, 12), "settings.ai.test_success %lld %lld")
        XCTAssertNotEqual(L10n.AI.Chat.send, "ai.chat.send")
        XCTAssertNotEqual(L10n.AI.Chat.inputPlaceholder, "ai.chat.input_placeholder")
        XCTAssertNotEqual(L10n.AI.Chat.errorNoProvider, "ai.chat.error_no_provider")
        XCTAssertNotEqual(L10n.AI.Chat.errorHTTP(401), "ai.chat.error_http %lld")
        XCTAssertNotEqual(L10n.AI.Chat.errorModelDisabled("deepseek-v3"), "ai.chat.error_model_disabled %@")
        XCTAssertNotEqual(L10n.AI.Chat.errorModelDisabledGeneric, "ai.chat.error_model_disabled_generic")
        XCTAssertNotEqual(L10n.AI.Chat.errorRateLimitFree, "ai.chat.error_rate_limit_free")
        XCTAssertNotEqual(L10n.AI.Chat.errorRateLimit, "ai.chat.error_rate_limit")
        XCTAssertNotEqual(L10n.AI.Chat.errorAuth, "ai.chat.error_auth")
        XCTAssertNotEqual(L10n.AI.Chat.errorQuota, "ai.chat.error_quota")
        XCTAssertNotEqual(L10n.AI.Chat.errorModelNotFound("x"), "ai.chat.error_model_not_found %@")
        XCTAssertNotEqual(L10n.AI.Chat.errorModelNotFoundGeneric, "ai.chat.error_model_not_found_generic")
        XCTAssertNotEqual(L10n.AI.Chat.errorModelRetired("glm-4.5"), "ai.chat.error_model_retired %@")
        XCTAssertNotEqual(L10n.AI.Chat.errorServer, "ai.chat.error_server")
        XCTAssertNotEqual(L10n.AI.Chat.errorProvider("detail"), "ai.chat.error_provider %@")
        XCTAssertNotEqual(L10n.Action.addToAIChat, "action.add_to_ai_chat")
        XCTAssertNotEqual(L10n.AI.Attachment.visionUnavailable, "ai.attachment.vision_unavailable")
        XCTAssertNotEqual(L10n.AI.Chat.defaultAttachmentPrompt, "ai.chat.default_attachment_prompt")
        XCTAssertNotEqual(L10n.Settings.AI.installCLISuccess, "settings.ai.install_cli_success")
        XCTAssertNotEqual(L10n.Settings.AI.installCLIMissingBinary, "settings.ai.install_cli_missing_binary")
        XCTAssertNotEqual(L10n.AI.History.title, "ai.history.title")
        XCTAssertNotEqual(L10n.AI.History.sourceSnippet("Demo"), "ai.history.source_snippet %@")
        XCTAssertNotEqual(L10n.AI.Actions.applySelected, "ai.actions.apply_selected")
        XCTAssertNotEqual(L10n.AI.Processes.title, "ai.processes.title")
        XCTAssertNotEqual(L10n.AI.Processes.openHelp, "ai.processes.open_help")
        XCTAssertNotEqual(L10n.AI.Processes.empty, "ai.processes.empty")
        XCTAssertNotEqual(L10n.AI.Processes.terminate, "ai.processes.terminate")
        XCTAssertNotEqual(L10n.AI.Processes.terminateAll, "ai.processes.terminate_all")
        XCTAssertNotEqual(L10n.AI.Processes.runningElapsed("1:02"), "ai.processes.running_elapsed %@")
        XCTAssertNotEqual(L10n.AI.Processes.closeWindowMessage(2), "ai.processes.close_window_message %lld")
        XCTAssertNotEqual(L10n.AI.Processes.outputTabTitle("demo"), "ai.processes.output_tab_title %@")
        XCTAssertNotEqual(L10n.AI.Processes.detachConfirmTitle, "ai.processes.detach_confirm_title")
        XCTAssertNotEqual(L10n.AI.Slash.summarize, "ai.slash.summarize")
        XCTAssertNotEqual(L10n.AI.Explain.button, "ai.explain.button")
        XCTAssertNotEqual(L10n.AI.Preview.sendToAI, "ai.preview.send_to_ai")
        XCTAssertNotEqual(L10n.AI.Compare.menu, "ai.compare.menu")
        XCTAssertNotEqual(L10n.Settings.AI.usageSection, "settings.ai.usage_section")
        XCTAssertNotEqual(L10n.Settings.AI.fetchModels, "settings.ai.fetch_models")
        XCTAssertNotEqual(L10n.Settings.AI.addSelectedModels, "settings.ai.add_selected_models")
        XCTAssertNotEqual(L10n.Settings.AI.removeModel, "settings.ai.remove_model")
        XCTAssertNotEqual(L10n.Settings.AI.manualAddSection, "settings.ai.manual_add_section")
        XCTAssertNotEqual(L10n.Settings.AI.fetchModelsSuccess(3, 2), "settings.ai.fetch_models_success %lld %lld")
        XCTAssertNotEqual(L10n.Settings.AI.discoveredAllAdded(2), "settings.ai.discovered_all_added %lld")
        XCTAssertNotEqual(L10n.Settings.AI.fetchModelsDecodeFailed, "settings.ai.fetch_models_decode_failed")
        XCTAssertNotEqual(L10n.AI.Mode.ask, "ai.mode.ask")
        XCTAssertNotEqual(L10n.AI.Mode.analyze, "ai.mode.analyze")
        XCTAssertNotEqual(L10n.AI.Mode.workflow, "ai.mode.workflow")
        XCTAssertNotEqual(L10n.AI.Mode.workflowSubtitle, "ai.mode.workflow_subtitle")
        XCTAssertNotEqual(L10n.AI.Mode.reasonWorkflow, "ai.mode.reason_workflow")
        XCTAssertNotEqual(L10n.AI.Mode.switchAndSend, "ai.mode.switch_and_send")
        XCTAssertNotEqual(
            L10n.Settings.AI.taskAcceptanceWorkflowFooter,
            "settings.ai.task_acceptance_workflow_footer"
        )
        XCTAssertNotEqual(L10n.AI.Workflow.progressTitle, "ai.workflow.progress_title")
        XCTAssertNotEqual(L10n.AI.Workflow.confirmExecute, "ai.workflow.confirm_execute")
        XCTAssertNotEqual(L10n.AI.Workflow.ruleSavedToast, "ai.workflow.rule_saved_toast")
        XCTAssertNotEqual(L10n.AI.Workflow.detailTabAbout, "ai.workflow.detail_tab_about")
        XCTAssertNotEqual(L10n.AI.Workflow.forcePass, "ai.workflow.force_pass")
        XCTAssertNotEqual(L10n.AI.Workflow.pauseAuto, "ai.workflow.pause_auto")
        XCTAssertNotEqual(L10n.AI.Workflow.verifyTypeCheck, "ai.workflow.verify_type_check")
        XCTAssertFalse(L10n.AI.Workflow.failureBanner("x").contains("ai.workflow.failure_banner"))
        XCTAssertNotEqual(L10n.AI.GuidanceSidebar.collapse, "ai.guidance_sidebar.collapse")
        XCTAssertNotEqual(L10n.AI.GuidanceSidebar.expand, "ai.guidance_sidebar.expand")
        XCTAssertNotEqual(L10n.AI.GuidanceSidebar.resizeHelp, "ai.guidance_sidebar.resize_help")
        XCTAssertNotEqual(L10n.AI.GuidanceSidebar.toolbarToggle, "ai.guidance_sidebar.toolbar_toggle")
        XCTAssertNotEqual(L10n.AI.GuidanceSidebar.emptyTitle, "ai.guidance_sidebar.empty_title")
        XCTAssertNotEqual(
            L10n.Settings.AI.workflowAutoStartAfterPlan,
            "settings.ai.workflow_auto_start_after_plan"
        )
        XCTAssertNotEqual(
            L10n.Settings.AI.workflowDefaultAdvanceMode,
            "settings.ai.workflow_default_advance_mode"
        )
        XCTAssertNotEqual(L10n.AI.Workflow.advanceModeAutomatic, "ai.workflow.advance_mode_automatic")
        XCTAssertNotEqual(L10n.AI.Workflow.advanceModeManual, "ai.workflow.advance_mode_manual")
        XCTAssertNotEqual(L10n.AI.Workflow.awaitingAdvanceTitle, "ai.workflow.awaiting_advance_title")
        XCTAssertNotEqual(L10n.AI.Workflow.advanceNext, "ai.workflow.advance_next")
        XCTAssertFalse(L10n.AI.Workflow.nextNodeHint("x").contains("ai.workflow.next_node_hint"))
        XCTAssertNotEqual(L10n.AI.Workflow.deliverableOutcomeText, "ai.workflow.deliverable_outcome_text")
        XCTAssertNotEqual(L10n.AI.Workflow.saveDeliverable, "ai.workflow.save_deliverable")
        XCTAssertNotEqual(
            L10n.Settings.AI.Section.workflowRules,
            "settings.ai.section.workflow_rules"
        )
        XCTAssertNotEqual(
            L10n.Settings.AI.workflowPreferRuleLibrary,
            "settings.ai.workflow_prefer_rule_library"
        )
        XCTAssertNotEqual(L10n.Settings.AI.autoSwitchChatMode, "settings.ai.auto_switch_chat_mode")
        XCTAssertNotEqual(L10n.Settings.AI.chatModeSwitchStyle, "settings.ai.chat_mode_switch_style")
        XCTAssertNotEqual(L10n.Settings.AI.chatModeManual, "settings.ai.chat_mode_manual")
        XCTAssertNotEqual(L10n.Settings.AI.chatModeAuto, "settings.ai.chat_mode_auto")
        XCTAssertNotEqual(L10n.Settings.AI.actionApprovalSection, "settings.ai.action_approval_section")
        XCTAssertNotEqual(L10n.Settings.AI.requireActionApproval, "settings.ai.require_action_approval")
        XCTAssertNotEqual(L10n.Settings.AI.requireActionApprovalFooter, "settings.ai.require_action_approval_footer")
        XCTAssertNotEqual(L10n.Settings.AI.requireFileOpApproval, "settings.ai.require_file_op_approval")
        XCTAssertNotEqual(L10n.Settings.AI.requireFileOpApprovalFooter, "settings.ai.require_file_op_approval_footer")
        XCTAssertNotEqual(L10n.Settings.Tab.contextMenu, "settings.tab.context_menu")
        XCTAssertNotEqual(L10n.Settings.ContextMenu.listHeader, "settings.context_menu.list_header")
        XCTAssertNotEqual(L10n.ContextMenu.confirmTitle, "context_menu.confirm_title")
        XCTAssertNotEqual(L10n.Settings.AI.taskAcceptanceSection, "settings.ai.task_acceptance_section")
        XCTAssertNotEqual(L10n.Settings.AI.taskAcceptanceEnabled, "settings.ai.task_acceptance_enabled")
        XCTAssertNotEqual(L10n.Settings.AI.taskAcceptanceChecksHeader, "settings.ai.task_acceptance_checks_header")
        XCTAssertNotEqual(L10n.Settings.AI.taskAcceptanceVisionEnabled, "settings.ai.task_acceptance_vision_enabled")
        XCTAssertNotEqual(
            L10n.Settings.AI.taskAcceptanceVisionEnabledFooter,
            "settings.ai.task_acceptance_vision_enabled_footer"
        )
        XCTAssertNotEqual(
            L10n.Settings.AI.taskAcceptanceMaxRoundsFooter,
            "settings.ai.task_acceptance_max_rounds_footer"
        )
        XCTAssertNotEqual(L10n.AI.Acceptance.dismissProgress, "ai.acceptance.dismiss_progress")
        XCTAssertNotEqual(L10n.AI.Acceptance.progressTitle, "ai.acceptance.progress_title")
        XCTAssertNotEqual(L10n.AI.Acceptance.kindHTMLDataViz, "ai.acceptance.kind.html_data_viz")
        XCTAssertNotEqual(L10n.Settings.AI.localActionsSection, "settings.ai.local_actions_section")
        XCTAssertNotEqual(L10n.Settings.AI.localActionsFooter, "settings.ai.local_actions_footer")
        XCTAssertNotEqual(L10n.Settings.AI.localActionsDestructive, "settings.ai.local_actions_destructive")
        XCTAssertNotEqual(L10n.Settings.AI.localActionsFields("from, to"), "settings.ai.local_actions_fields %@")
        XCTAssertNotEqual(L10n.Settings.AI.skillsSection, "settings.ai.skills_section")
        XCTAssertNotEqual(L10n.Settings.AI.skillMatchMode, "settings.ai.skill_match_mode")
        XCTAssertNotEqual(L10n.Settings.AI.skillMatchSuggest, "settings.ai.skill_match_suggest")
        XCTAssertNotEqual(L10n.Settings.AI.skillHubSearch, "settings.ai.skill_hub_search")
        XCTAssertNotEqual(L10n.Settings.AI.skillHubInstallSuccess, "settings.ai.skill_hub_install_success")
        XCTAssertNotEqual(L10n.Settings.AI.skillsFooter, "settings.ai.skills_footer")
        XCTAssertNotEqual(L10n.Settings.AI.Section.webResearch, "settings.ai.section.web_research")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.gate, "settings.ai.web_research.gate")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.modeLight, "settings.ai.web_research.mode_light")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.doctorMissingUVX, "settings.ai.web_research.doctor_missing_uvx")
        XCTAssertNotEqual(L10n.AI.WebResearch.chipLight, "ai.web_research.chip_light")
        XCTAssertNotEqual(L10n.AI.WebResearch.privateHostBlocked, "ai.web_research.private_host_blocked")
        XCTAssertNotEqual(L10n.AI.WebResearch.searching, "ai.web_research.searching")
        XCTAssertNotEqual(L10n.AI.WebResearch.deepSuggestTitle, "ai.web_research.deep_suggest_title")
        XCTAssertNotEqual(L10n.AI.WebResearch.coveDisclaimer, "ai.web_research.cove_disclaimer")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.resetMemory, "settings.ai.web_research.reset_memory")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.coveFooter, "settings.ai.web_research.cove_footer")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.proxyEnabled, "settings.ai.web_research.proxy_enabled")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.proxyHost, "settings.ai.web_research.proxy_host")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.proxyPort, "settings.ai.web_research.proxy_port")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.proxyPreview("http://127.0.0.1:7890"), "settings.ai.web_research.proxy_preview %@")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.proxyFooter, "settings.ai.web_research.proxy_footer")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.previewProxyEnabled, "settings.ai.web_research.preview_proxy_enabled")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.previewProxyHelp, "settings.ai.web_research.preview_proxy_help")
        XCTAssertNotEqual(L10n.AI.Actions.openTimedOutProxyHint, "ai.actions.open_timed_out_proxy_hint")
        XCTAssertFalse(L10n.AI.Actions.openPreviewProxyBadge("127.0.0.1:7890").contains("%@"))
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.yuanbaoEnabled, "settings.ai.web_research.yuanbao_enabled")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.yuanbaoMissing, "settings.ai.web_research.yuanbao_missing")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.openWebSearchEnabled, "settings.ai.web_research.open_web_search_enabled")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.openWebSearchHelp, "settings.ai.web_research.open_web_search_help")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.cascadeFooter, "settings.ai.web_research.cascade_footer")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.doctorCascadeOK, "settings.ai.web_research.doctor_cascade_ok")
        XCTAssertNotEqual(L10n.AI.WebResearch.pathTitle, "ai.web_research.path_title")
        XCTAssertNotEqual(L10n.AI.WebResearch.pathYuanbao, "ai.web_research.path_yuanbao")
        XCTAssertNotEqual(L10n.AI.WebResearch.pathHit, "ai.web_research.path_hit")
        XCTAssertNotEqual(L10n.AI.WebResearch.pathDirectURL, "ai.web_research.path_direct_url")
        XCTAssertNotEqual(L10n.AI.WebResearch.pathDirectURL, "ai.web_research.path_direct_url")
        XCTAssertNotEqual(L10n.AI.WebResearch.deepSuggestTitle, "ai.web_research.deep_suggest_title")
        XCTAssertNotEqual(L10n.AI.WebResearch.coveDisclaimer, "ai.web_research.cove_disclaimer")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.resetMemory, "settings.ai.web_research.reset_memory")
        XCTAssertNotEqual(L10n.Settings.AI.WebResearch.coveFooter, "settings.ai.web_research.cove_footer")
        XCTAssertNotEqual(L10n.AI.Skills.useAndSend, "ai.skills.use_and_send")
        XCTAssertNotEqual(L10n.AI.Skills.skipAndSend, "ai.skills.skip_and_send")
        XCTAssertNotEqual(L10n.AI.Skills.viewOnHub, "ai.skills.view_on_hub")
        XCTAssertNotEqual(L10n.AI.Skills.suggestTitle("Demo"), "ai.skills.suggest_title %@")
        XCTAssertNotEqual(L10n.AI.Skills.autoAttached("X"), "ai.skills.auto_attached %@")
        XCTAssertNotEqual(L10n.AI.Skills.installStatusInstalled, "ai.skills.install_status_installed")
        XCTAssertNotEqual(L10n.AI.Skills.installStatusNotInstalled, "ai.skills.install_status_not_installed")
        XCTAssertNotEqual(L10n.AI.Skills.pagePrevious, "ai.skills.page_previous")
        XCTAssertNotEqual(L10n.AI.Skills.pageNext, "ai.skills.page_next")
        XCTAssertNotEqual(L10n.AI.Skills.pageIndicator(1, 3), "ai.skills.page_indicator %lld %lld")
        XCTAssertNotEqual(L10n.AI.Actions.allowWithoutApproval, "ai.actions.allow_without_approval")
        XCTAssertNotEqual(L10n.AI.Actions.allowWithoutApprovalHelp, "ai.actions.allow_without_approval_help")
        XCTAssertNotEqual(L10n.AI.Actions.allowFileOpsWithoutApproval, "ai.actions.allow_file_ops_without_approval")
        XCTAssertNotEqual(L10n.AI.Actions.allowFileOpsWithoutApprovalHelp, "ai.actions.allow_file_ops_without_approval_help")
        XCTAssertNotEqual(L10n.AI.Actions.opLabel(.write, done: false), "ai.actions.op.write")
        XCTAssertNotEqual(L10n.AI.Actions.opLabel(.write, done: true), "ai.actions.op.write_done")
        XCTAssertNotEqual(L10n.AI.Actions.opLabel(.shell, done: false), "ai.actions.op.shell")
        XCTAssertNotEqual(L10n.AI.Actions.opLabel(.open, done: false), "ai.actions.op.open")
        XCTAssertNotEqual(L10n.AI.Actions.opLabel(.copy, done: false), "ai.actions.op.copy")
        XCTAssertNotEqual(L10n.AI.Actions.opLabel(.trash, done: false), "ai.actions.op.trash")
        XCTAssertNotEqual(L10n.AI.Actions.opLabel(.tag, done: false), "ai.actions.op.tag")
        XCTAssertNotEqual(L10n.AI.Actions.opLabel(.navigate, done: false), "ai.actions.op.navigate")
        XCTAssertNotEqual(L10n.AI.Actions.noExplorerWindow, "ai.actions.no_explorer_window")
        XCTAssertNotEqual(L10n.AI.Actions.targetExists("a.txt"), "ai.actions.target_exists %@")
        XCTAssertNotEqual(AIActionCatalog.summary(for: .copy), "ai.actions.catalog.copy")
        XCTAssertNotEqual(L10n.AI.Actions.openFailed, "ai.actions.open_failed")
        XCTAssertNotEqual(L10n.AI.Actions.openTimedOut, "ai.actions.open_timed_out")
        XCTAssertNotEqual(L10n.AI.Actions.openDismissed, "ai.actions.open_dismissed")
        XCTAssertNotEqual(L10n.AI.Actions.openSuperseded, "ai.actions.open_superseded")
        XCTAssertNotEqual(L10n.AI.Actions.openPreviewClose, "ai.actions.open_preview_close")
        XCTAssertNotEqual(L10n.AI.Actions.openAddressPlaceholder, "ai.actions.open_address_placeholder")
        XCTAssertNotEqual(L10n.AI.Actions.openReload, "ai.actions.open_reload")
        XCTAssertNotEqual(L10n.AI.Actions.openInvalidURL, "ai.actions.open_invalid_url")
        XCTAssertNotEqual(L10n.AI.Actions.shellFailed, "ai.actions.shell_failed")
        XCTAssertNotEqual(L10n.AI.Actions.resultSummaryPrefix, "ai.actions.result_summary_prefix")
        XCTAssertNotEqual(L10n.AI.Chat.roleLocal, "ai.chat.role_local")
        XCTAssertNotEqual(L10n.AI.Chat.streamingActionsGenerating, "ai.chat.streaming_actions_generating")
        XCTAssertNotEqual(L10n.AI.Chat.streamingActionsReady, "ai.chat.streaming_actions_ready")
        XCTAssertNotEqual(L10n.AI.Chat.streamingCodeBlockNamed("html"), "ai.chat.streaming_code_block_named %@")
        XCTAssertNotEqual(L10n.AI.Chat.streamingToolsGenerating, "ai.chat.streaming_tools_generating")
        XCTAssertNotEqual(L10n.AI.Chat.streamingToolsReady, "ai.chat.streaming_tools_ready")
        XCTAssertNotEqual(L10n.AI.Chat.streamingToolsSearch("q"), "ai.chat.streaming_tools_search %@")
        XCTAssertNotEqual(L10n.AI.Chat.streamingToolsFetch("u"), "ai.chat.streaming_tools_fetch %@")
        XCTAssertNotEqual(L10n.AI.Actions.localResultTitle, "ai.actions.local_result_title")
        XCTAssertNotEqual(L10n.AI.Actions.askAIContinue, "ai.actions.ask_ai_continue")
        XCTAssertNotEqual(L10n.AI.Actions.askAIContinuePrompt, "ai.actions.ask_ai_continue_prompt")
        XCTAssertNotEqual(L10n.AI.Actions.askAIContinueHelpRepair, "ai.actions.ask_ai_continue_help_repair")
        XCTAssertNotEqual(L10n.AI.Actions.askAIContinueHelpSynthesize, "ai.actions.ask_ai_continue_help_synthesize")
        XCTAssertNotEqual(L10n.AI.Actions.askAIContinueHelpAdvance, "ai.actions.ask_ai_continue_help_advance")
        XCTAssertNotEqual(L10n.AI.Actions.askAISynthesize, "ai.actions.ask_ai_synthesize")
        XCTAssertNotEqual(L10n.AI.Actions.askAISynthesizePrompt, "ai.actions.ask_ai_synthesize_prompt")
        XCTAssertNotEqual(
            L10n.AI.Actions.askAISynthesizeAcceptedPrompt,
            "ai.actions.ask_ai_synthesize_accepted_prompt"
        )
        XCTAssertNotEqual(L10n.AI.Actions.askAISynthesizeDisplay, "ai.actions.ask_ai_synthesize_display")
        XCTAssertNotEqual(L10n.AI.Actions.askAIAdvance, "ai.actions.ask_ai_advance")
        XCTAssertNotEqual(L10n.AI.Actions.askAIAdvancePrompt, "ai.actions.ask_ai_advance_prompt")
        XCTAssertNotEqual(L10n.AI.Actions.askAIAdvanceDisplay, "ai.actions.ask_ai_advance_display")
        XCTAssertNotEqual(L10n.AI.Actions.localStatusOK, "ai.actions.local_status_ok")
        XCTAssertNotEqual(L10n.AI.Actions.localStatusNeedsAttention, "ai.actions.local_status_needs_attention")
        XCTAssertNotEqual(L10n.AI.Actions.localKindWrite, "ai.actions.local_kind_write")
        XCTAssertNotEqual(L10n.AI.Actions.localShellExit(0), "ai.actions.local_shell_exit %lld")
        XCTAssertNotEqual(L10n.AI.Actions.localAttentionHint("x"), "ai.actions.local_attention_hint %@")
        XCTAssertNotEqual(L10n.AI.Actions.localPageExpand, "ai.actions.local_page_expand")
        XCTAssertNotEqual(L10n.AI.Actions.localPageUnavailable, "ai.actions.local_page_unavailable")
        XCTAssertNotEqual(
            L10n.AI.Actions.localAutoRetryProgress(1, 3),
            "ai.actions.local_auto_retry_progress %lld %lld"
        )
        XCTAssertNotEqual(
            L10n.AI.Actions.localAutoRetryExhausted(3),
            "ai.actions.local_auto_retry_exhausted %lld"
        )
        XCTAssertNotEqual(L10n.AI.Actions.confirmProceed, "ai.actions.confirm_proceed")
        XCTAssertNotEqual(L10n.AI.Actions.bytesLabel(12), "ai.actions.bytes %lld")
        XCTAssertNotEqual(L10n.AI.Chat.thinkingWaiting, "ai.chat.thinking_waiting")
        XCTAssertNotEqual(L10n.AI.Chat.thinkingLive, "ai.chat.thinking_live")
        XCTAssertNotEqual(L10n.AI.Chat.thinkingDone, "ai.chat.thinking_done")
        XCTAssertNotEqual(L10n.AI.Chat.thinkingElapsed(3), "ai.chat.thinking_elapsed %lld")
        XCTAssertNotEqual(L10n.AI.Mode.allowAutoSwitch, "ai.mode.allow_auto_switch")
        XCTAssertNotEqual(L10n.AI.Mode.allowAutoSwitchHelp, "ai.mode.allow_auto_switch_help")
        XCTAssertNotEqual(L10n.AI.Chat.copyRaw, "ai.chat.copy_raw")
        XCTAssertNotEqual(L10n.AI.Chat.copiedRaw, "ai.chat.copied_raw")
        XCTAssertNotEqual(L10n.AI.Chat.copyRawHelp, "ai.chat.copy_raw_help")
        XCTAssertNotEqual(L10n.AI.Chat.sendContext, "ai.chat.send_context")
        XCTAssertNotEqual(L10n.AI.Chat.metaCWD("Demo"), "ai.chat.meta_cwd %@")
        XCTAssertNotEqual(L10n.AI.Chat.metaMode("Ask"), "ai.chat.meta_mode %@")
        XCTAssertNotEqual(L10n.AI.Chat.metaSelected("a.py"), "ai.chat.meta_selected %@")
        let workspace = L10n.AI.Chat.workspaceContext(cwd: "/tmp", selectedSummary: "a.py")
        XCTAssertNotEqual(workspace, "ai.chat.workspace_context %@ %@")
        // HTML 交付必须 write+open，禁止只贴聊天源码（TAP 入口）。
        XCTAssertTrue(
            workspace.contains("HARD RULE") || workspace.contains("硬性规则"),
            "workspace_context should require write+open for HTML deliverables"
        )
        XCTAssertTrue(
            workspace.localizedCaseInsensitiveContains("write")
                && workspace.localizedCaseInsensitiveContains("open"),
            "workspace_context should mention write and open"
        )
        XCTAssertNotEqual(L10n.AI.Chat.workspaceNoSelection, "ai.chat.workspace_no_selection")
        XCTAssertNotEqual(L10n.AI.Actions.overwriteTitle, "ai.actions.overwrite_title")
        XCTAssertNotEqual(L10n.AI.Attachment.spreadsheetExtracted, "ai.attachment.spreadsheet_extracted")
        XCTAssertNotEqual(L10n.AI.ModelPicker.searchPlaceholder, "ai.model_picker.search_placeholder")
        XCTAssertNotEqual(L10n.Settings.AI.apiKeySaved, "settings.ai.api_key_saved")
        XCTAssertNotEqual(L10n.Settings.AI.showAPIKey, "settings.ai.show_api_key")
        XCTAssertFalse(L10n.Settings.AI.apiKeySaved.lowercased().contains("keychain"))
        XCTAssertFalse(L10n.Settings.AI.apiKeySaved.contains("钥匙串"))


        XCTAssertNotEqual(L10n.Dock.Output.showTerminal, "dock.output.new_bottom_panel")
        XCTAssertNotEqual(L10n.Dock.Bottom.layoutMenu, "dock.bottom.layout_menu")
        XCTAssertNotEqual(L10n.Dock.Bottom.splitColumns, "dock.bottom.split_columns")
        XCTAssertNotEqual(L10n.Dock.Bottom.mergeTabs, "dock.bottom.merge_tabs")
        XCTAssertNotEqual(L10n.Dock.Bottom.moveToNewColumn, "dock.bottom.move_to_new_column")
        XCTAssertNotEqual(L10n.Dock.Bottom.splitNeedTwoTabs, "dock.bottom.split_need_two_tabs")
        XCTAssertNotEqual(L10n.Settings.General.maxBottomColumns, "settings.general.max_bottom_columns")
        XCTAssertNotEqual(L10n.Settings.General.maxBottomColumnsFooter, "settings.general.max_bottom_columns_footer")
        XCTAssertNotEqual(L10n.Snippets.Variable.n, "snippets.variable.n")
        XCTAssertNotEqual(L10n.Snippets.Variable.ask, "snippets.variable.ask")
        XCTAssertNotEqual(L10n.Snippets.Variable.askNamed, "snippets.variable.ask_named")
        XCTAssertNotEqual(L10n.Snippets.Ask.formTitle, "snippets.ask.form_title")
        XCTAssertNotEqual(L10n.Snippets.Ask.continueButton, "snippets.ask.continue")
        XCTAssertNotEqual(L10n.Snippets.Ask.forSnippet("Demo"), "snippets.ask.for_snippet Demo")
        XCTAssertNotEqual(L10n.Error.SnippetAsk.emptyPrompt, "error.snippet_ask.empty_prompt")
        XCTAssertNotEqual(L10n.Error.SnippetAsk.unclosedBrace, "error.snippet_ask.unclosed_brace")
        XCTAssertNotEqual(L10n.Error.SnippetAsk.invalidId("x"), "error.snippet_ask.invalid_id x")
        XCTAssertNotEqual(L10n.OperationRecording.variablesTitle, "operation_recording.variables_title")
        XCTAssertNotEqual(L10n.OperationRecording.testScript, "operation_recording.test_script")
        XCTAssertNotEqual(L10n.OperationRecording.Validation.passed, "operation_recording.validation.passed")
        XCTAssertNotEqual(L10n.Snippets.VariableHelp.columnToken, "snippets.variable_help.column_token")
        XCTAssertNotEqual(L10n.Snippets.Editor.sectionScript, "snippets.editor.section_script")
        XCTAssertNotEqual(L10n.Snippets.VariableHelp.footer, "snippets.variable_help.footer")
        XCTAssertNotEqual(L10n.Snippets.ScopeDesc.singleSelection, "snippets.scope.single_selection.desc")
        XCTAssertNotEqual(L10n.Toolbar.newWindow, "toolbar.new_window")
        XCTAssertNotEqual(L10n.Action.compressOne("demo"), "action.compress_one demo")
        XCTAssertNotEqual(L10n.Action.extractHere, "action.extract_here")
        XCTAssertNotEqual(L10n.Action.preview, "action.preview")
        XCTAssertNotEqual(L10n.Action.openInDetachedPreview, "action.open_in_detached_preview")
        XCTAssertNotEqual(L10n.Action.calculateFolderSize, "action.calculate_folder_size")
        XCTAssertNotEqual(L10n.Action.showFinderInfo, "action.show_finder_info")
        XCTAssertNotEqual(L10n.Action.manageStorage, "action.manage_storage")
        XCTAssertNotEqual(L10n.Settings.Preview.DoubleClick.defaultApp, "settings.preview.double_click.default_app")
        XCTAssertNotEqual(L10n.Settings.menuItem, "settings.menu_item")
        XCTAssertNotEqual(L10n.CommandPalette.placeholder, "command_palette.placeholder")
        XCTAssertNotEqual(L10n.CommandPalette.menuTitle, "command_palette.menu_title")
        XCTAssertNotEqual(L10n.CommandPalette.noResults, "command_palette.no_results")
        XCTAssertNotEqual(L10n.CommandPalette.snippetsSection, "command_palette.snippets_section")
        XCTAssertNotEqual(L10n.Settings.windowTitle, "settings.window_title")
        XCTAssertNotEqual(L10n.Settings.Preview.ArchiveDoubleClick.extract, "settings.preview.archive_double_click.extract")
        XCTAssertNotEqual(L10n.Settings.Preview.ExternalMultiImage.singleWindowWithStrip, "settings.preview.external_multi_image.single_window_with_strip")
        XCTAssertNotEqual(L10n.Settings.Preview.HandlerGroup.pdf, "settings.preview.handler_group.pdf")
        XCTAssertNotEqual(L10n.Archive.jobCompress, "archive.job.compress")
        XCTAssertNotEqual(L10n.Preview.Toolbar.extract, "preview.toolbar.extract")
        XCTAssertNotEqual(L10n.Preview.Toolbar.runScript, "preview.toolbar.run_script")
        XCTAssertNotEqual(L10n.Preview.Toolbar.extractSelected, "preview.toolbar.extract_selected")
        XCTAssertNotEqual(L10n.Preview.Toolbar.previousMatch, "preview.toolbar.previous_match")
        XCTAssertNotEqual(L10n.Preview.Toolbar.clearSearch, "preview.toolbar.clear_search")
        XCTAssertNotEqual(L10n.Preview.Toolbar.searchNoResults, "preview.toolbar.search_no_results")
        XCTAssertNotEqual(L10n.Preview.Toolbar.searchTruncated, "preview.toolbar.search_truncated")
        XCTAssertNotEqual(L10n.Preview.Toolbar.searchTruncatedHint, "preview.toolbar.search_truncated_hint")
        XCTAssertNotEqual(L10n.Search.modeFilename, "search.mode.filename")
        XCTAssertNotEqual(L10n.Search.modeFile, "search.mode.file")
        XCTAssertNotEqual(L10n.Search.modeContent, "search.mode.content")
        XCTAssertNotEqual(L10n.Search.modeToggleAccessibility, "search.mode.toggle_accessibility")
        XCTAssertNotEqual(L10n.Search.contentPrompt, "search.content_prompt")
        XCTAssertNotEqual(L10n.Search.contentNoResults, "search.content_no_results")
        XCTAssertNotEqual(L10n.Search.findInFolder, "search.content_find_in_folder")
        XCTAssertNotEqual(L10n.Search.filterInclude, "search.filter.include")
        XCTAssertNotEqual(L10n.Help.entryName("content_search"), "help.entry.content_search.name")
        XCTAssertNotEqual(L10n.Preview.TextEdit.edit, "preview.text_edit.edit")
        XCTAssertNotEqual(L10n.Preview.TextEdit.preview, "preview.text_edit.preview")
        XCTAssertNotEqual(L10n.Preview.TextEdit.save, "preview.text_edit.save")
        XCTAssertNotEqual(L10n.Preview.TextEdit.tooLarge, "preview.text_edit.too_large")
        XCTAssertNotEqual(L10n.Preview.Archive.loadingMore, "preview.archive.loading_more")
        XCTAssertNotEqual(L10n.Preview.Chrome.revealInFileList, "preview.chrome.reveal_in_file_list")
        XCTAssertNotEqual(L10n.Settings.Preview.customize, "settings.preview.customize")
        XCTAssertNotEqual(L10n.Settings.Preview.Mode.archive, "settings.preview.mode.archive")
        XCTAssertNotEqual(L10n.Settings.Preview.folderContentsToggle, "settings.preview.folder_contents.toggle")
        XCTAssertNotEqual(L10n.Archive.passwordTitle, "archive.password.title")
    }

    func testExplorerEnglishStringsMatchCatalog() {
        guard let enBundle = localizedBundle(language: "en", parent: Bundle.module) else {
            // SPM 可能仅打包 xcstrings；回退验证运行时解析结果
            XCTAssertTrue(L10n.Sidebar.favorites == "Favorites" || L10n.Sidebar.favorites == "个人收藏")
            return
        }
        XCTAssertEqual(
            enBundle.localizedString(forKey: "sidebar.favorites", value: nil, table: nil),
            "Favorites"
        )
        XCTAssertEqual(
            enBundle.localizedString(forKey: "sidebar.trash", value: nil, table: nil),
            "Trash"
        )
    }

    func testExplorerChineseStringsMatchCatalog() {
        guard let zhBundle = localizedBundle(language: "zh-Hans", parent: Bundle.module) else {
            return
        }
        XCTAssertEqual(
            zhBundle.localizedString(forKey: "sidebar.favorites", value: nil, table: nil),
            "个人收藏"
        )
        XCTAssertEqual(
            zhBundle.localizedString(forKey: "sidebar.trash", value: nil, table: nil),
            "废纸篓"
        )
    }

    func testShortcutsSettingsStringsResolve() {
        XCTAssertNotEqual(L10n.Settings.Tab.shortcuts, "settings.tab.shortcuts")
        XCTAssertNotEqual(L10n.Settings.Shortcuts.globalToggle, "settings.shortcut.global_toggle")
        XCTAssertNotEqual(L10n.Settings.Shortcuts.globalToggleEnabled, "settings.shortcut.global_toggle_enabled")
        XCTAssertNotEqual(L10n.Settings.Shortcuts.cheatSheet, "settings.shortcut.cheat_sheet")
        XCTAssertNotEqual(L10n.Settings.Shortcuts.copyPath, "settings.shortcut.copy_path")
        XCTAssertNotEqual(L10n.Settings.Shortcuts.previewTextEdit, "settings.shortcut.preview_text_edit")
        XCTAssertNotEqual(L10n.Settings.Shortcuts.category("global"), "settings.shortcuts.category.global")
        XCTAssertNotEqual(L10n.Settings.Shortcuts.category("navigation"), "settings.shortcuts.category.navigation")
        XCTAssertNotEqual(L10n.Settings.General.fileListRowHover, "settings.file_list.row_hover_highlight")
        XCTAssertNotEqual(L10n.Toolbar.hoverPreview, "settings.general.hover_preview")
        XCTAssertFalse(L10n.Toolbar.hoverPreview.isEmpty)
        XCTAssertEqual(L10n.Toolbar.hoverPreview, L10n.Settings.General.hoverPreview)
        XCTAssertEqual(L10n.Toolbar.autoFolderSize, L10n.Settings.General.autoFolderSize)
        XCTAssertEqual(L10n.Toolbar.useIconPreview, L10n.Settings.General.useIconPreview)
        XCTAssertNotEqual(L10n.Toolbar.autoHideRightPanel, "toolbar.auto_hide_right_panel")
        XCTAssertFalse(L10n.Toolbar.autoHideRightPanel.isEmpty)
        XCTAssertNotEqual(L10n.Toolbar.browseSettings, "toolbar.browse_settings")
        XCTAssertFalse(L10n.Toolbar.browseSettings.isEmpty)
        XCTAssertNotEqual(L10n.Settings.General.browseSection, "settings.general.browse_section")
        XCTAssertNotEqual(L10n.Settings.General.browseSectionFooter, "settings.general.browse_section_footer")
        XCTAssertNotEqual(L10n.Settings.General.autoFolderSize, "settings.general.auto_folder_size")
        XCTAssertNotEqual(L10n.Settings.General.useIconPreview, "settings.general.use_icon_preview")
        XCTAssertNotEqual(L10n.Settings.General.hoverPreview, "settings.general.hover_preview")
        XCTAssertNotEqual(L10n.Settings.General.singleWindowMode, "settings.general.single_window_mode")
        XCTAssertNotEqual(L10n.Settings.General.singleWindowModeFooter, "settings.general.single_window_mode_footer")
        XCTAssertFalse(L10n.Settings.General.singleWindowMode.isEmpty)
    }

    func testHelpStringsResolveFromStringsTable() {
        let defaults = UserDefaults.standard
        let previous = defaults.string(forKey: ModuleLocalization.preferenceKey)
        defer {
            if let previous {
                defaults.set(previous, forKey: ModuleLocalization.preferenceKey)
            } else {
                defaults.removeObject(forKey: ModuleLocalization.preferenceKey)
            }
            _ = ModuleLocalization.setLanguage(InterfaceLanguage(rawValue: previous ?? "") ?? .system)
        }

        XCTAssertTrue(ModuleLocalization.setLanguage(.zhHans))
        XCTAssertEqual(L10n.Help.windowTitle, "MeoFind 功能速查表")
        XCTAssertEqual(L10n.Help.cheatSheetMenu, "功能速查表")
        XCTAssertEqual(L10n.Help.entryName("file_list"), "文件列表")
        XCTAssertNotEqual(L10n.Help.entryName("file_list"), "help.entry.file_list.name")
        XCTAssertEqual(L10n.Help.entryName("toolbar_customize"), "自定义工具栏")
        XCTAssertNotEqual(L10n.Help.entryName("toolbar_customize"), "help.entry.toolbar_customize.name")
        XCTAssertEqual(L10n.Help.sectionTitle("toolbar"), "工具栏")
        XCTAssertEqual(L10n.Help.entryName("connect_server"), "连接服务器")
        XCTAssertNotEqual(L10n.Help.entryName("connect_server"), "help.entry.connect_server.name")
        XCTAssertEqual(L10n.Help.entryShortcut("connect_server"), "⌘K")
    }

    func testDefaultViewerStringsResolve() {
        XCTAssertNotEqual(L10n.Settings.DefaultViewer.title, "settings.default_viewer.title")
        XCTAssertNotEqual(L10n.Settings.DefaultViewer.setSuccess, "settings.default_viewer.set_success")
        XCTAssertNotEqual(L10n.Settings.DefaultViewer.restoreSuccess, "settings.default_viewer.restore_success")
        XCTAssertNotEqual(L10n.Settings.Git.title, "settings.git.title")
        XCTAssertNotEqual(L10n.Settings.Git.choose, "settings.git.choose")
        XCTAssertNotEqual(L10n.Settings.Git.notFound, "settings.git.not_found")
        XCTAssertNotEqual(
            L10n.Error.DefaultViewer.launchServices(-50),
            "error.default_viewer.launch_services %lld"
        )
        XCTAssertTrue(L10n.Error.DefaultViewer.launchServices(-50).contains("-50"))
    }

    func testPreviewHandlerGroupImageHintResolves() {
        XCTAssertNotEqual(
            L10n.Settings.Preview.HandlerGroup.imageHint,
            "settings.preview.handler_group.image.hint"
        )
    }

    func testWordDocumentPreviewToolbarStringsResolve() {
        XCTAssertNotEqual(L10n.Preview.Toolbar.wordDocumentToFormatted, "preview.toolbar.word_document_to_formatted")
        XCTAssertNotEqual(L10n.Preview.Toolbar.wordDocumentToText, "preview.toolbar.word_document_to_text")
    }

    func testSpreadsheetPreviewToolbarStringsResolve() {
        XCTAssertNotEqual(L10n.Preview.Toolbar.spreadsheetToQuickLook, "preview.toolbar.spreadsheet_to_quicklook")
        XCTAssertNotEqual(L10n.Preview.Toolbar.spreadsheetToText, "preview.toolbar.spreadsheet_to_text")
    }

    func testMarkdownMermaidPreviewStringsResolve() {
        XCTAssertNotEqual(L10n.Preview.Markdown.mermaidRendering, "preview.markdown.mermaid_rendering")
        XCTAssertNotEqual(L10n.Preview.Markdown.mermaidRenderFailed, "preview.markdown.mermaid_render_failed")
        XCTAssertNotEqual(L10n.Preview.Markdown.outlineTitle, "preview.markdown.outline_title")
        XCTAssertNotEqual(L10n.Preview.Markdown.outlineEmpty, "preview.markdown.outline_empty")
        XCTAssertNotEqual(L10n.Preview.Toolbar.markdownOutlineShow, "preview.toolbar.markdown_outline_show")
        XCTAssertNotEqual(L10n.Preview.Toolbar.markdownOutlineHide, "preview.toolbar.markdown_outline_hide")
        XCTAssertNotEqual(L10n.Preview.Epub.chapterProgress(1, 3), "preview.epub.chapter_progress %lld %lld")
        XCTAssertNotEqual(L10n.Preview.Epub.noChapters, "preview.epub.no_chapters")
        XCTAssertNotEqual(L10n.Preview.Toolbar.epubChapters, "preview.toolbar.epub_chapters")
        XCTAssertNotEqual(L10n.Error.Epub.unzipFailed, "error.epub.unzip_failed")
        XCTAssertNotEqual(L10n.Preview.Eml.from, "preview.eml.from")
        XCTAssertNotEqual(L10n.Preview.Eml.attachments, "preview.eml.attachments")
        XCTAssertNotEqual(L10n.Error.Eml.invalidFormat, "error.eml.invalid_format")
        XCTAssertNotEqual(L10n.Preview.Font.family, "preview.font.family")
        XCTAssertNotEqual(L10n.Error.Font.unableToLoad, "error.font.unable_to_load")
    }

    func testMoveBlockedAlertStringsResolve() {
        XCTAssertNotEqual(L10n.Alert.moveBlockedTitle, "alert.move_blocked.title")
        XCTAssertNotEqual(
            L10n.Alert.moveBlockedMessage(.alreadyInDestination),
            "alert.move_blocked.already_in_destination"
        )
        XCTAssertNotEqual(
            L10n.Alert.moveBlockedMessage(.sourceMissing),
            "alert.move_blocked.source_missing"
        )
    }

    func testPathBarClipboardMenuStringResolves() {
        XCTAssertNotEqual(L10n.Action.openClipboardPath, "action.open_clipboard_path")
        XCTAssertFalse(L10n.Action.openClipboardPath.isEmpty)
        XCTAssertNotEqual(L10n.Action.revealInFinder, "action.reveal_in_finder")
        XCTAssertFalse(L10n.Action.revealInFinder.isEmpty)
        XCTAssertNotEqual(L10n.Action.copyDirectoryName, "action.copy_directory_name")
        XCTAssertFalse(L10n.Action.copyDirectoryName.isEmpty)
    }

    func testFilePropertiesStringsResolve() {
        XCTAssertNotEqual(L10n.Properties.windowTitle, "properties.window_title")
        XCTAssertNotEqual(L10n.Properties.copyPath, "properties.copy_path")
        XCTAssertNotEqual(L10n.Properties.Section.tags, "properties.section.tags")
        XCTAssertNotEqual(L10n.Properties.Section.comment, "properties.section.comment")
        XCTAssertNotEqual(L10n.Properties.Section.info, "properties.section.info")
        XCTAssertNotEqual(L10n.Properties.Status.autoSaveHint, "properties.status.auto_save_hint")
        XCTAssertNotEqual(L10n.Properties.Status.pending, "properties.status.pending")
        XCTAssertNotEqual(L10n.Properties.Status.saved, "properties.status.saved")
        XCTAssertNotEqual(L10n.Properties.Status.commentCleared, "properties.status.comment_cleared")
        XCTAssertNotEqual(L10n.Properties.Status.retry, "properties.status.retry")
        XCTAssertNotEqual(L10n.Properties.selectedCount(3), "properties.selected_count %lld")
        XCTAssertNotEqual(L10n.Properties.removeTag("work"), "properties.remove_tag %@")
        XCTAssertNotEqual(L10n.Properties.Info.folder, "properties.info.folder")
        XCTAssertFalse(L10n.Properties.tagEmptyHint.isEmpty)
    }

    private func localizedBundle(language: String, parent: Bundle) -> Bundle? {
        guard let path = parent.path(forResource: language, ofType: "lproj") else {
            return nil
        }
        return Bundle(path: path)
    }
}
