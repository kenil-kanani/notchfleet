#if DEBUG
    import Foundation
    import NotchFleetKit

    /// Made-up requests for checking the cards without T3 Code, in debug builds only:
    /// `open NotchFleet.app --args --card <sample>`.
    @MainActor
    final class SampleCards: CardSource {
        enum Sample: String, CaseIterable {
            // Questions.
            case single, multi, paged, typed, access, unsent, unreadable, elsewhere
            // Approvals, waits and guest messages, finished in T3 Code.
            case command, files, app, secret, link, waiting, guest, handled
            /// An approval, a question and a guest message at once.
            case queue

            var kind: AttentionItem.Kind {
                switch self {
                case .command, .files, .app, .handled, .queue: .approval
                case .secret, .link, .waiting: .wait
                case .guest: .guestRequest
                default: .question
                }
            }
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
            let usesCodex = [.multi, .paged, .command, .files, .handled, .queue].contains(sample)
            let title =
                switch sample {
                case .multi, .paged: "Set up preview deploys"
                case .command, .files, .handled, .queue: "Migrate billing to Stripe v2"
                case .app: "Triage this week's bugs"
                case .secret, .link, .waiting: "Deploy preview stack"
                default: "Fix flaky checkout test"
                }
            threads["t-1"] = ThreadSummary(
                threadID: "t-1", title: title, status: .running, waitingForInput: true, projectID: "p-1",
                providerInstanceID: usesCodex ? "codex" : "claudeAgent",
                model: usesCodex ? "gpt-5.5" : "claude-opus-5-5",
                runtimeMode: sample == .access ? "full-access" : "approval-required"
            )
            threads["t-2"] = ThreadSummary(
                threadID: "t-2", title: "Fix flaky checkout test", status: .running, waitingForInput: true,
                projectID: "p-1", providerInstanceID: "claudeAgent", model: "claude-opus-5-5",
                runtimeMode: "approval-required")
        }

        /// Puts the sample in the queue, as if an agent had just asked.
        func start() {
            var attention = AttentionQueue()
            attention.insert(
                AttentionItem(
                    id: "r-1", threadID: "t-1", kind: sample.kind, arrivedAt: .now,
                    askedBy: sample == .guest ? "Maya" : nil))
            if sample == .queue {
                attention.insert(AttentionItem(id: "r-2", threadID: "t-2", kind: .question, arrivedAt: .now + 1))
                attention.insert(
                    AttentionItem(id: "r-3", threadID: "t-2", kind: .guestRequest, arrivedAt: .now + 2, askedBy: "Maya")
                )
            }
            model.fleet.attention = attention
            if sample == .elsewhere || sample == .handled {
                Task {
                    try? await Task.sleep(for: .seconds(4))
                    model.fleet.attention = AttentionQueue()
                }
            }
        }

        func requestDetail(for item: AttentionItem) async -> RequestDetail? {
            try? await Task.sleep(for: .milliseconds(150))
            switch sample {
            case .command, .handled, .queue:
                return .approval(prompt: "pnpm prisma migrate dev --name billing_v2", kind: nil, reason: nil)
            case .files:
                return .approval(prompt: nil, kind: .fileChange, reason: "Updates the price IDs for the new plans.")
            case .app:
                return .approval(prompt: nil, kind: .appRequest, reason: "Linear wants to read issues in team ENG.")
            case .secret: return .secret(name: "STRIPE_TEST_KEY")
            case .link: return .machineLink(address: "https://big-box.local:3773")
            default: return nil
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
