import CoreAudioTypes
import CoreVideo
import Foundation

/// A type of audio file, and what it's called.
private struct FileType {

    let id: AudioFileTypeID
    let name: String
    let extensions: [String]
    let types: [String]
    let mimeTypes: [String]
    /// What it holds, of what's read and written here.
    let formats: [AudioFormatID]

    /// Those read here, in order of their codes, as Apple's are.
    static let all: [FileType] = [
        FileType(id: kAudioFileAIFCType, name: "AIFC", extensions: ["aifc", "aiff", "aif"], types: ["public.aifc-audio"],
                 mimeTypes: ["audio/aiff", "audio/x-aiff"], formats: [kAudioFormatLinearPCM]),
        FileType(id: kAudioFileAIFFType, name: "AIFF", extensions: ["aiff", "aif"], types: ["public.aiff-audio"],
                 mimeTypes: ["audio/aiff", "audio/x-aiff"], formats: [kAudioFormatLinearPCM]),
        FileType(id: kAudioFileMP2Type, name: "MPEG Layer 2", extensions: ["mp2", "mpeg", "mpa", "m1a", "m2a"], types: ["public.mp2"],
                 mimeTypes: ["audio/mpeg", "audio/x-mpeg", "audio/mpg", "audio/x-mpg", "audio/mpa"], formats: [kAudioFormatMPEGLayer2]),
        FileType(id: kAudioFileMP3Type, name: "MPEG Layer 3", extensions: ["mp3", "mpeg", "mpa", "m1a", "m2a"], types: ["public.mp3"],
                 mimeTypes: ["audio/mp3", "audio/x-mp3", "audio/x-mpeg3", "audio/x-mpeg", "audio/mpeg", "audio/mpeg3", "audio/mpg",
                             "audio/x-mpg", "audio/mpa"], formats: [kAudioFormatMPEGLayer3]),
        FileType(id: fourCharacterCode("Oggf"), name: "Ogg", extensions: ["opus", "ogg", "oga"], types: ["org.xiph.ogg-audio"],
                 mimeTypes: ["audio/ogg"], formats: [kAudioFormatOpus, kAudioFormatFLAC]),
        FileType(id: kAudioFileWAVEType, name: "WAVE", extensions: ["wav"], types: ["com.microsoft.waveform-audio"],
                 mimeTypes: ["audio/wav", "audio/wave", "audio/x-wav", "audio/vnd.wave"], formats: [kAudioFormatLinearPCM]),
        FileType(id: kAudioFileAC3Type, name: "AC3", extensions: ["ac3"], types: ["public.ac3-audio"],
                 mimeTypes: ["audio/ac3", "audio/x-ac3"], formats: [kAudioFormatAC3]),
        FileType(id: kAudioFileAAC_ADTSType, name: "AAC ADTS", extensions: ["aac", "adts"], types: ["public.aac-audio"],
                 mimeTypes: ["audio/aac", "audio/x-aac"], formats: [kAudioFormatMPEG4AAC]),
        FileType(id: kAudioFileCAFType, name: "CAF", extensions: ["caf", "caff"], types: ["com.apple.coreaudio-format"],
                 mimeTypes: ["audio/x-caf"],
                 formats: [kAudioFormatMPEGLayer2, kAudioFormatMPEGLayer3, kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatAC3,
                           kAudioFormatAppleLossless, kAudioFormatALaw, kAudioFormatEnhancedAC3, kAudioFormatFLAC, kAudioFormatLinearPCM,
                           kAudioFormatOpus, kAudioFormatULaw]),
        FileType(id: fourCharacterCode("ec-3"), name: "EC3", extensions: ["ec3", "eac3"], types: ["public.enhanced-ac3-audio"],
                 mimeTypes: ["audio/eac3", "audio/x-eac3"], formats: [kAudioFormatEnhancedAC3]),
        FileType(id: kAudioFileFLACType, name: "FLAC", extensions: ["flac"], types: ["org.xiph.flac"],
                 mimeTypes: ["audio/flac"], formats: [kAudioFormatFLAC]),
        FileType(id: kAudioFileM4AType, name: "Apple MPEG-4 Audio", extensions: ["m4a", "m4r"],
                 types: ["public.mpeg-4-audio", "com.apple.m4a-audio", "com.apple.mpeg-4-ringtone"],
                 mimeTypes: ["audio/x-m4a", "audio/x-m4r"], formats: [kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatAppleLossless]),
        FileType(id: kAudioFileM4BType, name: "Apple MPEG-4 AudioBooks", extensions: ["m4b"], types: ["public.mpeg-4-audiobooks"],
                 mimeTypes: ["audio/x-m4b"], formats: [kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatAppleLossless]),
        FileType(id: kAudioFileMPEG4Type, name: "MPEG-4 Audio", extensions: ["mp4", "mpg4"], types: ["public.mpeg-4"],
                 mimeTypes: ["audio/mp4"], formats: [kAudioFormatMPEG4AAC, kAudioFormatMPEG4AAC_HE, kAudioFormatAppleLossless]),
    ]

    var isWritable: Bool {
        [kAudioFileWAVEType, kAudioFileAIFFType, kAudioFileAIFCType, kAudioFileCAFType, kAudioFileM4AType, kAudioFileM4BType,
         kAudioFileMPEG4Type].contains(id)
    }

    /// The kinds of `format` it holds, with no rate or channels given.
    func descriptions(_ format: AudioFormatID) -> [AudioStreamBasicDescription]? {
        guard formats.contains(format) else { return nil }
        guard format == kAudioFormatLinearPCM else {
            var description = AudioStreamBasicDescription()
            description.mFormatID = format
            return [description]
        }
        let kinds: [(bits: UInt32, float: Bool)] = [(8, false), (16, false), (24, false), (32, false), (32, true), (64, true)]
        return [true, false].flatMap { big in
            kinds.compactMap { bits, float -> AudioStreamBasicDescription? in
                // A byte has no order: it's given once, as a container has it.
                if bits == 8, id == kAudioFileCAFType, !big { return nil }
                let kind = AudioStreamBasicDescription.linearPCM(rate: 48000, channels: 1, bits: bits, float: float,
                                                                 signed: bits > 8 || id != kAudioFileWAVEType,
                                                                 bigEndian: big && !(bits == 8 && id == kAudioFileWAVEType))
                if bits == 8, id == kAudioFileWAVEType, !big { return nil }
                guard AudioFile.check(id, kind) == noErr, float || kind.isBigEndian == big || bits == 8 else { return nil }
                var description = AudioStreamBasicDescription()
                description.mFormatID = format
                description.mFormatFlags = kind.mFormatFlags
                description.mBitsPerChannel = bits
                return description
            }
        }
    }
}

/// A property's bytes, or why there are none. An object in them is given to
/// whoever asked.
private func globalInfo(_ id: AudioFilePropertyID, _ specifier: UnsafeRawBufferPointer) -> (OSStatus, [UInt8]) {
    func codes(_ codes: [UInt32]) -> (OSStatus, [UInt8]) { (noErr, codes.flatMap { AudioQueue.bytes($0) }) }
    func object(_ object: AnyObject) -> (OSStatus, [UInt8]) {
        (noErr, AudioQueue.bytes(UInt(bitPattern: Unmanaged.passRetained(object).toOpaque())))
    }
    func type() -> (OSStatus, FileType?) {
        guard specifier.count == 4 else { return (kAudioFileBadPropertySizeError, nil) }
        let id = specifier.loadUnaligned(as: UInt32.self)
        guard let type = FileType.all.first(where: { $0.id == id }) else { return (kAudioFileUnsupportedFileTypeError, nil) }
        return (noErr, type)
    }
    func types(_ names: (FileType) -> [String]) -> (OSStatus, [UInt8]) {
        guard specifier.count == MemoryLayout<UnsafeRawPointer>.size, let object = specifier.loadUnaligned(as: UnsafeRawPointer?.self) else {
            return (kAudioFileBadPropertySizeError, [])
        }
        let name = (Unmanaged<CFString>.fromOpaque(object).takeUnretainedValue() as String).lowercased()
        return codes(FileType.all.filter { names($0).contains { $0.lowercased() == name } }.map(\.id))
    }
    func all(_ names: (FileType) -> [String]) -> (OSStatus, [UInt8]) {
        object(Array(Set(FileType.all.flatMap(names))).sorted() as NSArray)
    }
    switch id {
    case kAudioFileGlobalInfo_ReadableTypes: return codes(FileType.all.map(\.id))
    case kAudioFileGlobalInfo_WritableTypes: return codes(FileType.all.filter(\.isWritable).map(\.id))
    case kAudioFileGlobalInfo_AllExtensions: return all(\.extensions)
    case kAudioFileGlobalInfo_AllUTIs: return all(\.types)
    case kAudioFileGlobalInfo_AllMIMETypes: return all(\.mimeTypes)
    case kAudioFileGlobalInfo_TypesForExtension: return types(\.extensions)
    case kAudioFileGlobalInfo_TypesForUTI: return types(\.types)
    case kAudioFileGlobalInfo_TypesForMIMEType: return types(\.mimeTypes)
    case kAudioFileGlobalInfo_FileTypeName, kAudioFileGlobalInfo_ExtensionsForType, kAudioFileGlobalInfo_UTIsForType,
         kAudioFileGlobalInfo_MIMETypesForType, kAudioFileGlobalInfo_AvailableFormatIDs:
        let (status, type) = type()
        guard let type else { return (status, []) }
        return switch id {
        case kAudioFileGlobalInfo_FileTypeName: object(type.name as NSString)
        case kAudioFileGlobalInfo_ExtensionsForType: object(type.extensions as NSArray)
        case kAudioFileGlobalInfo_UTIsForType: object(type.types as NSArray)
        case kAudioFileGlobalInfo_MIMETypesForType: object(type.mimeTypes as NSArray)
        default: codes(type.formats)
        }
    case kAudioFileGlobalInfo_AvailableStreamDescriptionsForFormat:
        guard specifier.count == MemoryLayout<AudioFileTypeAndFormatID>.size else { return (kAudioFileBadPropertySizeError, []) }
        let asked = specifier.loadUnaligned(as: AudioFileTypeAndFormatID.self)
        guard let type = FileType.all.first(where: { $0.id == asked.mFileType }) else { return (kAudioFileUnsupportedFileTypeError, []) }
        guard let descriptions = type.descriptions(asked.mFormatID) else { return (kAudioFileUnsupportedDataFormatError, []) }
        return (noErr, descriptions.withUnsafeBytes { Array($0) })
    default:
        return (kAudioFileUnspecifiedError, [])
    }
}

/// The size of something about the types of audio file there are.
@discardableResult
public func AudioFileGetGlobalInfoSize(
    _ inPropertyID: AudioFilePropertyID,
    _ inSpecifierSize: UInt32,
    _ inSpecifier: UnsafeMutableRawPointer?,
    _ outDataSize: UnsafeMutablePointer<UInt32>
) -> OSStatus {
    let (status, bytes) = globalInfo(inPropertyID, UnsafeRawBufferPointer(start: inSpecifier, count: inSpecifier == nil ? 0 : Int(inSpecifierSize)))
    guard status == noErr else { return status }
    outDataSize.pointee = UInt32(bytes.count)
    // It's the object's size that was asked, not the object.
    if isObject(inPropertyID) {
        Unmanaged<AnyObject>.fromOpaque(bytes.withUnsafeBytes { $0.loadUnaligned(as: UnsafeRawPointer.self) }).release()
    }
    return noErr
}

/// Something about the types of audio file there are, such as their names
/// and which are for an extension. An object's the caller's to release.
@discardableResult
public func AudioFileGetGlobalInfo(
    _ inPropertyID: AudioFilePropertyID,
    _ inSpecifierSize: UInt32,
    _ inSpecifier: UnsafeMutableRawPointer?,
    _ ioDataSize: UnsafeMutablePointer<UInt32>,
    _ outPropertyData: UnsafeMutableRawPointer
) -> OSStatus {
    guard !isObject(inPropertyID) || ioDataSize.pointee >= 8 else { return kAudioFileBadPropertySizeError }
    let (status, bytes) = globalInfo(inPropertyID, UnsafeRawBufferPointer(start: inSpecifier, count: inSpecifier == nil ? 0 : Int(inSpecifierSize)))
    guard status == noErr else { return status }
    let count = min(Int(ioDataSize.pointee), bytes.count)
    if count > 0 { bytes.withUnsafeBytes { outPropertyData.copyMemory(from: $0.baseAddress!, byteCount: count) } }
    ioDataSize.pointee = UInt32(count)
    return noErr
}

private func isObject(_ id: AudioFilePropertyID) -> Bool {
    [kAudioFileGlobalInfo_AllExtensions, kAudioFileGlobalInfo_AllUTIs, kAudioFileGlobalInfo_AllMIMETypes, kAudioFileGlobalInfo_FileTypeName,
     kAudioFileGlobalInfo_ExtensionsForType, kAudioFileGlobalInfo_UTIsForType, kAudioFileGlobalInfo_MIMETypesForType].contains(id)
}
