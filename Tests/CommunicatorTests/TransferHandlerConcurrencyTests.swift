//
//  TransferHandlerConcurrencyTests.swift
//  CommunicatorTests
//

import XCTest
@testable import Communicator

/// Transfer completion handler storage under concurrent start and finish access.
///
/// `WCSessionFileTransfer` and `WCSessionUserInfoTransfer` cannot be constructed in
/// tests, and transfers fail before reaching the session on a simulator without a
/// paired watch, so these tests drive `LockedDictionary` (the storage `SessionDelegate`
/// uses for all three handler kinds) directly, with `NSObject` keys. "Start" stores a
/// handler the way `Communicator` does; "finish" reads it the way `SessionDelegate`
/// does and calls it after the lock is released. Run them with Thread Sanitizer enabled.
final class TransferHandlerConcurrencyTests: XCTestCase {

    private typealias Completion = (Result<Void, Error>) -> Void

    func testConcurrentStartAndFinishCallEachHandlerOncePerFinish() {
        let handlers = LockedDictionary<NSObject, Completion>()
        let transferCount = 2_000
        let transfers = (0 ..< transferCount).map { _ in NSObject() }
        let callCounts = LockedDictionary<Int, Int>()

        // Starts on several lanes, each followed by its finish on another queue,
        // so writes of new keys interleave with reads and calls of earlier ones.
        let finishes = DispatchGroup()
        DispatchQueue.concurrentPerform(iterations: transferCount) { index in
            let transfer = transfers[index]
            handlers[transfer] = { _ in
                callCounts[index] = (callCounts[index] ?? 0) + 1
            }
            DispatchQueue.global().async(group: finishes) {
                guard let handler = handlers[transfer] else {
                    return XCTFail("Handler for transfer \(index) was lost")
                }
                handler(.success(()))
            }
        }
        XCTAssertEqual(finishes.wait(timeout: .now() + 30), .success)

        for index in 0 ..< transferCount {
            XCTAssertEqual(callCounts[index], 1, "transfer \(index)")
        }
        // Entries are kept after a finish, as before.
        XCTAssertTrue(transfers.allSatisfy { handlers[$0] != nil })
    }

    func testAssigningNilRemovesTheKey() {
        let handlers = LockedDictionary<NSObject, Completion>()
        let transfer = NSObject()

        handlers[transfer] = { _ in }
        XCTAssertNotNil(handlers[transfer])

        let noCompletion: Completion? = nil
        handlers[transfer] = noCompletion
        XCTAssertNil(handlers[transfer])
    }

    func testNilCompletionStoresNothing() {
        let handlers = LockedDictionary<NSObject, Completion>()
        let transfer = NSObject()
        let noCompletion: Completion? = nil

        handlers[transfer] = noCompletion

        XCTAssertNil(handlers[transfer])
    }

}
