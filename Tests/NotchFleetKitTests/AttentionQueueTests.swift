import Foundation
import Testing

@testable import NotchFleetKit

struct AttentionQueueTests {
    private func item(_ id: String, thread: String = "t1", kind: AttentionItem.Kind = .question, at seconds: Double)
        -> AttentionItem
    {
        AttentionItem(id: id, threadID: thread, kind: kind, arrivedAt: Date(timeIntervalSince1970: seconds))
    }

    @Test func startsEmpty() {
        let queue = AttentionQueue()
        #expect(queue.isEmpty)
        #expect(queue.current == nil)
    }

    @Test func oldestRequestComesFirst() {
        var queue = AttentionQueue()
        queue.insert(item("b", at: 20))
        queue.insert(item("a", at: 10))
        queue.insert(item("c", at: 30))
        #expect(queue.items.map(\.id) == ["a", "b", "c"])
        #expect(queue.current?.id == "a")
    }

    @Test func requestsArrivingAtTheSameTimeKeepTheirOrder() {
        var queue = AttentionQueue()
        queue.insert(item("first", at: 10))
        queue.insert(item("second", at: 10))
        #expect(queue.items.map(\.id) == ["first", "second"])
    }

    @Test func ignoresARequestItAlreadyHas() {
        var queue = AttentionQueue()
        let first = queue.insert(item("a", at: 10))
        let again = queue.insert(item("a", at: 50))
        #expect(first)
        #expect(!again)
        #expect(queue.count == 1)
    }

    @Test func removesAnAnsweredRequest() {
        var queue = AttentionQueue()
        queue.insert(item("a", at: 10))
        queue.insert(item("b", at: 20))
        let removed = queue.remove(id: "a")
        let missing = queue.remove(id: "missing")
        #expect(removed?.id == "a")
        #expect(missing == nil)
        #expect(queue.current?.id == "b")
    }

    @Test func removesEveryRequestFromAThread() {
        var queue = AttentionQueue()
        queue.insert(item("a", thread: "t1", at: 10))
        queue.insert(item("b", thread: "t2", at: 20))
        queue.insert(item("c", thread: "t1", at: 30))
        queue.removeAll(threadID: "t1")
        #expect(queue.items.map(\.id) == ["b"])
    }
}
