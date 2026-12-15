import Foundation

/// A session of VideoToolbox's: of compression, decompression, or pixel
/// transfer or rotation.
public typealias VTSession = CFTypeRef

/// A session whose properties can be read and set.
protocol VTPropertySession: AnyObject {

    /// The property's value, or why there is none.
    func copyProperty(_ key: String) -> (status: OSStatus, value: CFTypeRef?)

    func setProperty(_ key: String, _ value: CFTypeRef?) -> OSStatus

    /// The properties it has, and what each may be.
    func copySupportedProperties() -> (status: OSStatus, properties: [String: Any]?)
}

/// What `VTSessionCopySupportedPropertyDictionary` says of a property.
func describeProperty(type: CFString? = nil, values: [String]? = nil, isReadOnly: Bool = false) -> [String: Any] {
    var property: [String: Any] = [
        kVTPropertyReadWriteStatusKey as String: (isReadOnly ? kVTPropertyReadWriteStatus_ReadOnly : kVTPropertyReadWriteStatus_ReadWrite) as String,
    ]
    if let type { property[kVTPropertyTypeKey as String] = type as String }
    if let values { property[kVTPropertySupportedValueListKey as String] = values }
    return property
}

/// Sets one of a session's properties: `kVTPropertyNotSupportedErr` for a
/// key it doesn't have, or can't set.
@discardableResult
public func VTSessionSetProperty(_ session: VTSession, key propertyKey: CFString, value propertyValue: CFTypeRef?) -> OSStatus {
    guard let session = session as? VTPropertySession else { return kVTParameterErr }
    return session.setProperty(propertyKey as String, propertyValue)
}

/// Copies one of a session's properties into `valueOut`, a `CFTypeRef?`.
@discardableResult
public func VTSessionCopyProperty(
    _ session: VTSession,
    key propertyKey: CFString,
    allocator: CFAllocator?,
    valueOut propertyValueOut: UnsafeMutableRawPointer?
) -> OSStatus {
    guard let session = session as? VTPropertySession, let propertyValueOut else { return kVTParameterErr }
    let (status, value) = session.copyProperty(propertyKey as String)
    propertyValueOut.assumingMemoryBound(to: CFTypeRef?.self).pointee = status == noErr ? value : nil
    return status
}

/// Sets each of a dictionary's properties, stopping at the first that
/// can't be.
@discardableResult
public func VTSessionSetProperties(_ session: VTSession, propertyDictionary dictionary: CFDictionary) -> OSStatus {
    guard let session = session as? VTPropertySession else { return kVTParameterErr }
    for case let (key as String, value) in dictionary as NSDictionary {
        let status = session.setProperty(key, value as AnyObject)
        guard status == noErr else { return status }
    }
    return noErr
}

/// Copies what properties a session has: each key, with its type, whether
/// it can be set, and the values it takes, where they're known.
@discardableResult
public func VTSessionCopySupportedPropertyDictionary(
    _ session: VTSession,
    supportedPropertyDictionaryOut: UnsafeMutablePointer<CFDictionary?>
) -> OSStatus {
    supportedPropertyDictionaryOut.pointee = nil
    guard let session = session as? VTPropertySession else { return kVTParameterErr }
    let (status, properties) = session.copySupportedProperties()
    if let properties { supportedPropertyDictionaryOut.pointee = properties as NSDictionary }
    return status
}

/// Copies the properties to keep with a session's output, to set in
/// another to go on with it: none, of those a session has here.
@discardableResult
public func VTSessionCopySerializableProperties(
    _ session: VTSession,
    allocator: CFAllocator?,
    dictionaryOut: UnsafeMutablePointer<CFDictionary?>
) -> OSStatus {
    dictionaryOut.pointee = nil
    guard let session = session as? VTPropertySession else { return kVTParameterErr }
    return session is VTCompressionSession ? session.copySupportedProperties().status : kVTParameterErr
}
