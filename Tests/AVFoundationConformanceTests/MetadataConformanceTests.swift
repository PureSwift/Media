import CoreMedia
import Foundation
import Testing

/// Metadata's identifiers, its data types and the descriptions of it, by
/// Apple's CoreMedia on its platforms and by this package's on Linux.
@Suite struct MetadataConformanceTests {

    private func identifier(_ key: CFTypeRef, _ space: String) -> (OSStatus, String?) {
        var identifier: CFString?
        let status = CMMetadataCreateIdentifierForKeyAndKeySpace(
            allocator: nil, key: key, keySpace: space as CFString, identifierOut: &identifier)
        return (status, identifier as String?)
    }

    private func key(_ identifier: String) -> (key: CFTypeRef?, space: String?) {
        var key: CFTypeRef?
        var space: CFString?
        _ = CMMetadataCreateKeyFromIdentifier(allocator: nil, identifier: identifier as CFString, keyOut: &key)
        _ = CMMetadataCreateKeySpaceFromIdentifier(allocator: nil, identifier: identifier as CFString, keySpaceOut: &space)
        return (key, space as String?)
    }

    private func specification(_ identifier: String, _ type: CFString) -> [String: CFPropertyList] {
        [
            kCMMetadataFormatDescriptionMetadataSpecificationKey_Identifier as String: identifier as CFString,
            kCMMetadataFormatDescriptionMetadataSpecificationKey_DataType as String: type,
        ]
    }

    @Test func anIdentifierIsAKeyInItsSpace() {
        #expect(identifier("title" as CFString, "mdta") == (0, "mdta/title"))
        #expect(identifier("a b/%+@" as CFString, "mdta") == (0, "mdta/a%20b%2F%25+@"))
        #expect(identifier("TIT2" as CFString, "udta") == (0, "udta/TIT2"))
        #expect(identifier("title" as CFString, "udta").0 == kCMMetadataIdentifierError_BadKeyLength)
        #expect(identifier(NSNumber(value: 1_234_567), "mdta").0 == kCMMetadataIdentifierError_BadKeyType)
        #expect(identifier(Data([1, 0x41, 0xFF]) as NSData, "mdta") == (0, "mdta/%01A%FF"))
        #expect(key("mdta/title").key as? String == "title" && key("mdta/title").space == "mdta")
        #expect(key("udta/TIT2").key as? NSNumber == 1_414_091_826)
        var data: CFData?
        #expect(CMMetadataCreateKeyFromIdentifierAsCFData(allocator: nil, identifier: "udta/%A9nam" as CFString, keyOut: &data) == noErr)
        #expect(data.map { $0 as Data } == Data([0xA9, 0x6E, 0x61, 0x6D]))
    }

    @Test func typesConformToBaseTypes() {
        let place = kCMMetadataDataType_QuickTimeMetadataLocation_ISO6709, text = kCMMetadataBaseDataType_UTF8
        #expect(CMMetadataDataTypeRegistryDataTypeIsBaseDataType(text) && !CMMetadataDataTypeRegistryDataTypeIsBaseDataType(place))
        #expect(CMMetadataDataTypeRegistryGetBaseDataTypeForConformingDataType(place) == text)
        #expect(CMMetadataDataTypeRegistryDataTypeConformsToDataType(place, conformsTo: text))
        #expect(!CMMetadataDataTypeRegistryDataTypeConformsToDataType(text, conformsTo: kCMMetadataBaseDataType_RawData))
        #expect(CMMetadataDataTypeRegistryGetDataTypeDescription(text) as String == "UTF-8 string")

        func register(_ type: String, _ description: String, _ conforming: [CFString]) -> OSStatus {
            CMMetadataDataTypeRegistryRegisterDataType(
                type as CFString, description: description as CFString, conformingDataTypes: conforming as CFArray)
        }
        #expect(register("org.pureswift.a", "a", [text]) == noErr)
        #expect(register("org.pureswift.a", "a", [text]) == noErr)
        #expect(register("org.pureswift.a", "a", [kCMMetadataBaseDataType_SInt8]) == kCMMetadataDataTypeRegistryError_DataTypeAlreadyRegistered)
        #expect(register("org.pureswift.b", "b", []) == kCMMetadataDataTypeRegistryError_RequiresConformingBaseType)
        #expect(register("org.pureswift.c", "c", ["org.pureswift.a" as CFString]) == noErr)
        #expect(CMMetadataDataTypeRegistryGetBaseDataTypeForConformingDataType("org.pureswift.c" as CFString) == text)
        #expect(register("org.pureswift.d", "d", [text, kCMMetadataBaseDataType_SInt8]) == kCMMetadataDataTypeRegistryError_MultipleConformingBaseTypes)
    }

    @Test func aDescriptionHasAKeyForEachIdentifier() throws {
        let text = kCMMetadataBaseDataType_UTF8
        let format = try CMFormatDescription(boxedMetadataSpecifications: [specification("mdta/x", text), specification("udta/%A9nam", text)])
        #expect(format.mediaType == .metadata && format.mediaSubType == .init(rawValue: kCMMetadataFormatType_Boxed))
        #expect(Set(format.identifiers) == ["mdta/x", "udta/%A9nam"])
        let first = try #require(format.keyWithLocalID(1))
        #expect(first[kCMMetadataFormatDescriptionKey_Namespace as String] as? NSNumber == 0x6D64_7461)
        #expect((first[kCMMetadataFormatDescriptionKey_Value as String] as? NSData) as Data? == Data("x".utf8))
        #expect((first[kCMMetadataFormatDescriptionKey_DataType as String] as? NSData) as Data? == Data([0, 0, 0, 1]))
        #expect(format.keyWithLocalID(9) == nil)

        let other = try CMFormatDescription(boxedMetadataSpecifications: [specification("mdta/x", text), specification("mdta/z", text)])
        let merged = try CMFormatDescription(sourceMetadata: format, otherSourceDescription: other)
        #expect(Set(merged.identifiers) == ["mdta/x", "udta/%A9nam", "mdta/z"])
        let added = try CMFormatDescription(sourceMetadata: format, specifications: [specification("mdta/w", text)])
        #expect(added.identifiers.count == 3)
        #expect(throws: (any Error).self) {
            _ = try CMFormatDescription(boxedMetadataSpecifications: [specification("mdta/x", "com.apple.metadata.datatype.MacRoman" as CFString)])
        }
    }
}
