import AudioToolbox
import Testing

/// That AudioToolbox's types have the layouts of Apple's, for the files
/// and properties they're read from.
@Suite struct AudioToolboxLayoutConformanceTests {

    @Test func aCAFFilesTypesArePacked() {
        #expect(MemoryLayout<CAFFileHeader>.size == 8)
        #expect(MemoryLayout<CAFChunkHeader>.size == 12)
        #expect(MemoryLayout<CAFAudioDescription>.size == 32)
        #expect(MemoryLayout<CAFPositionPeak>.size == 12)
        #expect(MemoryLayout<CAFMarker>.size == 28)
        #expect(MemoryLayout<CAFRegion>.size == 40)
        #expect(MemoryLayout<CAFStringID>.size == 12)
        #expect(MemoryLayout<CAF_UUID_ChunkHeader>.size == 28)
        var header = CAFChunkHeader(mChunkType: 1, mChunkSize: 0x0102030405060708)
        #expect(header.mChunkSize == 0x0102030405060708)
        header.mChunkSize = -1
        #expect(withUnsafeBytes(of: header) { Array($0) } == [1, 0, 0, 0] + [UInt8](repeating: 255, count: 8))
    }

    @Test func propertiesTypesAreAsLong() {
        #expect(MemoryLayout<AudioUnitParameterInfo>.stride == 104)
        #expect(MemoryLayout<AudioUnitParameter>.stride == 24)
        #expect(MemoryLayout<AudioUnitConnection>.stride == 16)
        #expect(MemoryLayout<CATempoMapEntry>.stride == 16)
        #expect(MemoryLayout<CAMeterTrackEntry>.stride == 16)
        #expect(MemoryLayout<MIDINoteMessage>.size == 8)
        #expect(MemoryLayout<AudioComponentDescription>.size == 20)
    }

    @Test func renderEventsAreNumbered() {
        #expect(AURenderEventType.parameter.rawValue == 1)
        #expect(AURenderEventType.parameterRamp.rawValue == 2)
        #expect(AURenderEventType.MIDI.rawValue == 8)
        #expect(AURenderEventType.midiSysEx.rawValue == 9)
        #expect(AURenderEventType.midiEventList.rawValue == 10)
    }
}
