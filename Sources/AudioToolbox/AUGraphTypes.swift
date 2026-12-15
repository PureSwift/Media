// The types of Apple's AUGraph.h, laid out as they are there.

import CoreAudioTypes
import Foundation

public typealias AUGraph = OpaquePointer

public typealias AUNode = Int32

public struct AudioUnitNodeConnection: @unchecked Sendable {

    public var sourceNode: AUNode

    public var sourceOutputNumber: UInt32

    public var destNode: AUNode

    public var destInputNumber: UInt32

    public init() {
        sourceNode = 0
        sourceOutputNumber = 0
        destNode = 0
        destInputNumber = 0
    }

    public init(
        sourceNode: AUNode,
        sourceOutputNumber: UInt32,
        destNode: AUNode,
        destInputNumber: UInt32
    ) {
        self.sourceNode = sourceNode
        self.sourceOutputNumber = sourceOutputNumber
        self.destNode = destNode
        self.destInputNumber = destInputNumber
    }
}

public typealias AUNodeConnection = AudioUnitNodeConnection

public struct AUNodeRenderCallback: @unchecked Sendable {

    public var destNode: AUNode

    public var destInputNumber: AudioUnitElement

    public var cback: AURenderCallbackStruct

    public init() {
        destNode = 0
        destInputNumber = 0
        cback = AURenderCallbackStruct()
    }

    public init(
        destNode: AUNode,
        destInputNumber: AudioUnitElement,
        cback: AURenderCallbackStruct
    ) {
        self.destNode = destNode
        self.destInputNumber = destInputNumber
        self.cback = cback
    }
}

public struct AUNodeInteraction: @unchecked Sendable {

    public var nodeInteractionType: UInt32

    public var nodeInteraction: AUNodeInteraction.__Unnamed_union_nodeInteraction

    public init() {
        nodeInteractionType = 0
        nodeInteraction = AUNodeInteraction.__Unnamed_union_nodeInteraction()
    }

    public init(
        nodeInteractionType: UInt32,
        nodeInteraction: AUNodeInteraction.__Unnamed_union_nodeInteraction
    ) {
        self.nodeInteractionType = nodeInteractionType
        self.nodeInteraction = nodeInteraction
    }
}
