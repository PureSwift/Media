/// A value that can be attached to a buffer: one a property list holds, or
/// made of them.
public protocol CVAttachmentValueRepresentable {

    /// The value attached, or nil if that's not one of these.
    static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> Self?

    var rawAttachmentValueRepresentation: CVAttachmentRawValue { get }
}

/// A value as it's attached: what CoreFoundation's types hold it as.
public struct CVAttachmentRawValue: Equatable, ExpressibleByDictionaryLiteral, @unchecked Sendable {

    public typealias Key = String

    public typealias Value = (any CVAttachmentValueRepresentable)?

    /// What's attached.
    package var object: NSObject

    package init(_ object: NSObject) {
        self.object = object
    }

    /// Nil for a value that isn't a property list's.
    package init?(any value: Any?) {
        guard let object = value.flatMap(Self.object) else { return nil }
        self.object = object
    }

    /// Foundation's object for a value: Linux's collections give Swift's
    /// values back for the objects put in them.
    static func object(_ value: Any) -> NSObject? {
        switch value {
        case let object as NSObject: object
        case let string as String: string as NSString
        case let data as Data: data as NSData
        case let date as Date: date as NSDate
        case let url as URL: url as NSURL
        case let uuid as UUID: uuid as NSUUID
        case let number as NSNumber: number
        case let array as [Any]: NSArray(array: array.compactMap(object))
        case let items as [AnyHashable: Any]: dictionary(items)
        default: nil
        }
    }

    static func dictionary(_ items: [AnyHashable: Any]) -> NSDictionary {
        let dictionary = NSMutableDictionary()
        for (key, value) in items {
            guard let key = object(key.base), let value = object(value) else { continue }
            dictionary.setObject(value, forKey: key)
        }
        return dictionary
    }

    /// An empty dictionary.
    public init() {
        object = NSDictionary()
    }

    /// A dictionary, without the keys whose values are nil.
    public init(dictionaryLiteral elements: (String, (any CVAttachmentValueRepresentable)?)...) {
        let items = NSMutableDictionary()
        for case let (key, value?) in elements { items[key as NSString] = value.rawAttachmentValueRepresentation.object }
        object = items
    }

    /// A dictionary's value: nil for one it hasn't, or of another type.
    public subscript<Value>(_ key: String, as type: Value.Type = Value.self) -> Value? where Value: CVAttachmentValueRepresentable {
        get {
            CVAttachmentRawValue(any: (object as? NSDictionary)?.object(forKey: key as NSString)).flatMap(Value.makeFromRawAttachmentValue)
        }
        set {
            let items = (object as? NSDictionary).flatMap { $0.mutableCopy() as? NSMutableDictionary } ?? NSMutableDictionary()
            if let newValue {
                items[key as NSString] = newValue.rawAttachmentValueRepresentation.object
            } else {
                items.removeObject(forKey: key as NSString)
            }
            object = items
        }
    }

    public static func == (a: CVAttachmentRawValue, b: CVAttachmentRawValue) -> Bool {
        a.object.isEqual(b.object)
    }
}

// MARK: - Numbers

protocol NumberAttachmentValue: CVAttachmentValueRepresentable {
    init(attached number: NSNumber)
    var number: NSNumber { get }
}

extension NumberAttachmentValue {

    static func make(_ repr: CVAttachmentRawValue) -> Self? {
        (repr.object as? NSNumber).map { Self(attached: $0) }
    }
}

extension Bool: CVAttachmentValueRepresentable, NumberAttachmentValue {
    init(attached number: NSNumber) { self = number.boolValue }
    var number: NSNumber { NSNumber(value: self) }
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> Bool? { make(repr) }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(number) }
}

extension Int: CVAttachmentValueRepresentable, NumberAttachmentValue {
    init(attached number: NSNumber) { self = number.intValue }
    var number: NSNumber { NSNumber(value: self) }
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> Int? { make(repr) }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(number) }
}

extension Int8: CVAttachmentValueRepresentable, NumberAttachmentValue {
    init(attached number: NSNumber) { self = number.int8Value }
    var number: NSNumber { NSNumber(value: self) }
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> Int8? { make(repr) }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(number) }
}

extension Int16: CVAttachmentValueRepresentable, NumberAttachmentValue {
    init(attached number: NSNumber) { self = number.int16Value }
    var number: NSNumber { NSNumber(value: self) }
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> Int16? { make(repr) }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(number) }
}

extension Int32: CVAttachmentValueRepresentable, NumberAttachmentValue {
    init(attached number: NSNumber) { self = number.int32Value }
    var number: NSNumber { NSNumber(value: self) }
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> Int32? { make(repr) }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(number) }
}

extension Int64: CVAttachmentValueRepresentable, NumberAttachmentValue {
    init(attached number: NSNumber) { self = number.int64Value }
    var number: NSNumber { NSNumber(value: self) }
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> Int64? { make(repr) }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(number) }
}

extension UInt: CVAttachmentValueRepresentable, NumberAttachmentValue {
    init(attached number: NSNumber) { self = number.uintValue }
    var number: NSNumber { NSNumber(value: self) }
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> UInt? { make(repr) }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(number) }
}

extension UInt8: CVAttachmentValueRepresentable, NumberAttachmentValue {
    init(attached number: NSNumber) { self = number.uint8Value }
    var number: NSNumber { NSNumber(value: self) }
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> UInt8? { make(repr) }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(number) }
}

extension UInt16: CVAttachmentValueRepresentable, NumberAttachmentValue {
    init(attached number: NSNumber) { self = number.uint16Value }
    var number: NSNumber { NSNumber(value: self) }
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> UInt16? { make(repr) }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(number) }
}

extension UInt32: CVAttachmentValueRepresentable, NumberAttachmentValue {
    init(attached number: NSNumber) { self = number.uint32Value }
    var number: NSNumber { NSNumber(value: self) }
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> UInt32? { make(repr) }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(number) }
}

extension UInt64: CVAttachmentValueRepresentable, NumberAttachmentValue {
    init(attached number: NSNumber) { self = number.uint64Value }
    var number: NSNumber { NSNumber(value: self) }
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> UInt64? { make(repr) }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(number) }
}

extension Float: CVAttachmentValueRepresentable, NumberAttachmentValue {
    init(attached number: NSNumber) { self = number.floatValue }
    var number: NSNumber { NSNumber(value: self) }
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> Float? { make(repr) }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(number) }
}

extension Double: CVAttachmentValueRepresentable, NumberAttachmentValue {
    init(attached number: NSNumber) { self = number.doubleValue }
    var number: NSNumber { NSNumber(value: self) }
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> Double? { make(repr) }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(number) }
}

extension CGFloat: CVAttachmentValueRepresentable, NumberAttachmentValue {
    init(attached number: NSNumber) { self = CGFloat(number.doubleValue) }
    var number: NSNumber { NSNumber(value: Double(self)) }
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> CGFloat? { make(repr) }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(number) }
}

// MARK: - Foundation's

extension String: CVAttachmentValueRepresentable {
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> String? { (repr.object as? NSString).map { $0 as String } }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(self as NSString) }
}

extension Data: CVAttachmentValueRepresentable {
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> Data? { (repr.object as? NSData).map { $0 as Data } }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(self as NSData) }
}

extension Date: CVAttachmentValueRepresentable {
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> Date? { (repr.object as? NSDate).map { $0 as Date } }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(self as NSDate) }
}

extension URL: CVAttachmentValueRepresentable {
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> URL? { (repr.object as? NSURL).map { $0 as URL } }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(self as NSURL) }
}

extension UUID: CVAttachmentValueRepresentable {
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> UUID? { (repr.object as? NSUUID).map { $0 as UUID } }
    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { CVAttachmentRawValue(self as NSUUID) }
}

extension CGSize: CVAttachmentValueRepresentable {

    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> CGSize? {
        guard let width = repr["Width", as: Double.self], let height = repr["Height", as: Double.self] else { return nil }
        return CGSize(width: width, height: height)
    }

    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { ["Width": Double(width), "Height": Double(height)] }
}

extension CGRect: CVAttachmentValueRepresentable {

    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> CGRect? {
        guard let x = repr["X", as: Double.self], let y = repr["Y", as: Double.self], let size = CGSize.makeFromRawAttachmentValue(repr) else { return nil }
        return CGRect(origin: CGPoint(x: x, y: y), size: size)
    }

    public var rawAttachmentValueRepresentation: CVAttachmentRawValue {
        ["X": Double(origin.x), "Y": Double(origin.y), "Width": Double(size.width), "Height": Double(size.height)]
    }
}

// MARK: - Collections

extension Array: CVAttachmentValueRepresentable where Element: CVAttachmentValueRepresentable {

    /// Nil if any element isn't of the array's type.
    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> Array<Element>? {
        guard let array = repr.object as? NSArray else { return nil }
        let elements = array.compactMap { CVAttachmentRawValue(any: $0).flatMap(Element.makeFromRawAttachmentValue) }
        return elements.count == array.count ? elements : nil
    }

    public var rawAttachmentValueRepresentation: CVAttachmentRawValue {
        CVAttachmentRawValue(NSArray(array: map { $0.rawAttachmentValueRepresentation.object }))
    }
}

extension Set: CVAttachmentValueRepresentable where Element: CVAttachmentValueRepresentable {

    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> Set<Element>? {
        if let set = repr.object as? NSSet {
            return [Element].makeFromRawAttachmentValue(CVAttachmentRawValue(NSArray(array: set.allObjects))).map { Set($0) }
        }
        return [Element].makeFromRawAttachmentValue(repr).map { Set($0) }
    }

    public var rawAttachmentValueRepresentation: CVAttachmentRawValue {
        CVAttachmentRawValue(NSSet(array: map { $0.rawAttachmentValueRepresentation.object }))
    }
}

extension Dictionary: CVAttachmentValueRepresentable where Key: CVAttachmentValueRepresentable, Value: CVAttachmentValueRepresentable {

    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> Dictionary<Key, Value>? {
        guard let dictionary = repr.object as? NSDictionary else { return nil }
        var items: [Key: Value] = [:]
        for key in dictionary.allKeys {
            guard let raw = CVAttachmentRawValue(any: key), let value = CVAttachmentRawValue(any: dictionary.object(forKey: raw.object)),
                let key = Key.makeFromRawAttachmentValue(raw), let value = Value.makeFromRawAttachmentValue(value)
            else { return nil }
            items[key] = value
        }
        return items
    }

    public var rawAttachmentValueRepresentation: CVAttachmentRawValue {
        let items = NSMutableDictionary()
        for (key, value) in self {
            items.setObject(value.rawAttachmentValueRepresentation.object, forKey: key.rawAttachmentValueRepresentation.object)
        }
        return CVAttachmentRawValue(items)
    }
}

extension RawRepresentable where RawValue: CVAttachmentValueRepresentable {

    public static func makeFromRawAttachmentValue(_ repr: CVAttachmentRawValue) -> Self? {
        RawValue.makeFromRawAttachmentValue(repr).flatMap { Self(rawValue: $0) }
    }

    public var rawAttachmentValueRepresentation: CVAttachmentRawValue { rawValue.rawAttachmentValueRepresentation }
}
