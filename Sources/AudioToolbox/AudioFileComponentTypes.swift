// The types of Apple's AudioFileComponent.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public typealias AudioFileComponent = AudioComponentInstance

public typealias AudioFileComponentPropertyID = UInt32

public typealias ReadBytesFDF = @Sendable (UnsafeMutableRawPointer, DarwinBoolean, Int64, UnsafeMutablePointer<UInt32>, UnsafeMutableRawPointer) -> OSStatus

public typealias WriteBytesFDF = @Sendable (UnsafeMutableRawPointer, DarwinBoolean, Int64, UnsafeMutablePointer<UInt32>, UnsafeRawPointer) -> OSStatus

public typealias ReadPacketsFDF = @Sendable (UnsafeMutableRawPointer, DarwinBoolean, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<AudioStreamPacketDescription>?, Int64, UnsafeMutablePointer<UInt32>, UnsafeMutableRawPointer) -> OSStatus

public typealias ReadPacketDataFDF = @Sendable (UnsafeMutableRawPointer, DarwinBoolean, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<AudioStreamPacketDescription>?, Int64, UnsafeMutablePointer<UInt32>, UnsafeMutableRawPointer) -> OSStatus

public typealias WritePacketsFDF = @Sendable (UnsafeMutableRawPointer, DarwinBoolean, UInt32, UnsafePointer<AudioStreamPacketDescription>?, Int64, UnsafeMutablePointer<UInt32>, UnsafeRawPointer) -> OSStatus

public typealias GetPropertyInfoFDF = @Sendable (UnsafeMutableRawPointer, AudioFilePropertyID, UnsafeMutablePointer<UInt32>?, UnsafeMutablePointer<UInt32>?) -> OSStatus

public typealias GetPropertyFDF = @Sendable (UnsafeMutableRawPointer, AudioFilePropertyID, UnsafeMutablePointer<UInt32>, UnsafeMutableRawPointer) -> OSStatus

public typealias SetPropertyFDF = @Sendable (UnsafeMutableRawPointer, AudioFilePropertyID, UInt32, UnsafeRawPointer) -> OSStatus

public typealias CountUserDataFDF = @Sendable (UnsafeMutableRawPointer, UInt32, UnsafeMutablePointer<UInt32>) -> OSStatus

public typealias GetUserDataSizeFDF = @Sendable (UnsafeMutableRawPointer, UInt32, UInt32, UnsafeMutablePointer<UInt32>) -> OSStatus

public typealias GetUserDataFDF = @Sendable (UnsafeMutableRawPointer, UInt32, UInt32, UnsafeMutablePointer<UInt32>, UnsafeMutableRawPointer) -> OSStatus

public typealias SetUserDataFDF = @Sendable (UnsafeMutableRawPointer, UInt32, UInt32, UInt32, UnsafeRawPointer) -> OSStatus

public typealias AudioFileComponentCreateURLProc = @Sendable (UnsafeMutableRawPointer, CFURL, UnsafePointer<AudioStreamBasicDescription>, UInt32) -> OSStatus

public typealias AudioFileComponentOpenURLProc = @Sendable (UnsafeMutableRawPointer, CFURL, Int8, Int32) -> OSStatus

public typealias AudioFileComponentOpenWithCallbacksProc = @Sendable (UnsafeMutableRawPointer, UnsafeMutableRawPointer, AudioFile_ReadProc, AudioFile_WriteProc, AudioFile_GetSizeProc, AudioFile_SetSizeProc) -> OSStatus

public typealias AudioFileComponentInitializeWithCallbacksProc = @Sendable (UnsafeMutableRawPointer, UnsafeMutableRawPointer, AudioFile_ReadProc, AudioFile_WriteProc, AudioFile_GetSizeProc, AudioFile_SetSizeProc, UInt32, UnsafePointer<AudioStreamBasicDescription>, UInt32) -> OSStatus

public typealias AudioFileComponentCloseProc = @Sendable (UnsafeMutableRawPointer) -> OSStatus

public typealias AudioFileComponentOptimizeProc = @Sendable (UnsafeMutableRawPointer) -> OSStatus

public typealias AudioFileComponentReadBytesProc = @Sendable (UnsafeMutableRawPointer, DarwinBoolean, Int64, UnsafeMutablePointer<UInt32>, UnsafeMutableRawPointer) -> OSStatus

public typealias AudioFileComponentWriteBytesProc = @Sendable (UnsafeMutableRawPointer, DarwinBoolean, Int64, UnsafeMutablePointer<UInt32>, UnsafeRawPointer) -> OSStatus

public typealias AudioFileComponentReadPacketsProc = @Sendable (UnsafeMutableRawPointer, DarwinBoolean, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<AudioStreamPacketDescription>?, Int64, UnsafeMutablePointer<UInt32>, UnsafeMutableRawPointer) -> OSStatus

public typealias AudioFileComponentReadPacketDataProc = @Sendable (UnsafeMutableRawPointer, DarwinBoolean, UnsafeMutablePointer<UInt32>, UnsafeMutablePointer<AudioStreamPacketDescription>?, Int64, UnsafeMutablePointer<UInt32>, UnsafeMutableRawPointer) -> OSStatus

public typealias AudioFileComponentWritePacketsProc = @Sendable (UnsafeMutableRawPointer, DarwinBoolean, UInt32, UnsafePointer<AudioStreamPacketDescription>?, Int64, UnsafeMutablePointer<UInt32>, UnsafeRawPointer) -> OSStatus

public typealias AudioFileComponentGetPropertyInfoProc = @Sendable (UnsafeMutableRawPointer, AudioFileComponentPropertyID, UnsafeMutablePointer<UInt32>?, UnsafeMutablePointer<UInt32>?) -> OSStatus

public typealias AudioFileComponentGetPropertyProc = @Sendable (UnsafeMutableRawPointer, AudioFileComponentPropertyID, UnsafeMutablePointer<UInt32>, UnsafeMutableRawPointer) -> OSStatus

public typealias AudioFileComponentSetPropertyProc = @Sendable (UnsafeMutableRawPointer, AudioFileComponentPropertyID, UInt32, UnsafeRawPointer) -> OSStatus

public typealias AudioFileComponentCountUserDataProc = @Sendable (UnsafeMutableRawPointer, UInt32, UnsafeMutablePointer<UInt32>) -> OSStatus

public typealias AudioFileComponentGetUserDataSizeProc = @Sendable (UnsafeMutableRawPointer, UInt32, UInt32, UnsafeMutablePointer<UInt32>) -> OSStatus

public typealias AudioFileComponentGetUserDataSize64Proc = @Sendable (UnsafeMutableRawPointer, UInt32, UInt32, UnsafeMutablePointer<UInt64>) -> OSStatus

public typealias AudioFileComponentGetUserDataProc = @Sendable (UnsafeMutableRawPointer, UInt32, UInt32, UnsafeMutablePointer<UInt32>, UnsafeMutableRawPointer) -> OSStatus

public typealias AudioFileComponentGetUserDataAtOffsetProc = @Sendable (UnsafeMutableRawPointer, UInt32, UInt32, Int64, UnsafeMutablePointer<UInt32>, UnsafeMutableRawPointer) -> OSStatus

public typealias AudioFileComponentSetUserDataProc = @Sendable (UnsafeMutableRawPointer, UInt32, UInt32, UInt32, UnsafeRawPointer) -> OSStatus

public typealias AudioFileComponentRemoveUserDataProc = @Sendable (UnsafeMutableRawPointer, UInt32, UInt32) -> OSStatus

public typealias AudioFileComponentExtensionIsThisFormatProc = @Sendable (UnsafeMutableRawPointer, CFString, UnsafeMutablePointer<UInt32>) -> OSStatus

public typealias AudioFileComponentFileDataIsThisFormatProc = @Sendable (UnsafeMutableRawPointer, UInt32, UnsafeRawPointer, UnsafeMutablePointer<UInt32>) -> OSStatus

public typealias AudioFileComponentGetGlobalInfoSizeProc = @Sendable (UnsafeMutableRawPointer, AudioFileComponentPropertyID, UInt32, UnsafeRawPointer?, UnsafeMutablePointer<UInt32>) -> OSStatus

public typealias AudioFileComponentGetGlobalInfoProc = @Sendable (UnsafeMutableRawPointer, AudioFileComponentPropertyID, UInt32, UnsafeRawPointer?, UnsafeMutablePointer<UInt32>, UnsafeMutableRawPointer) -> OSStatus
