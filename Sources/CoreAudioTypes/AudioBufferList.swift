import Glibc

/// Bytes of audio somewhere in memory, and the channels interleaved in them.
public struct AudioBuffer {

    public var mNumberChannels: UInt32

    public var mDataByteSize: UInt32

    public var mData: UnsafeMutableRawPointer?

    public init() {
        self.init(mNumberChannels: 0, mDataByteSize: 0, mData: nil)
    }

    public init(mNumberChannels: UInt32, mDataByteSize: UInt32, mData: UnsafeMutableRawPointer?) {
        self.mNumberChannels = mNumberChannels
        self.mDataByteSize = mDataByteSize
        self.mData = mData
    }

    /// A buffer of a typed buffer's memory.
    public init<Element>(_ typedBuffer: UnsafeMutableBufferPointer<Element>, numberOfChannels: Int) {
        self.init(
            mNumberChannels: UInt32(numberOfChannels),
            mDataByteSize: UInt32(typedBuffer.count * MemoryLayout<Element>.stride),
            mData: typedBuffer.baseAddress.map(UnsafeMutableRawPointer.init)
        )
    }
}

/// As many buffers as `mNumberBuffers` says: the first here, the rest after
/// it in memory, as in C, where the list is a structure that ends in an
/// array. `UnsafeMutableAudioBufferListPointer` reaches them all.
public struct AudioBufferList {

    public var mNumberBuffers: UInt32

    public var mBuffers: AudioBuffer

    public init() {
        self.init(mNumberBuffers: 0, mBuffers: AudioBuffer())
    }

    public init(mNumberBuffers: UInt32, mBuffers: AudioBuffer) {
        self.mNumberBuffers = mNumberBuffers
        self.mBuffers = mBuffers
    }

    /// The bytes a list of this many buffers takes.
    public static func sizeInBytes(maximumBuffers: Int) -> Int {
        precondition(maximumBuffers >= 1, "a list holds at least one buffer")
        return MemoryLayout<AudioBufferList>.size + (maximumBuffers - 1) * MemoryLayout<AudioBuffer>.stride
    }

    /// A list of this many empty buffers, in memory `free` releases.
    public static func allocate(maximumBuffers: Int) -> UnsafeMutableAudioBufferListPointer {
        let size = sizeInBytes(maximumBuffers: maximumBuffers)
        let memory = calloc(1, size)!.bindMemory(to: AudioBufferList.self, capacity: 1)
        memory.pointee.mNumberBuffers = UInt32(maximumBuffers)
        return UnsafeMutableAudioBufferListPointer(memory)
    }
}

/// A list of buffers as a collection of them.
public struct UnsafeMutableAudioBufferListPointer {

    public var unsafeMutablePointer: UnsafeMutablePointer<AudioBufferList>

    public var unsafePointer: UnsafePointer<AudioBufferList> {
        UnsafePointer(unsafeMutablePointer)
    }

    public init(_ p: UnsafeMutablePointer<AudioBufferList>) {
        unsafeMutablePointer = p
    }

    public init?(_ p: UnsafeMutablePointer<AudioBufferList>?) {
        guard let p else { return nil }
        self.init(p)
    }

    /// The buffers the list says it has.
    public var count: Int {
        get { Int(unsafeMutablePointer.pointee.mNumberBuffers) }
        nonmutating set { unsafeMutablePointer.pointee.mNumberBuffers = UInt32(newValue) }
    }

    private var buffers: UnsafeMutablePointer<AudioBuffer> {
        UnsafeMutableRawPointer(unsafeMutablePointer)
            .advanced(by: MemoryLayout<AudioBufferList>.offset(of: \.mBuffers)!)
            .assumingMemoryBound(to: AudioBuffer.self)
    }
}

extension UnsafeMutableAudioBufferListPointer: MutableCollection, RandomAccessCollection {

    public typealias Index = Int

    public var startIndex: Int { 0 }

    public var endIndex: Int { count }

    public subscript(index: Int) -> AudioBuffer {
        get {
            precondition(index >= 0 && index < count, "no buffer \(index)")
            return buffers[index]
        }
        nonmutating set {
            precondition(index >= 0 && index < count, "no buffer \(index)")
            buffers[index] = newValue
        }
    }
}
