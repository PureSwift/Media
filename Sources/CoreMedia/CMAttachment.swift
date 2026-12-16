// Values attached to a buffer by key: each goes with what's made from the
// buffer, if its mode says so, or stays.

/// Whether an attachment goes with what's made from its buffer.
public typealias CMAttachmentMode = UInt32

/// What has attachments: a block buffer, a sample buffer or an image buffer.
/// Any other object has none, and keeps none.
public typealias CMAttachmentBearer = CFTypeRef

public typealias CMAttachmentValueRepresentable = CVAttachmentValueRepresentable

public typealias CMAttachmentRawValue = CVAttachmentRawValue

public typealias CMAttachmentPropagationMode = CVAttachmentMode

public typealias CMAttachmentKeyDefinitions = CVAttachmentKeyDefinitions

public typealias CMAttachmentAccess = CVAttachmentAccess

public typealias CMAttachmentContainer = CVAttachmentContainer

/// A block buffer's or sample buffer's attachments.
final class AttachmentTable: @unchecked Sendable {

    private let lock = NSLock()

    /// Nil until one is set.
    private var items: [String: (value: CFTypeRef, mode: CMAttachmentMode)]?

    subscript(key: String) -> (value: CFTypeRef, mode: CMAttachmentMode)? {
        get { lock.withLock { items?[key] } }
        set { lock.withLock { if newValue != nil || items != nil { items = items ?? [:]; items?[key] = newValue } } }
    }

    func removeAll() {
        lock.withLock { if items != nil { items = [:] } }
    }

    /// Those of one mode; nil if none was ever set.
    func values(_ mode: CMAttachmentMode) -> [String: CFTypeRef]? {
        lock.withLock { items.map { $0.filter { $0.value.mode == mode }.mapValues(\.value) } }
    }
}

/// Taking a class's values by key, for what's in CoreVideo.
protocol AttachmentTableBearer: CVAttachmentBearer {
    var attachmentTable: AttachmentTable { get }
}

extension AttachmentTableBearer {

    package func rawAttachment(_ key: String) -> (value: CVAttachmentRawValue, mode: CVAttachmentMode)? {
        attachmentTable[key].flatMap { item in
            CVAttachmentRawValue(any: item.value).map { ($0, CVAttachmentMode(rawValue: item.mode) ?? .shouldNotPropagate) }
        }
    }

    package func setRawAttachment(_ key: String, _ value: CVAttachmentRawValue?, mode: CVAttachmentMode) {
        attachmentTable[key] = value.map { ($0.object, mode.rawValue) }
    }

    package func rawAttachments(_ mode: CVAttachmentMode) -> [String: CFTypeRef] { attachmentTable.values(mode.rawValue) ?? [:] }

    package func removeRawAttachments() { attachmentTable.removeAll() }

    /// Takes another's attachments: those that propagate, or all.
    func takeAttachments(of other: some AttachmentTableBearer, all: Bool = false) {
        for mode in all ? [kCMAttachmentMode_ShouldPropagate, kCMAttachmentMode_ShouldNotPropagate] : [kCMAttachmentMode_ShouldPropagate] {
            for (key, value) in other.attachmentTable.values(mode) ?? [:] { attachmentTable[key] = (value, mode) }
        }
    }
}

extension CMBlockBuffer: AttachmentTableBearer {}

extension CMSampleBuffer: AttachmentTableBearer {}

private func table(_ bearer: CMAttachmentBearer) -> AttachmentTable? {
    switch bearer {
    case let buffer as CMBlockBuffer: buffer.attachmentTable
    case let buffer as CMSampleBuffer: buffer.attachmentTable
    default: nil
    }
}

// MARK: - Functions

/// Sets an attachment; a nil value removes it.
public func CMSetAttachment(_ target: CMAttachmentBearer, key: CFString, value: CFTypeRef?, attachmentMode: CMAttachmentMode) {
    if let buffer = target as? CVBuffer {
        guard let value else { return CVBufferRemoveAttachment(buffer, key) }
        CVBufferSetAttachment(buffer, key, value, CVAttachmentMode(rawValue: attachmentMode) ?? .shouldNotPropagate)
    } else {
        table(target)?[key as String] = value.map { ($0, attachmentMode) }
    }
}

/// An attachment, and its mode in `attachmentModeOut`; nil if there's none
/// by the key.
public func CMGetAttachment(
    _ target: CMAttachmentBearer, key: CFString, attachmentModeOut: UnsafeMutablePointer<CMAttachmentMode>?
) -> CFTypeRef? {
    if let buffer = target as? CVBuffer {
        var mode = CVAttachmentMode.shouldNotPropagate
        let value = CVBufferCopyAttachment(buffer, key, &mode)
        if value != nil { attachmentModeOut?.pointee = mode.rawValue }
        return value
    }
    let item = table(target)?[key as String]
    if let item { attachmentModeOut?.pointee = item.mode }
    return item?.value
}

public func CMRemoveAttachment(_ target: CMAttachmentBearer, key: CFString) {
    CMSetAttachment(target, key: key, value: nil, attachmentMode: 0)
}

public func CMRemoveAllAttachments(_ target: CMAttachmentBearer) {
    if let buffer = target as? CVBuffer { CVBufferRemoveAllAttachments(buffer) } else { table(target)?.removeAll() }
}

/// The attachments of one mode; nil if the buffer never had any.
public func CMCopyDictionaryOfAttachments(
    allocator: CFAllocator?, target: CMAttachmentBearer, attachmentMode: CMAttachmentMode
) -> sending CFDictionary? {
    if let buffer = target as? CVBuffer {
        return CVAttachmentMode(rawValue: attachmentMode).map { NSDictionary(dictionary: buffer.attachments($0)) }
    }
    return table(target)?.values(attachmentMode).map { NSDictionary(dictionary: $0) }
}

/// Attaches each of a dictionary's entries.
public func CMSetAttachments(_ target: CMAttachmentBearer, attachments theAttachments: CFDictionary, attachmentMode: CMAttachmentMode) {
    for (key, value) in theAttachments {
        guard let key = key as? String, let value = CVAttachmentRawValue(any: value)?.object ?? (value as AnyObject?) else { continue }
        CMSetAttachment(target, key: key as NSString, value: value, attachmentMode: attachmentMode)
    }
}

/// Copies the attachments that propagate to another buffer, beside those it
/// has.
public func CMPropagateAttachments(_ source: CMAttachmentBearer, destination: CMAttachmentBearer) {
    guard let attachments = CMCopyDictionaryOfAttachments(allocator: nil, target: source, attachmentMode: kCMAttachmentMode_ShouldPropagate)
    else { return }
    CMSetAttachments(destination, attachments: attachments, attachmentMode: kCMAttachmentMode_ShouldPropagate)
}

// MARK: - Swift

/// What has attachments.
public protocol CMAttachmentBearerProtocol {

    var attachments: CMAttachmentBearerAttachments { get }

    /// Copies the attachments that propagate to another.
    func propagateAttachments<T>(to destination: T) where T: CMAttachmentBearerProtocol
}

/// A buffer's attachments, by key: setting one attaches it to the buffer.
public struct CMAttachmentBearerAttachments: @unchecked Sendable {

    let bearer: CMAttachmentBearer

    public enum Mode: CMAttachmentMode, Sendable {
        case shouldNotPropagate = 0
        case shouldPropagate = 1
    }

    /// An attachment, and whether it propagates.
    public enum Value: @unchecked Sendable {
        case shouldNotPropagate(Any)
        case shouldPropagate(Any)

        public var value: Any {
            switch self {
            case .shouldNotPropagate(let value), .shouldPropagate(let value): value
            }
        }

        public var mode: Mode {
            switch self {
            case .shouldNotPropagate: .shouldNotPropagate
            case .shouldPropagate: .shouldPropagate
            }
        }
    }

    public subscript(key: String) -> Value? {
        get {
            var mode: CMAttachmentMode = 0
            guard let value = CMGetAttachment(bearer, key: key as NSString, attachmentModeOut: &mode) else { return nil }
            return mode == kCMAttachmentMode_ShouldPropagate ? .shouldPropagate(swift(value)) : .shouldNotPropagate(swift(value))
        }
        nonmutating set {
            guard let newValue else { return CMRemoveAttachment(bearer, key: key as NSString) }
            let object: CFTypeRef = CVAttachmentRawValue(any: newValue.value)?.object ?? newValue.value as AnyObject
            CMSetAttachment(bearer, key: key as NSString, value: object, attachmentMode: newValue.mode.rawValue)
        }
    }

    public func removeAll() {
        CMRemoveAllAttachments(bearer)
    }

    public var nonPropagated: [String: Any] { values(.shouldNotPropagate) }

    public var propagated: [String: Any] { values(.shouldPropagate) }

    private func values(_ mode: Mode) -> [String: Any] {
        guard let items = CMCopyDictionaryOfAttachments(allocator: nil, target: bearer, attachmentMode: mode.rawValue) else { return [:] }
        var values: [String: Any] = [:]
        for case let (key as String, value) in items { values[key] = swift(value) }
        return values
    }

    /// Sets each of these, beside those there are.
    public func merge(_ attachments: [String: Any], mode: Mode) {
        for (key, value) in attachments { self[key] = mode == .shouldPropagate ? .shouldPropagate(value) : .shouldNotPropagate(value) }
    }
}

/// Foundation's strings as Swift's, which on Linux `as?` doesn't convert.
func swift(_ value: Any) -> Any {
    (value as? NSString).map { $0 as String } ?? value
}

extension CMAttachmentBearerProtocol where Self: AnyObject {

    public func propagateAttachments<T>(to destination: T) where T: CMAttachmentBearerProtocol {
        CMPropagateAttachments(self, destination: destination.attachments.bearer)
    }
}

extension CMBlockBuffer: CMAttachmentBearerProtocol {

    public var attachments: CMAttachmentBearerAttachments {
        get { CMAttachmentBearerAttachments(bearer: self) }
        set {}
    }
}

extension CMSampleBuffer: CMAttachmentBearerProtocol {

    public var attachments: CMAttachmentBearerAttachments {
        get { CMAttachmentBearerAttachments(bearer: self) }
        set {}
    }
}

extension CVBuffer: CMAttachmentBearerProtocol {

    public var attachments: CMAttachmentBearerAttachments {
        get { CMAttachmentBearerAttachments(bearer: self) }
        set {}
    }
}
