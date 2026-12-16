// The speakers and microphones a stream's channels are for. A tag's high 16
// bits number the layout and its low 16 count its channels, so two names may
// have one value.

// MARK: - Speakers and microphones

public let kAudioChannelLayoutTag_Binaural: AudioChannelLayoutTag = (106 << 16) | 2
public let kAudioChannelLayoutTag_Cube: AudioChannelLayoutTag = (112 << 16) | 8
public let kAudioChannelLayoutTag_Emagic_Default_7_1: AudioChannelLayoutTag = (129 << 16) | 8
public let kAudioChannelLayoutTag_Hexagonal: AudioChannelLayoutTag = (110 << 16) | 6
public let kAudioChannelLayoutTag_MatrixStereo: AudioChannelLayoutTag = (103 << 16) | 2
public let kAudioChannelLayoutTag_MidSide: AudioChannelLayoutTag = (104 << 16) | 2
public let kAudioChannelLayoutTag_Octagonal: AudioChannelLayoutTag = (111 << 16) | 8
public let kAudioChannelLayoutTag_Pentagonal: AudioChannelLayoutTag = (109 << 16) | 5
public let kAudioChannelLayoutTag_Quadraphonic: AudioChannelLayoutTag = (108 << 16) | 4
public let kAudioChannelLayoutTag_SMPTE_DTV: AudioChannelLayoutTag = (130 << 16) | 8
public let kAudioChannelLayoutTag_StereoHeadphones: AudioChannelLayoutTag = (102 << 16) | 2
public let kAudioChannelLayoutTag_XY: AudioChannelLayoutTag = (105 << 16) | 2

// MARK: - MPEG

public let kAudioChannelLayoutTag_MPEG_1_0: AudioChannelLayoutTag = (100 << 16) | 1
public let kAudioChannelLayoutTag_MPEG_2_0: AudioChannelLayoutTag = (101 << 16) | 2
public let kAudioChannelLayoutTag_MPEG_3_0_A: AudioChannelLayoutTag = (113 << 16) | 3
public let kAudioChannelLayoutTag_MPEG_4_0_A: AudioChannelLayoutTag = (115 << 16) | 4
public let kAudioChannelLayoutTag_MPEG_5_0_A: AudioChannelLayoutTag = (117 << 16) | 5
public let kAudioChannelLayoutTag_MPEG_5_0_B: AudioChannelLayoutTag = (118 << 16) | 5
public let kAudioChannelLayoutTag_MPEG_5_0_C: AudioChannelLayoutTag = (119 << 16) | 5
public let kAudioChannelLayoutTag_MPEG_5_0_E: AudioChannelLayoutTag = (216 << 16) | 5
public let kAudioChannelLayoutTag_MPEG_5_1_B: AudioChannelLayoutTag = (122 << 16) | 6
public let kAudioChannelLayoutTag_MPEG_5_1_C: AudioChannelLayoutTag = (123 << 16) | 6
public let kAudioChannelLayoutTag_MPEG_5_1_E: AudioChannelLayoutTag = (217 << 16) | 6
public let kAudioChannelLayoutTag_MPEG_6_1_A: AudioChannelLayoutTag = (125 << 16) | 7
public let kAudioChannelLayoutTag_MPEG_6_1_B: AudioChannelLayoutTag = (218 << 16) | 7
public let kAudioChannelLayoutTag_MPEG_7_1_A: AudioChannelLayoutTag = (126 << 16) | 8
public let kAudioChannelLayoutTag_MPEG_7_1_D: AudioChannelLayoutTag = (219 << 16) | 8

// MARK: - Audio units

public let kAudioChannelLayoutTag_AudioUnit_4: AudioChannelLayoutTag = (108 << 16) | 4
public let kAudioChannelLayoutTag_AudioUnit_5: AudioChannelLayoutTag = (109 << 16) | 5
public let kAudioChannelLayoutTag_AudioUnit_5_0: AudioChannelLayoutTag = (118 << 16) | 5
public let kAudioChannelLayoutTag_AudioUnit_5_1: AudioChannelLayoutTag = (121 << 16) | 6
public let kAudioChannelLayoutTag_AudioUnit_6: AudioChannelLayoutTag = (110 << 16) | 6
public let kAudioChannelLayoutTag_AudioUnit_6_0: AudioChannelLayoutTag = (139 << 16) | 6
public let kAudioChannelLayoutTag_AudioUnit_6_1: AudioChannelLayoutTag = (125 << 16) | 7
public let kAudioChannelLayoutTag_AudioUnit_7_0: AudioChannelLayoutTag = (140 << 16) | 7
public let kAudioChannelLayoutTag_AudioUnit_7_0_Front: AudioChannelLayoutTag = (148 << 16) | 7
public let kAudioChannelLayoutTag_AudioUnit_7_1: AudioChannelLayoutTag = (128 << 16) | 8
public let kAudioChannelLayoutTag_AudioUnit_7_1_Front: AudioChannelLayoutTag = (126 << 16) | 8
public let kAudioChannelLayoutTag_AudioUnit_8: AudioChannelLayoutTag = (111 << 16) | 8

// MARK: - AAC

public let kAudioChannelLayoutTag_AAC_6_0: AudioChannelLayoutTag = (141 << 16) | 6
public let kAudioChannelLayoutTag_AAC_6_1: AudioChannelLayoutTag = (142 << 16) | 7
public let kAudioChannelLayoutTag_AAC_7_0: AudioChannelLayoutTag = (143 << 16) | 7
public let kAudioChannelLayoutTag_AAC_7_1_B: AudioChannelLayoutTag = (183 << 16) | 8
public let kAudioChannelLayoutTag_AAC_7_1_C: AudioChannelLayoutTag = (184 << 16) | 8
public let kAudioChannelLayoutTag_AAC_Octagonal: AudioChannelLayoutTag = (144 << 16) | 8
public let kAudioChannelLayoutTag_AAC_Quadraphonic: AudioChannelLayoutTag = (108 << 16) | 4

// MARK: - AC-3

public let kAudioChannelLayoutTag_AC3_1_0_1: AudioChannelLayoutTag = (149 << 16) | 2
public let kAudioChannelLayoutTag_AC3_2_1_1: AudioChannelLayoutTag = (153 << 16) | 4
public let kAudioChannelLayoutTag_AC3_3_0: AudioChannelLayoutTag = (150 << 16) | 3
public let kAudioChannelLayoutTag_AC3_3_0_1: AudioChannelLayoutTag = (152 << 16) | 4
public let kAudioChannelLayoutTag_AC3_3_1: AudioChannelLayoutTag = (151 << 16) | 4
public let kAudioChannelLayoutTag_AC3_3_1_1: AudioChannelLayoutTag = (154 << 16) | 5

// MARK: - Enhanced AC-3

public let kAudioChannelLayoutTag_EAC3_6_1_A: AudioChannelLayoutTag = (157 << 16) | 7
public let kAudioChannelLayoutTag_EAC3_6_1_B: AudioChannelLayoutTag = (158 << 16) | 7
public let kAudioChannelLayoutTag_EAC3_6_1_C: AudioChannelLayoutTag = (159 << 16) | 7
public let kAudioChannelLayoutTag_EAC3_7_1_A: AudioChannelLayoutTag = (160 << 16) | 8
public let kAudioChannelLayoutTag_EAC3_7_1_B: AudioChannelLayoutTag = (161 << 16) | 8
public let kAudioChannelLayoutTag_EAC3_7_1_C: AudioChannelLayoutTag = (162 << 16) | 8
public let kAudioChannelLayoutTag_EAC3_7_1_D: AudioChannelLayoutTag = (163 << 16) | 8
public let kAudioChannelLayoutTag_EAC3_7_1_E: AudioChannelLayoutTag = (164 << 16) | 8
public let kAudioChannelLayoutTag_EAC3_7_1_F: AudioChannelLayoutTag = (165 << 16) | 8
public let kAudioChannelLayoutTag_EAC3_7_1_G: AudioChannelLayoutTag = (166 << 16) | 8
public let kAudioChannelLayoutTag_EAC3_7_1_H: AudioChannelLayoutTag = (167 << 16) | 8
public let kAudioChannelLayoutTag_EAC_6_0_A: AudioChannelLayoutTag = (155 << 16) | 6
public let kAudioChannelLayoutTag_EAC_7_0_A: AudioChannelLayoutTag = (156 << 16) | 7

// MARK: - DTS

public let kAudioChannelLayoutTag_DTS_3_1: AudioChannelLayoutTag = (168 << 16) | 4
public let kAudioChannelLayoutTag_DTS_4_1: AudioChannelLayoutTag = (169 << 16) | 5
public let kAudioChannelLayoutTag_DTS_6_0_A: AudioChannelLayoutTag = (170 << 16) | 6
public let kAudioChannelLayoutTag_DTS_6_0_B: AudioChannelLayoutTag = (171 << 16) | 6
public let kAudioChannelLayoutTag_DTS_6_0_C: AudioChannelLayoutTag = (172 << 16) | 6
public let kAudioChannelLayoutTag_DTS_6_1_A: AudioChannelLayoutTag = (173 << 16) | 7
public let kAudioChannelLayoutTag_DTS_6_1_B: AudioChannelLayoutTag = (174 << 16) | 7
public let kAudioChannelLayoutTag_DTS_6_1_C: AudioChannelLayoutTag = (175 << 16) | 7
public let kAudioChannelLayoutTag_DTS_6_1_D: AudioChannelLayoutTag = (182 << 16) | 7
public let kAudioChannelLayoutTag_DTS_7_0: AudioChannelLayoutTag = (176 << 16) | 7
public let kAudioChannelLayoutTag_DTS_7_1: AudioChannelLayoutTag = (177 << 16) | 8
public let kAudioChannelLayoutTag_DTS_8_0_A: AudioChannelLayoutTag = (178 << 16) | 8
public let kAudioChannelLayoutTag_DTS_8_0_B: AudioChannelLayoutTag = (179 << 16) | 8
public let kAudioChannelLayoutTag_DTS_8_1_A: AudioChannelLayoutTag = (180 << 16) | 9
public let kAudioChannelLayoutTag_DTS_8_1_B: AudioChannelLayoutTag = (181 << 16) | 9

// MARK: - Dolby Atmos

public let kAudioChannelLayoutTag_Atmos_5_1_2: AudioChannelLayoutTag = (194 << 16) | 8
public let kAudioChannelLayoutTag_Atmos_5_1_4: AudioChannelLayoutTag = (195 << 16) | 10
public let kAudioChannelLayoutTag_Atmos_7_1_2: AudioChannelLayoutTag = (196 << 16) | 10
public let kAudioChannelLayoutTag_Atmos_7_1_4: AudioChannelLayoutTag = (192 << 16) | 12
public let kAudioChannelLayoutTag_Atmos_9_1_6: AudioChannelLayoutTag = (193 << 16) | 16

// MARK: - WAVE files

public let kAudioChannelLayoutTag_WAVE_2_1: AudioChannelLayoutTag = (133 << 16) | 3
public let kAudioChannelLayoutTag_WAVE_3_0: AudioChannelLayoutTag = (113 << 16) | 3
public let kAudioChannelLayoutTag_WAVE_4_0_A: AudioChannelLayoutTag = (132 << 16) | 4
public let kAudioChannelLayoutTag_WAVE_4_0_B: AudioChannelLayoutTag = (185 << 16) | 4
public let kAudioChannelLayoutTag_WAVE_5_0_A: AudioChannelLayoutTag = (117 << 16) | 5
public let kAudioChannelLayoutTag_WAVE_5_0_B: AudioChannelLayoutTag = (186 << 16) | 5
public let kAudioChannelLayoutTag_WAVE_5_1_A: AudioChannelLayoutTag = (121 << 16) | 6
public let kAudioChannelLayoutTag_WAVE_5_1_B: AudioChannelLayoutTag = (187 << 16) | 6
public let kAudioChannelLayoutTag_WAVE_6_1: AudioChannelLayoutTag = (188 << 16) | 7
public let kAudioChannelLayoutTag_WAVE_7_1: AudioChannelLayoutTag = (189 << 16) | 8

// MARK: - Ogg

public let kAudioChannelLayoutTag_Ogg_3_0: AudioChannelLayoutTag = (150 << 16) | 3
public let kAudioChannelLayoutTag_Ogg_4_0: AudioChannelLayoutTag = (185 << 16) | 4
public let kAudioChannelLayoutTag_Ogg_5_0: AudioChannelLayoutTag = (212 << 16) | 5
public let kAudioChannelLayoutTag_Ogg_5_1: AudioChannelLayoutTag = (213 << 16) | 6
public let kAudioChannelLayoutTag_Ogg_6_1: AudioChannelLayoutTag = (214 << 16) | 7
public let kAudioChannelLayoutTag_Ogg_7_1: AudioChannelLayoutTag = (215 << 16) | 8

// MARK: - The ITU

public let kAudioChannelLayoutTag_ITU_1_0: AudioChannelLayoutTag = (100 << 16) | 1
public let kAudioChannelLayoutTag_ITU_2_0: AudioChannelLayoutTag = (101 << 16) | 2
public let kAudioChannelLayoutTag_ITU_2_1: AudioChannelLayoutTag = (131 << 16) | 3
public let kAudioChannelLayoutTag_ITU_2_2: AudioChannelLayoutTag = (132 << 16) | 4
public let kAudioChannelLayoutTag_ITU_3_0: AudioChannelLayoutTag = (113 << 16) | 3
public let kAudioChannelLayoutTag_ITU_3_1: AudioChannelLayoutTag = (115 << 16) | 4
public let kAudioChannelLayoutTag_ITU_3_2: AudioChannelLayoutTag = (117 << 16) | 5
public let kAudioChannelLayoutTag_ITU_3_2_1: AudioChannelLayoutTag = (121 << 16) | 6
public let kAudioChannelLayoutTag_ITU_3_4_1: AudioChannelLayoutTag = (128 << 16) | 8

// MARK: - DVD

public let kAudioChannelLayoutTag_DVD_0: AudioChannelLayoutTag = (100 << 16) | 1
public let kAudioChannelLayoutTag_DVD_1: AudioChannelLayoutTag = (101 << 16) | 2
public let kAudioChannelLayoutTag_DVD_2: AudioChannelLayoutTag = (131 << 16) | 3
public let kAudioChannelLayoutTag_DVD_3: AudioChannelLayoutTag = (132 << 16) | 4
public let kAudioChannelLayoutTag_DVD_4: AudioChannelLayoutTag = (133 << 16) | 3
public let kAudioChannelLayoutTag_DVD_5: AudioChannelLayoutTag = (134 << 16) | 4
public let kAudioChannelLayoutTag_DVD_6: AudioChannelLayoutTag = (135 << 16) | 5
public let kAudioChannelLayoutTag_DVD_7: AudioChannelLayoutTag = (113 << 16) | 3
public let kAudioChannelLayoutTag_DVD_8: AudioChannelLayoutTag = (115 << 16) | 4
public let kAudioChannelLayoutTag_DVD_9: AudioChannelLayoutTag = (117 << 16) | 5
public let kAudioChannelLayoutTag_DVD_10: AudioChannelLayoutTag = (136 << 16) | 4
public let kAudioChannelLayoutTag_DVD_11: AudioChannelLayoutTag = (137 << 16) | 5
public let kAudioChannelLayoutTag_DVD_12: AudioChannelLayoutTag = (121 << 16) | 6
public let kAudioChannelLayoutTag_DVD_13: AudioChannelLayoutTag = (115 << 16) | 4
public let kAudioChannelLayoutTag_DVD_14: AudioChannelLayoutTag = (117 << 16) | 5
public let kAudioChannelLayoutTag_DVD_15: AudioChannelLayoutTag = (136 << 16) | 4
public let kAudioChannelLayoutTag_DVD_16: AudioChannelLayoutTag = (137 << 16) | 5
public let kAudioChannelLayoutTag_DVD_17: AudioChannelLayoutTag = (121 << 16) | 6
public let kAudioChannelLayoutTag_DVD_18: AudioChannelLayoutTag = (138 << 16) | 5
public let kAudioChannelLayoutTag_DVD_19: AudioChannelLayoutTag = (118 << 16) | 5
public let kAudioChannelLayoutTag_DVD_20: AudioChannelLayoutTag = (122 << 16) | 6

// MARK: - Coding-independent code points

public let kAudioChannelLayoutTag_CICP_1: AudioChannelLayoutTag = (100 << 16) | 1
public let kAudioChannelLayoutTag_CICP_2: AudioChannelLayoutTag = (101 << 16) | 2
public let kAudioChannelLayoutTag_CICP_3: AudioChannelLayoutTag = (113 << 16) | 3
public let kAudioChannelLayoutTag_CICP_4: AudioChannelLayoutTag = (115 << 16) | 4
public let kAudioChannelLayoutTag_CICP_5: AudioChannelLayoutTag = (117 << 16) | 5
public let kAudioChannelLayoutTag_CICP_6: AudioChannelLayoutTag = (121 << 16) | 6
public let kAudioChannelLayoutTag_CICP_7: AudioChannelLayoutTag = (127 << 16) | 8
public let kAudioChannelLayoutTag_CICP_9: AudioChannelLayoutTag = (131 << 16) | 3
public let kAudioChannelLayoutTag_CICP_10: AudioChannelLayoutTag = (132 << 16) | 4
public let kAudioChannelLayoutTag_CICP_11: AudioChannelLayoutTag = (125 << 16) | 7
public let kAudioChannelLayoutTag_CICP_12: AudioChannelLayoutTag = (128 << 16) | 8
public let kAudioChannelLayoutTag_CICP_13: AudioChannelLayoutTag = (204 << 16) | 24
public let kAudioChannelLayoutTag_CICP_14: AudioChannelLayoutTag = (205 << 16) | 8
public let kAudioChannelLayoutTag_CICP_15: AudioChannelLayoutTag = (206 << 16) | 12
public let kAudioChannelLayoutTag_CICP_16: AudioChannelLayoutTag = (207 << 16) | 10
public let kAudioChannelLayoutTag_CICP_17: AudioChannelLayoutTag = (208 << 16) | 12
public let kAudioChannelLayoutTag_CICP_18: AudioChannelLayoutTag = (209 << 16) | 14
public let kAudioChannelLayoutTag_CICP_19: AudioChannelLayoutTag = (210 << 16) | 12
public let kAudioChannelLayoutTag_CICP_20: AudioChannelLayoutTag = (211 << 16) | 14

// MARK: - Logic

public let kAudioChannelLayoutTag_Logic_4_0_A: AudioChannelLayoutTag = (115 << 16) | 4
public let kAudioChannelLayoutTag_Logic_4_0_B: AudioChannelLayoutTag = (116 << 16) | 4
public let kAudioChannelLayoutTag_Logic_4_0_C: AudioChannelLayoutTag = (197 << 16) | 4
public let kAudioChannelLayoutTag_Logic_5_0_A: AudioChannelLayoutTag = (117 << 16) | 5
public let kAudioChannelLayoutTag_Logic_5_0_B: AudioChannelLayoutTag = (118 << 16) | 5
public let kAudioChannelLayoutTag_Logic_5_0_C: AudioChannelLayoutTag = (119 << 16) | 5
public let kAudioChannelLayoutTag_Logic_5_0_D: AudioChannelLayoutTag = (120 << 16) | 5
public let kAudioChannelLayoutTag_Logic_5_1_A: AudioChannelLayoutTag = (121 << 16) | 6
public let kAudioChannelLayoutTag_Logic_5_1_B: AudioChannelLayoutTag = (122 << 16) | 6
public let kAudioChannelLayoutTag_Logic_5_1_C: AudioChannelLayoutTag = (123 << 16) | 6
public let kAudioChannelLayoutTag_Logic_5_1_D: AudioChannelLayoutTag = (124 << 16) | 6
public let kAudioChannelLayoutTag_Logic_6_0_A: AudioChannelLayoutTag = (141 << 16) | 6
public let kAudioChannelLayoutTag_Logic_6_0_B: AudioChannelLayoutTag = (198 << 16) | 6
public let kAudioChannelLayoutTag_Logic_6_0_C: AudioChannelLayoutTag = (139 << 16) | 6
public let kAudioChannelLayoutTag_Logic_6_1_A: AudioChannelLayoutTag = (142 << 16) | 7
public let kAudioChannelLayoutTag_Logic_6_1_B: AudioChannelLayoutTag = (199 << 16) | 7
public let kAudioChannelLayoutTag_Logic_6_1_C: AudioChannelLayoutTag = (125 << 16) | 7
public let kAudioChannelLayoutTag_Logic_6_1_D: AudioChannelLayoutTag = (200 << 16) | 7
public let kAudioChannelLayoutTag_Logic_7_1_A: AudioChannelLayoutTag = (128 << 16) | 8
public let kAudioChannelLayoutTag_Logic_7_1_B: AudioChannelLayoutTag = (201 << 16) | 8
public let kAudioChannelLayoutTag_Logic_7_1_C: AudioChannelLayoutTag = (128 << 16) | 8
public let kAudioChannelLayoutTag_Logic_7_1_SDDS_A: AudioChannelLayoutTag = (126 << 16) | 8
public let kAudioChannelLayoutTag_Logic_7_1_SDDS_B: AudioChannelLayoutTag = (127 << 16) | 8
public let kAudioChannelLayoutTag_Logic_7_1_SDDS_C: AudioChannelLayoutTag = (129 << 16) | 8
public let kAudioChannelLayoutTag_Logic_Atmos_5_1_2: AudioChannelLayoutTag = (194 << 16) | 8
public let kAudioChannelLayoutTag_Logic_Atmos_5_1_4: AudioChannelLayoutTag = (195 << 16) | 10
public let kAudioChannelLayoutTag_Logic_Atmos_7_1_2: AudioChannelLayoutTag = (196 << 16) | 10
public let kAudioChannelLayoutTag_Logic_Atmos_7_1_4_A: AudioChannelLayoutTag = (192 << 16) | 12
public let kAudioChannelLayoutTag_Logic_Atmos_7_1_4_B: AudioChannelLayoutTag = (202 << 16) | 12
public let kAudioChannelLayoutTag_Logic_Atmos_7_1_6: AudioChannelLayoutTag = (203 << 16) | 14
public let kAudioChannelLayoutTag_Logic_Mono: AudioChannelLayoutTag = (100 << 16) | 1
public let kAudioChannelLayoutTag_Logic_Quadraphonic: AudioChannelLayoutTag = (108 << 16) | 4
public let kAudioChannelLayoutTag_Logic_Stereo: AudioChannelLayoutTag = (101 << 16) | 2

// MARK: - TMH

public let kAudioChannelLayoutTag_TMH_10_2_full: AudioChannelLayoutTag = (146 << 16) | 21
public let kAudioChannelLayoutTag_TMH_10_2_std: AudioChannelLayoutTag = (145 << 16) | 16

// MARK: - Ambisonics: a tag without its channels, which are or'd in

public let kAudioChannelLayoutTag_Ambisonic_B_Format: AudioChannelLayoutTag = (107 << 16) | 4
public let kAudioChannelLayoutTag_HOA_ACN_N3D: AudioChannelLayoutTag = 191 << 16
public let kAudioChannelLayoutTag_HOA_ACN_SN3D: AudioChannelLayoutTag = 190 << 16

// MARK: - Reserved

public let kAudioChannelLayoutTag_BeginReserved: AudioChannelLayoutTag = 0xF000_0000
public let kAudioChannelLayoutTag_EndReserved: AudioChannelLayoutTag = 0xFFFE_FFFF
public let kAudioChannelLayoutTag_Unknown: AudioChannelLayoutTag = 0xFFFF_0000
