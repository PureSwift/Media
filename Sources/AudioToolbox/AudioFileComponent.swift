import CoreAudioTypes
import CoreVideo
import Foundation

// A file component reads and writes a type of file: there are none here but
// those a process registers, as `AudioFile` has its own. Their functions
// are C's, found by selector, and one that isn't there is `unimpErr`.

/// What a C function that reads or writes a file calls, with a box that has
/// the Swift ones.
private final class FileCallbacks {
    let clientData: UnsafeMutableRawPointer
    let read: AudioFile_ReadProc
    let write: AudioFile_WriteProc
    let getSize: AudioFile_GetSizeProc
    let setSize: AudioFile_SetSizeProc

    init(_ clientData: UnsafeMutableRawPointer, _ read: @escaping AudioFile_ReadProc, _ write: @escaping AudioFile_WriteProc,
         _ getSize: @escaping AudioFile_GetSizeProc, _ setSize: @escaping AudioFile_SetSizeProc) {
        self.clientData = clientData
        self.read = read
        self.write = write
        self.getSize = getSize
        self.setSize = setSize
    }

    static func from(_ box: UnsafeMutableRawPointer) -> FileCallbacks { Unmanaged<FileCallbacks>.fromOpaque(box).takeUnretainedValue() }

    typealias Read = @convention(c) (UnsafeMutableRawPointer, Int64, UInt32, UnsafeMutableRawPointer, UnsafeMutablePointer<UInt32>) -> OSStatus
    typealias Write = @convention(c) (UnsafeMutableRawPointer, Int64, UInt32, UnsafeRawPointer, UnsafeMutablePointer<UInt32>) -> OSStatus
    typealias GetSize = @convention(c) (UnsafeMutableRawPointer) -> Int64
    typealias SetSize = @convention(c) (UnsafeMutableRawPointer, Int64) -> OSStatus

    static let readFunction: Read = { box, position, count, buffer, actual in
        let callbacks = from(box)
        return callbacks.read(callbacks.clientData, position, count, buffer, actual)
    }
    static let writeFunction: Write = { box, position, count, buffer, actual in
        let callbacks = from(box)
        return callbacks.write(callbacks.clientData, position, count, buffer, actual)
    }
    static let getSizeFunction: GetSize = { box in
        let callbacks = from(box)
        return callbacks.getSize(callbacks.clientData)
    }
    static let setSizeFunction: SetSize = { box, size in
        let callbacks = from(box)
        return callbacks.setSize(callbacks.clientData, size)
    }
}

/// Closes the file a component has open.
@discardableResult
public func AudioFileComponentCloseFile(_ inComponent: AudioFileComponent) -> OSStatus {
    plugIn(inComponent)?.call(kAudioFileCloseSelect) ?? unimpErr
}

/// How many chunks of data with an ID the file has.
@discardableResult
public func AudioFileComponentCountUserData(
    _ inComponent: AudioFileComponent,
    _ inUserDataID: UInt32,
    _ outNumberItems: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UnsafeMutableRawPointer) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileCountUserDataSelect, as: Function.self) else { return unimpErr }
    return function(this, inUserDataID, outNumberItems)
}

/// Makes a file of the component's type.
@discardableResult
public func AudioFileComponentCreateURL(
    _ inComponent: AudioFileComponent,
    _ inFileRef: CFURL,
    _ inFormat: UnsafePointer<AudioStreamBasicDescription>,
    _ inFlags: UInt32
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeRawPointer, UInt32) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileCreateURLSelect, as: Function.self) else { return unimpErr }
    return function(this, Unmanaged.passUnretained(inFileRef).toOpaque(), inFormat, inFlags)
}

/// Whether a file extension is one of the component's.
@discardableResult
public func AudioFileComponentExtensionIsThisFormat(
    _ inComponent: AudioFileComponent,
    _ inExtension: CFString,
    _ outResult: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileExtensionIsThisFormatSelect, as: Function.self) else { return unimpErr }
    return function(this, Unmanaged.passUnretained(inExtension).toOpaque(), outResult)
}

/// Whether the start of a file is one of the component's.
@discardableResult
public func AudioFileComponentFileDataIsThisFormat(
    _ inComponent: AudioFileComponent,
    _ inDataByteSize: UInt32,
    _ inData: UnsafeRawPointer,
    _ outResult: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UnsafeRawPointer, UnsafeMutableRawPointer) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileFileDataIsThisFormatSelect, as: Function.self) else { return unimpErr }
    return function(this, inDataByteSize, inData, outResult)
}

/// What the component says of its type of file.
@discardableResult
public func AudioFileComponentGetGlobalInfo(
    _ inComponent: AudioFileComponent,
    _ inPropertyID: AudioFileComponentPropertyID,
    _ inSpecifierSize: UInt32,
    _ inSpecifier: UnsafeRawPointer?,
    _ ioPropertyDataSize: UnsafeMutablePointer<UInt32>,
    _ outPropertyData: UnsafeMutableRawPointer
) -> OSStatus {
    typealias Function = @convention(c) (
        UnsafeMutableRawPointer, UInt32, UInt32, UnsafeRawPointer?, UnsafeMutableRawPointer,
        UnsafeMutableRawPointer
    ) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileGetGlobalInfoSelect, as: Function.self) else { return unimpErr }
    return function(this, inPropertyID, inSpecifierSize, inSpecifier, ioPropertyDataSize, outPropertyData)
}

/// The bytes it takes to say it.
@discardableResult
public func AudioFileComponentGetGlobalInfoSize(
    _ inComponent: AudioFileComponent,
    _ inPropertyID: AudioFileComponentPropertyID,
    _ inSpecifierSize: UInt32,
    _ inSpecifier: UnsafeRawPointer?,
    _ outPropertySize: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32, UnsafeRawPointer?, UnsafeMutableRawPointer) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileGetGlobalInfoSizeSelect, as: Function.self) else { return unimpErr }
    return function(this, inPropertyID, inSpecifierSize, inSpecifier, outPropertySize)
}

/// A property of the open file.
@discardableResult
public func AudioFileComponentGetProperty(
    _ inComponent: AudioFileComponent,
    _ inPropertyID: AudioFileComponentPropertyID,
    _ ioPropertyDataSize: UnsafeMutablePointer<UInt32>,
    _ outPropertyData: UnsafeMutableRawPointer
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UnsafeMutableRawPointer, UnsafeMutableRawPointer) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileGetPropertySelect, as: Function.self) else { return unimpErr }
    return function(this, inPropertyID, ioPropertyDataSize, outPropertyData)
}

/// The bytes a property takes, and whether it can be set.
@discardableResult
public func AudioFileComponentGetPropertyInfo(
    _ inComponent: AudioFileComponent,
    _ inPropertyID: AudioFileComponentPropertyID,
    _ outPropertySize: UnsafeMutablePointer<UInt32>?,
    _ outWritable: UnsafeMutablePointer<UInt32>?
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UnsafeMutableRawPointer?, UnsafeMutableRawPointer?) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileGetPropertyInfoSelect, as: Function.self) else { return unimpErr }
    return function(this, inPropertyID, outPropertySize, outWritable)
}

/// A chunk of data.
@discardableResult
public func AudioFileComponentGetUserData(
    _ inComponent: AudioFileComponent,
    _ inUserDataID: UInt32,
    _ inIndex: UInt32,
    _ ioUserDataSize: UnsafeMutablePointer<UInt32>,
    _ outUserData: UnsafeMutableRawPointer
) -> OSStatus {
    typealias Function = @convention(c) (
        UnsafeMutableRawPointer, UInt32, UInt32, UnsafeMutableRawPointer, UnsafeMutableRawPointer,
        
    ) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileGetUserDataSelect, as: Function.self) else { return unimpErr }
    return function(this, inUserDataID, inIndex, ioUserDataSize, outUserData)
}

/// A chunk of data, from a place in it.
@discardableResult
public func AudioFileComponentGetUserDataAtOffset(
    _ inComponent: AudioFileComponent,
    _ inUserDataID: UInt32,
    _ inIndex: UInt32,
    _ inOffset: Int64,
    _ ioUserDataSize: UnsafeMutablePointer<UInt32>,
    _ outUserData: UnsafeMutableRawPointer
) -> OSStatus {
    typealias Function = @convention(c) (
        UnsafeMutableRawPointer, UInt32, UInt32, Int64, UnsafeMutableRawPointer,
        UnsafeMutableRawPointer
    ) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileGetUserDataAtOffsetSelect, as: Function.self) else { return unimpErr }
    return function(this, inUserDataID, inIndex, inOffset, ioUserDataSize, outUserData)
}

/// The bytes in a chunk of data.
@discardableResult
public func AudioFileComponentGetUserDataSize(
    _ inComponent: AudioFileComponent,
    _ inUserDataID: UInt32,
    _ inIndex: UInt32,
    _ outUserDataSize: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32, UnsafeMutableRawPointer) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileGetUserDataSizeSelect, as: Function.self) else { return unimpErr }
    return function(this, inUserDataID, inIndex, outUserDataSize)
}

/// The bytes in a chunk of data, of any length.
@discardableResult
public func AudioFileComponentGetUserDataSize64(
    _ inComponent: AudioFileComponent,
    _ inUserDataID: UInt32,
    _ inIndex: UInt32,
    _ outUserDataSize: UnsafeMutablePointer<UInt64>
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32, UnsafeMutableRawPointer) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileGetUserDataSize64Select, as: Function.self) else { return unimpErr }
    return function(this, inUserDataID, inIndex, outUserDataSize)
}

/// Makes a file that's read and written through functions.
@discardableResult
public func AudioFileComponentInitializeWithCallbacks(
    _ inComponent: AudioFileComponent,
    _ inClientData: UnsafeMutableRawPointer,
    _ inReadFunc: @escaping AudioFile_ReadProc,
    _ inWriteFunc: @escaping AudioFile_WriteProc,
    _ inGetSizeFunc: @escaping AudioFile_GetSizeProc,
    _ inSetSizeFunc: @escaping AudioFile_SetSizeProc,
    _ inFileType: UInt32,
    _ inFormat: UnsafePointer<AudioStreamBasicDescription>,
    _ inFlags: UInt32
) -> OSStatus {
    typealias Function = @convention(c) (
        UnsafeMutableRawPointer, UnsafeMutableRawPointer, FileCallbacks.Read, FileCallbacks.Write, FileCallbacks.GetSize,
        FileCallbacks.SetSize, UInt32, UnsafeRawPointer, UInt32
    ) -> OSStatus
    guard let plugIn = plugIn(inComponent),
          let (function, this) = plugIn.method(kAudioFileInitializeWithCallbacksSelect, as: Function.self) else { return unimpErr }
    let callbacks = FileCallbacks(inClientData, inReadFunc, inWriteFunc, inGetSizeFunc, inSetSizeFunc)
    plugIn.keep(callbacks)
    return function(this, Unmanaged.passUnretained(callbacks).toOpaque(), FileCallbacks.readFunction, FileCallbacks.writeFunction,
                    FileCallbacks.getSizeFunction, FileCallbacks.setSizeFunction, inFileType, inFormat, inFlags)
}

/// Opens a file.
@discardableResult
public func AudioFileComponentOpenURL(
    _ inComponent: AudioFileComponent,
    _ inFileRef: CFURL,
    _ inPermissions: Int8,
    _ inFileDescriptor: Int32
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer, Int8, Int32) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileOpenURLSelect, as: Function.self) else { return unimpErr }
    return function(this, Unmanaged.passUnretained(inFileRef).toOpaque(), inPermissions, inFileDescriptor)
}

/// Opens a file that's read and written through functions.
@discardableResult
public func AudioFileComponentOpenWithCallbacks(
    _ inComponent: AudioFileComponent,
    _ inClientData: UnsafeMutableRawPointer,
    _ inReadFunc: @escaping AudioFile_ReadProc,
    _ inWriteFunc: @escaping AudioFile_WriteProc,
    _ inGetSizeFunc: @escaping AudioFile_GetSizeProc,
    _ inSetSizeFunc: @escaping AudioFile_SetSizeProc
) -> OSStatus {
    typealias Function = @convention(c) (
        UnsafeMutableRawPointer, UnsafeMutableRawPointer, FileCallbacks.Read, FileCallbacks.Write, FileCallbacks.GetSize,
        FileCallbacks.SetSize
    ) -> OSStatus
    guard let plugIn = plugIn(inComponent),
          let (function, this) = plugIn.method(kAudioFileOpenWithCallbacksSelect, as: Function.self) else { return unimpErr }
    let callbacks = FileCallbacks(inClientData, inReadFunc, inWriteFunc, inGetSizeFunc, inSetSizeFunc)
    plugIn.keep(callbacks)
    return function(this, Unmanaged.passUnretained(callbacks).toOpaque(), FileCallbacks.readFunction, FileCallbacks.writeFunction,
                    FileCallbacks.getSizeFunction, FileCallbacks.setSizeFunction)
}

/// Puts the file's data in order.
@discardableResult
public func AudioFileComponentOptimize(_ inComponent: AudioFileComponent) -> OSStatus {
    plugIn(inComponent)?.call(kAudioFileOptimizeSelect) ?? unimpErr
}

/// Reads bytes of audio.
@discardableResult
public func AudioFileComponentReadBytes(
    _ inComponent: AudioFileComponent,
    _ inUseCache: Bool,
    _ inStartingByte: Int64,
    _ ioNumBytes: UnsafeMutablePointer<UInt32>,
    _ outBuffer: UnsafeMutableRawPointer
) -> OSStatus {
    typealias Function = @convention(c) (
        UnsafeMutableRawPointer, UInt8, Int64, UnsafeMutableRawPointer, UnsafeMutableRawPointer,
        
    ) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileReadBytesSelect, as: Function.self) else { return unimpErr }
    return function(this, inUseCache ? 1 : 0, inStartingByte, ioNumBytes, outBuffer)
}

/// Reads packets that fit the bytes there are.
@discardableResult
public func AudioFileComponentReadPacketData(
    _ inComponent: AudioFileComponent,
    _ inUseCache: Bool,
    _ ioNumBytes: UnsafeMutablePointer<UInt32>,
    _ outPacketDescriptions: UnsafeMutablePointer<AudioStreamPacketDescription>?,
    _ inStartingPacket: Int64,
    _ ioNumPackets: UnsafeMutablePointer<UInt32>,
    _ outBuffer: UnsafeMutableRawPointer
) -> OSStatus {
    typealias Function = @convention(c) (
        UnsafeMutableRawPointer, UInt8, UnsafeMutableRawPointer, UnsafeMutableRawPointer?, Int64,
        UnsafeMutableRawPointer, UnsafeMutableRawPointer
    ) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileReadPacketDataSelect, as: Function.self) else { return unimpErr }
    return function(this, inUseCache ? 1 : 0, ioNumBytes, outPacketDescriptions, inStartingPacket, ioNumPackets, outBuffer)
}

/// Reads packets.
@discardableResult
public func AudioFileComponentReadPackets(
    _ inComponent: AudioFileComponent,
    _ inUseCache: Bool,
    _ outNumBytes: UnsafeMutablePointer<UInt32>,
    _ outPacketDescriptions: UnsafeMutablePointer<AudioStreamPacketDescription>?,
    _ inStartingPacket: Int64,
    _ ioNumPackets: UnsafeMutablePointer<UInt32>,
    _ outBuffer: UnsafeMutableRawPointer
) -> OSStatus {
    typealias Function = @convention(c) (
        UnsafeMutableRawPointer, UInt8, UnsafeMutableRawPointer, UnsafeMutableRawPointer?, Int64,
        UnsafeMutableRawPointer, UnsafeMutableRawPointer
    ) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileReadPacketsSelect, as: Function.self) else { return unimpErr }
    return function(this, inUseCache ? 1 : 0, outNumBytes, outPacketDescriptions, inStartingPacket, ioNumPackets, outBuffer)
}

/// Takes a chunk of data out.
@discardableResult
public func AudioFileComponentRemoveUserData(_ inComponent: AudioFileComponent, _ inUserDataID: UInt32, _ inIndex: UInt32) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileRemoveUserDataSelect, as: Function.self) else { return unimpErr }
    return function(this, inUserDataID, inIndex)
}

/// Sets a property of the open file.
@discardableResult
public func AudioFileComponentSetProperty(
    _ inComponent: AudioFileComponent,
    _ inPropertyID: AudioFileComponentPropertyID,
    _ inPropertyDataSize: UInt32,
    _ inPropertyData: UnsafeRawPointer
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32, UnsafeRawPointer) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileSetPropertySelect, as: Function.self) else { return unimpErr }
    return function(this, inPropertyID, inPropertyDataSize, inPropertyData)
}

/// Puts a chunk of data in.
@discardableResult
public func AudioFileComponentSetUserData(
    _ inComponent: AudioFileComponent,
    _ inUserDataID: UInt32,
    _ inIndex: UInt32,
    _ inUserDataSize: UInt32,
    _ inUserData: UnsafeRawPointer
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt32, UInt32, UInt32, UnsafeRawPointer) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileSetUserDataSelect, as: Function.self) else { return unimpErr }
    return function(this, inUserDataID, inIndex, inUserDataSize, inUserData)
}

/// Writes bytes of audio.
@discardableResult
public func AudioFileComponentWriteBytes(
    _ inComponent: AudioFileComponent,
    _ inUseCache: Bool,
    _ inStartingByte: Int64,
    _ ioNumBytes: UnsafeMutablePointer<UInt32>,
    _ inBuffer: UnsafeRawPointer
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UInt8, Int64, UnsafeMutableRawPointer, UnsafeRawPointer) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileWriteBytesSelect, as: Function.self) else { return unimpErr }
    return function(this, inUseCache ? 1 : 0, inStartingByte, ioNumBytes, inBuffer)
}

/// Writes packets.
@discardableResult
public func AudioFileComponentWritePackets(
    _ inComponent: AudioFileComponent,
    _ inUseCache: Bool,
    _ inNumBytes: UInt32,
    _ inPacketDescriptions: UnsafePointer<AudioStreamPacketDescription>?,
    _ inStartingPacket: Int64,
    _ ioNumPackets: UnsafeMutablePointer<UInt32>,
    _ inBuffer: UnsafeRawPointer
) -> OSStatus {
    typealias Function = @convention(c) (
        UnsafeMutableRawPointer, UInt8, UInt32, UnsafeRawPointer?, Int64,
        UnsafeMutableRawPointer, UnsafeRawPointer
    ) -> OSStatus
    guard let (function, this) = plugIn(inComponent)?.method(kAudioFileWritePacketsSelect, as: Function.self) else { return unimpErr }
    return function(this, inUseCache ? 1 : 0, inNumBytes, inPacketDescriptions, inStartingPacket, ioNumPackets, inBuffer)
}

// MARK: - Legacy file references

/// FSRef storage belongs to the calling Carbon runtime. File components
/// receive it unchanged without requiring Carbon types in this module.
@discardableResult
public func AudioFileComponentCreate(
    _ component: AudioFileComponent, _ parent: UnsafeRawPointer, _ name: CFString,
    _ format: UnsafePointer<AudioStreamBasicDescription>, _ flags: UInt32, _ result: UnsafeMutableRawPointer
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeRawPointer,
                                         UnsafeRawPointer, UInt32, UnsafeMutableRawPointer) -> OSStatus
    guard let (function, context) = plugIn(component)?.method(kAudioFileCreateSelect, as: Function.self) else { return unimpErr }
    return withExtendedLifetime(name) {
        function(context, parent, Unmanaged.passUnretained(name).toOpaque(), format, flags, result)
    }
}

@discardableResult
public func AudioFileComponentInitialize(
    _ component: AudioFileComponent, _ file: UnsafeRawPointer,
    _ format: UnsafePointer<AudioStreamBasicDescription>, _ flags: UInt32
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, UnsafeRawPointer, UInt32) -> OSStatus
    guard let (function, context) = plugIn(component)?.method(kAudioFileInitializeSelect, as: Function.self) else { return unimpErr }
    return function(context, file, format, flags)
}

@discardableResult
public func AudioFileComponentOpenFile(
    _ component: AudioFileComponent, _ file: UnsafeRawPointer, _ permissions: Int8, _ reference: Int16
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UnsafeRawPointer, Int8, Int16) -> OSStatus
    guard let (function, context) = plugIn(component)?.method(kAudioFileOpenSelect, as: Function.self) else { return unimpErr }
    return function(context, file, permissions, reference)
}

@discardableResult
public func AudioFileComponentFileIsThisFormat(
    _ component: AudioFileComponent, _ reference: Int16, _ result: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, Int16, UnsafeMutablePointer<UInt32>) -> OSStatus
    guard let (function, context) = plugIn(component)?.method(kAudioFileFileIsThisFormatSelect, as: Function.self) else {
        return unimpErr
    }
    return function(context, reference, result)
}

/// Format probes borrow the supplied callbacks only for the synchronous query.
@discardableResult
public func AudioFileComponentDataIsThisFormat(
    _ component: AudioFileComponent, _ client: UnsafeMutableRawPointer?,
    _ read: AudioFile_ReadProc?, _ write: AudioFile_WriteProc?,
    _ size: AudioFile_GetSizeProc?, _ resize: AudioFile_SetSizeProc?,
    _ result: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    typealias Function = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?, FileCallbacks.Read?,
        FileCallbacks.Write?, FileCallbacks.GetSize?, FileCallbacks.SetSize?, UnsafeMutablePointer<UInt32>) -> OSStatus
    guard let (function, context) = plugIn(component)?.method(kAudioFileDataIsThisFormatSelect, as: Function.self) else {
        return unimpErr
    }
    if read == nil && write == nil && size == nil && resize == nil {
        return function(context, client, nil, nil, nil, nil, result)
    }
    guard let client else { return kAudio_ParamError }
    let callbacks = FileCallbacks(client, read ?? { _, _, _, _, _ in unimpErr },
        write ?? { _, _, _, _, _ in unimpErr }, size ?? { _ in 0 }, resize ?? { _, _ in unimpErr })
    return withExtendedLifetime(callbacks) {
        function(context, Unmanaged.passUnretained(callbacks).toOpaque(),
                 read == nil ? nil : FileCallbacks.readFunction, write == nil ? nil : FileCallbacks.writeFunction,
                 size == nil ? nil : FileCallbacks.getSizeFunction, resize == nil ? nil : FileCallbacks.setSizeFunction, result)
    }
}

/// Foreign file components use their own CF objects, FSRefs and callbacks.
/// The host calls this method with the matching AudioFileComponent C signature
/// while it owns the instance. The method and context expire on disposal.
@_spi(CAudioComponent)
public func AudioFileComponentMethod(
    _ component: AudioFileComponent, _ selector: Int16
) -> (AudioComponentMethod, UnsafeMutableRawPointer)? {
    guard (kAudioFileCreateSelect...kAudioFileGetUserDataAtOffsetSelect).contains(Int(selector)),
          let instance = plugIn(component), instance.hasExternalMethodContext else { return nil }
    return instance.method(Int(selector), as: AudioComponentMethod.self)
}
