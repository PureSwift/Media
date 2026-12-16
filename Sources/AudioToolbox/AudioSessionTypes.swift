// The types of Apple's AudioSession.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public typealias AudioSessionPropertyID = UInt32

public typealias AudioSessionInterruptionType = UInt32

public typealias AudioSessionInterruptionListener = @Sendable (UnsafeMutableRawPointer?, UInt32) -> Void

public typealias AudioSessionPropertyListener = @convention(c) @Sendable (UnsafeMutableRawPointer?, AudioSessionPropertyID, UInt32, UnsafeRawPointer?) -> Void
