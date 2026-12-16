// MARK: - Keys

/// Whether a key's values go with what's made from a buffer.
public protocol CVAttachmentModePreference: Sendable {
    static var preferredMode: CVAttachmentMode { get }
}

public enum CVAttachmentModePreferenceShouldPropagate: CVAttachmentModePreference {
    public static var preferredMode: CVAttachmentMode { .shouldPropagate }
}

public enum CVAttachmentModePreferenceShouldNotPropagate: CVAttachmentModePreference {
    public static var preferredMode: CVAttachmentMode { .shouldNotPropagate }
}

/// An attachment's key, and the type of its values.
public struct CVAttachmentKeyDefinition<ModePreference, Value>: Hashable, Sendable, ExpressibleByStringLiteral
where ModePreference: CVAttachmentModePreference, Value: CVAttachmentValueRepresentable {

    public var rawValue: String

    public init(_ rawValue: String) {
        self.rawValue = rawValue
    }

    public init(stringLiteral rawValue: String) {
        self.rawValue = rawValue
    }
}

/// A key whose value is `defaultValue` when none is attached: that value
/// itself is never attached.
public struct CVAttachmentKeyDefinitionWithDefault<ModePreference, Value>: Sendable, Equatable
where ModePreference: CVAttachmentModePreference, Value: CVAttachmentValueRepresentable & Equatable & Sendable {

    public var rawValue: String

    public var defaultValue: Value

    public init(_ rawValue: String, default defaultValue: Value) {
        self.rawValue = rawValue
        self.defaultValue = defaultValue
    }
}

extension CVAttachmentKeyDefinitionWithDefault: Hashable where Value: Hashable {}

/// Several keys whose values make one.
public struct CVAttachmentCompositeKeyDefinition<ModePreference, Value>: Hashable, Sendable, ExpressibleByArrayLiteral
where ModePreference: CVAttachmentModePreference, Value: CVAttachmentValueRepresentable {

    public var rawValues: [String]

    public init(_ rawValues: String...) {
        self.rawValues = rawValues
    }

    public init(arrayLiteral rawValues: String...) {
        self.rawValues = rawValues
    }
}

/// The keys a kind of buffer has, each a static property.
public protocol CVAttachmentKeyDefinitions {
    typealias ShouldPropagate = CVAttachmentModePreferenceShouldPropagate
    typealias ShouldNotPropagate = CVAttachmentModePreferenceShouldNotPropagate
    typealias Key = CVAttachmentKeyDefinition
    typealias KeyWithDefault = CVAttachmentKeyDefinitionWithDefault
    typealias CompositeKey = CVAttachmentCompositeKeyDefinition
}

// MARK: - Reading and writing by key

/// Attachments, read and written one at a time.
protocol AttachmentStore {
    func raw(_ key: String) -> (value: CVAttachmentRawValue, mode: CVAttachmentMode)?
    mutating func setRaw(_ key: String, _ value: CVAttachmentRawValue?, mode: CVAttachmentMode)
}

extension AttachmentStore {

    func value<Mode, Value>(_ key: CVAttachmentKeyDefinition<Mode, Value>) -> Value? {
        raw(key.rawValue).flatMap { Value.makeFromRawAttachmentValue($0.value) }
    }

    mutating func set<Mode, Value>(_ key: CVAttachmentKeyDefinition<Mode, Value>, _ value: Value?) {
        setRaw(key.rawValue, value?.rawAttachmentValueRepresentation, mode: Mode.preferredMode)
    }

    func value<Mode, Value>(_ key: CVAttachmentKeyDefinitionWithDefault<Mode, Value>) -> Value {
        raw(key.rawValue).flatMap { Value.makeFromRawAttachmentValue($0.value) } ?? key.defaultValue
    }

    mutating func set<Mode, Value>(_ key: CVAttachmentKeyDefinitionWithDefault<Mode, Value>, _ value: Value) {
        setRaw(key.rawValue, value == key.defaultValue ? nil : value.rawAttachmentValueRepresentation, mode: Mode.preferredMode)
    }

    func value<Mode, Value>(_ key: CVAttachmentCompositeKeyDefinition<Mode, Value>) -> Value? {
        let items = NSMutableDictionary()
        for key in key.rawValues { if let value = raw(key)?.value { items[key as NSString] = value.object } }
        return items.count == 0 ? nil : Value.makeFromRawAttachmentValue(CVAttachmentRawValue(items))
    }

    /// Sets the keys the value has. Those it hasn't stay as they were, as
    /// Apple's leaves them; nil removes them all.
    mutating func set<Mode, Value>(_ key: CVAttachmentCompositeKeyDefinition<Mode, Value>, _ value: Value?) {
        let items = value?.rawAttachmentValueRepresentation.object as? NSDictionary
        for key in key.rawValues {
            let item = CVAttachmentRawValue(any: items?.object(forKey: key as NSString))
            if item != nil || value == nil { setRaw(key, item, mode: Mode.preferredMode) }
        }
    }
}

/// A buffer that values are attached to: one of CoreVideo's, or of
/// CoreMedia's.
package protocol CVAttachmentBearer: AnyObject {

    func rawAttachment(_ key: String) -> (value: CVAttachmentRawValue, mode: CVAttachmentMode)?

    /// Attaches a value, or removes the one there is.
    func setRawAttachment(_ key: String, _ value: CVAttachmentRawValue?, mode: CVAttachmentMode)

    /// The attachments of a mode.
    func rawAttachments(_ mode: CVAttachmentMode) -> [String: CFTypeRef]

    func removeRawAttachments()
}

extension CVBuffer: CVAttachmentBearer {

    package func rawAttachment(_ key: String) -> (value: CVAttachmentRawValue, mode: CVAttachmentMode)? {
        attachment(key).flatMap { attachment in CVAttachmentRawValue(any: attachment.value).map { ($0, attachment.mode) } }
    }

    package func setRawAttachment(_ key: String, _ value: CVAttachmentRawValue?, mode: CVAttachmentMode) {
        if let value { setAttachment(key, value.object, mode: mode) } else { removeAttachment(key) }
    }

    package func rawAttachments(_ mode: CVAttachmentMode) -> [String: CFTypeRef] { attachments(mode) }

    package func removeRawAttachments() { removeAllAttachments() }
}

/// A buffer's attachments, each a property of its type: of a buffer that
/// can be written, they can be set.
///
/// Apple's can't outlive the buffer. Here it keeps the buffer instead.
@dynamicMemberLookup
public struct CVAttachmentAccess<Keys>: ~Copyable where Keys: CVAttachmentKeyDefinitions {

    struct Store: AttachmentStore {

        let buffer: any CVAttachmentBearer

        func raw(_ key: String) -> (value: CVAttachmentRawValue, mode: CVAttachmentMode)? { buffer.rawAttachment(key) }

        func setRaw(_ key: String, _ value: CVAttachmentRawValue?, mode: CVAttachmentMode) {
            buffer.setRawAttachment(key, value, mode: mode)
        }
    }

    var store: Store

    package init(_ buffer: any CVAttachmentBearer) {
        store = Store(buffer: buffer)
    }

    public subscript<ModePreference, Value>(dynamicMember keyPath: KeyPath<Keys.Type, CVAttachmentKeyDefinition<ModePreference, Value>>) -> Value? {
        get { store.value(Keys.self[keyPath: keyPath]) }
        set { store.set(Keys.self[keyPath: keyPath], newValue) }
    }

    public subscript<ModePreference, Value>(
        dynamicMember keyPath: KeyPath<Keys.Type, CVAttachmentKeyDefinitionWithDefault<ModePreference, Value>>
    ) -> Value {
        get { store.value(Keys.self[keyPath: keyPath]) }
        set { store.set(Keys.self[keyPath: keyPath], newValue) }
    }

    public subscript<ModePreference, Value>(
        dynamicMember keyPath: KeyPath<Keys.Type, CVAttachmentCompositeKeyDefinition<ModePreference, Value>>
    ) -> Value? {
        get { store.value(Keys.self[keyPath: keyPath]) }
        set { store.set(Keys.self[keyPath: keyPath], newValue) }
    }

    /// The value by a key's string; nil if there's none or it's of another
    /// type.
    public subscript<Value>(_ rawKey: String, as type: Value.Type = Value.self) -> (value: Value, mode: CVAttachmentMode)?
    where Value: CVAttachmentValueRepresentable {
        get { store.raw(rawKey).flatMap { raw in Value.makeFromRawAttachmentValue(raw.value).map { ($0, raw.mode) } } }
        set { store.setRaw(rawKey, newValue?.value.rawAttachmentValueRepresentation, mode: newValue?.mode ?? .shouldNotPropagate) }
    }

    public func copy() -> CVAttachmentContainer<Keys> {
        CVAttachmentContainer(
            propagated: store.buffer.rawAttachments(.shouldPropagate), nonPropagated: store.buffer.rawAttachments(.shouldNotPropagate))
    }

    /// Copies the attachments that propagate from another buffer's.
    public mutating func propagate(from other: borrowing CVAttachmentAccess<Keys>) {
        for (key, value) in other.store.buffer.rawAttachments(.shouldPropagate) {
            store.buffer.setRawAttachment(key, CVAttachmentRawValue(any: value), mode: .shouldPropagate)
        }
    }

    public mutating func update(from store: CVAttachmentContainer<Keys>) {
        for (key, item) in store.items { self.store.setRaw(key, item.value, mode: item.mode) }
    }

    public mutating func removeAll() {
        store.buffer.removeRawAttachments()
    }

    /// The mode a key's value is attached with; nil if it isn't.
    public func attachedMode(of key: String) -> CVAttachmentMode? {
        store.raw(key)?.mode
    }

    public func attachedMode(
        of keyPath: KeyPath<Keys.Type, CVAttachmentKeyDefinition<some CVAttachmentModePreference, some CVAttachmentValueRepresentable>>
    ) -> CVAttachmentMode? {
        attachedMode(of: Keys.self[keyPath: keyPath].rawValue)
    }

    public func attachedMode(
        of keyPath: KeyPath<
            Keys.Type, CVAttachmentKeyDefinitionWithDefault<some CVAttachmentModePreference, some CVAttachmentValueRepresentable & Equatable & Sendable>
        >
    ) -> CVAttachmentMode? {
        attachedMode(of: Keys.self[keyPath: keyPath].rawValue)
    }
}

/// Attachments of no buffer, to give to one.
@dynamicMemberLookup
public struct CVAttachmentContainer<Keys>: Sendable, Equatable where Keys: CVAttachmentKeyDefinitions {

    struct Item: Equatable {
        var value: CVAttachmentRawValue
        var mode: CVAttachmentMode
    }

    struct Store: AttachmentStore, Equatable {

        var items: [String: Item] = [:]

        func raw(_ key: String) -> (value: CVAttachmentRawValue, mode: CVAttachmentMode)? { items[key].map { ($0.value, $0.mode) } }

        mutating func setRaw(_ key: String, _ value: CVAttachmentRawValue?, mode: CVAttachmentMode) {
            items[key] = value.map { Item(value: $0, mode: mode) }
        }
    }

    var store = Store()

    var items: [String: Item] { store.items }

    public init(
        propagated: [String: any CVAttachmentValueRepresentable] = [:], nonPropagated: [String: any CVAttachmentValueRepresentable] = [:]
    ) {
        for (key, value) in propagated { store.setRaw(key, value.rawAttachmentValueRepresentation, mode: .shouldPropagate) }
        for (key, value) in nonPropagated { store.setRaw(key, value.rawAttachmentValueRepresentation, mode: .shouldNotPropagate) }
    }

    init(propagated: [String: CFTypeRef], nonPropagated: [String: CFTypeRef]) {
        for (key, value) in propagated { store.setRaw(key, CVAttachmentRawValue(any: value), mode: .shouldPropagate) }
        for (key, value) in nonPropagated { store.setRaw(key, CVAttachmentRawValue(any: value), mode: .shouldNotPropagate) }
    }

    public subscript<ModePreference, Value>(dynamicMember keyPath: KeyPath<Keys.Type, CVAttachmentKeyDefinition<ModePreference, Value>>) -> Value? {
        get { store.value(Keys.self[keyPath: keyPath]) }
        set { store.set(Keys.self[keyPath: keyPath], newValue) }
    }

    public subscript<ModePreference, Value>(
        dynamicMember keyPath: KeyPath<Keys.Type, CVAttachmentKeyDefinitionWithDefault<ModePreference, Value>>
    ) -> Value {
        get { store.value(Keys.self[keyPath: keyPath]) }
        set { store.set(Keys.self[keyPath: keyPath], newValue) }
    }

    public subscript<ModePreference, Value>(
        dynamicMember keyPath: KeyPath<Keys.Type, CVAttachmentCompositeKeyDefinition<ModePreference, Value>>
    ) -> Value? {
        get { store.value(Keys.self[keyPath: keyPath]) }
        set { store.set(Keys.self[keyPath: keyPath], newValue) }
    }

    public subscript<Value>(_ rawKey: String, as type: Value.Type = Value.self) -> (value: Value, mode: CVAttachmentMode)?
    where Value: CVAttachmentValueRepresentable {
        get { store.raw(rawKey).flatMap { raw in Value.makeFromRawAttachmentValue(raw.value).map { ($0, raw.mode) } } }
        set { store.setRaw(rawKey, newValue?.value.rawAttachmentValueRepresentation, mode: newValue?.mode ?? .shouldNotPropagate) }
    }

    /// Takes another's attachments, in place of those by the same keys.
    public mutating func update(from other: CVAttachmentContainer<Keys>) {
        store.items.merge(other.items) { $1 }
    }

    public mutating func removeAll() {
        store.items.removeAll()
    }

    public func attachedMode(of key: String) -> CVAttachmentMode? {
        store.raw(key)?.mode
    }

    public func attachedMode(
        of keyPath: KeyPath<Keys.Type, CVAttachmentKeyDefinition<some CVAttachmentModePreference, some CVAttachmentValueRepresentable>>
    ) -> CVAttachmentMode? {
        attachedMode(of: Keys.self[keyPath: keyPath].rawValue)
    }

    public func attachedMode(
        of keyPath: KeyPath<
            Keys.Type, CVAttachmentKeyDefinitionWithDefault<some CVAttachmentModePreference, some CVAttachmentValueRepresentable & Equatable & Sendable>
        >
    ) -> CVAttachmentMode? {
        attachedMode(of: Keys.self[keyPath: keyPath].rawValue)
    }
}
