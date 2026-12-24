import Foundation

/// 引导式流程在线拆解：completeOnce → Schema 校验 → 一次重试 → 内置模板降级。
enum AIWorkflowPlanner {
    struct Outcome: Sendable {
        var definition: AIWorkflowDefinition
        /// `online` / `online_retry` / `builtin_fallback`
        var source: String
        var diagnostics: String?
    }

    static let defaultTimeoutSeconds: TimeInterval = 45

    static func plan(
        goal: String,
        provider: AIProviderConfig,
        model: AIModelConfig,
        apiKey: String?,
        timeoutSeconds: TimeInterval = defaultTimeoutSeconds,
        complete: (
            _ provider: AIProviderConfig,
            _ model: AIModelConfig,
            _ apiKey: String?,
            _ messages: [AIChatRequestMessage],
            _ timeout: TimeInterval
        ) async throws -> String = AIChatService.completeOnce
    ) async -> Outcome {
        let trimmed = goal.trimmingCharacters(in: .whitespacesAndNewlines)
        let effectiveGoal = trimmed.isEmpty ? L10n.AI.Acceptance.defaultGoal : trimmed

        if let first = await attempt(
            goal: effectiveGoal,
            provider: provider,
            model: model,
            apiKey: apiKey,
            timeoutSeconds: timeoutSeconds,
            complete: complete
        ) {
            return Outcome(definition: first, source: "online", diagnostics: nil)
        }

        if let second = await attempt(
            goal: effectiveGoal,
            provider: provider,
            model: model,
            apiKey: apiKey,
            timeoutSeconds: timeoutSeconds,
            complete: complete,
            retryHint: true
        ) {
            return Outcome(definition: second, source: "online_retry", diagnostics: nil)
        }

        let fallback = AIWorkflowBuiltinTemplates.webLocalHTML(goal: effectiveGoal)
        return Outcome(
            definition: fallback,
            source: "builtin_fallback",
            diagnostics: "planner_fallback"
        )
    }

    /// 仅解析 + 校验（单测 / 离线）。
    static func parseOrNil(_ raw: String) -> AIWorkflowDefinition? {
        switch AIWorkflowDefinitionParser.parse(from: raw) {
        case .success(let def): return def
        case .failure: return nil
        }
    }

    static func systemPrompt() -> String {
        let kinds = AIWorkflowNodeKind.allCases.map(\.rawValue).joined(separator: ", ")
        return """
        You are MeoFind's guided-workflow planner. Decompose the user's delivery task into a verifiable step graph.

        Output ONLY one JSON object (no markdown prose outside JSON). Schema:
        {
          "schemaVersion": 1,
          "title": "short title",
          "goal": "one verifiable sentence",
          "taskFamily": "web_local_html|local_query|web_preview|file_mutate|script_tool|generic",
          "tags": ["optional"],
          "nodes": [
            {
              "id": "snake_case_id",
              "title": "short label",
              "kind": "<one of: \(kinds)>",
              "required": true,
              "dependsOn": ["upstream_id"],
              "actionsHint": ["write","open","shell"],
              "verify": {
                "type": "none|check|judge|judge_vision_optional|human",
                "checkIds": ["file_exists","open_status_ok","page_text_not_match","shell_exit_0","mutate_ok","html_multi_written","html_href_signal"],
                "rubric": "optional judge rubric — must mirror the user's acceptance criteria"
              },
              "outputs": ["optional_field"]
            }
          ],
          "edges": [{"from":"a","to":"b"}]
        }

        Rules:
        1. 4–10 nodes; every kind MUST be from the vocabulary above.
        2. Must include at least one of: verify_runtime, accept, deliver.
        3. Prefer registered checkIds for verify.type=check.
        4. No empty fluff nodes; dependsOn must reference existing ids.
        5. For local HTML/page delivery use taskFamily web_local_html with implement(write) → verify_runtime(open) → accept.
        6. Multipage / cross-link goals (e.g. index+about+gallery, 互链): accept must use checkIds including html_multi_written and html_href_signal (and/or shell_exit_0 after a link scan). Do NOT rely only on opening the home page + chart-style judge.
        7. Every accept/verify node should set a concrete verify.rubric that restates the user's gate in one sentence.
        8. edges may be omitted; dependsOn is enough.
        """
    }

    private static func attempt(
        goal: String,
        provider: AIProviderConfig,
        model: AIModelConfig,
        apiKey: String?,
        timeoutSeconds: TimeInterval,
        complete: (
            _ provider: AIProviderConfig,
            _ model: AIModelConfig,
            _ apiKey: String?,
            _ messages: [AIChatRequestMessage],
            _ timeout: TimeInterval
        ) async throws -> String,
        retryHint: Bool = false
    ) async -> AIWorkflowDefinition? {
        var user = """
        ## User goal
        \(goal)
        """
        if retryHint {
            user += """


            ## Retry
            Previous output was invalid. Return ONLY valid JSON matching the schema. Include a delivery gate node.
            """
        }

        do {
            let text = try await complete(
                provider,
                model,
                apiKey,
                [
                    AIChatRequestMessage(role: .system, content: systemPrompt()),
                    AIChatRequestMessage(role: .user, content: user),
                ],
                timeoutSeconds
            )
            return parseOrNil(text)
        } catch {
            return nil
        }
    }
}
