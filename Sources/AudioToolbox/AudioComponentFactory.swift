import CoreAudioTypes
import Foundation

/// Makes the functions of a component registered in the process.
public typealias AudioComponentFactoryFunction = @Sendable (UnsafePointer<AudioComponentDescription>) -> UnsafeMutablePointer<AudioComponentPlugInInterface>?
