/// A session of VideoToolbox's: a decompression session here.
public typealias VTSession = CFTypeRef

/// A session whose properties can be read and set.
protocol VTPropertySession: AnyObject {

    /// The property's value, or why there is none.
    func copyProperty(_ key: String) -> (status: OSStatus, value: CFTypeRef?)

    func setProperty(_ key: String, _ value: CFTypeRef?) -> OSStatus
}

/// Sets one of a session's properties: `kVTPropertyNotSupportedErr` for a
/// key it doesn't have, or can't set.
public func VTSessionSetProperty(_ session: VTSession, key propertyKey: CFString, value propertyValue: CFTypeRef?) -> OSStatus {
    guard let session = session as? VTPropertySession else { return kVTParameterErr }
    return session.setProperty(propertyKey as String, propertyValue)
}

/// Copies one of a session's properties into `valueOut`, a `CFTypeRef?`.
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
public func VTSessionSetProperties(_ session: VTSession, propertyDictionary dictionary: CFDictionary) -> OSStatus {
    guard let session = session as? VTPropertySession else { return kVTParameterErr }
    for case let (key as String, value) in dictionary as NSDictionary {
        let status = session.setProperty(key, value as AnyObject)
        guard status == noErr else { return status }
    }
    return noErr
}
