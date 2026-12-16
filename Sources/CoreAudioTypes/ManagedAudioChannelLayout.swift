// Channel layouts with as many descriptions as they need, which C's
// structure has only one of, as CoreAudio's Swift overlay has them.

extension AudioChannelLayout {

    /// Where the descriptions begin.
    private static let descriptionsOffset = MemoryLayout<AudioChannelLayout>.offset(of: \.mChannelDescriptions)!

    /// The size of a layout with room for so many descriptions.
    public static func sizeInBytes(maximumDescriptions: Int) -> Int {
        precondition(maximumDescriptions > 0, "a layout has room for a description at least")
        return descriptionsOffset + maximumDescriptions * MemoryLayout<AudioChannelDescription>.stride
    }

    /// Memory for a layout with so many descriptions, all zero, that
    /// whoever asked is to free.
    public static func allocate(maximumDescriptions: Int) -> AudioChannelLayout.UnsafeMutablePointer {
        let size = sizeInBytes(maximumDescriptions: maximumDescriptions)
        let memory = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        memory.initializeMemory(as: UInt8.self, repeating: 0, count: size)
        let layout = UnsafeMutablePointer(memory.assumingMemoryBound(to: AudioChannelLayout.self))
        layout.count = maximumDescriptions
        return layout
    }

    fileprivate static func descriptions(_ layout: Swift.UnsafePointer<AudioChannelLayout>) -> Swift.UnsafePointer<AudioChannelDescription> {
        (UnsafeRawPointer(layout) + descriptionsOffset).assumingMemoryBound(to: AudioChannelDescription.self)
    }

    /// A layout's descriptions, to read and change where they are.
    public struct UnsafeMutablePointer {

        public var unsafeMutablePointer: Swift.UnsafeMutablePointer<AudioChannelLayout>

        public init(_ p: Swift.UnsafeMutablePointer<AudioChannelLayout>) {
            unsafeMutablePointer = p
        }

        public init?(_ p: Swift.UnsafeMutablePointer<AudioChannelLayout>?) {
            guard let p else { return nil }
            unsafeMutablePointer = p
        }

        /// How many descriptions it says it has.
        public var count: Int {
            get { Int(unsafeMutablePointer.pointee.mNumberChannelDescriptions) }
            nonmutating set { unsafeMutablePointer.pointee.mNumberChannelDescriptions = UInt32(newValue) }
        }

        public var unsafePointer: Swift.UnsafePointer<AudioChannelLayout> { Swift.UnsafePointer(unsafeMutablePointer) }
    }

    /// A layout's descriptions, to read where they are.
    public struct UnsafePointer {

        public var unsafePointer: Swift.UnsafePointer<AudioChannelLayout>

        public init(_ p: Swift.UnsafePointer<AudioChannelLayout>) {
            unsafePointer = p
        }

        public init?(_ p: Swift.UnsafePointer<AudioChannelLayout>?) {
            guard let p else { return nil }
            unsafePointer = p
        }

        /// How many descriptions it says it has.
        public var count: Int { Int(unsafePointer.pointee.mNumberChannelDescriptions) }
    }
}

extension AudioChannelLayout.UnsafeMutablePointer: MutableCollection, RandomAccessCollection {

    public typealias Element = AudioChannelDescription

    public typealias Index = Int

    public typealias Indices = Range<Int>

    public var startIndex: Int { 0 }

    public var endIndex: Int { count }

    public subscript(index: Int) -> AudioChannelDescription {
        get {
            precondition(indices.contains(index))
            return AudioChannelLayout.descriptions(unsafePointer)[index]
        }
        nonmutating set {
            precondition(indices.contains(index))
            Swift.UnsafeMutablePointer(mutating: AudioChannelLayout.descriptions(unsafePointer))[index] = newValue
        }
    }
}

extension AudioChannelLayout.UnsafePointer: RandomAccessCollection {

    public typealias Element = AudioChannelDescription

    public typealias Index = Int

    public typealias Indices = Range<Int>

    public var startIndex: Int { 0 }

    public var endIndex: Int { count }

    public subscript(index: Int) -> AudioChannelDescription {
        precondition(indices.contains(index))
        return AudioChannelLayout.descriptions(unsafePointer)[index]
    }
}

/// A channel layout that keeps its own memory: a value, unlike C's.
public struct ManagedAudioChannelLayout: @unchecked Sendable {

    /// The memory, shared by copies until one changes.
    private final class Storage {

        let layout: AudioChannelLayout.UnsafePointer

        let deallocator: (AudioChannelLayout.UnsafePointer) -> Void

        init(_ layout: AudioChannelLayout.UnsafePointer, _ deallocator: @escaping (AudioChannelLayout.UnsafePointer) -> Void) {
            self.layout = layout
            self.deallocator = deallocator
        }

        deinit {
            deallocator(layout)
        }
    }

    private var storage: Storage

    /// A layout in memory that `deallocator` frees once it's done with.
    public init(
        audioChannelLayoutPointer: AudioChannelLayout.UnsafePointer, deallocator: @escaping (AudioChannelLayout.UnsafePointer) -> Void
    ) {
        storage = Storage(audioChannelLayoutPointer, deallocator)
    }

    /// The layout a tag names. Its one description is of an unknown channel.
    public init(tag: AudioChannelLayoutTag) {
        self.init(maximumDescriptions: 1)
        self.tag = tag
    }

    /// A layout of so many channels, all unknown.
    public init(maximumDescriptions: Int) {
        self.init(channelDescriptions: Array(repeating: Self.unknown, count: maximumDescriptions))
    }

    /// A layout that describes its channels one by one.
    public init(channelDescriptions: [AudioChannelDescription]) {
        let layout = AudioChannelLayout.allocate(maximumDescriptions: channelDescriptions.count)
        for (index, description) in channelDescriptions.enumerated() { layout[index] = description }
        self.init(audioChannelLayoutPointer: AudioChannelLayout.UnsafePointer(layout.unsafePointer)) {
            UnsafeRawPointer($0.unsafePointer).deallocate()
        }
    }

    private static let unknown = AudioChannelDescription(
        mChannelLabel: kAudioChannelLabel_Unknown, mChannelFlags: [], mCoordinates: (0, 0, 0))

    /// Makes the memory this value's alone, to change.
    private mutating func makeUnique() {
        guard !isKnownUniquelyReferenced(&storage) else { return }
        let size = sizeInBytes
        let copy = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: 16)
        copy.copyMemory(from: storage.layout.unsafePointer, byteCount: size)
        storage = Storage(AudioChannelLayout.UnsafePointer(Swift.UnsafePointer(copy.assumingMemoryBound(to: AudioChannelLayout.self)))) {
            UnsafeRawPointer($0.unsafePointer).deallocate()
        }
    }

    public var tag: AudioChannelLayoutTag {
        get { withUnsafePointer { $0.pointee.mChannelLayoutTag } }
        set { withUnsafeMutablePointer { $0.pointee.mChannelLayoutTag = newValue } }
    }

    public var bitmap: AudioChannelBitmap {
        get { withUnsafePointer { $0.pointee.mChannelBitmap } }
        set { withUnsafeMutablePointer { $0.pointee.mChannelBitmap = newValue } }
    }

    /// Makes it describe its channels, all of them unknown.
    public mutating func setAllToUnknown() {
        tag = kAudioChannelLayoutTag_UseChannelDescriptions
        bitmap = []
        for index in channelDescriptions.indices { channelDescriptions[index] = Self.unknown }
    }

    public var channelDescriptions: ChannelDescriptions {
        get { ChannelDescriptions(layout: self) }
        _modify {
            var descriptions = ChannelDescriptions(layout: self)
            // Else its memory would be copied to change a description.
            self = Self.empty
            defer { self = descriptions.layout }
            yield &descriptions
        }
    }

    private static let empty = ManagedAudioChannelLayout(maximumDescriptions: 1)

    public var sizeInBytes: Int {
        AudioChannelLayout.sizeInBytes(maximumDescriptions: Swift.max(storage.layout.count, 1))
    }

    /// How many channels its tag, bitmap or descriptions say it has.
    public var numberOfChannels: Int {
        withUnsafePointer { $0.pointee.numberOfChannels }
    }

    public func withUnsafePointer<Result>(_ body: (UnsafePointer<AudioChannelLayout>) throws -> Result) rethrows -> Result {
        try body(storage.layout.unsafePointer)
    }

    public mutating func withUnsafeMutablePointer<Result>(
        _ body: (UnsafeMutablePointer<AudioChannelLayout>) throws -> Result
    ) rethrows -> Result {
        makeUnique()
        return try body(UnsafeMutablePointer(mutating: storage.layout.unsafePointer))
    }

    /// A layout's descriptions, as a collection.
    public struct ChannelDescriptions: MutableCollection, RandomAccessCollection {

        public typealias Element = AudioChannelDescription

        public typealias Index = Int

        public typealias Indices = Range<Int>

        fileprivate var layout: ManagedAudioChannelLayout

        public var startIndex: Int { 0 }

        public var endIndex: Int { count }

        public var count: Int { layout.storage.layout.count }

        public subscript(index: Int) -> AudioChannelDescription {
            get { layout.storage.layout[index] }
            set { layout.withUnsafeMutablePointer { AudioChannelLayout.UnsafeMutablePointer($0)[index] = newValue } }
        }
    }
}

extension ManagedAudioChannelLayout.ChannelDescriptions: Equatable {

    public static func == (lhs: Self, rhs: Self) -> Bool { lhs.elementsEqual(rhs) }
}

extension ManagedAudioChannelLayout: Equatable {

    public static func == (lhs: ManagedAudioChannelLayout, rhs: ManagedAudioChannelLayout) -> Bool {
        lhs.tag == rhs.tag && lhs.bitmap == rhs.bitmap && lhs.channelDescriptions == rhs.channelDescriptions
    }
}

extension AudioChannelLayout {

    /// How many channels its tag, bitmap or descriptions say it has.
    package var numberOfChannels: Int {
        switch mChannelLayoutTag {
        case kAudioChannelLayoutTag_UseChannelDescriptions: Int(mNumberChannelDescriptions)
        case kAudioChannelLayoutTag_UseChannelBitmap: mChannelBitmap.rawValue.nonzeroBitCount
        default: Int(mChannelLayoutTag & 0xFFFF)
        }
    }
}
