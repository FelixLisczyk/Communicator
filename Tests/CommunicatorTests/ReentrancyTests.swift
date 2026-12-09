//
//  ReentrancyTests.swift
//  CommunicatorTests
//

import XCTest
@testable import Communicator

/// Handlers may call back into Communicator without deadlocking: no user code runs
/// while the observer or transfer handler storage is locked.
final class ReentrancyTests: XCTestCase {

    private static let queueKey = DispatchSpecificKey<String>()

    func testObserverHandlerCanCallBackIntoCommunicator() {
        let identifier = "ReentrancyTests.observer.\(UUID().uuidString)"
        let followUpIdentifier = "\(identifier).followUp"
        let queue = DispatchQueue(label: "ReentrancyTests.observer")
        queue.setSpecific(key: Self.queueKey, value: identifier)
        let reentered = expectation(description: "re-entrant handler finished")
        let otherDelivered = expectation(description: "other observer delivered on the same queue")
        let followUpDelivered = expectation(description: "follow-up notification delivered")
        var selfObservation: Observation? // Only touched on `queue` after registration.

        let followUpObservation = ImmediateMessage.observe(queue: queue) { message in
            guard message.identifier == followUpIdentifier else { return }
            followUpDelivered.fulfill()
        }
        defer { ImmediateMessage.unobserve(followUpObservation) }

        let other = ImmediateMessage.observe(queue: queue) { message in
            guard message.identifier == identifier else { return }
            otherDelivered.fulfill()
        }
        defer { ImmediateMessage.unobserve(other) }

        let observation = ImmediateMessage.observe(queue: queue) { message in
            guard message.identifier == identifier else { return }
            XCTAssertEqual(DispatchQueue.getSpecific(key: Self.queueKey), identifier)
            let nested = ImmediateMessage.observe(queue: queue) { _ in }
            ImmediateMessage.unobserve(nested)
            if let selfObservation {
                ImmediateMessage.unobserve(selfObservation)
            }
            ImmediateMessage.notifyObservers(ImmediateMessage(identifier: followUpIdentifier))
            _ = Communicator.shared.currentReachability
            reentered.fulfill()
        }
        queue.sync { selfObservation = observation }
        defer { ImmediateMessage.unobserve(observation) }

        ImmediateMessage.notifyObservers(ImmediateMessage(identifier: identifier))
        wait(for: [reentered, otherDelivered, followUpDelivered], timeout: 10)
    }

    func testCompletionHandlerCanCallBackIntoCommunicator() {
        typealias Completion = (Result<Void, Error>) -> Void
        let handlers = LockedDictionary<NSObject, Completion>()
        let first = NSObject()
        let second = NSObject()
        let finished = expectation(description: "re-entrant completion handler finished")

        handlers[first] = { _ in
            // Start another transfer in the same storage, as a handler sending a follow-up would.
            handlers[second] = { _ in }
            let observation = ImmediateMessage.observe { _ in }
            ImmediateMessage.unobserve(observation)
            _ = Communicator.shared.currentReachability
            finished.fulfill()
        }

        // Finish on another queue, the way `SessionDelegate` does: copy out, then call.
        DispatchQueue.global().async {
            handlers[first]?(.success(()))
        }

        wait(for: [finished], timeout: 10)
        XCTAssertNotNil(handlers[second])
    }

}
