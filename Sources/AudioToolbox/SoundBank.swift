import CoreAudioTypes
import CoreVideo
import Foundation

/// A bank of instruments, DLS or SoundFont 2: a RIFF file.
struct SoundBank {

    struct Instrument {
        let name: String
        /// Which bank MIDI picks it from, and its program there.
        let bankMSB: Int
        let bankLSB: Int
        let program: Int
    }

    let name: String?

    private(set) var instruments: [Instrument] = []

    private struct Chunk {
        let id: String
        let data: Data
        /// What a list is of.
        var kind: String? { id == "LIST" || id == "RIFF" ? String(decoding: data.prefix(4), as: UTF8.self) : nil }
        var children: [Chunk] { Chunk.all(in: data.dropFirst(4)) }

        static func all(in data: Data) -> [Chunk] {
            var chunks: [Chunk] = []
            var at = data.startIndex
            while data.endIndex - at >= 8 {
                let size = Int(data.little32(at + 4))
                let start = at + 8, end = min(start + size, data.endIndex)
                chunks.append(Chunk(id: String(decoding: data[at..<(at + 4)], as: UTF8.self), data: data[start..<end]))
                at = min(start + size + size & 1, data.endIndex)
            }
            return chunks
        }
    }

    /// The bank in a file: `nil` if it isn't one.
    init?(_ data: Data) {
        guard let file = Chunk.all(in: data).first, file.id == "RIFF", let kind = file.kind, kind == "DLS " || kind == "sfbk" else { return nil }
        let chunks = file.children
        func named(_ chunks: [Chunk]) -> String? {
            chunks.first { $0.kind == "INFO" }?.children.first { $0.id == "INAM" }.map { $0.data.string }
        }
        name = named(chunks)
        if kind == "DLS " {
            for list in chunks where list.kind == "lins" {
                for instrument in list.children where instrument.kind == "ins " {
                    let parts = instrument.children
                    guard let header = parts.first(where: { $0.id == "insh" })?.data, header.count >= 12 else { continue }
                    let bank = header.little32(header.startIndex + 4)
                    add(named(parts) ?? "", bank: Int(bank >> 8 & 0x7F), low: Int(bank & 0x7F), drums: bank >> 31 != 0,
                        program: Int(header.little32(header.startIndex + 8) & 0x7F))
                }
            }
        } else if let presets = chunks.first(where: { $0.kind == "pdta" })?.children.first(where: { $0.id == "phdr" })?.data {
            // 38 bytes each, the last of them to end them.
            for index in 0..<max(presets.count / 38 - 1, 0) {
                let at = presets.startIndex + index * 38
                let bank = Int(presets.little16(at + 22))
                add(presets[at..<(at + 20)].string, bank: bank & 0x7F, low: 0, drums: bank == 128, program: Int(presets.little16(at + 20)))
            }
        }
    }

    /// Adds one, its bank a variation of General MIDI's, as Apple's has it,
    /// unless it has both parts.
    private mutating func add(_ name: String, bank: Int, low: Int, drums: Bool, program: Int) {
        let (msb, lsb) = low != 0 ? (bank, low) : (drums ? 120 : 121, bank)
        instruments.append(Instrument(name: name, bankMSB: msb, bankLSB: lsb, program: program))
    }
}

extension Data {

    fileprivate func little16(_ at: Index) -> UInt16 { UInt16(self[at]) | UInt16(self[at + 1]) << 8 }

    fileprivate func little32(_ at: Index) -> UInt32 { UInt32(little16(at)) | UInt32(little16(at + 2)) << 16 }

    /// Up to its first zero.
    fileprivate var string: String { String(decoding: prefix { $0 != 0 }, as: UTF8.self) }
}

// MARK: - Functions

/// The name of a bank of instruments, DLS or SoundFont 2: without one, its
/// file's, and an error.
@discardableResult
public func CopyNameFromSoundBank(_ inURL: CFURL, _ outName: UnsafeMutablePointer<Unmanaged<CFString>?>) -> OSStatus {
    let url = inURL as URL
    guard let data = try? Data(contentsOf: url, options: .mappedIfSafe), let bank = SoundBank(data) else {
        outName.pointee = Unmanaged.passRetained(url.lastPathComponent as NSString)
        return kAudioUnitErr_InvalidFile
    }
    outName.pointee = Unmanaged.passRetained((bank.name ?? url.lastPathComponent) as NSString)
    return noErr
}

/// A bank's instruments, a dictionary each: its name, program and bank.
@discardableResult
public func CopyInstrumentInfoFromSoundBank(_ inURL: CFURL, _ outInstrumentInfo: UnsafeMutablePointer<Unmanaged<CFArray>?>) -> OSStatus {
    outInstrumentInfo.pointee = nil
    // -43, a file that isn't there.
    guard let data = try? Data(contentsOf: inURL as URL, options: .mappedIfSafe) else { return -43 }
    guard let bank = SoundBank(data) else { return kAudioUnitErr_InvalidFile }
    let instruments = bank.instruments.map { instrument -> NSDictionary in
        [kInstrumentInfoKey_Name: instrument.name as NSString, kInstrumentInfoKey_Program: instrument.program as NSNumber,
         kInstrumentInfoKey_MSB: instrument.bankMSB as NSNumber, kInstrumentInfoKey_LSB: instrument.bankLSB as NSNumber]
    }
    outInstrumentInfo.pointee = Unmanaged.passRetained(instruments as NSArray)
    return noErr
}
