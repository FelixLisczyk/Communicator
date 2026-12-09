//
//  ObserverConcurrencyTests.swift
//  CommunicatorTests
//

import WatchConnectivity
import XCTest
@testable import Communicator

/// Stress tests for the observer storage of `Observable` types.
///
/// Run them with Thread Sanitizer enabled: a data race on the observer
/// storage is reported by TSan even when the run does not crash.
/// The workload is bounded (`lanes` × `iterations`) to keep CPU use modest.
final class ObserverConcurrencyTests: XCTestCase {

    private static let lanes = 8
    private static let iterations = 300

    /// Registers and removes `ImmediateMessage` observers on several lanes while
    /// other lanes notify through `notifyObservers(_:)`.
    func testConcurrentObserveUnobserveAndNotifyDoNotRace() {
        let handlerQueue = DispatchQueue(label: "ObserverConcurrencyTests.immediateMessage")
        let message = ImmediateMessage(identifier: "ObserverConcurrencyTests.stress")

        DispatchQueue.concurrentPerform(iterations: Self.lanes) { lane in
            for _ in 0 ..< Self.iterations {
                if lane.isMultiple(of: 4) {
                    ImmediateMessage.notifyObservers(message)
                } else {
                    let observation = ImmediateMessage.observe(queue: handlerQueue) { _ in }
                    ImmediateMessage.unobserve(observation)
                }
            }
        }

        handlerQueue.sync {}
    }

    /// Mirrors SNIPNOTES-F: the session delegate notifies `Reachability` observers
    /// (as it does when activation completes) while observers register and unregister.
    func testDelegateNotificationWhileObservingDoesNotRace() throws {
        _ = Communicator.shared
        let delegate = try XCTUnwrap(WCSession.default.delegate as? SessionDelegate)
        let handlerQueue = DispatchQueue(label: "ObserverConcurrencyTests.reachability")

        DispatchQueue.concurrentPerform(iterations: Self.lanes) { lane in
            for _ in 0 ..< Self.iterations {
                if lane.isMultiple(of: 4) {
                    delegate.sessionReachabilityDidChange(WCSession.default)
                } else {
                    let observation = Reachability.observe(queue: handlerQueue) { _ in }
                    Reachability.unobserve(observation)
                }
            }
        }

        handlerQueue.sync {}
    }

    // MARK: Lost observers

    // These checks use `ImmediateMessage` and `GuaranteedMessage` only: the session never
    // emits them on its own (unlike `Reachability` and `Communicator.State`), and every
    // handler also filters by this test's own payload identifier.

    /// Observers whose `observe` returned before a notification started each receive it
    /// exactly once, while unrelated observers are added and removed on other queues.
    func testRegisteredObserversReceiveEveryNotificationDuringConcurrentChurn() {
        let identifier = "ObserverConcurrencyTests.registered.\(UUID().uuidString)"
        let targetQueue = DispatchQueue(label: "ObserverConcurrencyTests.target")
        let churnQueue = DispatchQueue(label: "ObserverConcurrencyTests.churn")
        let targetCount = 16
        let notificationCount = 200
        var counts = [Int](repeating: 0, count: targetCount) // Only touched on `targetQueue`.

        let targets = (0 ..< targetCount).map { index in
            ImmediateMessage.observe(queue: targetQueue) { message in
                guard message.identifier == identifier else { return }
                counts[index] += 1
            }
        }
        defer { targets.forEach(ImmediateMessage.unobserve) }

        let churn = DispatchGroup()
        for _ in 0 ..< 3 {
            DispatchQueue.global().async(group: churn) {
                for _ in 0 ..< Self.iterations {
                    let observation = ImmediateMessage.observe(queue: churnQueue) { _ in }
                    ImmediateMessage.unobserve(observation)
                }
            }
        }
        for _ in 0 ..< notificationCount {
            ImmediateMessage.notifyObservers(ImmediateMessage(identifier: identifier))
        }
        XCTAssertEqual(churn.wait(timeout: .now() + 30), .success)

        targetQueue.sync {}
        churnQueue.sync {}
        XCTAssertEqual(counts, [Int](repeating: notificationCount, count: targetCount))
    }

    /// Observers whose `unobserve` returned before a notification started receive nothing,
    /// while other observers of the same type are registered and removed concurrently.
    func testRemovedObserversReceiveNothingDuringConcurrentChurn() {
        let identifier = "ObserverConcurrencyTests.removed.\(UUID().uuidString)"
        let removedQueue = DispatchQueue(label: "ObserverConcurrencyTests.removed")
        let keptQueue = DispatchQueue(label: "ObserverConcurrencyTests.kept")
        let churnQueue = DispatchQueue(label: "ObserverConcurrencyTests.removedChurn")
        let notificationCount = 200
        var removedDeliveries = 0 // Only touched on `removedQueue`.
        var keptDeliveries = 0 // Only touched on `keptQueue`.

        let removed = (0 ..< 16).map { _ in
            GuaranteedMessage.observe(queue: removedQueue) { message in
                guard message.identifier == identifier else { return }
                removedDeliveries += 1
            }
        }
        let kept = GuaranteedMessage.observe(queue: keptQueue) { message in
            guard message.identifier == identifier else { return }
            keptDeliveries += 1
        }
        defer { GuaranteedMessage.unobserve(kept) }

        // Remove concurrently with each other, all before the first notification starts.
        DispatchQueue.concurrentPerform(iterations: removed.count) { index in
            GuaranteedMessage.unobserve(removed[index])
        }

        let churn = DispatchGroup()
        for _ in 0 ..< 3 {
            DispatchQueue.global().async(group: churn) {
                for _ in 0 ..< Self.iterations {
                    let observation = GuaranteedMessage.observe(queue: churnQueue) { _ in }
                    GuaranteedMessage.unobserve(observation)
                }
            }
        }
        for _ in 0 ..< notificationCount {
            GuaranteedMessage.notifyObservers(GuaranteedMessage(identifier: identifier))
        }
        XCTAssertEqual(churn.wait(timeout: .now() + 30), .success)

        removedQueue.sync {}
        keptQueue.sync {}
        churnQueue.sync {}
        XCTAssertEqual(removedDeliveries, 0)
        XCTAssertEqual(keptDeliveries, notificationCount)
    }

}
