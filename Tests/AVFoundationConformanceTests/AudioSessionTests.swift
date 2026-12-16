#if os(Linux)
import AudioToolbox
import Foundation
import Testing

@Suite struct AudioSessionTests {
    @Test func preferencesAndListeners() {
        let id = UInt32(kAudioSessionProperty_PreferredHardwareSampleRate)
        var size: UInt32 = 0
        #expect(AudioSessionGetPropertySize(id, &size) == noErr)
        #expect(size == 8)
        var original = 0.0
        #expect(AudioSessionGetProperty(id, &size, &original) == noErr)
        defer {
            AudioSessionRemovePropertyListener(id)
            AudioSessionSetProperty(id, 8, &original)
        }
        var rate = Double.nan
        #expect(AudioSessionSetProperty(id, 4, &rate) == kAudioSessionBadPropertySizeError)
        #expect(AudioSessionSetProperty(id, 8, &rate) == kAudio_ParamError)
        #expect(AudioSessionGetPropertySize(.max, &size) == kAudioSessionUnsupportedPropertyError)
        let proc: AudioSessionPropertyListener = { context, property, count, data in
            guard let context, let data, count == 8 else { return }
            var bytes = count
            var value = 0.0
            guard AudioSessionGetProperty(property, &bytes, &value) == noErr,
                  value == data.loadUnaligned(as: Double.self) else { return }
            context.assumingMemoryBound(to: Int.self).pointee += 1
        }
        let counters = UnsafeMutablePointer<Int>.allocate(capacity: 2)
        counters.initialize(repeating: 0, count: 2)
        defer {
            AudioSessionRemovePropertyListener(id)
            counters.deinitialize(count: 2)
            counters.deallocate()
        }
        #expect(AudioSessionAddPropertyListener(id, proc, counters) == noErr)
        #expect(AudioSessionAddPropertyListener(id, proc, counters + 1) == noErr)
        rate = 48000
        #expect(AudioSessionSetProperty(id, 8, &rate) == noErr)
        #expect(AudioSessionSetProperty(id, 8, &rate) == noErr)
        #expect(AudioSessionRemovePropertyListenerWithUserData(id, proc, counters) == noErr)
        rate = 32000
        #expect(AudioSessionSetProperty(id, 8, &rate) == noErr)
        #expect(AudioSessionRemovePropertyListener(id) == noErr)
        rate = 24000
        #expect(AudioSessionSetProperty(id, 8, &rate) == noErr)
        #expect(counters[0] == 1 && counters[1] == 2)
        #expect(AudioSessionSetActive(true) == noErr)
        #expect(AudioSessionSetActiveWithFlags(false, 1) == noErr)
        #expect(AudioSessionSetActiveWithFlags(false, 2) == kAudio_ParamError)
    }
}
#endif
