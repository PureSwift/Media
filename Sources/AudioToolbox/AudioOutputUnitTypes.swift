// The types of Apple's AudioOutputUnit.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public typealias AudioOutputUnitStartProc = @Sendable (UnsafeMutableRawPointer) -> OSStatus

public typealias AudioOutputUnitStopProc = @Sendable (UnsafeMutableRawPointer) -> OSStatus
