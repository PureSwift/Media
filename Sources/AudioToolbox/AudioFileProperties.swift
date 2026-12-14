// The types, properties and results of audio files, as Apple names them.

/// An audio file, as C code holds it.
public typealias AudioFileID = OpaquePointer

/// A kind of audio file: `kAudioFileWAVEType`.
public typealias AudioFileTypeID = UInt32

public typealias AudioFilePropertyID = UInt32

/// What a file is opened for.
public enum AudioFilePermissions: Int8, Sendable {
    case readPermission = 1
    case writePermission = 2
    case readWritePermission = 3
}

/// How a file is made.
public struct AudioFileFlags: OptionSet, Hashable, Sendable {

    public var rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    /// Replaces a file that's there.
    public static let eraseFile = AudioFileFlags(rawValue: 1)

    /// Starts the audio where the header ends, not at a page.
    public static let dontPageAlignAudioData = AudioFileFlags(rawValue: 2)
}

/// How many of a file's frames are sound, and how many before and after
/// it are an encoder's.
public struct AudioFilePacketTableInfo: Hashable, Sendable {

    public var mNumberValidFrames: Int64

    public var mPrimingFrames: Int32

    public var mRemainderFrames: Int32

    public init() {
        self.init(mNumberValidFrames: 0, mPrimingFrames: 0, mRemainderFrames: 0)
    }

    public init(mNumberValidFrames: Int64, mPrimingFrames: Int32, mRemainderFrames: Int32) {
        self.mNumberValidFrames = mNumberValidFrames
        self.mPrimingFrames = mPrimingFrames
        self.mRemainderFrames = mRemainderFrames
    }
}

// MARK: Types

public let kAudioFileAIFFType: AudioFileTypeID = 0x4149_4646  // 'AIFF'
public let kAudioFileAIFCType: AudioFileTypeID = 0x4149_4643  // 'AIFC'
public let kAudioFileWAVEType: AudioFileTypeID = 0x5741_5645  // 'WAVE'
public let kAudioFileRF64Type: AudioFileTypeID = 0x5246_3634  // 'RF64'
public let kAudioFileWave64Type: AudioFileTypeID = 0x5736_3466  // 'W64f'
public let kAudioFileBW64Type: AudioFileTypeID = 0x4257_3634  // 'BW64'
public let kAudioFileSoundDesigner2Type: AudioFileTypeID = 0x5364_3266  // 'Sd2f'
public let kAudioFileNextType: AudioFileTypeID = 0x4E65_5854  // 'NeXT'
public let kAudioFileMP3Type: AudioFileTypeID = 0x4D50_4733  // 'MPG3'
public let kAudioFileMP2Type: AudioFileTypeID = 0x4D50_4732  // 'MPG2'
public let kAudioFileMP1Type: AudioFileTypeID = 0x4D50_4731  // 'MPG1'
public let kAudioFileAC3Type: AudioFileTypeID = 0x6163_2D33  // 'ac-3'
public let kAudioFileAAC_ADTSType: AudioFileTypeID = 0x6164_7473  // 'adts'
public let kAudioFileMPEG4Type: AudioFileTypeID = 0x6D70_3466  // 'mp4f'
public let kAudioFileM4AType: AudioFileTypeID = 0x6D34_6166  // 'm4af'
public let kAudioFileM4BType: AudioFileTypeID = 0x6D34_6266  // 'm4bf'
public let kAudioFileCAFType: AudioFileTypeID = 0x6361_6666  // 'caff'
public let kAudioFile3GPType: AudioFileTypeID = 0x3367_7070  // '3gpp'
public let kAudioFile3GP2Type: AudioFileTypeID = 0x3367_3270  // '3g2p'
public let kAudioFileAMRType: AudioFileTypeID = 0x616D_7266  // 'amrf'
public let kAudioFileFLACType: AudioFileTypeID = 0x666C_6163  // 'flac'
public let kAudioFileLATMInLOASType: AudioFileTypeID = 0x6C6F_6166  // 'loaf'

// MARK: Properties

public let kAudioFilePropertyFileFormat: AudioFilePropertyID = 0x6666_6D74  // 'ffmt'
public let kAudioFilePropertyDataFormat: AudioFilePropertyID = 0x6466_6D74  // 'dfmt'
public let kAudioFilePropertyIsOptimized: AudioFilePropertyID = 0x6F70_746D  // 'optm'
public let kAudioFilePropertyMagicCookieData: AudioFilePropertyID = 0x6D67_6963  // 'mgic'
public let kAudioFilePropertyAudioDataByteCount: AudioFilePropertyID = 0x6263_6E74  // 'bcnt'
public let kAudioFilePropertyAudioDataPacketCount: AudioFilePropertyID = 0x7063_6E74  // 'pcnt'
public let kAudioFilePropertyMaximumPacketSize: AudioFilePropertyID = 0x7073_7A65  // 'psze'
public let kAudioFilePropertyDataOffset: AudioFilePropertyID = 0x646F_6666  // 'doff'
public let kAudioFilePropertyChannelLayout: AudioFilePropertyID = 0x636D_6170  // 'cmap'
public let kAudioFilePropertyDeferSizeUpdates: AudioFilePropertyID = 0x6473_7A75  // 'dszu'
public let kAudioFilePropertyPacketSizeUpperBound: AudioFilePropertyID = 0x706B_7562  // 'pkub'
public let kAudioFilePropertyBitRate: AudioFilePropertyID = 0x6272_6174  // 'brat'
public let kAudioFilePropertyPacketTableInfo: AudioFilePropertyID = 0x706E_666F  // 'pnfo'
public let kAudioFilePropertyEstimatedDuration: AudioFilePropertyID = 0x6564_7572  // 'edur'

// MARK: Results

public let kAudioFileUnspecifiedError: OSStatus = 0x7768_743F  // 'wht?'
public let kAudioFileUnsupportedFileTypeError: OSStatus = 0x7479_703F  // 'typ?'
public let kAudioFileUnsupportedDataFormatError: OSStatus = 0x666D_743F  // 'fmt?'
public let kAudioFileUnsupportedPropertyError: OSStatus = 0x7074_793F  // 'pty?'
public let kAudioFileBadPropertySizeError: OSStatus = 0x2173_697A  // '!siz'
public let kAudioFilePermissionsError: OSStatus = 0x7072_6D3F  // 'prm?'
public let kAudioFileNotOptimizedError: OSStatus = 0x6F70_746D  // 'optm'
public let kAudioFileInvalidChunkError: OSStatus = 0x6368_6B3F  // 'chk?'
public let kAudioFileDoesNotAllow64BitDataSizeError: OSStatus = 0x6F66_663F  // 'off?'
public let kAudioFileInvalidPacketOffsetError: OSStatus = 0x7063_6B3F  // 'pck?'
public let kAudioFileInvalidPacketDependencyError: OSStatus = 0x6465_703F  // 'dep?'
public let kAudioFileInvalidFileError: OSStatus = 0x6474_613F  // 'dta?'
public let kAudioFileOperationNotSupportedError: OSStatus = 0x6F70_3F3F  // 'op??'
public let kAudioFileNotOpenError: OSStatus = -38
public let kAudioFileEndOfFileError: OSStatus = -39
public let kAudioFilePositionError: OSStatus = -40
public let kAudioFileFileNotFoundError: OSStatus = -43

// MARK: - Extended audio files

/// A file read and written as linear PCM of the caller's choosing, as C
/// code holds it.
public typealias ExtAudioFileRef = OpaquePointer

public typealias ExtAudioFilePropertyID = UInt32

public let kExtAudioFileProperty_FileDataFormat: ExtAudioFilePropertyID = 0x6666_6D74  // 'ffmt'
public let kExtAudioFileProperty_FileChannelLayout: ExtAudioFilePropertyID = 0x6663_6C6F  // 'fclo'
public let kExtAudioFileProperty_ClientDataFormat: ExtAudioFilePropertyID = 0x6366_6D74  // 'cfmt'
public let kExtAudioFileProperty_ClientChannelLayout: ExtAudioFilePropertyID = 0x6363_6C6F  // 'cclo'
public let kExtAudioFileProperty_CodecManufacturer: ExtAudioFilePropertyID = 0x636D_616E  // 'cman'
public let kExtAudioFileProperty_AudioConverter: ExtAudioFilePropertyID = 0x6163_6E76  // 'acnv'
public let kExtAudioFileProperty_AudioFile: ExtAudioFilePropertyID = 0x6166_696C  // 'afil'
public let kExtAudioFileProperty_FileMaxPacketSize: ExtAudioFilePropertyID = 0x666D_7073  // 'fmps'
public let kExtAudioFileProperty_ClientMaxPacketSize: ExtAudioFilePropertyID = 0x636D_7073  // 'cmps'
public let kExtAudioFileProperty_FileLengthFrames: ExtAudioFilePropertyID = 0x2366_726D  // '#frm'
public let kExtAudioFileProperty_ConverterConfig: ExtAudioFilePropertyID = 0x6163_6366  // 'accf'
public let kExtAudioFileProperty_IOBufferSizeBytes: ExtAudioFilePropertyID = 0x696F_6273  // 'iobs'
public let kExtAudioFileProperty_IOBuffer: ExtAudioFilePropertyID = 0x696F_6266  // 'iobf'
public let kExtAudioFileProperty_PacketTable: ExtAudioFilePropertyID = 0x7874_7069  // 'xpti'

public let kExtAudioFileError_InvalidProperty: OSStatus = -66561
public let kExtAudioFileError_InvalidPropertySize: OSStatus = -66562
public let kExtAudioFileError_NonPCMClientFormat: OSStatus = -66563
public let kExtAudioFileError_InvalidChannelMap: OSStatus = -66564
public let kExtAudioFileError_InvalidOperationOrder: OSStatus = -66565
public let kExtAudioFileError_InvalidDataFormat: OSStatus = -66566
public let kExtAudioFileError_MaxPacketSizeUnknown: OSStatus = -66567
public let kExtAudioFileError_InvalidSeek: OSStatus = -66568
public let kExtAudioFileError_AsyncWriteTooLarge: OSStatus = -66569
public let kExtAudioFileError_AsyncWriteBufferOverflow: OSStatus = -66570
