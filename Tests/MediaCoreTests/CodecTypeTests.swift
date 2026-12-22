@testable import MediaCore
import Testing

/// Codecs by the codes files give them, which must stay as they are.
@Suite struct CodecTypeTests {

    @Test func namesCodecsByTheirCodes() {
        let names: [(CodecType, String)] = [
            ("cvid", "Cinepak"), ("SVQ1", "Sorenson Video"), ("svqi", "Sorenson Video"), ("SVQ3", "Sorenson Video 3"), ("rle ", "Animation"),
            ("smc ", "Graphics"), ("rpza", "Video"), ("8BPS", "Planar RGB"), ("dvc ", "DV"), ("dvcp", "DV - PAL"),
            ("mjpa", "Motion JPEG A"), ("mjpb", "Motion JPEG B"), ("raw ", "Uncompressed"), ("2vuy", "Uncompressed 4:2:2 (2vuy)"),
            ("yuv2", "Component Video"), ("v210", "Uncompressed 10-bit 4:2:2"), ("apco", "Apple ProRes 422 Proxy"), ("apcs", "Apple ProRes 422 LT"),
            ("apcn", "Apple ProRes 422"), ("apch", "Apple ProRes 422 HQ"), ("ap4h", "Apple ProRes 4444"), ("ap4x", "Apple ProRes 4444 XQ"),
            ("png ", "PNG"), ("tiff", "TIFF"), ("ima4", "IMA 4:1"), ("ulaw", "µ-law 2:1"), ("alaw", "A-law 2:1"), ("MAC3", "MACE 3:1"),
            ("MAC6", "MACE 6:1"), ("QDM2", "QDesign Music 2"), ("Qclp", "Qualcomm PureVoice"), ("samr", "AMR Narrowband"), ("sawb", "AMR Wideband"),
            ("alac", "Apple Lossless"), ("lpcm", "Linear PCM"),
        ]
        for (type, name) in names { #expect(type.name == name) }
        #expect(CodecType("what").name == nil)
    }

    @Test func theTableHasEachCodeOnce() {
        var codes: Set<CodecType> = [], names: Set<String> = []
        for entry in CodecEntry.all {
            for code in [entry.type] + entry.kinds.map(\.type) + entry.aliases { #expect(codes.insert(code).inserted, "\(code)") }
            #expect(names.insert(entry.ffmpegName).inserted, "\(entry.ffmpegName)")
        }
    }

    @Test func aTrackKeepsTheKindItsFileSays() throws {
        let proRes = try #require(CodecEntry.entry(ffmpegName: "prores"))
        #expect(proRes.type(taggedAs: "ap4h") == .proRes4444)
        #expect(proRes.type(taggedAs: "what") == .proRes422)
        let mpeg2 = try #require(CodecEntry.entry(ffmpegName: "mpeg2video"))
        #expect(mpeg2.type(taggedAs: "mp4v") == .mpeg2Video)
    }

    @Test func namesLinearPCMAsFFmpegDoes() {
        #expect(PCMLayout.int16.ffmpegName == "pcm_s16le")
        #expect(PCMLayout(sampleType: .unsignedInteger, bitsPerSample: 8).ffmpegName == "pcm_u8")
        #expect(PCMLayout(sampleType: .float, bitsPerSample: 64, isBigEndian: true).ffmpegName == "pcm_f64be")
        #expect(PCMLayout(sampleType: .signedInteger, bitsPerSample: 16, isInterleaved: false).ffmpegName == "pcm_s16le_planar")
        #expect(PCMLayout(ffmpegName: "pcm_s24be") == PCMLayout(sampleType: .signedInteger, bitsPerSample: 24, isBigEndian: true))
        #expect(PCMLayout(ffmpegName: "pcm_mulaw") == nil)
    }
}
