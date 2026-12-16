// The speaker or microphone one channel is for, in a layout that describes
// its channels one by one.

// MARK: - Speakers

public let kAudioChannelLabel_Unused: AudioChannelLabel = 0
public let kAudioChannelLabel_Left: AudioChannelLabel = 1
public let kAudioChannelLabel_Right: AudioChannelLabel = 2
public let kAudioChannelLabel_Center: AudioChannelLabel = 3
public let kAudioChannelLabel_LFEScreen: AudioChannelLabel = 4
public let kAudioChannelLabel_LeftSurround: AudioChannelLabel = 5
public let kAudioChannelLabel_RightSurround: AudioChannelLabel = 6
public let kAudioChannelLabel_LeftCenter: AudioChannelLabel = 7
public let kAudioChannelLabel_RightCenter: AudioChannelLabel = 8
public let kAudioChannelLabel_CenterSurround: AudioChannelLabel = 9
public let kAudioChannelLabel_LeftSurroundDirect: AudioChannelLabel = 10
public let kAudioChannelLabel_RightSurroundDirect: AudioChannelLabel = 11
public let kAudioChannelLabel_CenterTopMiddle: AudioChannelLabel = 12
public let kAudioChannelLabel_TopCenterSurround: AudioChannelLabel = 12
public let kAudioChannelLabel_LeftTopFront: AudioChannelLabel = 13
public let kAudioChannelLabel_VerticalHeightLeft: AudioChannelLabel = 13
public let kAudioChannelLabel_CenterTopFront: AudioChannelLabel = 14
public let kAudioChannelLabel_VerticalHeightCenter: AudioChannelLabel = 14
public let kAudioChannelLabel_RightTopFront: AudioChannelLabel = 15
public let kAudioChannelLabel_VerticalHeightRight: AudioChannelLabel = 15
public let kAudioChannelLabel_TopBackLeft: AudioChannelLabel = 16
public let kAudioChannelLabel_TopBackCenter: AudioChannelLabel = 17
public let kAudioChannelLabel_TopBackRight: AudioChannelLabel = 18
public let kAudioChannelLabel_RearSurroundLeft: AudioChannelLabel = 33
public let kAudioChannelLabel_RearSurroundRight: AudioChannelLabel = 34
public let kAudioChannelLabel_LeftWide: AudioChannelLabel = 35
public let kAudioChannelLabel_RightWide: AudioChannelLabel = 36
public let kAudioChannelLabel_LFE2: AudioChannelLabel = 37
public let kAudioChannelLabel_LeftTotal: AudioChannelLabel = 38
public let kAudioChannelLabel_RightTotal: AudioChannelLabel = 39
public let kAudioChannelLabel_HearingImpaired: AudioChannelLabel = 40
public let kAudioChannelLabel_Narration: AudioChannelLabel = 41
public let kAudioChannelLabel_Mono: AudioChannelLabel = 42
public let kAudioChannelLabel_DialogCentricMix: AudioChannelLabel = 43
public let kAudioChannelLabel_CenterSurroundDirect: AudioChannelLabel = 44
public let kAudioChannelLabel_Haptic: AudioChannelLabel = 45
public let kAudioChannelLabel_LeftTopMiddle: AudioChannelLabel = 49
public let kAudioChannelLabel_RightTopMiddle: AudioChannelLabel = 51
public let kAudioChannelLabel_LeftTopRear: AudioChannelLabel = 52
public let kAudioChannelLabel_CenterTopRear: AudioChannelLabel = 53
public let kAudioChannelLabel_RightTopRear: AudioChannelLabel = 54
public let kAudioChannelLabel_LeftSideSurround: AudioChannelLabel = 55
public let kAudioChannelLabel_RightSideSurround: AudioChannelLabel = 56
public let kAudioChannelLabel_LeftBottom: AudioChannelLabel = 57
public let kAudioChannelLabel_RightBottom: AudioChannelLabel = 58
public let kAudioChannelLabel_CenterBottom: AudioChannelLabel = 59
public let kAudioChannelLabel_LeftTopSurround: AudioChannelLabel = 60
public let kAudioChannelLabel_RightTopSurround: AudioChannelLabel = 61
public let kAudioChannelLabel_LFE3: AudioChannelLabel = 62
public let kAudioChannelLabel_LeftBackSurround: AudioChannelLabel = 63
public let kAudioChannelLabel_RightBackSurround: AudioChannelLabel = 64
public let kAudioChannelLabel_LeftEdgeOfScreen: AudioChannelLabel = 65
public let kAudioChannelLabel_RightEdgeOfScreen: AudioChannelLabel = 66
public let kAudioChannelLabel_UseCoordinates: AudioChannelLabel = 100

// MARK: - Microphones and mixes

public let kAudioChannelLabel_Ambisonic_W: AudioChannelLabel = 200
public let kAudioChannelLabel_Ambisonic_X: AudioChannelLabel = 201
public let kAudioChannelLabel_Ambisonic_Y: AudioChannelLabel = 202
public let kAudioChannelLabel_Ambisonic_Z: AudioChannelLabel = 203
public let kAudioChannelLabel_MS_Mid: AudioChannelLabel = 204
public let kAudioChannelLabel_MS_Side: AudioChannelLabel = 205
public let kAudioChannelLabel_XY_X: AudioChannelLabel = 206
public let kAudioChannelLabel_XY_Y: AudioChannelLabel = 207
public let kAudioChannelLabel_BinauralLeft: AudioChannelLabel = 208
public let kAudioChannelLabel_BinauralRight: AudioChannelLabel = 209
public let kAudioChannelLabel_HeadphonesLeft: AudioChannelLabel = 301
public let kAudioChannelLabel_HeadphonesRight: AudioChannelLabel = 302
public let kAudioChannelLabel_ClickTrack: AudioChannelLabel = 304
public let kAudioChannelLabel_ForeignLanguage: AudioChannelLabel = 305
public let kAudioChannelLabel_Discrete: AudioChannelLabel = 400

// MARK: - Channels without a speaker, by number

public let kAudioChannelLabel_Discrete_0: AudioChannelLabel = (1 << 16) | 0
public let kAudioChannelLabel_Discrete_1: AudioChannelLabel = (1 << 16) | 1
public let kAudioChannelLabel_Discrete_2: AudioChannelLabel = (1 << 16) | 2
public let kAudioChannelLabel_Discrete_3: AudioChannelLabel = (1 << 16) | 3
public let kAudioChannelLabel_Discrete_4: AudioChannelLabel = (1 << 16) | 4
public let kAudioChannelLabel_Discrete_5: AudioChannelLabel = (1 << 16) | 5
public let kAudioChannelLabel_Discrete_6: AudioChannelLabel = (1 << 16) | 6
public let kAudioChannelLabel_Discrete_7: AudioChannelLabel = (1 << 16) | 7
public let kAudioChannelLabel_Discrete_8: AudioChannelLabel = (1 << 16) | 8
public let kAudioChannelLabel_Discrete_9: AudioChannelLabel = (1 << 16) | 9
public let kAudioChannelLabel_Discrete_10: AudioChannelLabel = (1 << 16) | 10
public let kAudioChannelLabel_Discrete_11: AudioChannelLabel = (1 << 16) | 11
public let kAudioChannelLabel_Discrete_12: AudioChannelLabel = (1 << 16) | 12
public let kAudioChannelLabel_Discrete_13: AudioChannelLabel = (1 << 16) | 13
public let kAudioChannelLabel_Discrete_14: AudioChannelLabel = (1 << 16) | 14
public let kAudioChannelLabel_Discrete_15: AudioChannelLabel = (1 << 16) | 15
public let kAudioChannelLabel_Discrete_65535: AudioChannelLabel = (1 << 16) | 65535

// MARK: - Ambisonic components, by number

public let kAudioChannelLabel_HOA_ACN: AudioChannelLabel = 500
public let kAudioChannelLabel_HOA_ACN_0: AudioChannelLabel = (2 << 16) | 0
public let kAudioChannelLabel_HOA_SN3D: AudioChannelLabel = (2 << 16) | 0
public let kAudioChannelLabel_HOA_ACN_1: AudioChannelLabel = (2 << 16) | 1
public let kAudioChannelLabel_HOA_ACN_2: AudioChannelLabel = (2 << 16) | 2
public let kAudioChannelLabel_HOA_ACN_3: AudioChannelLabel = (2 << 16) | 3
public let kAudioChannelLabel_HOA_ACN_4: AudioChannelLabel = (2 << 16) | 4
public let kAudioChannelLabel_HOA_ACN_5: AudioChannelLabel = (2 << 16) | 5
public let kAudioChannelLabel_HOA_ACN_6: AudioChannelLabel = (2 << 16) | 6
public let kAudioChannelLabel_HOA_ACN_7: AudioChannelLabel = (2 << 16) | 7
public let kAudioChannelLabel_HOA_ACN_8: AudioChannelLabel = (2 << 16) | 8
public let kAudioChannelLabel_HOA_ACN_9: AudioChannelLabel = (2 << 16) | 9
public let kAudioChannelLabel_HOA_ACN_10: AudioChannelLabel = (2 << 16) | 10
public let kAudioChannelLabel_HOA_ACN_11: AudioChannelLabel = (2 << 16) | 11
public let kAudioChannelLabel_HOA_ACN_12: AudioChannelLabel = (2 << 16) | 12
public let kAudioChannelLabel_HOA_ACN_13: AudioChannelLabel = (2 << 16) | 13
public let kAudioChannelLabel_HOA_ACN_14: AudioChannelLabel = (2 << 16) | 14
public let kAudioChannelLabel_HOA_ACN_15: AudioChannelLabel = (2 << 16) | 15
public let kAudioChannelLabel_HOA_ACN_65024: AudioChannelLabel = (2 << 16) | 65024
public let kAudioChannelLabel_HOA_N3D: AudioChannelLabel = (3 << 16) | 0

// MARK: - Objects

public let kAudioChannelLabel_Object: AudioChannelLabel = (4 << 16) | 0

// MARK: - Reserved

public let kAudioChannelLabel_BeginReserved: AudioChannelLabel = 0xF000_0000
public let kAudioChannelLabel_EndReserved: AudioChannelLabel = 0xFFFF_FFFE
public let kAudioChannelLabel_Unknown: AudioChannelLabel = 0xFFFF_FFFF
