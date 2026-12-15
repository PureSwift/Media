import Foundation

// Key-value observing's types, which Linux's Foundation hasn't, for the
// busses of an audio unit.

public struct NSKeyValueObservingOptions: OptionSet, Hashable, Sendable {

    public var rawValue: UInt

    public init(rawValue: UInt) {
        self.rawValue = rawValue
    }

    /// The change has the new value.
    public static let new = NSKeyValueObservingOptions(rawValue: 1)

    /// The change has the value before.
    public static let old = NSKeyValueObservingOptions(rawValue: 2)

    /// The observer's told at once of the value there is.
    public static let initial = NSKeyValueObservingOptions(rawValue: 4)

    /// The observer's told before each change too.
    public static let prior = NSKeyValueObservingOptions(rawValue: 8)
}

/// What a change has: `NSNull` for a value that's nil.
public struct NSKeyValueChangeKey: RawRepresentable, Hashable, Sendable {

    public var rawValue: String

    public init(rawValue: String) {
        self.rawValue = rawValue
    }

    /// 1, for a value that's been set.
    public static let kindKey = NSKeyValueChangeKey(rawValue: "kind")
    public static let newKey = NSKeyValueChangeKey(rawValue: "new")
    public static let oldKey = NSKeyValueChangeKey(rawValue: "old")
    public static let indexesKey = NSKeyValueChangeKey(rawValue: "indexes")

    /// 1, before a change.
    public static let notificationIsPriorKey = NSKeyValueChangeKey(rawValue: "notificationIsPrior")
}

/// What an object that observes values is told by. On Apple's platforms
/// every object has the method, and overrides it; here it has to say that
/// it does, with this protocol.
public protocol NSKeyValueObserver: NSObject {

    func observeValue(
        forKeyPath keyPath: String?, of object: Any?, change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?
    )
}

/// An object that observes a value, and how.
struct KeyValueObservation {

    weak var observer: NSObject?
    let key: String
    let options: NSKeyValueObservingOptions
    let context: UnsafeMutableRawPointer?

    func tell(of object: NSObject, _ values: [NSKeyValueChangeKey: Any]) {
        var change = values
        change[.kindKey] = 1
        (observer as? any NSKeyValueObserver)?.observeValue(forKeyPath: key, of: object, change: change, context: context)
    }

    /// Told before a change, if it asked.
    func willChange(_ object: NSObject, from old: Any?) {
        guard options.contains(.prior) else { return }
        tell(of: object, options.contains(.old) ? [.notificationIsPriorKey: 1, .oldKey: old ?? NSNull()] : [.notificationIsPriorKey: 1])
    }

    func didChange(_ object: NSObject, from old: Any?, to new: Any?) {
        var values: [NSKeyValueChangeKey: Any] = [:]
        if options.contains(.old) { values[.oldKey] = old ?? NSNull() }
        if options.contains(.new) { values[.newKey] = new ?? NSNull() }
        tell(of: object, values)
    }

    func start(_ object: NSObject, _ value: Any?) {
        guard options.contains(.initial) else { return }
        tell(of: object, options.contains(.new) ? [.newKey: value ?? NSNull()] : [:])
    }
}
