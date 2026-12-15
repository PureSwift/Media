// The types of Apple's AudioServices.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public typealias AudioServicesSystemSoundCompletionProc = @Sendable (SystemSoundID, UnsafeMutableRawPointer?) -> Void
