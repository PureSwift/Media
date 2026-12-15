import CoreAudioTypes
import Foundation

// Codecs are components: there are none here but those a process registers,
// as this module's converters hold their own. Their functions are C's,
// found by selector, and one that isn't there is `unimpErr`, as for
// Apple's.

/// Gives a codec input in buffers.
@discardableResult
public func AudioCodecAppendInputBufferList(
    _ inCodec: AudioCodec,
    _ inBufferList: UnsafePointer<AudioBufferList>,
    _ ioNumberPackets: UnsafeMutablePointer<UInt32>,
    _ inPacketDescription: UnsafePointer<AudioStreamPacketDescription>?,
    _ outBytesConsumed: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    typealias Function = @convention(c) (
        UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, UnsafeRawPointer?, UnsafeMutableRawPointer,
        
    ) -> OSStatus
    guard let (function, this) = plugIn(inCodec)?.method(Int(kAudioCodecAppendInputBufferListSelect), as: Function.self) else { return unimpErr }
    return function(this, inBufferList, ioNumberPackets, inPacketDescription, outBytesConsumed)
}

/// Gives a codec input; what it took is in the sizes.
@discardableResult
public func AudioCodecAppendInputData(
    _ inCodec: AudioCodec,
    _ inInputData: UnsafeRawPointer,
    _ ioInputDataByteSize: UnsafeMutablePointer<UInt32>,
    _ ioNumberPackets: UnsafeMutablePointer<UInt32>,
    _ inPacketDescription: UnsafePointer<AudioStreamPacketDescription>?
) -> OSStatus {
    typealias Function = @convention(c) (
        UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeRawPointer?,
        
    ) -> OSStatus
    guard let (function, this) = plugIn(inCodec)?.method(Int(kAudioCodecAppendInputDataSelect), as: Function.self) else { return unimpErr }
    return function(this, inInputData, ioInputDataByteSize, ioNumberPackets, inPacketDescription)
}

/// A codec's property.
@discardableResult
public func AudioCodecGetProperty(
    _ inCodec: AudioCodec,
    _ inPropertyID: AudioCodecPropertyID,
    _ ioPropertyDataSize: UnsafeMutablePointer<UInt32>,
    _ outPropertyData: UnsafeMutableRawPointer
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> OSStatus
    guard let (function, this) = plugIn(inCodec)?.method(Int(kAudioCodecGetPropertySelect), as: Function.self) else { return unimpErr }
    return function(this, inPropertyID, ioPropertyDataSize, outPropertyData)
}

/// The bytes a codec's property takes, and whether it can be set.
@discardableResult
public func AudioCodecGetPropertyInfo(
    _ inCodec: AudioCodec,
    _ inPropertyID: AudioCodecPropertyID,
    _ outSize: UnsafeMutablePointer<UInt32>?,
    _ outWritable: UnsafeMutablePointer<DarwinBoolean>?
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> OSStatus
    guard let (function, this) = plugIn(inCodec)?.method(Int(kAudioCodecGetPropertyInfoSelect), as: Function.self) else { return unimpErr }
    return function(this, inPropertyID, outSize, outWritable)
}

/// Gets a codec ready to convert from one format to the other.
@discardableResult
public func AudioCodecInitialize(
    _ inCodec: AudioCodec,
    _ inInputFormat: UnsafePointer<AudioStreamBasicDescription>?,
    _ inOutputFormat: UnsafePointer<AudioStreamBasicDescription>?,
    _ inMagicCookie: UnsafeRawPointer?,
    _ inMagicCookieByteSize: UInt32
) -> OSStatus {
    typealias Function = @convention(c) (
        UnsafeMutableRawPointer, UnsafeRawPointer?, UnsafeRawPointer?, UnsafeRawPointer?, UInt32,
        
    ) -> OSStatus
    guard let (function, this) = plugIn(inCodec)?.method(Int(kAudioCodecInitializeSelect), as: Function.self) else { return unimpErr }
    return function(this, inInputFormat, inOutputFormat, inMagicCookie, inMagicCookieByteSize)
}

/// Takes output a codec has made into buffers.
@discardableResult
public func AudioCodecProduceOutputBufferList(
    _ inCodec: AudioCodec,
    _ ioBufferList: UnsafeMutablePointer<AudioBufferList>,
    _ ioNumberPackets: UnsafeMutablePointer<UInt32>,
    _ outPacketDescription: UnsafeMutablePointer<AudioStreamPacketDescription>?,
    _ outStatus: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    typealias Function = @convention(c) (
        UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer?, UnsafeMutableRawPointer,
        
    ) -> OSStatus
    guard let (function, this) = plugIn(inCodec)?.method(Int(kAudioCodecProduceOutputBufferListSelect), as: Function.self) else { return unimpErr }
    return function(this, ioBufferList, ioNumberPackets, outPacketDescription, outStatus)
}

/// Takes output a codec has made, and whether there's more.
@discardableResult
public func AudioCodecProduceOutputPackets(
    _ inCodec: AudioCodec,
    _ outOutputData: UnsafeMutableRawPointer,
    _ ioOutputDataByteSize: UnsafeMutablePointer<UInt32>,
    _ ioNumberPackets: UnsafeMutablePointer<UInt32>,
    _ outPacketDescription: UnsafeMutablePointer<AudioStreamPacketDescription>?,
    _ outStatus: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    typealias Function = @convention(c) (
        UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer?,
        UnsafeMutableRawPointer
    ) -> OSStatus
    guard let (function, this) = plugIn(inCodec)?.method(Int(kAudioCodecProduceOutputDataSelect), as: Function.self) else { return unimpErr }
    return function(this, outOutputData, ioOutputDataByteSize, ioNumberPackets, outPacketDescription, outStatus)
}

/// Drops what a codec holds.
@discardableResult
public func AudioCodecReset(_ inCodec: AudioCodec) -> OSStatus {
    plugIn(inCodec)?.call(Int(kAudioCodecResetSelect)) ?? unimpErr
}

/// Sets a codec's property.
@discardableResult
public func AudioCodecSetProperty(
    _ inCodec: AudioCodec,
    _ inPropertyID: AudioCodecPropertyID,
    _ inPropertyDataSize: UInt32,
    _ inPropertyData: UnsafeRawPointer
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32, UnsafeRawPointer) -> OSStatus
    guard let (function, this) = plugIn(inCodec)?.method(Int(kAudioCodecSetPropertySelect), as: Function.self) else { return unimpErr }
    return function(this, inPropertyID, inPropertyDataSize, inPropertyData)
}

/// Ends a codec's conversion, so that its formats can be set.
@discardableResult
public func AudioCodecUninitialize(_ inCodec: AudioCodec) -> OSStatus {
    plugIn(inCodec)?.call(Int(kAudioCodecUninitializeSelect)) ?? unimpErr
}
