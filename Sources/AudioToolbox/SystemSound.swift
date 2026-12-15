import CoreAudioTypes
import CoreVideo
import Foundation
import MediaSDL

/// Short sounds a program plays by number, as Apple's System Sound
/// Services do: each is read whole, and played through SDL.
private final class SystemSounds: @unchecked Sendable {

    static let shared = SystemSounds()

    struct Sound {
        let samples: [Float]
        let rate: Int
        let channels: Int
        var isUISound: UInt32 = 1
        var completesIfAppDies: UInt32 = 0
    }

    struct Completion: @unchecked Sendable {
        let loop: RunLoop
        let mode: RunLoop.Mode
        let proc: AudioServicesSystemSoundCompletionProc
        let data: UnsafeMutableRawPointer?
    }

    /// One being played, which keeps itself until it has been.
    private final class Playing: @unchecked Sendable {
        let sound: Sound
        var next = 0
        var renderer: SDLAudioRenderer?
        var isDone = false
        init(_ sound: Sound) { self.sound = sound }
    }

    private let lock = NSLock()
    /// Apple's own sounds have the numbers below.
    private var nextID: SystemSoundID = 4097
    private var sounds: [SystemSoundID: Sound] = [:]
    private var completions: [SystemSoundID: Completion] = [:]
    private let queue = DispatchQueue(label: "SystemSounds")

    /// The desktop's alert, where there's one installed.
    private lazy var alert: Sound? = ["bell", "dialog-warning", "message"].lazy
        .map { URL(fileURLWithPath: "/usr/share/sounds/freedesktop/stereo/\($0).oga") }
        .compactMap { Self.read($0).1 }.first

    static func read(_ url: URL) -> (OSStatus, Sound?) {
        guard url.isFileURL, FileManager.default.fileExists(atPath: url.path) else { return (kAudioServicesSystemSoundUnspecifiedError, nil) }
        var opened: ExtAudioFileRef?
        let status = ExtAudioFileOpenURL(url as NSURL, &opened)
        guard status == noErr, let file = opened else { return (status, nil) }
        defer { ExtAudioFileDispose(file) }
        var format = AudioStreamBasicDescription()
        var size = UInt32(MemoryLayout<AudioStreamBasicDescription>.size)
        ExtAudioFileGetProperty(file, kExtAudioFileProperty_FileDataFormat, &size, &format)
        var client = AudioQueue.float(rate: format.mSampleRate, channels: Int(format.mChannelsPerFrame))
        let set = ExtAudioFileSetProperty(file, kExtAudioFileProperty_ClientDataFormat, size, &client)
        guard set == noErr else { return (set, nil) }
        let channels = Int(format.mChannelsPerFrame)
        var samples: [Float] = []
        var chunk = [Float](repeating: 0, count: 4096 * channels)
        while true {
            var frames: UInt32 = 4096
            let read = chunk.withUnsafeMutableBytes { bytes in
                var list = AudioBufferList(mNumberBuffers: 1, mBuffers: AudioBuffer(
                    mNumberChannels: UInt32(channels), mDataByteSize: UInt32(bytes.count), mData: bytes.baseAddress))
                return ExtAudioFileRead(file, &frames, &list)
            }
            guard read == noErr, frames > 0 else { break }
            samples += chunk.prefix(Int(frames) * channels)
        }
        return (noErr, Sound(samples: samples, rate: Int(format.mSampleRate.rounded()), channels: channels))
    }

    func add(_ sound: Sound) -> SystemSoundID {
        lock.withLock {
            defer { nextID += 1 }
            sounds[nextID] = sound
            return nextID
        }
    }

    func remove(_ id: SystemSoundID) -> Bool {
        lock.withLock {
            completions[id] = nil
            return sounds.removeValue(forKey: id) != nil
        }
    }

    func sound(_ id: SystemSoundID) -> Sound? { lock.withLock { sounds[id] } }

    /// Changes a sound's settings, if there is one.
    func change(_ id: SystemSoundID, _ change: (inout Sound) -> Void) {
        lock.withLock { if sounds[id] != nil { change(&sounds[id]!) } }
    }

    func setCompletion(_ id: SystemSoundID, _ completion: Completion) -> Bool {
        lock.withLock {
            guard sounds[id] != nil || id == kSystemSoundID_UserPreferredAlert, completions[id] == nil else { return false }
            completions[id] = completion
            return true
        }
    }

    func removeCompletion(_ id: SystemSoundID) { lock.withLock { completions[id] = nil } }

    func play(_ id: SystemSoundID, _ block: (@Sendable () -> Void)? = nil) {
        // The one it has now: one it's given while it plays is for the next.
        let completion = lock.withLock { completions[id] }
        queue.async { [self] in
            let finish: @Sendable () -> Void = {
                if let completion {
                    completion.loop.perform(inModes: [completion.mode]) { completion.proc(id, completion.data) }
                }
                block?()
            }
            let found = id == kSystemSoundID_UserPreferredAlert ? alert : sound(id)
            guard let found, !found.samples.isEmpty else { return finish() }
            let playing = Playing(found)
            playing.renderer = try? SDLAudioRenderer(sampleRate: found.rate, channels: found.channels) { [queue] samples, frames in
                let left = max(min(frames * found.channels, found.samples.count - playing.next), 0)
                for index in 0..<left { samples[index] = found.samples[playing.next + index] }
                for index in left..<(frames * found.channels) { samples[index] = 0 }
                playing.next += left
                guard playing.next == found.samples.count, !playing.isDone else { return }
                playing.isDone = true
                // What's just been given plays first.
                queue.asyncAfter(deadline: .now() + Double(frames) / Double(found.rate)) {
                    playing.renderer?.close()
                    playing.renderer = nil
                    finish()
                }
            }
            guard let renderer = playing.renderer else { return finish() }
            renderer.isPaused = false
        }
    }
}

// MARK: - Sounds

/// A number for a sound file, to play it by.
@discardableResult
public func AudioServicesCreateSystemSoundID(_ inFileURL: CFURL, _ outSystemSoundID: UnsafeMutablePointer<SystemSoundID>) -> OSStatus {
    let (status, sound) = SystemSounds.read(inFileURL as URL)
    guard let sound else { return status }
    outSystemSoundID.pointee = SystemSounds.shared.add(sound)
    return noErr
}

@discardableResult
public func AudioServicesDisposeSystemSoundID(_ inSystemSoundID: SystemSoundID) -> OSStatus {
    SystemSounds.shared.remove(inSystemSoundID) ? noErr : kAudioServicesSystemSoundUnspecifiedError
}

/// Plays a sound, without waiting for it.
public func AudioServicesPlaySystemSound(_ inSystemSoundID: SystemSoundID) {
    SystemSounds.shared.play(inSystemSoundID)
}

/// Plays a sound as an alert, which here is as any other: a device that
/// vibrates isn't made to.
public func AudioServicesPlayAlertSound(_ inSystemSoundID: SystemSoundID) {
    SystemSounds.shared.play(inSystemSoundID)
}

/// Plays a sound, then calls a block on another thread: at once if it's of
/// no sound.
public func AudioServicesPlaySystemSoundWithCompletion(_ inSystemSoundID: SystemSoundID, _ inCompletionBlock: (@Sendable () -> Void)?) {
    SystemSounds.shared.play(inSystemSoundID, inCompletionBlock)
}

public func AudioServicesPlayAlertSoundWithCompletion(_ inSystemSoundID: SystemSoundID, _ inCompletionBlock: (@Sendable () -> Void)?) {
    SystemSounds.shared.play(inSystemSoundID, inCompletionBlock)
}

/// Has a function called each time a sound has played, on a run loop, the
/// main one unless told. A sound has one:
/// `kAudioServicesSystemSoundUnspecifiedError` for another.
@discardableResult
public func AudioServicesAddSystemSoundCompletion(
    _ inSystemSoundID: SystemSoundID,
    _ inRunLoop: CFRunLoop?,
    _ inRunLoopMode: CFString?,
    _ inCompletionRoutine: @escaping AudioServicesSystemSoundCompletionProc,
    _ inClientData: UnsafeMutableRawPointer?
) -> OSStatus {
    let mode = inRunLoopMode.map { CFRunLoopMode($0).runLoopMode } ?? .default
    let completion = SystemSounds.Completion(loop: inRunLoop ?? .main, mode: mode, proc: inCompletionRoutine, data: inClientData)
    return SystemSounds.shared.setCompletion(inSystemSoundID, completion) ? noErr : kAudioServicesSystemSoundUnspecifiedError
}

public func AudioServicesRemoveSystemSoundCompletion(_ inSystemSoundID: SystemSoundID) {
    SystemSounds.shared.removeCompletion(inSystemSoundID)
}

// MARK: - Properties

private func property(_ id: AudioServicesPropertyID, _ specifier: UnsafeRawPointer?) -> (OSStatus, UInt32) {
    guard id == kAudioServicesPropertyIsUISound || id == kAudioServicesPropertyCompletePlaybackIfAppDies else {
        return (kAudioServicesUnsupportedPropertyError, 0)
    }
    guard let sound = specifier.flatMap({ SystemSounds.shared.sound($0.loadUnaligned(as: SystemSoundID.self)) }) else {
        return (kAudioServicesSystemSoundUnspecifiedError, 0)
    }
    return (noErr, id == kAudioServicesPropertyIsUISound ? sound.isUISound : sound.completesIfAppDies)
}

@discardableResult
public func AudioServicesGetPropertyInfo(
    _ inPropertyID: AudioServicesPropertyID,
    _ inSpecifierSize: UInt32,
    _ inSpecifier: UnsafeRawPointer?,
    _ outPropertyDataSize: UnsafeMutablePointer<UInt32>?,
    _ outWritable: UnsafeMutablePointer<DarwinBoolean>?
) -> OSStatus {
    let status = property(inPropertyID, inSpecifier).0
    guard status == noErr else { return status }
    outPropertyDataSize?.pointee = 4
    outWritable?.pointee = true
    return noErr
}

/// Whether a sound is the interface's, or goes on if the program doesn't.
/// They're kept, and change nothing here.
@discardableResult
public func AudioServicesGetProperty(
    _ inPropertyID: AudioServicesPropertyID,
    _ inSpecifierSize: UInt32,
    _ inSpecifier: UnsafeRawPointer?,
    _ ioPropertyDataSize: UnsafeMutablePointer<UInt32>,
    _ outPropertyData: UnsafeMutableRawPointer?
) -> OSStatus {
    let (status, value) = property(inPropertyID, inSpecifier)
    // Apple's other two say the property's unsupported.
    guard status == noErr else { return kAudioServicesSystemSoundUnspecifiedError }
    guard ioPropertyDataSize.pointee >= 4 else { return kAudioServicesBadPropertySizeError }
    outPropertyData?.storeBytes(of: value, as: UInt32.self)
    ioPropertyDataSize.pointee = 4
    return noErr
}

@discardableResult
public func AudioServicesSetProperty(
    _ inPropertyID: AudioServicesPropertyID,
    _ inSpecifierSize: UInt32,
    _ inSpecifier: UnsafeRawPointer?,
    _ inPropertyDataSize: UInt32,
    _ inPropertyData: UnsafeRawPointer
) -> OSStatus {
    let status = property(inPropertyID, inSpecifier).0
    guard status == noErr, let inSpecifier else { return status }
    guard inPropertyDataSize >= 4 else { return kAudioServicesBadPropertySizeError }
    let value = inPropertyData.loadUnaligned(as: UInt32.self)
    SystemSounds.shared.change(inSpecifier.loadUnaligned(as: SystemSoundID.self)) {
        if inPropertyID == kAudioServicesPropertyIsUISound { $0.isUISound = value } else { $0.completesIfAppDies = value }
    }
    return noErr
}
