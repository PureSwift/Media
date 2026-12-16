// Descriptions of timed metadata: for boxed metadata, a table of the keys
// its items have, by the numbers that the items say them by.

import Foundation

/// Adds metadata's keys to a table, and keeps those it has.
private struct MetadataKeyTable {

    /// Keys by their numbers.
    private(set) var keys: [UInt32: NSDictionary] = [:]

    init() {}

    init(_ description: CMMetadataFormatDescription) {
        guard let table = description.extensions[.metadataKeyTable]?.propertyListRepresentation as? NSDictionary else { return }
        for (name, key) in CMFormatDescription.Extensions(table) {
            guard let number = UInt32(name as String), let key = key as? NSDictionary else { continue }
            keys[number] = key
        }
    }

    /// Its keys, in their numbers' order.
    var ordered: [NSDictionary] {
        keys.sorted { $0.key < $1.key }.map(\.value)
    }

    var extensions: CFDictionary? {
        guard !keys.isEmpty else { return nil }
        let table = NSMutableDictionary()
        for (number, key) in keys { table.setObject(key, forKey: String(number) as NSString) }
        let extensions = NSMutableDictionary()
        extensions.setObject(table.copy() as! NSDictionary, forKey: kCMFormatDescriptionExtensionKey_MetadataKeyTable)
        return extensions
    }

    mutating func insert(_ key: NSDictionary, number: UInt32) {
        keys[number] = key
    }

    /// Adds a key with the next number, unless the table has it already.
    mutating func append(_ key: NSDictionary) {
        func unnumbered(_ key: NSDictionary) -> NSMutableDictionary {
            let copy = key.mutableCopy() as! NSMutableDictionary
            copy.removeObject(forKey: kCMMetadataFormatDescriptionKey_LocalID)
            return copy
        }
        let added = unnumbered(key)
        guard !keys.values.contains(where: { unnumbered($0).isEqual(added) }) else { return }
        let number = (keys.keys.max() ?? 0) + 1
        added.setObject(NSNumber(value: number), forKey: kCMMetadataFormatDescriptionKey_LocalID)
        keys[number] = added.copy() as? NSDictionary
    }
}

/// A type as keys have it: a base type's number, or another's name and the
/// types it's of.
private func describe(type name: String, conforming: Bool) throws -> [CFString: NSObject] {
    guard let type = metadataDataType(name) else { throw CMFormatDescription.Error.invalidParameter }
    if type.isBase {
        guard let number = type.number else { throw CMFormatDescription.Error.allocationFailed }
        return [
            kCMMetadataFormatDescriptionKey_DataType: Data(bigEndianBytes(number)) as NSData,
            kCMMetadataFormatDescriptionKey_DataTypeNamespace: NSNumber(value: 0),
        ]
    }
    var items: [CFString: NSObject] = [
        kCMMetadataFormatDescriptionKey_DataType: Data(name.utf8) as NSData, kCMMetadataFormatDescriptionKey_DataTypeNamespace: NSNumber(value: 1),
    ]
    if conforming {
        items[kCMMetadataFormatDescriptionKey_ConformingDataTypes] = NSArray(
            array: try type.conformingTypes.map { NSDictionary(dictionary: try describe(type: $0, conforming: false)) })
    }
    return items
}

/// The key that a specification is of: its identifier and type, and
/// language, set-up and dependency if it says them.
private func key(specification: NSDictionary) throws -> NSDictionary {
    let values = CMFormatDescription.Extensions(specification)
    guard let identifier = values[kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier] as? NSString,
        let type = values[kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType] as? NSString
    else { throw CMFormatDescription.Error.invalidParameter }
    var keySpace: CFString?
    try check(CMMetadataCreateKeySpaceFromIdentifier(allocator: nil, identifier: identifier, keySpaceOut: &keySpace))
    var value: CFData?
    try check(CMMetadataCreateKeyFromIdentifierAsCFData(allocator: nil, identifier: identifier, keyOut: &value))
    guard let keySpace, let value else { throw CMFormatDescription.Error.invalidParameter }
    var items = try describe(type: type as String, conforming: true)
    items[kCMMetadataFormatDescriptionKey_Namespace] = NSNumber(value: namespace(keySpace as String))
    items[kCMMetadataFormatDescriptionKey_Value] = value
    if let tag = values[kCMMetadataFormatDescriptionMetadataSpecificationKey_ExtendedLanguageTag] {
        guard let tag = tag as? NSString else { throw CMFormatDescription.Error.invalidParameter }
        items[kCMMetadataFormatDescriptionKey_LanguageTag] = tag
    }
    if let data = values[kCMMetadataFormatDescriptionMetadataSpecificationKey_SetupData] {
        guard let data = data as? NSData else { throw CMFormatDescription.Error.invalidParameter }
        items[kCMMetadataFormatDescriptionKey_SetupData] = data
    }
    if let dependency = values[kCMMetadataFormatDescriptionMetadataSpecificationKey_StructuralDependency] {
        guard let dependency = dependency as? NSDictionary else { throw CMFormatDescription.Error.invalidParameter }
        items[kCMMetadataFormatDescriptionKey_StructuralDependency] = dependency
    }
    return NSDictionary(dictionary: items)
}

/// A key space's code, as keys have it.
private func namespace(_ keySpace: String) -> UInt32 {
    let code = ["org.id3": "id3 ", "icy": "icy "][keySpace] ?? keySpace
    return UInt32(bigEndian: (macRoman(code) ?? [])[...])
}

/// The key space whose code a key has, if it's one of characters.
private func keySpace(_ namespace: UInt32) -> String? {
    let bytes = Array(bigEndianBytes(namespace).drop { $0 == 0 })
    guard !bytes.isEmpty, bytes.allSatisfy({ $0 >= 0x20 }) else { return nil }
    let code = string(macRoman: bytes)
    return code == "id3 " ? "org.id3" : code
}

/// The identifier of a key in a table.
private func identifier(_ key: NSDictionary) -> String? {
    let values = CMFormatDescription.Extensions(key)
    guard let space = (values[kCMMetadataFormatDescriptionKey_Namespace] as? NSNumber).flatMap({ keySpace($0.uint32Value) }),
        let value = values[kCMMetadataFormatDescriptionKey_Value] as? NSData
    else { return nil }
    var identifier: CFString?
    _ = CMMetadataCreateIdentifierForKeyAndKeySpace(allocator: nil, key: value, keySpace: space as NSString, identifierOut: &identifier)
    return identifier.map { $0 as String }
}

extension CMFormatDescription {

    fileprivate convenience init(metadataType: FourCharCode, table: MetadataKeyTable) {
        self.init(mediaType: kCMMediaType_Metadata, mediaSubType: metadataType, extensions: table.extensions)
    }

    private convenience init(metadataType: FourCharCode, keys: [NSDictionary]?) throws {
        var table = MetadataKeyTable()
        if let keys {
            guard metadataType == kCMMetadataFormatType_Boxed, !keys.isEmpty else { throw Error.invalidParameter }
            for key in keys {
                let values = Extensions(key)
                // One without these isn't kept.
                guard let number = values[kCMMetadataFormatDescriptionKey_LocalID] as? NSNumber,
                    values[kCMMetadataFormatDescriptionKey_Namespace] is NSNumber, values[kCMMetadataFormatDescriptionKey_Value] is NSData
                else { continue }
                guard identifier(key) != nil else { throw Error.invalidParameter }
                table.insert(key, number: number.uint32Value)
            }
        } else if metadataType == kCMMetadataFormatType_Boxed {
            throw Error.invalidParameter
        }
        self.init(metadataType: metadataType, table: table)
    }

    /// For the functions, which are given an array of anything.
    fileprivate static func make(metadataType: FourCharCode, keys: CFArray?) throws -> CMFormatDescription {
        try CMFormatDescription(metadataType: metadataType, keys: keys.map { dictionaries($0) })
    }

    fileprivate static func make(metadataType: FourCharCode, specifications: CFArray) throws -> CMFormatDescription {
        let specifications = dictionaries(specifications)
        guard metadataType == kCMMetadataFormatType_Boxed, !specifications.isEmpty else { throw Error.invalidParameter }
        var table = MetadataKeyTable()
        for specification in specifications { table.append(try key(specification: specification)) }
        return CMFormatDescription(metadataType: metadataType, table: table)
    }

    fileprivate static func dictionaries(_ array: CFArray) -> [NSDictionary] {
        array.map { CVAttachmentRawValue(any: $0)?.object as? NSDictionary ?? NSDictionary() }
    }

    fileprivate static func dictionaries(_ items: [[String: CFPropertyList]]) -> CFArray {
        NSArray(array: items.map { NSDictionary(dictionary: $0) })
    }

    /// Metadata of a type other than boxed, which must say its keys.
    public convenience init(metadataFormatType: MediaSubType) throws {
        try self.init(metadataType: metadataFormatType.rawValue, keys: nil)
    }

    public convenience init(boxedMetadataKeys: [[String: CFPropertyList]]) throws {
        try self.init(metadataType: kCMMetadataFormatType_Boxed, keys: Self.dictionaries(Self.dictionaries(boxedMetadataKeys)))
    }

    /// Boxed metadata of identifiers and their types. Two that are the
    /// same are one.
    public convenience init(boxedMetadataSpecifications: [[String: CFPropertyList]]) throws {
        self.init(copying: try Self.make(metadataType: kCMMetadataFormatType_Boxed, specifications: Self.dictionaries(boxedMetadataSpecifications)))
    }

    /// Another's metadata and more.
    public convenience init(sourceMetadata: CMMetadataFormatDescription, specifications: [[String: CFPropertyList]]) throws {
        self.init(copying: try sourceMetadata.adding(Self.dictionaries(specifications)))
    }

    /// The metadata of two.
    public convenience init(sourceMetadata: CMMetadataFormatDescription, otherSourceDescription: CMMetadataFormatDescription) throws {
        self.init(copying: try sourceMetadata.merging(otherSourceDescription))
    }

    fileprivate func adding(_ specifications: CFArray) throws -> CMFormatDescription {
        guard mediaTypeCode == kCMMediaType_Metadata, mediaSubTypeCode == kCMMetadataFormatType_Boxed else { throw Error.invalidParameter }
        var table = MetadataKeyTable(self)
        for specification in Self.dictionaries(specifications) { table.append(try key(specification: specification)) }
        return CMFormatDescription(metadataType: mediaSubTypeCode, table: table)
    }

    fileprivate func merging(_ other: CMFormatDescription) throws -> CMFormatDescription {
        guard mediaTypeCode == kCMMediaType_Metadata, other.mediaTypeCode == kCMMediaType_Metadata, mediaSubTypeCode == other.mediaSubTypeCode else {
            throw Error.invalidParameter
        }
        var table = MetadataKeyTable(self)
        for key in MetadataKeyTable(other).ordered { table.append(key) }
        return CMFormatDescription(metadataType: mediaSubTypeCode, table: table)
    }

    /// The key that items of boxed metadata say by a number.
    public func keyWithLocalID(_ localKeyID: OSType) -> [String: CFPropertyList]? {
        CMMetadataFormatDescriptionGetKeyWithLocalID(self, localKeyID: localKeyID).map { key in
            Dictionary(uniqueKeysWithValues: Extensions(key).map { ($0.key as String, $0.value) })
        }
    }

    /// What boxed metadata's items can be of, each once.
    public var identifiers: [String] {
        (CMMetadataFormatDescriptionGetIdentifiers(self) ?? NSArray()).compactMap { swift($0) as? String }
    }
}

// MARK: - Functions

/// Metadata of a type, with the keys that boxed metadata must say.
public func CMMetadataFormatDescriptionCreateWithKeys(
    allocator: CFAllocator?, metadataType: CMMetadataFormatType, keys: CFArray?,
    formatDescriptionOut: UnsafeMutablePointer<CMMetadataFormatDescription?>
) -> OSStatus {
    status { formatDescriptionOut.pointee = try .make(metadataType: metadataType, keys: keys) }
}

/// Boxed metadata of identifiers and their types.
public func CMMetadataFormatDescriptionCreateWithMetadataSpecifications(
    allocator: CFAllocator?, metadataType: CMMetadataFormatType, metadataSpecifications: CFArray,
    formatDescriptionOut: UnsafeMutablePointer<CMMetadataFormatDescription?>
) -> OSStatus {
    status { formatDescriptionOut.pointee = try .make(metadataType: metadataType, specifications: metadataSpecifications) }
}

/// A description's metadata and more.
public func CMMetadataFormatDescriptionCreateWithMetadataFormatDescriptionAndMetadataSpecifications(
    allocator: CFAllocator?, sourceDescription: CMMetadataFormatDescription, metadataSpecifications: CFArray,
    formatDescriptionOut: UnsafeMutablePointer<CMMetadataFormatDescription?>
) -> OSStatus {
    status { formatDescriptionOut.pointee = try sourceDescription.adding(metadataSpecifications) }
}

/// The metadata of two descriptions.
public func CMMetadataFormatDescriptionCreateByMergingMetadataFormatDescriptions(
    allocator: CFAllocator?, sourceDescription: CMMetadataFormatDescription, otherSourceDescription: CMMetadataFormatDescription,
    formatDescriptionOut: UnsafeMutablePointer<CMMetadataFormatDescription?>
) -> OSStatus {
    status { formatDescriptionOut.pointee = try sourceDescription.merging(otherSourceDescription) }
}

/// The key with a number in boxed metadata's table.
public func CMMetadataFormatDescriptionGetKeyWithLocalID(_ desc: CMMetadataFormatDescription, localKeyID: OSType) -> CFDictionary? {
    desc.mediaTypeCode == kCMMediaType_Metadata ? MetadataKeyTable(desc).keys[localKeyID] : nil
}

/// What boxed metadata's items can be of, each once; nil for metadata
/// without keys.
public func CMMetadataFormatDescriptionGetIdentifiers(_ desc: CMMetadataFormatDescription) -> CFArray? {
    guard desc.mediaTypeCode == kCMMediaType_Metadata else { return nil }
    var identifiers: [String] = []
    for case let name? in MetadataKeyTable(desc).ordered.map(identifier) where !identifiers.contains(name) { identifiers.append(name) }
    return identifiers.isEmpty ? nil : NSArray(array: identifiers.map { $0 as NSString })
}
