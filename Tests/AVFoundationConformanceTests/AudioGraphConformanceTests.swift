import AudioToolbox
import Foundation
import Testing

/// What Apple's graphs of audio units do, by Apple's AudioToolbox on its
/// platforms, and by this package's on Linux.
@Suite(.serialized) struct AudioGraphConformanceTests {

    private func state(_ graph: AUGraph) -> [Bool] {
        var (open, initialized, running) = (DarwinBoolean(false), DarwinBoolean(false), DarwinBoolean(false))
        AUGraphIsOpen(graph, &open)
        AUGraphIsInitialized(graph, &initialized)
        AUGraphIsRunning(graph, &running)
        return [open.boolValue, initialized.boolValue, running.boolValue]
    }

    private func description(_ type: OSType, _ subType: OSType) -> AudioComponentDescription {
        AudioComponentDescription(componentType: type, componentSubType: subType, componentManufacturer: kAudioUnitManufacturer_Apple,
                                  componentFlags: 0, componentFlagsMask: 0)
    }

    private func make() throws -> AUGraph {
        var graph: AUGraph?
        #expect(NewAUGraph(&graph) == noErr)
        return try #require(graph)
    }

    @Test func anEmptyOneOpensButHasNothingToStart() throws {
        let graph = try make()
        defer { DisposeAUGraph(graph) }
        #expect(state(graph) == [false, false, false])
        #expect(AUGraphOpen(graph) == noErr)
        #expect(AUGraphInitialize(graph) == noErr)
        #expect(AUGraphStart(graph) == kAUGraphErr_NodeNotFound)
        #expect(state(graph) == [true, true, false])
        #expect(AUGraphUninitialize(graph) == noErr)
        #expect(AUGraphClose(graph) == noErr)
        #expect(state(graph) == [false, false, false])
    }

    @Test func itRendersThroughItsNodes() throws {
        let graph = try make()
        defer { DisposeAUGraph(graph) }
        var output = description(kAudioUnitType_Output, kAudioUnitSubType_GenericOutput)
        var converter = description(kAudioUnitType_FormatConverter, kAudioUnitSubType_AUConverter)
        var (first, second, third): (AUNode, AUNode, AUNode) = (0, 0, 0)
        #expect(AUGraphAddNode(graph, &output, &first) == noErr)
        #expect(AUGraphAddNode(graph, &converter, &second) == noErr)
        #expect([first, second] == [1, 2])
        #expect(AUGraphAddNode(graph, &output, &third) == kAUGraphErr_OutputNodeErr)

        #expect(AUGraphConnectNodeInput(graph, second, 0, first, 0) == noErr)
        #expect(AUGraphConnectNodeInput(graph, second, 0, first, 0) == kAUGraphErr_InvalidConnection)
        #expect(AUGraphConnectNodeInput(graph, 77, 0, first, 0) == kAUGraphErr_InvalidConnection)
        var callback = AURenderCallbackStruct(inputProc: { _, _, _, _, frames, data in
            for buffer in UnsafeMutableAudioBufferListPointer(data!) {
                let samples = buffer.mData!.assumingMemoryBound(to: Float.self)
                for frame in 0..<Int(frames) { samples[frame] = 0.5 }
            }
            return noErr
        }, inputProcRefCon: nil)
        #expect(AUGraphSetNodeInputCallback(graph, second, 0, &callback) == noErr)
        var count: UInt32 = 0
        AUGraphGetNumberOfInteractions(graph, &count)
        #expect(count == 2)

        #expect(AUGraphOpen(graph) == noErr)
        #expect(AUGraphInitialize(graph) == noErr)
        #expect(state(graph) == [true, true, false])
        var unit: AudioUnit?
        #expect(AUGraphNodeInfo(graph, first, nil, &unit) == noErr)

        let channels = (0..<2).map { _ in UnsafeMutablePointer<Float>.allocate(capacity: 512) }
        defer { channels.forEach { $0.deallocate() } }
        let list = AudioBufferList.allocate(maximumBuffers: 2)
        defer { free(list.unsafeMutablePointer) }
        for index in 0..<2 { list[index] = AudioBuffer(mNumberChannels: 1, mDataByteSize: 2048, mData: channels[index]) }
        var flags = AudioUnitRenderActionFlags()
        var time = AudioTimeStamp()
        time.mFlags = .sampleTimeValid
        #expect(AudioUnitRender(try #require(unit), &flags, &time, 0, 512, list.unsafeMutablePointer) == noErr)
        #expect(channels[1][100] == 0.5)

        #expect(AUGraphStart(graph) == noErr)
        #expect(state(graph) == [true, true, true])
        #expect(AUGraphStop(graph) == noErr)
        #expect(AUGraphDisconnectNodeInput(graph, first, 0) == noErr)
        #expect(AUGraphDisconnectNodeInput(graph, first, 0) == kAUGraphErr_NodeNotFound)
        #expect(AUGraphClearConnections(graph) == noErr)
        AUGraphGetNumberOfInteractions(graph, &count)
        #expect(count == 0)
    }

    @Test func aNodeCanBeAGraph() throws {
        let graph = try make()
        defer { DisposeAUGraph(graph) }
        var node: AUNode = 0
        #expect(AUGraphNewNodeSubGraph(graph, &node) == noErr)
        var isGraph: DarwinBoolean = false
        #expect(AUGraphIsNodeSubGraph(graph, node, &isGraph) == noErr)
        #expect(isGraph == true)
        var inner: AUGraph?
        #expect(AUGraphGetNodeInfoSubGraph(graph, node, &inner) == noErr)
        #expect(inner != nil)
    }
}
