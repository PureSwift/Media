import AudioToolbox
import Foundation
import Testing

/// What Apple's System Sound Services do, by Apple's AudioToolbox on its
/// platforms, and by this package's on Linux, through SDL's dummy driver.
@Suite(.serialized) struct SystemSoundConformanceTests {

    private let url = FileManager.default.temporaryDirectory.appendingPathComponent("\(UUID()).wav")

    init() throws {
        #if os(Linux)
        setenv("SDL_AUDIO_DRIVER", "dummy", 1)
        #endif
        var format = AudioStreamBasicDescription(
            mSampleRate: 44100, mFormatID: kAudioFormatLinearPCM, mFormatFlags: kAudioFormatFlagIsSignedInteger | kAudioFormatFlagIsPacked,
            mBytesPerPacket: 2, mFramesPerPacket: 1, mBytesPerFrame: 2, mChannelsPerFrame: 1, mBitsPerChannel: 16, mReserved: 0)
        var file: AudioFileID?
        #expect(AudioFileCreateWithURL(url as CFURL, kAudioFileWAVEType, &format, .eraseFile, &file) == noErr)
        var silence = [Int16](repeating: 0, count: 4410)
        var count: UInt32 = 4410
        #expect(AudioFileWritePackets(try #require(file), false, 8820, nil, 0, &count, &silence) == noErr)
        AudioFileClose(try #require(file))
    }

    @Test func itsSettingsAreKept() throws {
        defer { try? FileManager.default.removeItem(at: url) }
        var sound: SystemSoundID = 0
        #expect(AudioServicesCreateSystemSoundID(url as CFURL, &sound) == noErr)
        #expect(sound != 0)
        var value: UInt32 = 9
        var size: UInt32 = 4
        #expect(AudioServicesGetProperty(kAudioServicesPropertyIsUISound, 4, &sound, &size, &value) == noErr)
        #expect(value == 1)
        value = 0
        #expect(AudioServicesSetProperty(kAudioServicesPropertyIsUISound, 4, &sound, 4, &value) == noErr)
        value = 9
        AudioServicesGetProperty(kAudioServicesPropertyIsUISound, 4, &sound, &size, &value)
        #expect(value == 0)
        #expect(AudioServicesDisposeSystemSoundID(sound) == noErr)
        #expect(AudioServicesDisposeSystemSoundID(sound) == kAudioServicesSystemSoundUnspecifiedError)
    }

    @Test func aMissingFileHasNoSound() {
        defer { try? FileManager.default.removeItem(at: url) }
        var sound: SystemSoundID = 7
        let missing = URL(fileURLWithPath: "/missing.wav")
        #expect(AudioServicesCreateSystemSoundID(missing as CFURL, &sound) == kAudioServicesSystemSoundUnspecifiedError)
        #expect(sound == 7)
    }

    @Test(.enabled(if: isLinux || ProcessInfo.processInfo.environment["CI"] == nil, "Needs a device to play on"))
    func itTellsWhenItHasPlayed() async throws {
        defer { try? FileManager.default.removeItem(at: url) }
        var sound: SystemSoundID = 0
        #expect(AudioServicesCreateSystemSoundID(url as CFURL, &sound) == noErr)
        let played = sound
        await withCheckedContinuation { continuation in
            AudioServicesPlaySystemSoundWithCompletion(played) { continuation.resume() }
        }
        AudioServicesDisposeSystemSoundID(sound)
    }
}

private var isLinux: Bool {
    #if os(Linux)
    true
    #else
    false
    #endif
}
