import CoreAudioTypes
import Foundation
import Testing

/// Channel layouts and lists of audio buffers, by Apple's CoreAudioTypes on
/// its platforms and by this package's on Linux.
@Suite struct ChannelLayoutConformanceTests {

    @Test func aTagSaysHowManyChannels() {
        #expect(AudioChannelLayoutTag_GetNumberOfChannels(kAudioChannelLayoutTag_Stereo) == 2)
        #expect(AudioChannelLayoutTag_GetNumberOfChannels(kAudioChannelLayoutTag_MPEG_5_1_A) == 6)
        #expect(AudioChannelLayoutTag_GetNumberOfChannels(kAudioChannelLayoutTag_AAC_7_1) == 8)
    }

    @Test func aLayoutHasItsDescriptions() {
        let size = AudioChannelLayout.sizeInBytes(maximumDescriptions: 3)
        #expect(size == 72)
        let layout = AudioChannelLayout.allocate(maximumDescriptions: 3)
        defer { free(layout.unsafeMutablePointer) }
        for index in layout.indices { layout[index].mChannelLabel = kAudioChannelLabel_Left + UInt32(index) }
        #expect(layout.map(\.mChannelLabel) == [kAudioChannelLabel_Left, kAudioChannelLabel_Right, kAudioChannelLabel_Center])
    }

    @Test func aListHasItsBuffers() {
        #expect(AudioBufferList.sizeInBytes(maximumBuffers: 3) == 56)
        let list = AudioBufferList.allocate(maximumBuffers: 3)
        defer { free(list.unsafeMutablePointer) }
        #expect(list.count == 3)
        list[2].mNumberChannels = 5
        #expect(list.map(\.mNumberChannels) == [0, 0, 5])
    }
}
