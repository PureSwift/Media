import CoreAudioTypes
import CoreVideo
import Foundation

func audioUnitError(_ status: OSStatus) -> NSError {
    NSError(domain: NSOSStatusErrorDomain, code: Int(status))
}

/// One of an audio unit's inputs or outputs, and its format.
public class AUAudioUnitBus: NSObject, @unchecked Sendable {

    private let lock = NSLock()
    private var storedFormat: AVAudioFormat
    private var storedIsEnabled = false
    private var storedName: String?
    private var storedLatency: TimeInterval = 0
    private var storedAllocates = true
    private var storedCounts: [NSNumber]?
    private var storedMaximum: AUAudioChannelCount = .max
    private var storedTags: [NSNumber]?

    /// Where it is, once it's in an array.
    fileprivate(set) weak var owner: AUAudioUnit?
    public fileprivate(set) var busType: AUAudioUnitBusType = .input
    public fileprivate(set) var index = 0

    /// The array it's in, which tells its observers.
    fileprivate weak var array: AUAudioUnitBusArray?

    /// A bus of a version 2 unit: its format is the unit's.
    private let v2: V2Bus?

    struct V2Bus: @unchecked Sendable {
        let unit: AudioUnit
        let scope: AudioUnitScope
        let element: AudioUnitElement

        func get<T>(_ id: AudioUnitPropertyID, _ initial: T) -> T? { V2.get(unit, id, scope, element, initial) }

        func set<T>(_ id: AudioUnitPropertyID, _ value: T) -> OSStatus { V2.set(unit, id, scope, element, value) }
    }

    public init(format: AVAudioFormat) throws {
        storedFormat = format
        v2 = nil
    }

    init(v2: V2Bus) {
        self.v2 = v2
        storedFormat = AVAudioFormat(standardFormatWithSampleRate: 44100, channels: 2)!
        storedMaximum = 0
    }

    public var format: AVAudioFormat {
        if let v2, var format = v2.get(kAudioUnitProperty_StreamFormat, AudioStreamBasicDescription()) {
            // A layout for what a format of more channels has to have one.
            let channels = format.mChannelsPerFrame
            let layout = channels > 2 ? AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | channels) : nil
            if let made = AVAudioFormat(streamDescription: &format, channelLayout: layout) { return made }
        }
        return lock.withLock { storedFormat }
    }

    /// Gives the bus another format, if its constraints and the audio unit
    /// allow it.
    public func setFormat(_ format: AVAudioFormat) throws {
        if let v2 {
            guard owner?.renderResourcesAllocated != true else { throw audioUnitError(kAudioUnitErr_PropertyNotWritable) }
            let status = changing("format", to: format) { v2.set(kAudioUnitProperty_StreamFormat, format.streamDescription.pointee) }
            guard status == noErr else { throw audioUnitError(status) }
            return
        }
        let (counts, maximum) = lock.withLock { (storedCounts, storedMaximum) }
        guard format.channelCount <= maximum, counts?.contains(where: { $0.uint32Value == format.channelCount }) ?? true,
              owner?.shouldChange(to: format, for: self) ?? true else { throw audioUnitError(kAudioUnitErr_FormatNotSupported) }
        changing("format", to: format) { lock.withLock { storedFormat = format } }
    }

    /// Whether the bus is used: a host enables each input it gives audio
    /// to. A new one isn't.
    public var isEnabled: Bool {
        get { lock.withLock { storedIsEnabled } }
        set {
            changing("enabled", to: newValue) {
                lock.withLock { storedIsEnabled = newValue }
                if v2 != nil { owner?.enable(self, newValue) }
            }
        }
    }

    public var name: String? {
        get { lock.withLock { storedName } }
        set { changing("name", to: newValue) { lock.withLock { storedName = newValue } } }
    }

    /// The audio unit whose bus it is, which keeps it.
    public unowned(unsafe) var ownerAudioUnit: AUAudioUnit { owner! }

    /// The most the host takes to play what the bus gives, or to give what
    /// it takes, as the host tells it.
    public var contextPresentationLatency: TimeInterval {
        get { lock.withLock { storedLatency } }
        set {
            changing("contextPresentationLatency", to: newValue) {
                lock.withLock { storedLatency = newValue }
                _ = v2?.set(kAudioUnitProperty_PresentationLatency, newValue)
            }
        }
    }

    /// Whether the audio unit makes the bus's buffers.
    public var shouldAllocateBuffer: Bool {
        get { v2?.get(kAudioUnitProperty_ShouldAllocateBuffer, UInt32(1)).map { $0 != 0 } ?? lock.withLock { storedAllocates } }
        set {
            changing("shouldAllocateBuffer", to: newValue) {
                lock.withLock { storedAllocates = newValue }
                _ = v2?.set(kAudioUnitProperty_ShouldAllocateBuffer, UInt32(newValue ? 1 : 0))
            }
        }
    }

    /// The numbers of channels the bus may have, or nil for any. Set by the
    /// audio unit.
    public var supportedChannelCounts: [NSNumber]? {
        get { lock.withLock { storedCounts } }
        set { changing("supportedChannelCounts", to: newValue) { lock.withLock { storedCounts = newValue } } }
    }

    public var maximumChannelCount: AUAudioChannelCount {
        get { lock.withLock { storedMaximum } }
        set { changing("maximumChannelCount", to: newValue) { lock.withLock { storedMaximum = newValue } } }
    }

    public var supportedChannelLayoutTags: [NSNumber]? { nil }

    // MARK: Observing

    /// A property's value by its name, as an observer is told it.
    fileprivate func value(_ key: String) -> Any? {
        switch key {
        case "format": format
        case "enabled": isEnabled
        case "name": name
        case "contextPresentationLatency": contextPresentationLatency
        case "shouldAllocateBuffer": shouldAllocateBuffer
        case "supportedChannelCounts": supportedChannelCounts
        case "maximumChannelCount": maximumChannelCount
        default: nil
        }
    }

    /// Changes a property, telling its observers.
    private func changing<R>(_ key: String, to new: Any?, _ change: () -> R) -> R {
        let observations = array?.observations(of: key) ?? []
        guard !observations.isEmpty else { return change() }
        let old = value(key)
        for observation in observations { observation.willChange(self, from: old) }
        defer { for observation in observations { observation.didChange(self, from: old, to: new) } }
        return change()
    }
}

/// An audio unit's inputs, or its outputs.
public class AUAudioUnitBusArray: NSObject, @unchecked Sendable {

    private let lock = NSLock()
    private var busses: [AUAudioUnitBus] = []
    private weak var owner: AUAudioUnit?
    private let v2: V2Busses?

    public let busType: AUAudioUnitBusType

    /// A version 2 unit's inputs or outputs.
    struct V2Busses: @unchecked Sendable {
        let unit: AudioUnit
        let scope: AudioUnitScope
    }

    public init(audioUnit owner: AUAudioUnit, busType: AUAudioUnitBusType, busses busArray: [AUAudioUnitBus]) {
        self.owner = owner
        self.busType = busType
        v2 = nil
        super.init()
        replaceBusses(busArray)
    }

    public convenience init(audioUnit owner: AUAudioUnit, busType: AUAudioUnitBusType) {
        self.init(audioUnit: owner, busType: busType, busses: [])
    }

    init(owner: AUAudioUnit, busType: AUAudioUnitBusType, v2: V2Busses) {
        self.owner = owner
        self.busType = busType
        self.v2 = v2
        super.init()
        makeBusses()
    }

    private func makeBusses() {
        guard let v2 else { return }
        let count = V2.get(v2.unit, kAudioUnitProperty_ElementCount, v2.scope, 0, UInt32(0)) ?? 0
        let current = lock.withLock { busses }
        replaceBusses((0..<Int(count)).map { index in
            index < current.count ? current[index]
                : AUAudioUnitBus(v2: .init(unit: v2.unit, scope: v2.scope, element: AudioUnitElement(index)))
        })
    }

    public var count: Int { lock.withLock { busses.count } }

    public subscript(index: Int) -> AUAudioUnitBus { lock.withLock { busses[index] } }

    /// Whether `setBusCount(_:)` works: only for a version 2 unit whose
    /// elements can be added to.
    public var isCountChangeable: Bool {
        guard let v2 else { return false }
        var writable = DarwinBoolean(false)
        return AudioUnitGetPropertyInfo(v2.unit, kAudioUnitProperty_ElementCount, v2.scope, 0, nil, &writable) == noErr && writable.boolValue
    }

    public func setBusCount(_ count: Int) throws {
        guard let v2, isCountChangeable, count >= 0 else { throw audioUnitError(kAudioUnitErr_PropertyNotWritable) }
        let status = V2.set(v2.unit, kAudioUnitProperty_ElementCount, v2.scope, 0, UInt32(count))
        guard status == noErr else { throw audioUnitError(status) }
        makeBusses()
    }

    // MARK: Observing

    /// What observes the busses, the last added first.
    private var observations: [KeyValueObservation] = []

    fileprivate func observations(of key: String) -> [KeyValueObservation] {
        lock.withLock { observations.filter { $0.key == key && $0.observer != nil } }
    }

    /// Has an observer told of a property's changes on every bus, and on
    /// those that replace them: `format`, `enabled`, `name`,
    /// `contextPresentationLatency`, `shouldAllocateBuffer`,
    /// `supportedChannelCounts` or `maximumChannelCount`.
    ///
    /// The observer has to be an `NSKeyValueObserver`, which any object is
    /// on Apple's platforms. It isn't kept.
    public func addObserver(
        toAllBusses observer: NSObject, forKeyPath keyPath: String, options: NSKeyValueObservingOptions = [], context: UnsafeMutableRawPointer?
    ) {
        let observation = KeyValueObservation(observer: observer, key: keyPath, options: options, context: context)
        let busses = lock.withLock {
            observations.removeAll { $0.observer == nil }
            observations.insert(observation, at: 0)
            return self.busses
        }
        for bus in busses { observation.start(bus, bus.value(keyPath)) }
    }

    /// Stops what `addObserver` started last, with the same observer, key
    /// and context.
    public func removeObserver(fromAllBusses observer: NSObject, forKeyPath keyPath: String, context: UnsafeMutableRawPointer?) {
        lock.withLock {
            guard let index = observations.firstIndex(where: { $0.observer === observer && $0.key == keyPath && $0.context == context }) else { return }
            observations.remove(at: index)
        }
    }

    /// The audio unit whose busses they are, which keeps them.
    public unowned(unsafe) var ownerAudioUnit: AUAudioUnit { owner! }

    /// Gives an audio unit that adds and removes its busses others.
    public func replaceBusses(_ busArray: [AUAudioUnitBus]) {
        let (before, observations) = lock.withLock { (busses, observations) }
        for bus in before where !busArray.contains(where: { $0 === bus }) { bus.array = nil }
        for (index, bus) in busArray.enumerated() {
            let isNew = bus.array !== self
            bus.array = self
            bus.owner = owner
            bus.busType = busType
            bus.index = index
            if isNew { for observation in observations { observation.start(bus, bus.value(observation.key)) } }
        }
        lock.withLock { busses = busArray }
    }
}
