import Foundation
import Testing

@testable import NotchFleetKit

struct RequestDetailTests {
    private func activity(_ items: [ThreadActivity.Item]) -> ThreadActivity { ThreadActivity(items: items) }

    @Test func readsTheWaitingApprovalsPrompt() {
        let page = activity([
            .init(position: 1, type: "approval_request", status: "completed", text: "rm -rf build"),
            .init(position: 2, type: "command_execution", status: "running", text: "$ pnpm test"),
            .init(
                position: 3, type: "approval_request", status: "waiting", text: "pnpm prisma migrate dev\nfor billing"),
        ])
        #expect(
            page.waitingApproval == .approval(prompt: "pnpm prisma migrate dev\nfor billing", kind: nil, reason: nil))
        #expect(page.waitingRequest == nil)
    }

    @Test func anApprovalWithoutAPromptNamesItsKind() {
        #expect(ThreadActivity.approval(from: "file-change") == .approval(prompt: nil, kind: .fileChange, reason: nil))
        #expect(
            ThreadActivity.approval(from: "mcp-elicitation\nLinear wants to read issues")
                == .approval(prompt: nil, kind: .appRequest, reason: "Linear wants to read issues"))
        #expect(ThreadActivity.approval(from: nil) == .approval(prompt: nil, kind: nil, reason: nil))
    }

    @Test func picksTheNewestWaitingItem() {
        let page = activity([
            .init(position: 9, type: "approval_request", status: "waiting", text: "second"),
            .init(position: 4, type: "approval_request", status: "waiting", text: "first"),
        ])
        #expect(page.waitingApproval == .approval(prompt: "second", kind: nil, reason: nil))
    }

    @Test func readsWaitsThatSendNoEvent() {
        func request(_ type: String, _ text: String) -> RequestDetail? {
            activity([.init(position: 1, type: type, status: "waiting", text: text)]).waitingRequest
        }
        #expect(
            request("secret_request", "Asked the user for STRIPE_TEST_KEY: pending.")
                == .secret(name: "STRIPE_TEST_KEY"))
        #expect(
            request("link_request", "Asked the user to link https://box.local:3773: pending.")
                == .machineLink(address: "https://box.local:3773"))
        #expect(
            request("link_request", "Asked the user to link an environment: pending.") == .machineLink(address: nil))
        #expect(
            request("handoff_request", "Asked the user to move this thread to Big Box: pending.")
                == .move(to: "Big Box"))
        #expect(request("handoff_request", "Asked the user to move this thread: pending.") == .move(to: nil))
        #expect(request("feedback_request", "Asked the user to approve a bug report …: pending.") == .feedback)
        // Wording it doesn't know still says what kind of wait it is.
        #expect(request("secret_request", "Something else") == .secret(name: nil))
    }

    @Test func ignoresRequestsThatAreOver() {
        let page = activity([
            .init(position: 1, type: "secret_request", status: "completed", text: "Asked the user for KEY: saved.")
        ])
        #expect(page.waitingRequest == nil)
    }

    @Test func decodesAThreadRead() throws {
        let json = #"""
            {"thread":{"threadId":"t-1"},"recentRuns":[],"items":[{"position":12,"visibility":"local","sourceThreadId":"t-1",
            "itemId":"i-1","runId":null,"messageId":null,"type":"approval_request","status":"waiting","title":null,
            "text":"docker compose down -v","textTruncated":false,"updatedAt":"2026-12-13T20:24:47.172Z"}],
            "nextPosition":12,"hasMore":false}
            """#
        let page = try JSONDecoder().decode(ThreadActivity.self, from: Data(json.utf8))
        #expect(page.waitingApproval == .approval(prompt: "docker compose down -v", kind: nil, reason: nil))
    }
}
