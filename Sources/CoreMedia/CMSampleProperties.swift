import Foundation

// What a sample buffer says of each of its samples.

extension CMSampleBuffer {

    /// A sample's size, times and attachments.
    public struct SampleProperties: Sendable, Equatable {

        /// Nil where it isn't said.
        public var size: Int?

        public var timing: CMSampleTimingInfo

        public var attachments: SampleAttachments

        public init(size: Int? = nil, timing: CMSampleTimingInfo, attachments: SampleAttachments = .init()) {
            self.size = size
            self.timing = timing
            self.attachments = attachments
        }
    }

    /// Samples' sizes: each one's, or that of all of them.
    public enum SizePerSample: Sendable {

        case distinct([Int])

        case uniform(Int)

        subscript(index: Int) -> Int {
            switch self {
            case .distinct(let sizes): sizes[index]
            case .uniform(let size): size
            }
        }
    }

    /// Samples' times: each one's, or the first's, with the others after
    /// it, as long as it is.
    public enum TimingPerSample: Sendable {

        case distinct([CMSampleTimingInfo])

        case sequential(startingAt: CMSampleTimingInfo)

        public static func sequential(
            presentationTimeOfFirstSample: CMTime, uniformDuration: CMTime, decodeTimeOfFirstSample: CMTime = .invalid
        ) -> TimingPerSample {
            .sequential(
                startingAt: CMSampleTimingInfo(
                    duration: uniformDuration, presentationTimeStamp: presentationTimeOfFirstSample, decodeTimeStamp: decodeTimeOfFirstSample))
        }

        subscript(index: Int) -> CMSampleTimingInfo {
            switch self {
            case .distinct(let timings): timings[index]
            case .sequential(let first):
                index == 0
                    ? first
                    : CMSampleTimingInfo(
                        duration: first.duration, presentationTimeStamp: first.presentationTimeStamp + first.duration * Int64(index),
                        decodeTimeStamp: .invalid)
            }
        }

        /// One for all the timings if they're each after the one before.
        init(_ timings: [CMSampleTimingInfo]) {
            let sequence = TimingPerSample.sequential(startingAt: timings[0])
            self = timings.indices.allSatisfy { timings[$0] == sequence[$0] } ? sequence : .distinct(timings)
        }
    }

    /// The properties of a buffer's samples. Sizes and times are kept as
    /// one for all of them where they can be.
    public struct SamplePropertiesCollection: Sendable, RandomAccessCollection, MutableCollection {

        public typealias Index = Int

        public typealias Indices = Range<Int>

        public typealias Element = SampleProperties

        public let count: Int

        /// Nil where no sample's is said. A size of 0 is one that isn't.
        public var sizes: SizePerSample? {
            didSet { check() }
        }

        public var timings: TimingPerSample? {
            didSet { check() }
        }

        public var attachments: [SampleAttachments]? {
            didSet { check() }
        }

        public init() {
            self.init(sampleCount: 0, sizes: nil, timings: nil)
        }

        public init(sampleCount: Int, sizes: SizePerSample?, timings: TimingPerSample?, attachments: [SampleAttachments]? = nil) {
            count = sampleCount
            self.sizes = sizes
            self.timings = timings
            self.attachments = attachments
            check()
        }

        private func check() {
            if case .distinct(let sizes)? = sizes { precondition(sizes.count == count, "there has to be a size for each sample") }
            if case .distinct(let timings)? = timings { precondition(timings.count == count, "there has to be a timing for each sample") }
            if let attachments { precondition(attachments.count == count, "there have to be attachments for each sample") }
        }

        public var startIndex: Int { 0 }

        public var endIndex: Int { count }

        public subscript(position: Int) -> SampleProperties {
            get {
                precondition(indices.contains(position), "the index is out of range")
                return SampleProperties(
                    size: sizes.map { $0[position] }.flatMap { $0 == 0 ? nil : $0 }, timing: timings.map { $0[position] } ?? .invalid,
                    attachments: attachments?[position] ?? SampleAttachments())
            }
            set {
                let old = self[position]
                if newValue.size != old.size {
                    var sizes = indices.map { index in self.sizes.map { $0[index] } ?? 0 }
                    sizes[position] = newValue.size ?? 0
                    self.sizes = .distinct(sizes)
                }
                if newValue.timing != old.timing {
                    var timings = indices.map { index in self.timings.map { $0[index] } ?? .invalid }
                    timings[position] = newValue.timing
                    self.timings = .distinct(timings)
                }
                if newValue.attachments != old.attachments {
                    var attachments = self.attachments ?? indices.map { _ in SampleAttachments() }
                    attachments[position] = newValue.attachments
                    self.attachments = attachments
                }
            }
        }
    }
}

extension CMSampleBuffer.SizePerSample: ExpressibleByArrayLiteral, Equatable {

    public init(arrayLiteral elements: Int...) {
        self = .distinct(elements)
    }

    /// Whether they say the same of as many samples: one for all is equal
    /// to as many as there are, if they're all that.
    public static func == (lhs: CMSampleBuffer.SizePerSample, rhs: CMSampleBuffer.SizePerSample) -> Bool {
        switch (lhs, rhs) {
        case (.uniform(let a), .uniform(let b)): a == b
        case (.distinct(let a), .distinct(let b)): a == b
        case (.uniform(let size), .distinct(let sizes)), (.distinct(let sizes), .uniform(let size)): sizes.allSatisfy { $0 == size }
        }
    }
}

extension CMSampleBuffer.TimingPerSample: ExpressibleByArrayLiteral, Equatable {

    public init(arrayLiteral elements: CMSampleTimingInfo...) {
        self = .distinct(elements)
    }

    public static func == (lhs: CMSampleBuffer.TimingPerSample, rhs: CMSampleBuffer.TimingPerSample) -> Bool {
        switch (lhs, rhs) {
        case (.sequential(let a), .sequential(let b)): a == b
        case (.distinct(let a), .distinct(let b)): a == b
        case (.sequential, .distinct(let timings)): timings.indices.allSatisfy { lhs[$0] == timings[$0] }
        case (.distinct(let timings), .sequential): timings.indices.allSatisfy { rhs[$0] == timings[$0] }
        }
    }
}

extension CMSampleBuffer.SamplePropertiesCollection: ExpressibleByArrayLiteral, Equatable {

    public init(arrayLiteral elements: CMSampleBuffer.SampleProperties...) {
        self.init(elements)
    }

    public init(_ elements: some Collection<Element>) {
        let elements = Array(elements)
        let sizes = elements.map { $0.size ?? 0 }
        self.init(
            sampleCount: elements.count,
            sizes: elements.allSatisfy { $0.size == nil } ? nil : Set(sizes).count == 1 ? .uniform(sizes[0]) : .distinct(sizes),
            timings: elements.isEmpty ? nil : CMSampleBuffer.TimingPerSample(elements.map(\.timing)),
            attachments: elements.allSatisfy { $0.attachments.dictionaryRepresentation.isEmpty } ? nil : elements.map(\.attachments))
    }

    public static func == (lhs: CMSampleBuffer.SamplePropertiesCollection, rhs: CMSampleBuffer.SamplePropertiesCollection) -> Bool {
        lhs.elementsEqual(rhs)
    }
}
