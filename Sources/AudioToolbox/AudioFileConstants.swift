// The constants of Apple's AudioFile.h, with its values.

public let kAudioFileLoopDirection_NoLooping: UInt32 = 0
public let kAudioFileLoopDirection_Forward: UInt32 = 1
public let kAudioFileLoopDirection_Backward: UInt32 = 3
public let kAudioFileLoopDirection_ForwardAndBackward: UInt32 = 2

public let kAudioFileMarkerType_Generic: UInt32 = 0

public let kAudioFilePropertyMarkerList: AudioFilePropertyID = 0x6D6B_6C73  // 'mkls'

public let kAudioFilePropertyRegionList: AudioFilePropertyID = 0x7267_6C73  // 'rgls'

public let kAudioFilePropertyFrameToPacket: AudioFilePropertyID = 0x6672_706B  // 'frpk'
public let kAudioFilePropertyPacketToFrame: AudioFilePropertyID = 0x706B_6672  // 'pkfr'

public let kAudioFilePropertyPacketRangeByteCountUpperBound: AudioFilePropertyID = 0x7072_7562  // 'prub'

public let kAudioFilePropertyPacketToRollDistance: AudioFilePropertyID = 0x706B_726C  // 'pkrl'
public let kAudioFilePropertyRestrictsRandomAccess: AudioFilePropertyID = 0x7272_6170  // 'rrap'

public let kAudioFilePropertyNextIndependentPacket: AudioFilePropertyID = 0x6E69_6E64  // 'nind'
public let kAudioFilePropertyPreviousIndependentPacket: AudioFilePropertyID = 0x7069_6E64  // 'pind'

public let kAudioFilePropertyPacketToDependencyInfo: AudioFilePropertyID = 0x706B_6470  // 'pkdp'

public let kAFInfoDictionary_Album: String = "album"
public let kAFInfoDictionary_ApproximateDurationInSeconds: String = "approximate duration in seconds"
public let kAFInfoDictionary_Artist: String = "artist"
public let kAFInfoDictionary_ChannelLayout: String = "channel layout"
public let kAFInfoDictionary_Comments: String = "comments"
public let kAFInfoDictionary_Composer: String = "composer"
public let kAFInfoDictionary_Copyright: String = "copyright"
public let kAFInfoDictionary_EncodingApplication: String = "encoding application"
public let kAFInfoDictionary_Genre: String = "genre"
public let kAFInfoDictionary_ISRC: String = "ISRC"
public let kAFInfoDictionary_KeySignature: String = "key signature"
public let kAFInfoDictionary_Lyricist: String = "lyricist"
public let kAFInfoDictionary_NominalBitRate: String = "nominal bit rate"
public let kAFInfoDictionary_RecordedDate: String = "recorded date"
public let kAFInfoDictionary_SourceBitDepth: String = "source bit depth"
public let kAFInfoDictionary_SourceEncoder: String = "source encoder"
public let kAFInfoDictionary_SubTitle: String = "subtitle"
public let kAFInfoDictionary_Tempo: String = "tempo"
public let kAFInfoDictionary_TimeSignature: String = "time signature"
public let kAFInfoDictionary_Title: String = "title"
public let kAFInfoDictionary_TrackNumber: String = "track number"
public let kAFInfoDictionary_Year: String = "year"

public let kAudioFilePropertyFormatList: AudioFilePropertyID = 0x666C_7374  // 'flst'

public let kAudioFilePropertyDataFormatName: AudioFilePropertyID = 0x666E_6D65  // 'fnme'

public let kAudioFilePropertyPacketToByte: AudioFilePropertyID = 0x706B_6279  // 'pkby'
public let kAudioFilePropertyByteToPacket: AudioFilePropertyID = 0x6279_706B  // 'bypk'
public let kAudioFilePropertyChunkIDs: AudioFilePropertyID = 0x6368_6964  // 'chid'
public let kAudioFilePropertyInfoDictionary: AudioFilePropertyID = 0x696E_666F  // 'info'

public let kAudioFilePropertyReserveDuration: AudioFilePropertyID = 0x7273_7276  // 'rsrv'

public let kAudioFilePropertyID3Tag: AudioFilePropertyID = 0x6964_3374  // 'id3t'
public let kAudioFilePropertyID3TagOffset: AudioFilePropertyID = 0x6964_336F  // 'id3o'
public let kAudioFilePropertySourceBitDepth: AudioFilePropertyID = 0x7362_7464  // 'sbtd'
public let kAudioFilePropertyAlbumArtwork: AudioFilePropertyID = 0x6161_7274  // 'aart'
public let kAudioFilePropertyAudioTrackCount: AudioFilePropertyID = 0x6174_6374  // 'atct'
public let kAudioFilePropertyUseAudioTrack: AudioFilePropertyID = 0x7561_746B  // 'uatk'

public let kAudioFileGlobalInfo_ReadableTypes: AudioFilePropertyID = 0x6166_7266  // 'afrf'
public let kAudioFileGlobalInfo_WritableTypes: AudioFilePropertyID = 0x6166_7766  // 'afwf'
public let kAudioFileGlobalInfo_FileTypeName: AudioFilePropertyID = 0x6674_6E6D  // 'ftnm'
public let kAudioFileGlobalInfo_AvailableFormatIDs: AudioFilePropertyID = 0x666D_6964  // 'fmid'
public let kAudioFileGlobalInfo_AvailableStreamDescriptionsForFormat: AudioFilePropertyID = 0x7364_6964  // 'sdid'

public let kAudioFileGlobalInfo_AllExtensions: AudioFilePropertyID = 0x616C_7874  // 'alxt'
public let kAudioFileGlobalInfo_AllHFSTypeCodes: AudioFilePropertyID = 0x6168_6673  // 'ahfs'
public let kAudioFileGlobalInfo_AllUTIs: AudioFilePropertyID = 0x6175_7469  // 'auti'
public let kAudioFileGlobalInfo_AllMIMETypes: AudioFilePropertyID = 0x616D_696D  // 'amim'

public let kAudioFileGlobalInfo_ExtensionsForType: AudioFilePropertyID = 0x6665_7874  // 'fext'
public let kAudioFileGlobalInfo_HFSTypeCodesForType: AudioFilePropertyID = 0x6668_6673  // 'fhfs'
public let kAudioFileGlobalInfo_UTIsForType: AudioFilePropertyID = 0x6675_7469  // 'futi'
public let kAudioFileGlobalInfo_MIMETypesForType: AudioFilePropertyID = 0x666D_696D  // 'fmim'

public let kAudioFileGlobalInfo_TypesForExtension: AudioFilePropertyID = 0x7465_7874  // 'text'
public let kAudioFileGlobalInfo_TypesForHFSTypeCode: AudioFilePropertyID = 0x7468_6673  // 'thfs'
public let kAudioFileGlobalInfo_TypesForUTI: AudioFilePropertyID = 0x7475_7469  // 'tuti'
public let kAudioFileGlobalInfo_TypesForMIMEType: AudioFilePropertyID = 0x746D_696D  // 'tmim'
