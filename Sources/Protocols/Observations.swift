//
//  Observations.swift
//  Pods
//
//  Created by Kane Cheshire on 20/11/2019.
//

import Foundation

// Locking contract
//
// Every `Observable` type keeps its observers in one `Observations` instance.
// `observe`, `unobserve` and `notifyObservers` may run at the same time on any
// thread (WatchConnectivity notifies on its own delegate queue), so the store is
// guarded by a lock. No user code ever runs while the lock is held: notifying
// copies the observers out under the lock and then dispatches each handler
// asynchronously on the queue its observer passed to `observe`. Handlers may
// therefore call any Communicator API, including `observe` and `unobserve`,
// without deadlocking.
//
// An observer whose `observe` returned before a notification started is notified;
// one whose `unobserve` returned before a notification started is not. A handler
// already dispatched when `unobserve` is called may still run once.

public struct Observation: Hashable, Sendable {
    
    let uuid = UUID()
    let queue: DispatchQueue
    
}

/// The thread-safe observer store of an `Observable` type.
///
/// It is a reference type, so the `static var observations` of each conformance is
/// only ever read after its one-time initialization; all mutation happens inside
/// this instance, under its lock.
public final class Observations<H>: @unchecked Sendable {
    
    private let lock = NSLock()
    private var store: [Observation: H] = [:]
    
    public init() {}
    
    func insert(_ handler: H, for observation: Observation) {
        lock.lock()
        defer { lock.unlock() }
        store[observation] = handler
    }
    
    func remove(_ observation: Observation) {
        lock.lock()
        defer { lock.unlock() }
        store[observation] = nil
    }
    
    /// A copy of the current observers, taken under the lock.
    func snapshot() -> [Observation: H] {
        lock.lock()
        defer { lock.unlock() }
        return store
    }
    
}

public protocol Observable {
    
    static var observations: Observations<(Self) -> Void> { get set }
    
}

public extension Observable {
    
    @discardableResult
    static func observe(queue: DispatchQueue = .communicator, handler: @escaping (Self) -> Void) -> Observation {
        _ = Communicator.shared
        let observeration = Observation(queue: queue)
        observations.insert(handler, for: observeration)
        return observeration
    }
    
    static func unobserve(_ observeration: Observation) {
        observations.remove(observeration)
    }
    
}

extension Observable {
    
    static func notifyObservers(_ object: Self) {
        // The snapshot is taken under the lock; handlers are dispatched after it is released.
        let snapshot = observations.snapshot()
        snapshot.forEach { observation in
            observation.key.queue.async {
                observation.value(object)
            }
        }
    }
    
}

extension GuaranteedMessage: Observable {
    
    public static var observations: Observations<(Self) -> Void>  = .init()
    
}

extension Blob: Observable {
    
    public static var observations: Observations<(Self) -> Void>  = .init()
    
}

extension ImmediateMessage: Observable {
    
    public static var observations: Observations<(Self) -> Void>  = .init()
    
}

extension InteractiveImmediateMessage: Observable {
    
    public static var observations: Observations<(Self) -> Void>  = .init()
    
}

extension Context: Observable {
    
    public static var observations: Observations<(Self) -> Void>  = .init()
    
}

extension Reachability: Observable {
    
    public static var observations: Observations<(Self) -> Void>  = .init()
    
}

extension Communicator.State: Observable {
    
    public static var observations: Observations<(Self) -> Void>  = .init()
    
}

#if os(iOS)

extension WatchState: Observable {
    
    public static var observations: Observations<(Self) -> Void>  = .init()
    
}

#endif

#if os(watchOS)

extension ComplicationInfo: Observable {
    
    public static var observations: Observations<(Self) -> Void>  = .init()
    
}

extension PhoneState: Observable {
    
    public static var observations: Observations<(Self) -> Void>  = .init()
    
}

#endif
