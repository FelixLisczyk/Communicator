//
//  ObserverDeliveryTests.swift
//  CommunicatorTests
//

import XCTest
@testable import Communicator

/// Delivery semantics of `Observable`: each observer is notified once per event,
/// asynchronously, on the queue it passed to `observe`.
final class ObserverDeliveryTests: XCTestCase {

    private static let queueKey = DispatchSpecificKey<String>()

    func testHandlerRunsOnTheRequestedQueue() {
        let identifier = "ObserverDeliveryTests.queue.\(UUID().uuidString)"
        let queue = DispatchQueue(label: "ObserverDeliveryTests.requested")
        queue.setSpecific(key: Self.queueKey, value: identifier)
        let delivered = expectation(description: "delivered on the requested queue")

        let observation = ImmediateMessage.observe(queue: queue) { message in
            guard message.identifier == identifier else { return }
            XCTAssertEqual(DispatchQueue.getSpecific(key: Self.queueKey), identifier)
            delivered.fulfill()
        }
        defer { ImmediateMessage.unobserve(observation) }

        ImmediateMessage.notifyObservers(ImmediateMessage(identifier: identifier))
        wait(for: [delivered], timeout: 10)
    }

    func testDefaultQueueIsTheCommunicatorQueue() {
        let identifier = "ObserverDeliveryTests.default.\(UUID().uuidString)"
        let key = DispatchSpecificKey<String>()
        DispatchQueue.communicator.setSpecific(key: key, value: identifier)
        defer { DispatchQueue.communicator.setSpecific(key: key, value: nil) }
        let delivered = expectation(description: "delivered on the communicator queue")

        let observation = ImmediateMessage.observe { message in
            guard message.identifier == identifier else { return }
            XCTAssertEqual(DispatchQueue.getSpecific(key: key), identifier)
            delivered.fulfill()
        }
        defer { ImmediateMessage.unobserve(observation) }

        ImmediateMessage.notifyObservers(ImmediateMessage(identifier: identifier))
        wait(for: [delivered], timeout: 10)
    }

    func testEachObserverIsNotifiedOncePerEvent() {
        let identifier = "ObserverDeliveryTests.once.\(UUID().uuidString)"
        let queue = DispatchQueue(label: "ObserverDeliveryTests.once")
        var first = 0 // Only touched on `queue`.
        var second = 0 // Only touched on `queue`.

        let observations = [
            ImmediateMessage.observe(queue: queue) { message in
                if message.identifier == identifier { first += 1 }
            },
            ImmediateMessage.observe(queue: queue) { message in
                if message.identifier == identifier { second += 1 }
            },
        ]
        defer { observations.forEach(ImmediateMessage.unobserve) }

        for _ in 0 ..< 3 {
            ImmediateMessage.notifyObservers(ImmediateMessage(identifier: identifier))
        }

        queue.sync {}
        XCTAssertEqual(first, 3)
        XCTAssertEqual(second, 3)
    }

    func testNotifyingReturnsBeforeTheHandlerRuns() {
        let identifier = "ObserverDeliveryTests.async.\(UUID().uuidString)"
        let queue = DispatchQueue(label: "ObserverDeliveryTests.async")
        let gate = DispatchSemaphore(value: 0)
        let handlerRan = NSLock()
        var didRun = false
        let delivered = expectation(description: "delivered after the queue is released")

        let observation = ImmediateMessage.observe(queue: queue) { message in
            guard message.identifier == identifier else { return }
            handlerRan.lock()
            didRun = true
            handlerRan.unlock()
            delivered.fulfill()
        }
        defer { ImmediateMessage.unobserve(observation) }

        queue.async { gate.wait() } // Block the observer's serial queue.
        ImmediateMessage.notifyObservers(ImmediateMessage(identifier: identifier))

        handlerRan.lock()
        XCTAssertFalse(didRun, "notifyObservers must not run the handler synchronously")
        handlerRan.unlock()

        gate.signal()
        wait(for: [delivered], timeout: 10)
    }

}
