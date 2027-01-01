// User data ('udta'): items by type, kept as atoms. Those whose types start
// with '©' hold text in one or more languages, each with its length and a
// language code before it.

import struct Foundation.Data
import MediaCore

public struct MovieText: Hashable, Sendable {
    public var language: UInt16
    /// The bytes in the language's script, MacRoman for the Macintosh language codes.
    public var bytes: Data

    public init(language: UInt16 = 0, bytes: Data) {
        self.language = language
        self.bytes = bytes
    }
}

public extension FourCharacterCode {

    /// The type of an item of text: `©`, which is one byte in a file, and
    /// three characters, such as `nam` for the movie's name.
    static func movieText(_ name: String) -> FourCharacterCode {
        let code = FourCharacterCode(name).rawValue
        return FourCharacterCode(rawValue: 0xA9 << 24 | code >> 8)
    }
}

public extension Atom {

    /// A '©' item's strings.
    var movieTexts: [MovieText] {
        var reader = FieldReader(self)
        var texts: [MovieText] = []
        while reader.remaining >= 4, let length = try? reader.read(UInt16.self),
              let language = try? reader.read(UInt16.self), let bytes = try? reader.bytes(Int(length)) {
            texts.append(MovieText(language: language, bytes: bytes))
        }
        return texts
    }

    /// A '©' item of strings, each cut to the 65,535 bytes its length can say.
    init(_ type: FourCharacterCode, texts: [MovieText]) {
        var writer = FieldWriter()
        for text in texts {
            let bytes = text.bytes.prefix(Int(UInt16.max))
            writer.write(UInt16(bytes.count))
            writer.write(text.language)
            writer.write(bytes: bytes)
        }
        self.init(type, data: Data(writer.bytes))
    }
}
