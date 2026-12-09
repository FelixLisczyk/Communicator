//
//  LockedDictionary.swift
//  Communicator
//

import Foundation

/// A dictionary whose reads and writes are serialized by a lock, so it can be written
/// when a transfer starts (on the caller's thread) and read when it finishes
/// (on WatchConnectivity's delegate queue).
///
/// It keeps `Dictionary` subscript semantics: assigning `nil` removes the key.
/// Values are copied out under the lock; callers run them after the lock is released,
/// so no user code ever runs while the lock is held.
final class LockedDictionary<Key: Hashable, Value>: @unchecked Sendable {
    
    private let lock = NSLock()
    private var storage: [Key: Value] = [:]
    
    subscript(key: Key) -> Value? {
        get {
            lock.lock()
            defer { lock.unlock() }
            return storage[key]
        }
        set {
            lock.lock()
            defer { lock.unlock() }
            storage[key] = newValue
        }
    }
    
}
