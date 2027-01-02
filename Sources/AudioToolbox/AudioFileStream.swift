import CoreAudioTypes
import Foundation

/// An audio file's bytes, parsed as they come, as Apple's AudioToolbox
/// parses them: what the file says of itself, told as it's found, then its
/// packets. It parses WAVE, AIFF and AIFC, CAF, MPEG-4 of AAC or Apple
/// Lossless whose description comes before its audio, ADTS and MP3.
final class AudioFileStream {

    private let clientData: UnsafeMutableRawPointer

    private let listener: AudioFileStream_PropertyListenerProc

    private let packetsProc: AudioFileStream_PacketsProc

    private let hint: AudioFileTypeID

    /// How C code refers to this stream.
    private(set) var reference: AudioFileStreamID!

    // What's known of the file.

    private var type: AudioFileTypeID?

    private var format: AudioStreamBasicDescription?

    private var formatList: [AudioFormatListItem] = []

    private var cookie: [UInt8] = []

    private var channelLayout: [UInt8] = []

    private var byteCount: Int64?

    private var packetCount: Int64?

    private var maximumPacketSize: UInt32?

    private var dataOffset: Int64?

    private var packetTable: AudioFilePacketTableInfo?

    private var bitRate: UInt32?

    private var isReady = false

    /// Why it can't go on.
    private var failure: OSStatus = noErr

    // How its audio is in packets.

    private enum Packets {
        /// All of one size.
        case constant(UInt32)
        /// Each where a table says.
        case table([AudioFilePacket])
        /// Each starting with a header.
        case framed(AudioFrameHeader)
    }

    private var packets = Packets.constant(1)

    /// An MP3's places by the hundredth of its length, each of 256.
    private var contents: [UInt8]?

    /// What's come before the audio.
    private var header: [UInt8] = []

    /// The start of a packet that's yet to come whole.
    private var partial: [UInt8] = []

    /// Where the next byte is, from the audio's start.
    private var position: Int64 = 0

    /// The next packet, of those in a table.
    private var nextPacket = 0

    /// Whether the next bytes may start within a packet.
    private var isLost = false

    /// The packets given, and their bytes.
    private var givenPackets = 0

    private var givenBytes: Int64 = 0

    /// Changes when the stream moves, or closes, as it's parsing.
    private var generation = 0

    init(clientData: UnsafeMutableRawPointer, listener: @escaping AudioFileStream_PropertyListenerProc,
         packetsProc: @escaping AudioFileStream_PacketsProc, hint: AudioFileTypeID) {
        self.clientData = clientData
        self.listener = listener
        self.packetsProc = packetsProc
        self.hint = hint
        reference = OpaquePointer(Unmanaged.passUnretained(self).toOpaque())
    }

    func close() {
        generation += 1
        failure = kAudioFileStreamError_IllegalOperation
    }

    // MARK: Parsing

    func parse(_ bytes: UnsafeRawBufferPointer, discontinuity: Bool) -> OSStatus {
        guard failure == noErr else { return failure }
        guard !bytes.isEmpty else { return noErr }
        if isReady {
            if discontinuity { loseTrack() }
            if failure == noErr { give(bytes) }
            return failure
        }
        header += bytes
        guard header.count >= Self.leastHeader else { return noErr }
        let parsed = parseHeader()
        if failure == noErr, let start = parsed, isReady {
            let audio = Array(header[min(start, header.count)...])
            header = []
            audio.withUnsafeBytes { give($0) }
        }
        return failure
    }

    /// The bytes it waits for before it says what a file is.
    private static let leastHeader = 128

    private func fail(_ status: OSStatus) -> Int? {
        failure = status
        return nil
    }

    private func found(_ property: AudioFileStreamPropertyID) {
        guard failure == noErr else { return }
        var flags = AudioFileStreamPropertyFlags.propertyIsCached
        listener(clientData, reference, property, &flags)
    }

    private func found(type: AudioFileTypeID) {
        guard self.type == nil else { return }
        self.type = type
        found(kAudioFileStreamProperty_FileFormat)
    }

    private func becomeReady() {
        guard failure == noErr else { return }
        isReady = true
        found(kAudioFileStreamProperty_ReadyToProducePackets)
    }

    /// Reads the header there is. Where the audio's bytes start in it,
    /// once they do.
    private func parseHeader() -> Int? {
        switch (header.big(UInt32.self, at: 0), header.big(UInt32.self, at: 8), header.big(UInt32.self, at: 4)) {
        case (fourCharacterCode("RIFF"), fourCharacterCode("WAVE"), _):
            return parseWAVE()
        case (fourCharacterCode("FORM"), kAudioFileAIFFType, _), (fourCharacterCode("FORM"), kAudioFileAIFCType, _):
            return parseAIFF()
        case (kAudioFileCAFType, _, _):
            return parseCAF()
        case (_, _, fourCharacterCode("ftyp")):
            return parseMPEG4()
        default:
            return parseFrames()
        }
    }

    /// The chunks of a file, up to the one that holds its audio: where that
    /// one is, and its size.
    private func audioChunk(_ audio: UInt32, littleEndian: Bool) -> (offset: Int, size: UInt32)? {
        var offset = 12
        while let type = header.big(UInt32.self, at: offset),
              let size = littleEndian ? header.little(UInt32.self, at: offset + 4) : header.big(UInt32.self, at: offset + 4) {
            if type == audio { return (offset, size) }
            offset += 8 + Int(size) + Int(size & 1)
        }
        return nil
    }

    private func parseWAVE() -> Int? {
        found(type: kAudioFileWAVEType)
        guard let chunk = audioChunk(fourCharacterCode("data"), littleEndian: true) else { return nil }
        let start = chunk.offset + 8
        guard let layout = WAVEFile.read(AudioFileStorage(memory: Array(header[..<start]))) else {
            return fail(kAudioFileStreamError_UnsupportedDataFormat)
        }
        return foundConstant(layout.format, byteCount: Int64(chunk.size), start: start, hasPacketCount: true)
    }

    private func parseAIFF() -> Int? {
        found(type: header.big(UInt32.self, at: 8) ?? 0)
        guard let chunk = audioChunk(fourCharacterCode("SSND"), littleEndian: false) else { return nil }
        guard let blockOffset = header.big(UInt32.self, at: chunk.offset + 8), header.count >= chunk.offset + 16 else { return nil }
        let start = chunk.offset + 16 + Int(blockOffset)
        guard header.count >= start else { return nil }
        guard let (_, layout) = AIFFFile.read(AudioFileStorage(memory: Array(header[..<start]))) else {
            // Its format's after its audio, or missing.
            return fail(kAudioFileStreamError_NotOptimized)
        }
        return foundConstant(layout.format, byteCount: max(0, Int64(chunk.size) - 8 - Int64(blockOffset)), start: start, hasPacketCount: true)
    }

    /// Tells of a file whose packets are all of one size, as linear PCM's.
    private func foundConstant(_ format: AudioStreamBasicDescription, byteCount: Int64, start: Int, hasPacketCount: Bool) -> Int? {
        guard format.mBytesPerPacket > 0 else { return fail(kAudioFileStreamError_UnsupportedDataFormat) }
        packets = .constant(format.mBytesPerPacket)
        self.format = format
        found(kAudioFileStreamProperty_DataFormat)
        maximumPacketSize = format.mBytesPerPacket
        self.byteCount = byteCount
        found(kAudioFileStreamProperty_AudioDataByteCount)
        dataOffset = Int64(start)
        found(kAudioFileStreamProperty_DataOffset)
        // As Apple's, it doesn't count a CAF's.
        packetCount = hasPacketCount ? byteCount / Int64(format.mBytesPerPacket) : 0
        if hasPacketCount { found(kAudioFileStreamProperty_AudioDataPacketCount) }
        becomeReady()
        return start
    }

    private func parseCAF() -> Int? {
        found(type: kAudioFileCAFType)
        var offset = 8
        var layoutChunk: [UInt8] = []
        var hasTable = false
        while let type = header.big(UInt32.self, at: offset), let size = header.big(Int64.self, at: offset + 4) {
            guard size >= 0, size < Int64(Int32.max) || type == fourCharacterCode("data") else { return fail(kAudioFileStreamError_InvalidFile) }
            if type == fourCharacterCode("data") {
                let start = offset + 16
                guard header.count >= start else { return nil }
                guard let layout = CAFFile.read(AudioFileStorage(memory: Array(header[..<start]))) else {
                    return fail(kAudioFileStreamError_InvalidFile)
                }
                return foundCAF(layout, channelLayout: layoutChunk, hasTable: hasTable, start: start)
            }
            let end = offset + 12 + Int(size)
            guard header.count >= end else { return nil }
            if type == fourCharacterCode("chan") { layoutChunk = Array(header[(offset + 12)..<end]) }
            if type == fourCharacterCode("pakt") { hasTable = true }
            offset = end
        }
        return nil
    }

    private func foundCAF(_ layout: AudioFileLayout, channelLayout chunk: [UInt8], hasTable: Bool, start: Int) -> Int? {
        if layout.isConstantBitRate, layout.format.isLinearPCM, !hasTable {
            if let channels = Self.channelLayout(chunk) { channelLayout = channels }
            return foundConstant(layout.format, byteCount: layout.byteCount, start: start, hasPacketCount: false)
        }
        format = layout.format
        found(kAudioFileStreamProperty_DataFormat)
        cookie = layout.cookie
        if !cookie.isEmpty { found(kAudioFileStreamProperty_MagicCookieData) }
        if let channels = Self.channelLayout(chunk) {
            channelLayout = channels
            found(kAudioFileStreamProperty_ChannelLayout)
        }
        if hasTable {
            packetTable = AudioFilePacketTableInfo(mNumberValidFrames: layout.soundFrames, mPrimingFrames: layout.priming, mRemainderFrames: layout.remainder)
            packetCount = layout.packetCount
            found(kAudioFileStreamProperty_PacketTableInfo)
            maximumPacketSize = layout.maximumPacketSize
            found(kAudioFileStreamProperty_MaximumPacketSize)
        }
        byteCount = layout.byteCount
        found(kAudioFileStreamProperty_AudioDataByteCount)
        dataOffset = Int64(start)
        found(kAudioFileStreamProperty_DataOffset)
        if layout.isConstantBitRate {
            packets = .constant(layout.format.mBytesPerPacket)
            maximumPacketSize = layout.format.mBytesPerPacket
        } else {
            // Its packets can't be told apart without a table.
            guard hasTable else { return fail(kAudioFileStreamError_NotOptimized) }
            packets = .table(layout.packets)
        }
        becomeReady()
        return start
    }

    /// A CAF's channel layout, in this machine's order.
    private static func channelLayout(_ chunk: [UInt8]) -> [UInt8]? {
        guard let count = chunk.big(UInt32.self, at: 8), chunk.count >= 12 + Int(count) * 20 else { return nil }
        var writer = ByteWriter()
        for field in 0..<(3 + Int(count) * 5) { writer.little(chunk.big(UInt32.self, at: field * 4) ?? 0) }
        return writer.bytes
    }

    private func parseMPEG4() -> Int? {
        let brand = header.big(UInt32.self, at: 8)
        found(type: brand == fourCharacterCode("M4A ") ? kAudioFileM4AType : brand == fourCharacterCode("M4B ") ? kAudioFileM4BType : kAudioFileMPEG4Type)
        var offset = 0
        var hasMovie = false
        while let small = header.big(UInt32.self, at: offset), let type = header.big(UInt32.self, at: offset + 4) {
            var contents = offset + 8
            var size = UInt64(small)
            if size == 1 {
                guard let large = header.big(UInt64.self, at: offset + 8) else { return nil }
                size = large
                contents += 8
            }
            if type == fourCharacterCode("mdat") {
                // The audio can't be told apart before the movie's come.
                guard hasMovie else { return fail(kAudioFileStreamError_NotOptimized) }
                guard let (_, layout) = MPEG4File.read(AudioFileStorage(memory: Array(header[..<contents]))) else {
                    return fail(kAudioFileStreamError_UnsupportedDataFormat)
                }
                return foundMPEG4(layout, start: contents)
            }
            guard size >= UInt64(contents - offset), size < UInt64(Int32.max) else { return fail(kAudioFileStreamError_InvalidFile) }
            if type == fourCharacterCode("moov"), header.count >= offset + Int(size) { hasMovie = true }
            offset += Int(size)
        }
        return nil
    }

    private func foundMPEG4(_ layout: AudioFileLayout, start: Int) -> Int? {
        guard !layout.packets.isEmpty else { return fail(kAudioFileStreamError_NotOptimized) }
        packets = .table(layout.packets)
        found(kAudioFileStreamProperty_RestrictsRandomAccess)
        cookie = layout.cookie
        format = layout.format
        if layout.format.mFormatID == kAudioFormatAppleLossless {
            if let described = appleLosslessDescription(cookie: cookie) { format = described }
            formatList = format.map { [AudioFormatListItem(mASBD: $0, mChannelLayoutTag: channelLayoutTag(codedChannels: $0.mChannelsPerFrame))] } ?? []
        } else if let described = audioSpecificConfig(inCookie: cookie).flatMap(AACStreamFormat.init(audioSpecificConfig:)) {
            format = described.description
            formatList = described.formatList
        }
        found(kAudioFileStreamProperty_DataFormat)
        found(kAudioFileStreamProperty_MagicCookieData)
        if !formatList.isEmpty { found(kAudioFileStreamProperty_FormatList) }
        byteCount = layout.byteCount
        found(kAudioFileStreamProperty_AudioDataByteCount)
        packetCount = layout.packetCount
        found(kAudioFileStreamProperty_AudioDataPacketCount)
        maximumPacketSize = layout.maximumPacketSize
        found(kAudioFileStreamProperty_MaximumPacketSize)
        dataOffset = layout.dataOffset
        found(kAudioFileStreamProperty_DataOffset)
        if layout.validFrames != nil {
            packetTable = AudioFilePacketTableInfo(mNumberValidFrames: layout.soundFrames, mPrimingFrames: layout.priming, mRemainderFrames: layout.remainder)
            found(kAudioFileStreamProperty_PacketTableInfo)
        }
        position = Int64(start) - layout.dataOffset
        becomeReady()
        return start
    }

    // MARK: Frames

    /// ADTS or MP3, whose packets each have a header, after any ID3 tag.
    private func parseFrames() -> Int? {
        var start = 0
        while header.count >= start + 10, header[start..<(start + 3)].elementsEqual("ID3".utf8) {
            // Its size is of seven bits a byte, without its header and footer.
            let size = header[(start + 6)..<(start + 10)].reduce(0) { $0 << 7 | Int($1 & 0x7F) }
            start += 10 + size + (header[start + 5] & 0x10 != 0 ? 10 : 0)
        }
        guard header.count >= start + AudioFrameHeader.size else { return nil }
        var first = header.withUnsafeBytes { AudioFrameHeader($0, at: start) }
        if let found = first, let next = follower(of: found, at: start), next == false { first = nil }
        if first == nil, hint == kAudioFileAAC_ADTSType || hint == kAudioFileMP3Type {
            // Told what it is, it looks for where it starts.
            for offset in start..<(header.count - AudioFrameHeader.size) {
                guard let found = header.withUnsafeBytes({ AudioFrameHeader($0, at: offset) }), found.type == hint,
                      follower(of: found, at: offset) != false else { continue }
                first = found
                start = offset
                break
            }
            if first == nil, header.count < 65536 { return nil }
        }
        guard let first else { return fail(kAudioFileStreamError_UnsupportedFileType) }
        packets = .framed(first)
        maximumPacketSize = 0
        if first.type == kAudioFileAAC_ADTSType { return foundADTS(first, start: start) }
        // Its first frame may hold what's known of the rest, and no sound.
        guard header.count >= start + first.length else { return nil }
        return foundMP3(first, start: start)
    }

    /// Whether another frame follows one: nil if that's yet to come.
    private func follower(of frame: AudioFrameHeader, at offset: Int) -> Bool? {
        let next = offset + frame.length
        guard header.count >= next + AudioFrameHeader.size else { return nil }
        return header.withUnsafeBytes { AudioFrameHeader($0, at: next) }.map { frame.isLike($0) } ?? false
    }

    private func foundADTS(_ first: AudioFrameHeader, start: Int) -> Int? {
        found(type: kAudioFileAAC_ADTSType)
        let configuration = audioSpecificConfig(objectType: first.objectType, sampleRate: first.sampleRate, channels: Int(first.channels))
        let described = AACStreamFormat(sampleRate: first.sampleRate, channels: first.channels)
        cookie = elementaryStreamDescriptor(audioSpecificConfig: configuration, averageBitRate: 0, maximumBitRate: 0)
        found(kAudioFileStreamProperty_MagicCookieData)
        formatList = described.formatList
        found(kAudioFileStreamProperty_FormatList)
        format = described.description
        found(kAudioFileStreamProperty_DataFormat)
        var layout = AudioChannelLayout()
        layout.mChannelLayoutTag = channelLayoutTag(codedChannels: first.channels)
        channelLayout = withUnsafeBytes(of: layout) { Array($0) }
        found(kAudioFileStreamProperty_ChannelLayout)
        dataOffset = Int64(start)
        found(kAudioFileStreamProperty_DataOffset)
        becomeReady()
        return start
    }

    private func foundMP3(_ first: AudioFrameHeader, start: Int) -> Int? {
        var start = start
        if let tag = MP3Tag(Array(header[start..<(start + first.length)]), first) {
            // The tag's frame isn't sound: the audio starts after it.
            start += first.length
            contents = tag.contents
            if let frames = tag.frames, frames > 0, let bytes = tag.bytes, bytes > first.length {
                let audio = Int64(bytes) - Int64(first.length)
                bitRate = UInt32(clamping: Int64(Double(audio) * 8 * first.sampleRate / (Double(frames) * Double(first.frames))))
                found(kAudioFileStreamProperty_BitRate)
                byteCount = audio
                found(kAudioFileStreamProperty_AudioDataByteCount)
                packetCount = Int64(frames)
                found(kAudioFileStreamProperty_AudioDataPacketCount)
                let total = Int64(frames) * Int64(first.frames)
                if let (priming, remainder) = tag.gaps, total >= Int64(priming + remainder) {
                    packetTable = AudioFilePacketTableInfo(mNumberValidFrames: total - Int64(priming + remainder), mPrimingFrames: priming, mRemainderFrames: remainder)
                    found(kAudioFileStreamProperty_PacketTableInfo)
                }
            }
        }
        found(type: kAudioFileMP3Type)
        format = AudioStreamBasicDescription(mSampleRate: first.sampleRate, mFormatID: kAudioFormatMPEGLayer3, mFormatFlags: 0, mBytesPerPacket: 0,
                                             mFramesPerPacket: first.frames, mBytesPerFrame: 0, mChannelsPerFrame: first.channels, mBitsPerChannel: 0, mReserved: 0)
        found(kAudioFileStreamProperty_DataFormat)
        dataOffset = Int64(start)
        found(kAudioFileStreamProperty_DataOffset)
        becomeReady()
        return start
    }

    // MARK: Packets

    /// The bytes to come don't follow those before.
    private func loseTrack() {
        switch packets {
        case .constant:
            // As Apple's, only a CAF's go on: there's no telling where in a
            // packet they start.
            if type != kAudioFileCAFType { failure = kAudioFileStreamError_DiscontinuityCantRecover }
        case .table(let table):
            // They start with the next packet, or the one that's cut short.
            if table.indices.contains(nextPacket) { position = table[nextPacket].offset }
        case .framed:
            isLost = true
        }
        partial = []
    }

    /// Gives the packets that are whole in the audio's next bytes: one that
    /// started before them by itself, then the rest together.
    private func give(_ bytes: UnsafeRawBufferPointer) {
        switch packets {
        case .constant(let size): giveConstant(bytes, Int(size))
        case .table(let table): giveTable(bytes, table)
        case .framed(let first): giveFrames(bytes, first)
        }
    }

    /// Gives packets. Whether the stream is still where it was after.
    private func give(_ bytes: UnsafeRawBufferPointer, packets count: Int, _ descriptions: [AudioStreamPacketDescription]?) -> Bool {
        guard let base = bytes.baseAddress, count > 0 else { return true }
        let before = generation
        givenPackets += count
        givenBytes += Int64(bytes.count) - (descriptions?.first?.mStartOffset ?? 0)
        if var descriptions {
            descriptions.withUnsafeMutableBufferPointer {
                packetsProc(clientData, UInt32(bytes.count), UInt32(count), base, $0.baseAddress)
            }
        } else {
            packetsProc(clientData, UInt32(bytes.count), UInt32(count), base, nil)
        }
        return generation == before
    }

    /// Moves bytes to the partial packet, until it has `count`.
    private func fill(to count: Int, _ bytes: UnsafeRawBufferPointer, _ offset: inout Int) -> Bool {
        let taken = min(max(0, count - partial.count), bytes.count - offset)
        partial += bytes[offset..<(offset + taken)]
        offset += taken
        return partial.count >= count
    }

    private func takePartial() -> [UInt8] {
        defer { partial = [] }
        return partial
    }

    private func giveConstant(_ all: UnsafeRawBufferPointer, _ size: Int) {
        // What follows the audio isn't.
        let (rest, overflow) = (byteCount ?? .max).subtractingReportingOverflow(position)
        let left = overflow ? .max : max(0, rest)
        let bytes = UnsafeRawBufferPointer(rebasing: all.prefix(Int(clamping: left)))
        position += Int64(bytes.count)
        var offset = 0
        if !partial.isEmpty {
            guard fill(to: size, bytes, &offset) else { return }
            guard takePartial().withUnsafeBytes({ give($0, packets: 1, nil) }) else { return }
        }
        let whole = (bytes.count - offset) / size
        let end = offset + whole * size
        partial = Array(bytes[end...])
        _ = give(UnsafeRawBufferPointer(rebasing: bytes[offset..<end]), packets: whole, nil)
    }

    private func giveTable(_ bytes: UnsafeRawBufferPointer, _ table: [AudioFilePacket]) {
        var offset = 0
        let largest = type == kAudioFileCAFType ? 0 : Int(maximumPacketSize ?? 0)
        while nextPacket < table.count, offset < bytes.count {
            let packet = table[nextPacket]
            if !partial.isEmpty {
                let before = offset
                let isWhole = fill(to: Int(packet.size), bytes, &offset)
                position += Int64(offset - before)
                guard isWhole else { return }
                nextPacket += 1
                let description = AudioStreamPacketDescription(mStartOffset: 0, mVariableFramesInPacket: variableFrames(packet), mDataByteSize: packet.size)
                guard takePartial().withUnsafeBytes({ give($0, packets: 1, [description]) }) else { return }
                continue
            }
            let gap = packet.offset - position
            if gap < 0 {
                // It's passed.
                nextPacket += 1
                continue
            }
            let skipped = Int(clamping: min(gap, Int64(bytes.count - offset)))
            offset += skipped
            position += Int64(skipped)
            guard offset < bytes.count else { return }
            let available = bytes.count - offset
            // As many as follow one another. As Apple's, an MPEG-4 file's
            // come as many at once as would fit were they all the largest.
            let most = largest > 0 ? max(1, available / largest) : Int.max
            var descriptions: [AudioStreamPacketDescription] = []
            var length = 0
            while nextPacket < table.count, descriptions.count < most {
                let next = table[nextPacket]
                guard next.offset == packet.offset + Int64(length), length + Int(next.size) <= available else { break }
                descriptions.append(AudioStreamPacketDescription(mStartOffset: Int64(length), mVariableFramesInPacket: variableFrames(next), mDataByteSize: next.size))
                length += Int(next.size)
                nextPacket += 1
            }
            if descriptions.isEmpty {
                partial = Array(bytes[offset...])
                position += Int64(available)
                return
            }
            let run = UnsafeRawBufferPointer(rebasing: bytes[offset..<(offset + length)])
            offset += length
            position += Int64(length)
            guard give(run, packets: descriptions.count, descriptions) else { return }
        }
    }

    private func variableFrames(_ packet: AudioFilePacket) -> UInt32 {
        format?.mFramesPerPacket == 0 ? packet.frames : 0
    }

    private func giveFrames(_ bytes: UnsafeRawBufferPointer, _ first: AudioFrameHeader) {
        var offset = 0
        // The one that started before these bytes.
        while !partial.isEmpty {
            guard fill(to: AudioFrameHeader.size, bytes, &offset) else { return }
            guard let frame = partial.withUnsafeBytes({ AudioFrameHeader($0, at: 0) }), frame.isLike(first) else {
                // It isn't one.
                partial.removeFirst()
                if let next = partial.withUnsafeBytes({ nextFrame($0, from: 0, first) }) { partial.removeFirst(next) } else { partial = [] }
                continue
            }
            guard fill(to: frame.length, bytes, &offset) else { return }
            let packet = Array(partial[..<frame.length])
            partial.removeFirst(frame.length)
            guard packet.withUnsafeBytes({ give($0, packets: 1, [frame.packet(at: 0)]) }) else { return }
        }
        if isLost {
            guard let start = nextFrame(bytes, from: offset, first) else { return }
            // As Apple's, what's before an MP3's isn't given.
            if first.type == kAudioFileMP3Type { offset = start }
            isLost = false
        }
        // Those whole in them, with whatever is between.
        var descriptions: [AudioStreamPacketDescription] = []
        var end = offset
        while let start = nextFrame(bytes, from: end, first) {
            guard let frame = AudioFrameHeader(bytes, at: start), start + frame.length <= bytes.count else {
                partial = Array(bytes[start...])
                break
            }
            descriptions.append(frame.packet(at: start - offset))
            end = start + frame.length
        }
        _ = give(UnsafeRawBufferPointer(rebasing: bytes[offset..<end]), packets: descriptions.count, descriptions)
    }

    /// Where a frame like `first` starts, or may, at the end of the bytes.
    private func nextFrame(_ bytes: UnsafeRawBufferPointer, from start: Int, _ first: AudioFrameHeader) -> Int? {
        var offset = start
        while offset < bytes.count {
            guard offset + AudioFrameHeader.size <= bytes.count else {
                if bytes[offset] == 0xFF, offset + 1 == bytes.count || bytes[offset + 1] & 0xE0 == 0xE0 { return offset }
                offset += 1
                continue
            }
            if let frame = AudioFrameHeader(bytes, at: offset), frame.isLike(first) {
                // One where none was expected has another after it.
                let next = offset + frame.length
                if offset == start && !isLost || next + AudioFrameHeader.size > bytes.count { return offset }
                if let following = AudioFrameHeader(bytes, at: next), following.isLike(first) { return offset }
            }
            offset += 1
        }
        return nil
    }

    // MARK: Moving

    /// The bytes of a packet, on average: what the file says, or those
    /// given so far.
    private var averagePacketSize: Double? {
        if let byteCount, let packetCount, packetCount > 0 { return Double(byteCount) / Double(packetCount) }
        return averageGivenSize
    }

    private var averageGivenSize: Double? { givenPackets > 0 ? Double(givenBytes) / Double(givenPackets) : nil }

    /// Moves to a packet: its offset, from the audio's start, where the
    /// next bytes parsed are to be from.
    func seek(to packet: Int64) -> (OSStatus, Int64, AudioFileStreamSeekFlags) {
        guard isReady else { return (kAudioFileStreamError_DataUnavailable, 0, []) }
        var offset: Int64 = 0
        var flags: AudioFileStreamSeekFlags = []
        switch packets {
        case .constant(let size):
            offset = packet.multipliedReportingOverflow(by: Int64(size)).partialValue
        case .table(let table):
            let isCAF = type == kAudioFileCAFType
            guard packet >= 0, isCAF || packet != table.count else { return (isCAF ? -1 : kAudioFileStreamError_InvalidPacketOffset, 0, []) }
            guard packet < table.count else { return (isCAF ? kAudioFileEndOfFileError : kAudioFileStreamError_DataUnavailable, 0, []) }
            offset = table[Int(packet)].offset
            nextPacket = Int(packet)
        case .framed:
            let estimate = contentsOffset(packet) ?? averageGivenSize.map { Double(max(0, packet)) * $0 }
            guard let estimate else {
                guard packet <= 0 else { return (kAudioFileStreamError_DataUnavailable, 0, []) }
                break
            }
            offset = Int64(exactly: estimate.rounded(.down)) ?? .max
            flags = .offsetIsEstimated
            isLost = true
        }
        generation += 1
        partial = []
        // Far from either end of what a position holds.
        position = min(max(offset, -(1 << 62)), 1 << 62)
        return (noErr, offset, flags)
    }

    /// Where an MP3's table of contents says a packet is, about.
    private func contentsOffset(_ packet: Int64) -> Double? {
        guard let contents, let packetCount, packetCount > 0, let byteCount else { return nil }
        let percent = Double(max(0, packet)) / Double(packetCount) * 100
        guard percent < 100 else { return Double(byteCount) }
        let index = Int(percent)
        let low = Double(contents[index]), high = index < 99 ? Double(contents[index + 1]) : 256
        return (low + (high - low) * (percent - Double(index))) / 256 * Double(byteCount)
    }

    // MARK: Properties

    /// A property's value: for one that translates, of what's `given`.
    func property(_ id: AudioFileStreamPropertyID, given: UnsafeRawBufferPointer?) -> (status: OSStatus, size: Int, bytes: [UInt8]) {
        func value<T>(_ value: T?, missing: OSStatus? = nil) -> (OSStatus, Int, [UInt8]) {
            guard let value else {
                return (missing ?? (isReady ? kAudioFileStreamError_ValueUnknown : kAudioFileStreamError_DataUnavailable), MemoryLayout<T>.size, [])
            }
            return (noErr, MemoryLayout<T>.size, withUnsafeBytes(of: value) { Array($0) })
        }
        func data(_ bytes: [UInt8]) -> (OSStatus, Int, [UInt8]) {
            guard !bytes.isEmpty else { return (isReady ? kAudioFileStreamError_ValueUnknown : kAudioFileStreamError_DataUnavailable, 0, []) }
            return (noErr, bytes.count, bytes)
        }
        func translation<T>(_ empty: T, _ translate: (T) -> T?) -> (OSStatus, Int, [UInt8]) {
            let size = MemoryLayout<T>.size
            guard isReady else { return (kAudioFileStreamError_DataUnavailable, size, []) }
            guard let given else { return (noErr, size, []) }
            guard given.count == size else { return (kAudioFileStreamError_BadPropertySize, size, []) }
            return value(translate(given.loadUnaligned(as: T.self)), missing: kAudioFileStreamError_DataUnavailable)
        }
        switch id {
        case kAudioFileStreamProperty_ReadyToProducePackets:
            return value(UInt32(isReady ? 1 : 0))
        case kAudioFileStreamProperty_FileFormat:
            return value(type)
        case kAudioFileStreamProperty_DataFormat:
            return value(format)
        case kAudioFileStreamProperty_FormatList:
            return data(formatList.withUnsafeBytes { Array($0) })
        case kAudioFileStreamProperty_MagicCookieData:
            return data(cookie)
        case kAudioFileStreamProperty_ChannelLayout:
            return data(channelLayout)
        case kAudioFileStreamProperty_AudioDataByteCount:
            return value(byteCount.map(UInt64.init(clamping:)))
        case kAudioFileStreamProperty_AudioDataPacketCount:
            return value(packetCount.map(UInt64.init(clamping:)))
        case kAudioFileStreamProperty_MaximumPacketSize:
            return value(maximumPacketSize)
        case kAudioFileStreamProperty_DataOffset:
            return value(dataOffset)
        case kAudioFileStreamProperty_PacketTableInfo:
            return value(packetTable)
        case kAudioFileStreamProperty_PacketSizeUpperBound:
            return value(UInt32?.none)
        case kAudioFileStreamProperty_RestrictsRandomAccess:
            return value(UInt32(0))
        case kAudioFileStreamProperty_AverageBytesPerPacket:
            let isExact = switch packets {
            case .constant: true
            case .table: type == kAudioFileCAFType
            case .framed: false
            }
            return value(isReady ? isExact ? constantPacketSize ?? averagePacketSize : averageGivenSize : nil, missing: kAudioFileStreamError_DataUnavailable)
        case kAudioFileStreamProperty_BitRate:
            if let bitRate { return value(bitRate) }
            // A frame says, once one's come.
            if case .framed(let first) = packets, givenPackets > 0, first.bitRate > 0 { return value(first.bitRate) }
            return value(UInt32?.none, missing: kAudioFileStreamError_DataUnavailable)
        case kAudioFileStreamProperty_PacketToFrame:
            return translation(AudioFramePacketTranslation()) { given in
                guard let frames = format?.mFramesPerPacket, frames > 0 else { return nil }
                var given = given
                given.mFrame = given.mPacket.multipliedReportingOverflow(by: Int64(frames)).partialValue
                return given
            }
        case kAudioFileStreamProperty_FrameToPacket:
            return translation(AudioFramePacketTranslation()) { given in
                guard let frames = format?.mFramesPerPacket, frames > 0 else { return nil }
                let (packet, offset) = given.mFrame.quotientAndRemainder(dividingBy: Int64(frames))
                return AudioFramePacketTranslation(mFrame: given.mFrame, mPacket: packet, mFrameOffsetInPacket: UInt32(clamping: offset))
            }
        case kAudioFileStreamProperty_PacketToByte:
            if case .table(let table) = packets, type == kAudioFileCAFType, let given, given.count == MemoryLayout<AudioBytePacketTranslation>.size,
               !table.indices.contains(Int(clamping: given.loadUnaligned(as: AudioBytePacketTranslation.self).mPacket)) {
                return (kAudioFileStreamError_InvalidPacketOffset, given.count, [])
            }
            return translation(AudioBytePacketTranslation(), byte(ofPacket:))
        case kAudioFileStreamProperty_ByteToPacket:
            return translation(AudioBytePacketTranslation(), packet(atByte:))
        default:
            return (kAudioFileStreamError_UnsupportedProperty, 0, [])
        }
    }

    private var constantPacketSize: Double? {
        if case .constant(let size) = packets { return Double(size) }
        return nil
    }

    private func byte(ofPacket given: AudioBytePacketTranslation) -> AudioBytePacketTranslation? {
        var given = given
        given.mFlags = []
        switch packets {
        case .constant(let size):
            given.mByte = given.mPacket.multipliedReportingOverflow(by: Int64(size)).partialValue
        case .table(let table) where type == kAudioFileCAFType:
            given.mByte = table[Int(given.mPacket)].offset
        default:
            guard let average = averagePacketSize else { return nil }
            given.mByte = Int64(exactly: (Double(given.mPacket) * average).rounded(.down)) ?? .max
            given.mFlags = .bytePacketTranslationFlag_IsEstimate
        }
        return given
    }

    private func packet(atByte given: AudioBytePacketTranslation) -> AudioBytePacketTranslation? {
        var given = given
        given.mFlags = []
        if case .constant(let size) = packets {
            let (packet, offset) = given.mByte.quotientAndRemainder(dividingBy: Int64(size))
            given.mPacket = packet
            given.mByteOffsetInPacket = UInt32(clamping: offset)
            return given
        }
        if case .table(let table) = packets, type == kAudioFileCAFType, let byteCount, (0..<byteCount).contains(given.mByte) {
            // The last that starts by it.
            var low = 0, high = table.count
            while low < high {
                let middle = (low + high) / 2
                if table[middle].offset <= given.mByte { low = middle + 1 } else { high = middle }
            }
            guard low > 0 else { return nil }
            given.mPacket = Int64(low - 1)
            given.mByteOffsetInPacket = UInt32(clamping: given.mByte - table[low - 1].offset)
            return given
        }
        guard let average = averagePacketSize, average > 0 else { return nil }
        let packet = (Double(given.mByte) / average).rounded(.down)
        given.mPacket = Int64(exactly: packet) ?? .max
        given.mByteOffsetInPacket = UInt32(max(0, min(Double(UInt32.max), (Double(given.mByte) / average - packet) * average)))
        given.mFlags = .bytePacketTranslationFlag_IsEstimate
        return given
    }
}

// MARK: - Frames

/// The header of an ADTS or MP3 frame.
struct AudioFrameHeader: Equatable {

    /// The bytes that hold either's header.
    static let size = 7

    var type: AudioFileTypeID

    var sampleRate: Double

    var channels: UInt32

    /// The frames of sound in it.
    var frames: UInt32

    /// Its bytes, with its header's.
    var length: Int

    /// The header's bytes that aren't part of the packet: all of ADTS's,
    /// none of MP3's.
    var headerLength: Int

    /// AAC's kind.
    var objectType = 0

    /// The bytes of MP3's header and its channels' description, after which
    /// an encoder's tag is.
    var sideLength = 0

    var bitRate: UInt32 = 0

    private static let mpeg1BitRates: [UInt32] = [0, 32, 40, 48, 56, 64, 80, 96, 112, 128, 160, 192, 224, 256, 320]

    private static let mpeg2BitRates: [UInt32] = [0, 8, 16, 24, 32, 40, 48, 56, 64, 80, 96, 112, 128, 144, 160]

    init?(_ bytes: UnsafeRawBufferPointer, at offset: Int) {
        guard offset + Self.size <= bytes.count, bytes[offset] == 0xFF, bytes[offset + 1] & 0xE0 == 0xE0 else { return nil }
        let second = bytes[offset + 1], third = bytes[offset + 2], fourth = bytes[offset + 3]
        if second & 0xF6 == 0xF0 {
            let rate = Int(third >> 2 & 0xF), configuration = Int(third & 1) << 2 | Int(fourth >> 6)
            guard AACStreamFormat.sampleRates.indices.contains(rate), configuration > 0 else { return nil }
            type = kAudioFileAAC_ADTSType
            sampleRate = AACStreamFormat.sampleRates[rate]
            channels = AACStreamFormat.channels(configuration: configuration)
            frames = 1024
            objectType = Int(third >> 6) + 1
            headerLength = second & 1 == 1 ? 7 : 9
            length = Int(fourth & 3) << 11 | Int(bytes[offset + 4]) << 3 | Int(bytes[offset + 5] >> 5)
            guard length > headerLength else { return nil }
            return
        }
        // MPEG 1, 2 or 2.5, of layer 3.
        let version = second >> 3 & 3, rate = Int(third >> 2 & 3), index = Int(third >> 4)
        guard version != 1, second >> 1 & 3 == 1, rate < 3, (1..<15).contains(index) else { return nil }
        let isFirst = version == 3
        type = kAudioFileMP3Type
        sampleRate = [44100, 48000, 32000][rate] / (isFirst ? 1 : version == 2 ? 2 : 4)
        channels = fourth >> 6 == 3 ? 1 : 2
        frames = isFirst ? 1152 : 576
        bitRate = (isFirst ? Self.mpeg1BitRates : Self.mpeg2BitRates)[index] * 1000
        length = Int(frames) / 8 * Int(bitRate) / Int(sampleRate) + Int(third >> 1 & 1)
        headerLength = 0
        sideLength = 4 + (isFirst ? (channels == 1 ? 17 : 32) : (channels == 1 ? 9 : 17))
    }

    /// Whether both are of one stream.
    func isLike(_ other: AudioFrameHeader) -> Bool {
        type == other.type && sampleRate == other.sampleRate && frames == other.frames && (type == kAudioFileMP3Type || channels == other.channels)
    }

    func packet(at offset: Int) -> AudioStreamPacketDescription {
        AudioStreamPacketDescription(mStartOffset: Int64(offset + headerLength), mVariableFramesInPacket: 0, mDataByteSize: UInt32(length - headerLength))
    }
}

/// What an encoder says of an MP3 in its first frame: a Xing tag, and
/// LAME's after it.
private struct MP3Tag {

    var frames: UInt32?

    var bytes: UInt32?

    var contents: [UInt8]?

    /// The frames before the sound and after it.
    var gaps: (priming: Int32, remainder: Int32)?

    init?(_ frame: [UInt8], _ header: AudioFrameHeader) {
        var offset = header.sideLength
        let kind = frame.big(UInt32.self, at: offset)
        guard kind == fourCharacterCode("Xing") || kind == fourCharacterCode("Info"), let flags = frame.big(UInt32.self, at: offset + 4) else { return nil }
        offset += 8
        if flags & 1 != 0 {
            frames = frame.big(UInt32.self, at: offset)
            offset += 4
        }
        if flags & 2 != 0 {
            bytes = frame.big(UInt32.self, at: offset)
            offset += 4
        }
        if flags & 4 != 0 {
            // It's even for one of a constant rate, whose average does.
            if kind == fourCharacterCode("Xing"), frame.count >= offset + 100 { contents = Array(frame[offset..<(offset + 100)]) }
            offset += 100
        }
        if flags & 8 != 0 { offset += 4 }
        // The encoder's name is nine bytes, and its gaps at 21, of 12 bits.
        guard frame.count >= offset + 24, frame[offset] != 0 else { return }
        let gap = frame[(offset + 21)..<(offset + 24)].reduce(Int32(0)) { $0 << 8 | Int32($1) }
        gaps = (gap >> 12, gap & 0xFFF)
    }
}

// MARK: - Functions

private func fileStream(_ reference: AudioFileStreamID) -> AudioFileStream {
    Unmanaged<AudioFileStream>.fromOpaque(UnsafeRawPointer(reference)).takeUnretainedValue()
}

/// Makes a parser of an audio file's bytes, which calls back with what it
/// finds. The hint is for a file that doesn't start as its kind does.
@discardableResult
public func AudioFileStreamOpen(
    _ inClientData: UnsafeMutableRawPointer?,
    _ inPropertyListenerProc: @escaping AudioFileStream_PropertyListenerProc,
    _ inPacketsProc: @escaping AudioFileStream_PacketsProc,
    _ inFileTypeHint: AudioFileTypeID,
    _ outAudioFileStream: UnsafeMutablePointer<AudioFileStreamID?>
) -> OSStatus {
    // Callbacks take it as it is: C's may be null, but Swift's type isn't.
    let clientData = inClientData ?? UnsafeMutableRawPointer(bitPattern: 1)!
    let stream = AudioFileStream(clientData: clientData, listener: inPropertyListenerProc, packetsProc: inPacketsProc, hint: inFileTypeHint)
    _ = Unmanaged.passRetained(stream)
    outAudioFileStream.pointee = stream.reference
    return noErr
}

/// Parses the file's next bytes, calling back with the properties and
/// packets in them.
@discardableResult
public func AudioFileStreamParseBytes(
    _ inAudioFileStream: AudioFileStreamID,
    _ inDataByteSize: UInt32,
    _ inData: UnsafeRawPointer?,
    _ inFlags: AudioFileStreamParseFlags
) -> OSStatus {
    let stream = fileStream(inAudioFileStream)
    // A callback may close it.
    return withExtendedLifetime(stream) {
        stream.parse(UnsafeRawBufferPointer(start: inData, count: inData == nil ? 0 : Int(inDataByteSize)), discontinuity: inFlags.contains(.discontinuity))
    }
}

/// Moves to a packet: gives the offset, from the audio's start, that the
/// next bytes parsed are to be from.
@discardableResult
public func AudioFileStreamSeek(
    _ inAudioFileStream: AudioFileStreamID,
    _ inPacketOffset: Int64,
    _ outDataByteOffset: UnsafeMutablePointer<Int64>,
    _ ioFlags: UnsafeMutablePointer<AudioFileStreamSeekFlags>
) -> OSStatus {
    let (status, offset, flags) = fileStream(inAudioFileStream).seek(to: inPacketOffset)
    guard status == noErr else { return status }
    outDataByteOffset.pointee = offset
    ioFlags.pointee = flags
    return noErr
}

/// A property's size. None can be set.
@discardableResult
public func AudioFileStreamGetPropertyInfo(
    _ inAudioFileStream: AudioFileStreamID,
    _ inPropertyID: AudioFileStreamPropertyID,
    _ outPropertyDataSize: UnsafeMutablePointer<UInt32>?,
    _ outWritable: UnsafeMutablePointer<DarwinBoolean>?
) -> OSStatus {
    let (status, size, _) = fileStream(inAudioFileStream).property(inPropertyID, given: nil)
    // As Apple's, these have a size whether or not there's a value.
    let hasSize = [
        kAudioFileStreamProperty_PacketTableInfo, kAudioFileStreamProperty_PacketSizeUpperBound, kAudioFileStreamProperty_BitRate,
        kAudioFileStreamProperty_AverageBytesPerPacket, kAudioFileStreamProperty_PacketToFrame, kAudioFileStreamProperty_FrameToPacket,
        kAudioFileStreamProperty_PacketToByte, kAudioFileStreamProperty_ByteToPacket,
    ].contains(inPropertyID)
    guard status == noErr || hasSize else { return status }
    outPropertyDataSize?.pointee = UInt32(size)
    outWritable?.pointee = false
    return noErr
}

/// Copies a property into `outPropertyData`, which holds exactly its size,
/// or for the list of formats, at least.
@discardableResult
public func AudioFileStreamGetProperty(
    _ inAudioFileStream: AudioFileStreamID,
    _ inPropertyID: AudioFileStreamPropertyID,
    _ ioPropertyDataSize: UnsafeMutablePointer<UInt32>,
    _ outPropertyData: UnsafeMutableRawPointer
) -> OSStatus {
    let room = Int(ioPropertyDataSize.pointee)
    let (status, size, bytes) = fileStream(inAudioFileStream).property(inPropertyID, given: UnsafeRawBufferPointer(start: outPropertyData, count: room))
    guard status == noErr else { return status }
    guard inPropertyID == kAudioFileStreamProperty_FormatList ? room >= size : room == size else { return kAudioFileStreamError_BadPropertySize }
    bytes.withUnsafeBytes { if let base = $0.baseAddress { outPropertyData.copyMemory(from: base, byteCount: bytes.count) } }
    ioPropertyDataSize.pointee = UInt32(size)
    return noErr
}

/// No property can be set.
@discardableResult
public func AudioFileStreamSetProperty(
    _ inAudioFileStream: AudioFileStreamID,
    _ inPropertyID: AudioFileStreamPropertyID,
    _ inPropertyDataSize: UInt32,
    _ inPropertyData: UnsafeRawPointer
) -> OSStatus {
    kAudioFileStreamError_UnsupportedProperty
}

@discardableResult
public func AudioFileStreamClose(_ inAudioFileStream: AudioFileStreamID) -> OSStatus {
    let stream = Unmanaged<AudioFileStream>.fromOpaque(UnsafeRawPointer(inAudioFileStream)).takeRetainedValue()
    stream.close()
    return noErr
}
