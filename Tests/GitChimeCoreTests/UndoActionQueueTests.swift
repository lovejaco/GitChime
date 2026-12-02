import XCTest
@testable import GitChimeCore

@MainActor
final class UndoActionQueueTests: XCTestCase {
    func testEnqueueSuppressesImmediatelyAndCommitsAfterDelay() async throws {
        let queue = UndoActionQueue(delay: .milliseconds(60))
        let item = TestFixtures.makeNotification(id: "n1")
        var committed = false

        queue.enqueue(
            kind: .markDone(item),
            onCommit: {
                committed = true
            },
            onFailure: { _ in
                XCTFail("Should not fail")
            }
        )

        XCTAssertTrue(queue.suppressedIDs.contains("n1"))
        XCTAssertEqual(queue.pendingActions.count, 1)
        XCTAssertFalse(committed)

        try await Task.sleep(for: .milliseconds(140))

        XCTAssertTrue(committed)
        XCTAssertFalse(queue.suppressedIDs.contains("n1"))
        XCTAssertTrue(queue.pendingActions.isEmpty)
    }

    func testUndoCancelsCommitAndRestoresSuppressedIDs() async throws {
        let queue = UndoActionQueue(delay: .milliseconds(80))
        let item = TestFixtures.makeNotification(id: "n2")
        var committed = false

        let actionID = queue.enqueue(
            kind: .markDone(item),
            onCommit: {
                committed = true
            },
            onFailure: { _ in }
        )

        XCTAssertTrue(queue.suppressedIDs.contains("n2"))
        let didUndo = queue.undo(id: actionID)
        XCTAssertTrue(didUndo)
        XCTAssertFalse(queue.suppressedIDs.contains("n2"))
        XCTAssertTrue(queue.pendingActions.isEmpty)

        try await Task.sleep(for: .milliseconds(150))
        XCTAssertFalse(committed)
    }

    func testFlushAllImmediatelyCommitsWithoutWaitingForDelay() async {
        let queue = UndoActionQueue(delay: .seconds(10))
        let item = TestFixtures.makeNotification(id: "n3")
        var committed = false

        queue.enqueue(
            kind: .markRead(item),
            onCommit: {
                committed = true
            },
            onFailure: { _ in }
        )

        await queue.flushAllImmediately()

        XCTAssertTrue(committed)
        XCTAssertTrue(queue.pendingActions.isEmpty)
        XCTAssertTrue(queue.suppressedIDs.isEmpty)
    }

    func testCommitFailureInvokesOnFailureAndClearsSuppression() async throws {
        enum SampleError: Error { case boom }

        let queue = UndoActionQueue(delay: .milliseconds(40))
        let item = TestFixtures.makeNotification(id: "n4")
        var capturedError: Error?

        queue.enqueue(
            kind: .ignore(item),
            onCommit: {
                throw SampleError.boom
            },
            onFailure: { error in
                capturedError = error
            }
        )

        try await Task.sleep(for: .milliseconds(120))

        XCTAssertNotNil(capturedError)
        XCTAssertFalse(queue.suppressedIDs.contains("n4"))
    }
}
