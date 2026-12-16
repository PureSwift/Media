import Testing
#if os(Linux)
@testable import AudioToolbox
#else
import AudioToolbox
#endif

@Suite struct AudioParameterEventTests {
    @Test func eventLayout() {
        #expect(MemoryLayout<AudioUnitParameterEvent>.stride == 32)
        #expect(MemoryLayout<AudioUnitParameterEvent>.alignment == 4)
        var event = AudioUnitParameterEvent()
        event.eventType = .parameterEvent_Ramped
        event.eventValues.ramp.startBufferOffset = -2
        event.eventValues.ramp.durationInFrames = 4
        event.eventValues.ramp.endValue = 1
        withUnsafeBytes(of: event) {
            #expect($0.loadUnaligned(fromByteOffset: 12, as: UInt32.self) == 2)
            #expect($0.loadUnaligned(fromByteOffset: 16, as: Int32.self) == -2)
            #expect($0.loadUnaligned(fromByteOffset: 20, as: UInt32.self) == 4)
            #expect($0.loadUnaligned(fromByteOffset: 28, as: Float.self) == 1)
        }
    }

    #if os(Linux)
    @Test func deviceGain() {
        var gain = DeviceGain()
        var event = AudioUnitParameterEvent()
        event.eventType = .parameterEvent_Ramped
        event.eventValues.ramp = .init(startBufferOffset: -2, durationInFrames: 4, startValue: 0, endValue: 1)
        gain.schedule(event)
        #expect((0..<3).map { _ in gain.next() } == [0.5, 0.75, 1])
        event.eventType = .parameterEvent_Immediate
        event.eventValues.immediate = .init(bufferOffset: 2, value: 0)
        gain.schedule(event)
        gain.enqueue(offset: 0, duration: 4, start: 1, end: 0)
        #expect((0..<2).map { _ in gain.next() } == [1, 0.75])
        #expect(gain.next() == 0)
        gain.enqueue(offset: 0, duration: 0, start: 0, end: 1)
        gain.enqueue(offset: 0, duration: 0, start: 0, end: 0.25)
        #expect(gain.next() == 0.25)
        gain.enqueue(offset: 1, duration: 0, start: 0, end: 1)
        gain.reset()
        #expect((0..<2).map { _ in gain.next() } == [0.25, 0.25])
    }
    #endif
}
