// Copyright (c) 2026 Miller Technology
// SPDX-License-Identifier: MIT
#if os(Linux)
import Glibc

// libasound's sequencer and MIDI event codec, opened at run time: a system
// without libasound has no MIDI, not a provider that fails to load.

enum ALSA {
    typealias Handle = OpaquePointer

    // snd_seq_open's streams and mode.
    static let openOutput: Int32 = 1, openInput: Int32 = 2

    // Port capabilities and types.
    static let capRead: UInt32 = 1 << 0, capWrite: UInt32 = 1 << 1
    static let capSubsRead: UInt32 = 1 << 5, capSubsWrite: UInt32 = 1 << 6, capNoExport: UInt32 = 1 << 7
    static let typeMIDIGeneric: UInt32 = 1 << 1, typeApplication: UInt32 = 1 << 20

    // Event types.
    static let eventNone: UInt8 = 0, eventStart: UInt8 = 30
    static let eventClientStart: UInt8 = 60, eventClientExit: UInt8 = 61, eventClientChange: UInt8 = 62
    static let eventPortStart: UInt8 = 63, eventPortExit: UInt8 = 64, eventPortChange: UInt8 = 65

    // Event flags.
    static let timeStampReal: UInt8 = 1 << 0, timeModeRelative: UInt8 = 1 << 1

    /// The system client, and its port that announces clients and ports.
    static let systemClient: UInt8 = 0, announcePort: UInt8 = 1
    /// The queue of events delivered at once.
    static let queueDirect: UInt8 = 253
    /// The address an event sent to a port's subscribers is sent to.
    static let subscribers = Address(client: 254, port: 253)
    static let eventSystemExclusive: UInt8 = 130

    typealias Open = @convention(c) (UnsafeMutablePointer<Handle?>, UnsafePointer<CChar>, Int32, Int32) -> Int32
    typealias Close = @convention(c) (Handle) -> Int32
    typealias SetName = @convention(c) (Handle, UnsafePointer<CChar>) -> Int32
    typealias ClientID = @convention(c) (Handle) -> Int32
    typealias CreatePort = @convention(c) (Handle, UnsafePointer<CChar>, UInt32, UInt32) -> Int32
    typealias DeletePort = @convention(c) (Handle, Int32) -> Int32
    typealias Connect = @convention(c) (Handle, Int32, Int32, Int32) -> Int32
    typealias Input = @convention(c) (Handle, UnsafeMutablePointer<UnsafeMutableRawPointer?>) -> Int32
    typealias Output = @convention(c) (Handle, UnsafeMutableRawPointer) -> Int32
    typealias Drain = @convention(c) (Handle) -> Int32
    typealias AllocQueue = @convention(c) (Handle) -> Int32
    typealias ControlQueue = @convention(c) (Handle, Int32, Int32, Int32, UnsafeMutableRawPointer?) -> Int32
    typealias InfoMalloc = @convention(c) (UnsafeMutablePointer<OpaquePointer?>) -> Int32
    typealias InfoFree = @convention(c) (OpaquePointer) -> Void
    typealias InfoSet = @convention(c) (OpaquePointer, Int32) -> Void
    typealias InfoGetInt = @convention(c) (OpaquePointer) -> Int32
    typealias InfoGetUInt = @convention(c) (OpaquePointer) -> UInt32
    typealias InfoGetName = @convention(c) (OpaquePointer) -> UnsafePointer<CChar>?
    typealias QueryNext = @convention(c) (Handle, OpaquePointer) -> Int32
    typealias CodecNew = @convention(c) (Int, UnsafeMutablePointer<OpaquePointer?>) -> Int32
    typealias CodecFree = @convention(c) (OpaquePointer) -> Void
    typealias CodecReset = @convention(c) (OpaquePointer) -> Void
    typealias CodecNoStatus = @convention(c) (OpaquePointer, Int32) -> Void
    typealias Encode = @convention(c) (OpaquePointer, UnsafePointer<UInt8>, Int, UnsafeMutableRawPointer) -> Int
    typealias Decode = @convention(c) (OpaquePointer, UnsafeMutablePointer<UInt8>, Int, UnsafeRawPointer) -> Int

    struct Functions {
        let open: Open, close: Close, setName: SetName, clientID: ClientID
        let createPort: CreatePort, deletePort: DeletePort
        let connectFrom: Connect, disconnectFrom: Connect, connectTo: Connect
        let input: Input, outputDirect: Output, drain: Drain
        let allocQueue: AllocQueue, controlQueue: ControlQueue
        let freeQueue: @convention(c) (Handle, Int32) -> Int32
        let removeEventsMalloc: InfoMalloc, removeEventsFree: InfoFree
        let removeEventsCondition: @convention(c) (OpaquePointer, UInt32) -> Void
        let removeEventsDestination: @convention(c) (OpaquePointer, UnsafeRawPointer) -> Void
        let removeEvents: @convention(c) (Handle, OpaquePointer) -> Int32
        let clientInfoMalloc: InfoMalloc, clientInfoFree: InfoFree, clientInfoSetClient: InfoSet
        let clientInfoGetClient: InfoGetInt, clientInfoGetName: InfoGetName, queryNextClient: QueryNext
        let clientInfoGetCard: InfoGetInt?
        let portInfoMalloc: InfoMalloc, portInfoFree: InfoFree, portInfoSetClient: InfoSet, portInfoSetPort: InfoSet
        let portInfoGetPort: InfoGetInt, portInfoGetName: InfoGetName, portInfoGetCapability: InfoGetUInt
        let portInfoGetType: InfoGetUInt, queryNextPort: QueryNext
        let codecNew: CodecNew, codecFree: CodecFree, resetEncode: CodecReset, resetDecode: CodecReset
        let noStatus: CodecNoStatus, encode: Encode, decode: Decode
    }

    /// libasound's functions; nil without libasound.
    static let functions: Functions? = {
        guard let library = dlopen("libasound.so.2", RTLD_NOW | RTLD_LOCAL) else {
            midiTrace("no libasound: \(dlerror().map { String(cString: $0) } ?? "")")
            return nil
        }
        func bind<T>(_ name: String, _ type: T.Type) -> T? { dlsym(library, name).map { unsafeBitCast($0, to: T.self) } }
        guard let open = bind("snd_seq_open", Open.self), let close = bind("snd_seq_close", Close.self),
              let setName = bind("snd_seq_set_client_name", SetName.self), let clientID = bind("snd_seq_client_id", ClientID.self),
              let createPort = bind("snd_seq_create_simple_port", CreatePort.self),
              let deletePort = bind("snd_seq_delete_simple_port", DeletePort.self),
              let connectFrom = bind("snd_seq_connect_from", Connect.self),
              let disconnectFrom = bind("snd_seq_disconnect_from", Connect.self),
              let connectTo = bind("snd_seq_connect_to", Connect.self),
              let input = bind("snd_seq_event_input", Input.self), let outputDirect = bind("snd_seq_event_output_direct", Output.self),
              let drain = bind("snd_seq_drain_output", Drain.self),
              let freeQueue = bind("snd_seq_free_queue", (@convention(c) (Handle, Int32) -> Int32).self),
              let removeEventsMalloc = bind("snd_seq_remove_events_malloc", InfoMalloc.self),
              let removeEventsFree = bind("snd_seq_remove_events_free", InfoFree.self),
              let removeEventsCondition = bind("snd_seq_remove_events_set_condition", (@convention(c) (OpaquePointer, UInt32) -> Void).self),
              let removeEventsDestination = bind("snd_seq_remove_events_set_dest", (@convention(c) (OpaquePointer, UnsafeRawPointer) -> Void).self),
              let removeEvents = bind("snd_seq_remove_events", (@convention(c) (Handle, OpaquePointer) -> Int32).self),
              let allocQueue = bind("snd_seq_alloc_queue", AllocQueue.self), let controlQueue = bind("snd_seq_control_queue", ControlQueue.self),
              let clientInfoMalloc = bind("snd_seq_client_info_malloc", InfoMalloc.self),
              let clientInfoFree = bind("snd_seq_client_info_free", InfoFree.self),
              let clientInfoSetClient = bind("snd_seq_client_info_set_client", InfoSet.self),
              let clientInfoGetClient = bind("snd_seq_client_info_get_client", InfoGetInt.self),
              let clientInfoGetName = bind("snd_seq_client_info_get_name", InfoGetName.self),
              let queryNextClient = bind("snd_seq_query_next_client", QueryNext.self),
              let portInfoMalloc = bind("snd_seq_port_info_malloc", InfoMalloc.self),
              let portInfoFree = bind("snd_seq_port_info_free", InfoFree.self),
              let portInfoSetClient = bind("snd_seq_port_info_set_client", InfoSet.self),
              let portInfoSetPort = bind("snd_seq_port_info_set_port", InfoSet.self),
              let portInfoGetPort = bind("snd_seq_port_info_get_port", InfoGetInt.self),
              let portInfoGetName = bind("snd_seq_port_info_get_name", InfoGetName.self),
              let portInfoGetCapability = bind("snd_seq_port_info_get_capability", InfoGetUInt.self),
              let portInfoGetType = bind("snd_seq_port_info_get_type", InfoGetUInt.self),
              let queryNextPort = bind("snd_seq_query_next_port", QueryNext.self),
              let codecNew = bind("snd_midi_event_new", CodecNew.self), let codecFree = bind("snd_midi_event_free", CodecFree.self),
              let resetEncode = bind("snd_midi_event_reset_encode", CodecReset.self),
              let resetDecode = bind("snd_midi_event_reset_decode", CodecReset.self),
              let noStatus = bind("snd_midi_event_no_status", CodecNoStatus.self),
              let encode = bind("snd_midi_event_encode", Encode.self), let decode = bind("snd_midi_event_decode", Decode.self)
        else {
            midiTrace("libasound lacks the sequencer functions")
            return nil
        }
        return Functions(open: open, close: close, setName: setName, clientID: clientID, createPort: createPort, deletePort: deletePort,
                         connectFrom: connectFrom, disconnectFrom: disconnectFrom, connectTo: connectTo, input: input, outputDirect: outputDirect, drain: drain,
                         allocQueue: allocQueue, controlQueue: controlQueue, freeQueue: freeQueue,
                         removeEventsMalloc: removeEventsMalloc, removeEventsFree: removeEventsFree,
                         removeEventsCondition: removeEventsCondition, removeEventsDestination: removeEventsDestination, removeEvents: removeEvents,
                         clientInfoMalloc: clientInfoMalloc, clientInfoFree: clientInfoFree, clientInfoSetClient: clientInfoSetClient,
                         clientInfoGetClient: clientInfoGetClient, clientInfoGetName: clientInfoGetName, queryNextClient: queryNextClient,
                         clientInfoGetCard: bind("snd_seq_client_info_get_card", InfoGetInt.self),
                         portInfoMalloc: portInfoMalloc, portInfoFree: portInfoFree, portInfoSetClient: portInfoSetClient,
                         portInfoSetPort: portInfoSetPort, portInfoGetPort: portInfoGetPort, portInfoGetName: portInfoGetName,
                         portInfoGetCapability: portInfoGetCapability, portInfoGetType: portInfoGetType, queryNextPort: queryNextPort,
                         codecNew: codecNew, codecFree: codecFree, resetEncode: resetEncode, resetDecode: resetDecode,
                         noStatus: noStatus, encode: encode, decode: decode)
    }()

    /// A sequencer address: a client and one of its ports.
    typealias Address = ALSAMIDIAddress

    enum Event {
        static let size = 28
        static let type = 0, flags = 1, queue = 3, seconds = 4, nanoseconds = 8, source = 12, destination = 14, data = 16

        static func address(_ event: UnsafeRawPointer, _ offset: Int) -> Address {
            Address(client: event.load(fromByteOffset: offset, as: UInt8.self), port: event.load(fromByteOffset: offset + 1, as: UInt8.self))
        }

        static func setAddress(_ event: UnsafeMutableRawPointer, _ offset: Int, _ address: Address) {
            event.storeBytes(of: address.client, toByteOffset: offset, as: UInt8.self)
            event.storeBytes(of: address.port, toByteOffset: offset + 1, as: UInt8.self)
        }
    }
}

@_spi(Transport) public struct ALSAMIDIAddress: Hashable, Sendable {
    public let client: UInt8
    public let port: UInt8

    init(client: UInt8, port: UInt8) {
        self.client = client
        self.port = port
    }
}

func midiTrace(_ message: @autoclosure () -> String) {
    if getenv("MEDIA_MIDI_TRACE") != nil { print("MIDI: " + message()) }
}
#endif
