#if os(Linux)
@_spi(CAudioComponent) import AudioToolbox
import Foundation
import Testing

@Suite struct AudioFileComponentTests {
    private typealias Probe = @convention(c) (UnsafeMutableRawPointer, Int16, UnsafeMutablePointer<UInt32>) -> Int32
    private typealias Size = @convention(c) (UnsafeMutableRawPointer) -> Int64
    private typealias DataProbe = @convention(c) (UnsafeMutableRawPointer, UnsafeMutableRawPointer?,
        UnsafeRawPointer?, UnsafeRawPointer?, Size?, UnsafeRawPointer?, UnsafeMutablePointer<UInt32>) -> Int32

    @Test func registeredFileSelectors() throws {
        var description = AudioComponentDescription(componentType: 0x74657374, componentSubType: 0x66696c65,
            componentManufacturer: 0x74657374, componentFlags: 0, componentFlagsMask: 0)
        let component = AudioComponentRegister(&description, "Test: file" as CFString, 1) { _ in
            let table = UnsafeMutablePointer<AudioComponentPlugInInterface>.allocate(capacity: 1)
            table.initialize(to: AudioComponentPlugInInterface(Open: { _, _ in noErr }, Close: { raw in
                let pointer = raw.assumingMemoryBound(to: AudioComponentPlugInInterface.self)
                pointer.deinitialize(count: 1)
                pointer.deallocate()
                return noErr
            }, Lookup: { selector in
                if selector == kAudioFileFileIsThisFormatSelect {
                    let probe: Probe = { context, number, result in
                        result.pointee = Int(bitPattern: context) == 42 && number == -7 ? 1 : 0
                        return noErr
                    }
                    return unsafeBitCast(probe, to: OpaquePointer.self)
                }
                if selector == kAudioFileDataIsThisFormatSelect {
                    let probe: DataProbe = { _, data, read, write, size, resize, result in
                        guard let data, let size, read == nil, write == nil, resize == nil else { return kAudio_ParamError }
                        result.pointee = size(data) == 1024 ? 1 : 0
                        return noErr
                    }
                    return unsafeBitCast(probe, to: OpaquePointer.self)
                }
                return nil
            }, reserved: nil))
            table.pointee.methodContext = UnsafeMutableRawPointer(bitPattern: 42)
            return table
        }
        var instance: AudioComponentInstance?
        #expect(AudioComponentInstanceNew(component, &instance) == noErr)
        let file = try #require(instance)
        defer { AudioComponentInstanceDispose(file) }
        var result: UInt32 = 0
        #expect(AudioFileComponentFileIsThisFormat(file, -7, &result) == noErr)
        #expect(result == 1)
        result = 0
        let client = UnsafeMutableRawPointer(bitPattern: 1024)
        let status = AudioFileComponentDataIsThisFormat(file, client, nil, nil, { Int64(Int(bitPattern: $0)) }, nil, &result)
        #expect(status == noErr && result == 1)
        #expect(AudioFileComponentMethod(file, 16)?.1 == UnsafeMutableRawPointer(bitPattern: 42))
        #expect(AudioFileComponentMethod(file, 31) == nil)
        #expect(AudioFileComponentOptimize(file) != noErr)
    }
}
#endif
