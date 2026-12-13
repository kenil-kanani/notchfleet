#if DEBUG
    import Foundation
    import NotchFleetKit

    /// Made-up questions for checking the card without T3 Code, in debug builds only:
    /// `open NotchFleet.app --args --question <sample>`.
    @MainActor
    final class SampleQuestions: QuestionSource {
        enum Sample: String, CaseIterable {
            case single, multi, paged, typed, access, unsent, unreadable, elsewhere
        }

        private let sample: Sample
        private let model: AppModel
        private(set) var threads: [String: ThreadSummary] = [:]
        let machine: T3Credential?

        init?(_ name: String, model: AppModel) {
            guard let sample = Sample(rawValue: name) else { return nil }
            self.sample = sample
            self.model = model
            machine = T3Credential(
                address: .thisMac, issuer: "", clientID: "", revocationEndpoint: nil, accessToken: "",
                expiresAt: .distantFuture, access: sample == .access ? .partial : .full,
                machine: MachineInfo(environmentId: "sample", label: "This Mac", serverVersion: "")
            )
            threads["t-1"] = ThreadSummary(
                threadID: "t-1",
                title: sample == .multi || sample == .paged ? "Set up preview deploys" : "Fix flaky checkout test",
                status: .running, waitingForInput: true, projectID: "p-1",
                providerInstanceID: sample == .multi || sample == .paged ? "codex" : "claudeAgent",
                model: sample == .multi || sample == .paged ? "gpt-5.5" : "claude-opus-5-5",
                runtimeMode: sample == .access ? "full-access" : "approval-required"
            )
        }

        /// Puts the sample question in the queue, as if an agent had just asked it.
        func start() {
            model.previewStatus = .question
            var attention = AttentionQueue()
            attention.insert(AttentionItem(id: "r-1", threadID: "t-1", kind: .question, arrivedAt: .now))
            model.fleet.attention = attention
            if sample == .elsewhere {
                Task {
                    try? await Task.sleep(for: .seconds(4))
                    model.fleet.attention = AttentionQueue()
                }
            }
        }

        func readQuestion(_ requestID: String, inThread threadID: String) async throws(MCPError) -> QuestionRequest {
            if sample == .unreadable { throw .unreachable }
            return QuestionRequest(requestID: requestID, questions: questions)
        }

        func answer(_ requestID: String, inThread threadID: String, with answers: JSONValue) async throws(MCPError) {
            try? await Task.sleep(for: .milliseconds(500))
            if sample == .unsent { throw .unreachable }
            model.fleet.attention.remove(id: requestID)
            model.previewStatus = nil
        }

        func projectTitle(for threadID: String) async -> String? { "acme/web" }

        private var questions: [UserQuestion] {
            switch sample {
            case .multi:
                [checks]
            case .paged:
                [
                    checks,
                    UserQuestion(
                        id: "db", header: "Database", question: "Which database should previews use?",
                        options: [
                            .init(label: "Branch the staging database", description: "Fast, with production-like data"),
                            .init(label: "Fresh empty database", description: "Clean, but needs seed data"),
                        ]),
                    UserQuestion(
                        id: "notes", header: "Anything else", question: "Anything I should know before I start?",
                        required: false),
                ]
            case .typed:
                [
                    UserQuestion(
                        id: "baseline", header: "Baseline",
                        question: "Which snapshot baseline should I compare against?",
                        options: [.init(label: "Latest main"), .init(label: "Last release tag")])
                ]
            default:
                [
                    UserQuestion(
                        id: "snapshots", header: "Snapshots", question: "Should I also update the snapshot files?",
                        options: [
                            .init(label: "Update them", description: "Re-record the 12 snapshots that changed"),
                            .init(label: "Leave them", description: "Keep them and list the diffs for me"),
                        ])
                ]
            }
        }

        private var checks: UserQuestion {
            UserQuestion(
                id: "checks", header: "Checks", question: "Which checks must pass before each preview deploy?",
                options: [
                    .init(label: "Unit tests", description: "About 40 seconds"),
                    .init(label: "Lint", description: "About 10 seconds"),
                    .init(label: "End-to-end tests", description: "About 6 minutes"),
                ],
                multiSelect: true, required: true)
        }
    }
#endif
