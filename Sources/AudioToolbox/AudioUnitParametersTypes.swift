// The types of Apple's AudioUnitParameters.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public enum AUAudioMixRenderingStyle: UInt32, Sendable {
    case audioMixRenderingStyle_Cinematic = 0
    case audioMixRenderingStyle_Studio = 1
    case audioMixRenderingStyle_InFrame = 2
    case audioMixRenderingStyle_CinematicBackgroundStem = 3
    case audioMixRenderingStyle_CinematicForegroundStem = 4
    case audioMixRenderingStyle_StudioForegroundStem = 5
    case audioMixRenderingStyle_InFrameForegroundStem = 6
    case audioMixRenderingStyle_Standard = 7
    case audioMixRenderingStyle_StudioBackgroundStem = 8
    case audioMixRenderingStyle_InFrameBackgroundStem = 9
}
