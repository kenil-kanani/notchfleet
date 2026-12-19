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
            // Runs that ended by themselves. `unsentreply` is a finished run whose reply can't be sent.
            case finished, failed, limit, unsentreply
            /// An approval, a question, a guest message and a finished run at once.
            case queue
            /// Five agents at once, and two runs ready for review, in the fleet view under the notch.
            case fleet
            /// A working thread opened from the fleet view, with its steps, Reply and Stop.
            case thread

            /// How the run ended, for result samples.
            var result: FleetState.RunResult? {
                switch self {
                case .finished, .unsentreply: .finished
                case .failed, .limit: .failed
                default: nil
                }
            }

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
            let usesCodex = [.multi, .paged, .command, .files, .handled, .queue, .failed].contains(sample)
            let title =
                switch sample {
                case .multi, .paged: "Set up preview deploys"
                case .command, .files, .handled, .queue: "Migrate billing to Stripe v2"
                case .app: "Triage this week's bugs"
                case .secret, .link, .waiting: "Deploy preview stack"
                case .finished, .unsentreply: "Add dark mode to settings"
                case .failed: "Upgrade to React 20"
                case .limit: "Refactor auth middleware"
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
            threads["t-3"] = ThreadSummary(
                threadID: "t-3", title: "Add dark mode to settings", status: .completed, projectID: "p-1",
                providerInstanceID: "claudeAgent", model: "claude-opus-5-5", runtimeMode: "full-access")
        }

        /// Whether the sample is the fleet view, which opens as if Peek had been clicked.
        var opensFleet: Bool { sample == .fleet || sample == .thread }

        /// The thread the sample opens up close, as if its row had been clicked.
        var opensThread: String? { sample == .thread ? "f-1" : nil }

        /// Puts the sample in the queue, as if an agent had just asked or a run had just ended.
        func start() {
            if sample == .fleet || sample == .thread {
                model.activeThreads = Self.fleetThreads
                for run in Self.reviewRuns { model.reviewList.add(run) }
                return
            }
            if let result = sample.result {
                model.endedRuns.add(EndedRun(threadID: "t-1", runID: "run-1", result: result, endedAt: .now))
                return
            }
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
                // Results wait behind everything that needs you.
                model.endedRuns.add(EndedRun(threadID: "t-3", runID: "run-3", result: .finished, endedAt: .now))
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

        func runDetail(for run: EndedRun) async -> RunDetail? {
            try? await Task.sleep(for: .milliseconds(150))
            switch sample {
            case .failed:
                return RunDetail(
                    failure: .init(
                        title: "Provider error",
                        message: "The provider returned an error: overloaded. Try again in a minute."),
                    duration: 540)
            case .limit:
                return RunDetail(
                    failure: .init(
                        title: nil,
                        message: "Claude usage limit reached. Send the message again once the limit resets."),
                    duration: 1_320)
            default:
                let message = """
                    Added a theme toggle under **Settings → Appearance** and updated 12 snapshots.

                    - All 214 tests pass
                    - No new warnings
                    """
                return RunDetail(message: MessagePreview.plainText(message), duration: 400)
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

        func projectTitle(for threadID: String) async -> String? {
            switch threadID {
            case "f-2", "f-5", "r-2": "acme/api"
            case "f-4": "notchfleet"
            default: "acme/web"
            }
        }

        func threadActivity(threadID: String) async throws(MCPError) -> ThreadActivity {
            try? await Task.sleep(for: .milliseconds(250))
            switch threadID {
            case "r-1":
                return ThreadActivity(
                    steps: [
                        ActivityStep(
                            id: "s-1", kind: .command, status: .done, title: "swift test",
                            output: "Building for debugging...\nBuild complete!\n✔ Test run with 167 tests passed"),
                        ActivityStep(
                            id: "s-2", kind: .fileChange, status: .done, title: "Package.swift", place: "notchfleet",
                            output: "@@ -1 +1 @@\n-// swift-tools-version: 6.3\n+// swift-tools-version: 6.4",
                            additions: 1, deletions: 1),
                    ],
                    message: "Bumped the Swift tools version to 6.4. All 167 tests pass.",
                    changedFiles: [ChangedFile(path: "Package.swift", additions: 1, deletions: 1)])
            case "r-2":
                return ThreadActivity(
                    steps: [
                        ActivityStep(
                            id: "s-1", kind: .command, status: .failed, title: "pnpm build",
                            output: "error TS2322: Type 'ReactNode' is not assignable to type 'Element'.\nExit code 2"),
                        ActivityStep(
                            id: "s-2", kind: .error, status: .failed, title: "Provider error",
                            output: "The provider returned an error: overloaded. Try again in a minute."),
                    ])
            default:
                let testOutput = (1...14).map { "  ✓ checkout applies coupon (run \($0))" }.joined(separator: "\n")
                return ThreadActivity(
                    steps: [
                        ActivityStep(
                            id: "s-1", kind: .command, status: .failed, title: "pnpm test --filter checkout",
                            output: "  ✗ checkout applies coupon\n    Expected 90, received 100\n1 failed, 41 passed"),
                        ActivityStep(id: "s-2", kind: .tool, status: .done, title: "Read checkout.ts"),
                        ActivityStep(
                            id: "s-3", kind: .fileChange, status: .done, title: "checkout.ts", place: "src/cart",
                            output: """
                                @@ -40,7 +40,8 @@ export async function checkout(cart: Cart) {
                                -  const coupon = applyCoupon(cart)
                                -  const total = await fetchTotal(cart)
                                +  const total = await fetchTotal(cart)
                                +  const coupon = await applyCoupon(cart, total)
                                +  await coupon.ready
                                """,
                            additions: 3, deletions: 2),
                        ActivityStep(
                            id: "s-4", kind: .command, status: .done, title: "pnpm test --filter checkout --repeat 14",
                            output: testOutput + "\n14 passed"),
                        ActivityStep(
                            id: "s-5", kind: .command, status: .running,
                            title: "pnpm test --filter checkout --repeat 50"),
                    ],
                    message: """
                        The flake came from the coupon check racing the cart total. It now waits for the total. \
                        Running the test 50 times to be sure.
                        """)
            }
        }

        func stopRun(threadID: String, runID: String?) async throws(MCPError) {
            try? await Task.sleep(for: .milliseconds(600))
            model.activeThreads.removeAll { $0.threadID == threadID }
        }

        func sendFollowUp(_ draft: FollowUpDraft, toThread threadID: String) async throws(MCPError) {
            try? await Task.sleep(for: .milliseconds(600))
            if sample == .unsentreply { throw .unreachable }
        }

        func runStart(threadID: String, runID: String) async -> Date? {
            try? await Task.sleep(for: .milliseconds(150))
            let minutesAgo: [String: Double] = ["run-f1": 6.7, "run-f2": 2.4, "run-f3": 14.2]
            return minutesAgo[runID].map { Date.now.addingTimeInterval(-$0 * 60) }
        }

        /// Runs ready for review in the fleet sample: one finished, one failed.
        private static let reviewRuns: [EndedRun] = {
            let now = Date.now
            return [
                EndedRun(
                    threadID: "r-2", runID: "run-r2", result: .failed, endedAt: now - 600,
                    thread: ThreadSummary(
                        threadID: "r-2", title: "Upgrade to React 20", status: .failed, projectID: "p-2",
                        providerInstanceID: "codex", model: "gpt-5.5", runtimeMode: "full-access")),
                EndedRun(
                    threadID: "r-1", runID: "run-r1", result: .finished, endedAt: now - 180,
                    thread: ThreadSummary(
                        threadID: "r-1", title: "Bump Swift tools to 6.4", status: .completed, projectID: "p-1",
                        providerInstanceID: "claudeAgent", model: "claude-opus-5-5", runtimeMode: "full-access")),
            ]
        }()

        /// What the fleet sample shows: agents working, one waiting on you, and two about to start.
        private static let fleetThreads: [ThreadSummary] = {
            let now = Date.now
            return [
                ThreadSummary(
                    threadID: "f-1", title: "Fix flaky checkout test", status: .running, createdAt: now - 400,
                    latestRunID: "run-f1", providerInstanceID: "claudeAgent", model: "claude-opus-5-5"),
                ThreadSummary(
                    threadID: "f-2", title: "Migrate billing to Stripe v2", status: .running, waitingForInput: true,
                    createdAt: now - 900, latestRunID: "run-f2", providerInstanceID: "codex", model: "gpt-5.5"),
                ThreadSummary(
                    threadID: "f-3", title: "Add dark mode to settings", status: .running, createdAt: now - 1_000,
                    latestRunID: "run-f3", providerInstanceID: "claudeAgent", model: "claude-sonnet-5-5"),
                ThreadSummary(
                    threadID: "f-4", title: "Write the 0.3 release notes", status: .starting, createdAt: now - 60,
                    providerInstanceID: "claudeAgent", model: "claude-haiku-5-5"),
                ThreadSummary(
                    threadID: "f-5", title: "Set up preview deploys", status: .queued, createdAt: now - 2_000,
                    latestRunID: "run-f5-old", providerInstanceID: "codex", model: "gpt-5.5"),
                ThreadSummary(
                    threadID: "f-6", title: "Research caption APIs", status: .running, isSubagent: true,
                    providerInstanceID: "claudeAgent", model: "claude-opus-5-5"),
            ]
        }()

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
