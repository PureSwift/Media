// swift-tools-version: 6.0
import PackageDescription

/// Media: Swift libraries for time-based media, Linux first and building on
/// any platform Swift does.
///
/// - `MediaCore`: media time and time ranges, media and codec types, format
///   descriptions, and sample buffers: the values every other target passes
///   around. No dependencies.
/// - `MovieFile`: the structure of QuickTime movie files: atoms, tracks,
///   edits and sample tables, read, changed and written, without decoding
///   what's in them. Depends on `MediaCore` only.
/// - `PixelBuffers`: images in memory or in shared GPU buffers, in packed
///   and planar pixel formats, with their color, and pools that reuse them.
///   Depends on `MediaCore` only.
/// - `MediaLog`: how much FFmpeg logs, and where, for all that use it.
/// - `VideoCodec`: decoding coded video to pixel buffers and encoding pixel
///   buffers, on FFmpeg's libavcodec (`CFFmpeg`), and converting them between
///   formats and sizes, on libswscale (`CFFmpegScale`).
/// - `AudioCodec`: decoding coded audio to linear PCM and encoding PCM, on
///   libavcodec, converted by libswresample (`CFFmpegResample`).
/// - `MediaFiles`: reading and writing media files and streams (MP4,
///   Matroska, WebM, MPEG-TS, HLS, and the rest FFmpeg knows) as tracks of
///   sample buffers, on FFmpeg's libavformat (`CFFmpegFormat`).
/// - `MediaPlayback`: playing a file, a stream or a timeline, its pictures in
///   step with its sound, through an `AudioOutput`; decoding one picture at a
///   time; and writing a timeline to a file.
/// - `MediaSDL`: an `AudioOutput` on SDL3's audio streams, from
///   PureSwift/SDL, as Cacao uses.
/// - `CoreMedia`, `AVFoundation` and `AVKit` (Linux only): the parts of
///   Apple's that play media (`CMTime`, `AVPlayer`, `VideoPlayer`), so
///   sources that import them compile, with the view on PureSwift/Cacao.
let package = Package(
    name: "Media",
    platforms: [
        // The standard library's Mutex.
        .macOS(.v15),
        .iOS(.v18),
        .tvOS(.v18),
        .watchOS(.v11),
        .visionOS(.v2),
    ],
    products: [
        .library(name: "MIDI", targets: ["MIDI"]),
        .library(name: "MediaCore", targets: ["MediaCore"]),
        .library(name: "MovieFile", targets: ["MovieFile"]),
        .library(name: "PixelBuffers", targets: ["PixelBuffers"]),
        .library(name: "MediaLog", targets: ["MediaLog"]),
        .library(name: "VideoCodec", targets: ["VideoCodec"]),
        .library(name: "AudioCodec", targets: ["AudioCodec"]),
        .library(name: "MediaFiles", targets: ["MediaFiles"]),
        .library(name: "MediaPlayback", targets: ["MediaPlayback"]),
        .library(name: "MediaSDL", targets: ["MediaSDL"]),
    ] + appleProducts,
    dependencies: [
        .package(url: "https://github.com/PureSwift/SDL.git", from: "3.3.0"),
    ] + appleDependencies,
    targets: [
        .target(name: "MIDI"),
        .testTarget(name: "MIDITests", dependencies: ["MIDI"]),
        .target(name: "MediaCore"),
        .target(name: "MovieFile", dependencies: ["MediaCore"]),
        .target(name: "PixelBuffers", dependencies: ["MediaCore"]),
        // FFmpeg's libavcodec and libavutil, from the system.
        .systemLibrary(
            name: "CFFmpeg",
            pkgConfig: "libavcodec",
            providers: [.apt(["libavcodec-dev", "libavutil-dev"]), .brew(["ffmpeg"])]
        ),
        .target(name: "MediaLog", dependencies: ["CFFmpeg"]),
        // FFmpeg's libswscale, from the system.
        .systemLibrary(
            name: "CFFmpegScale",
            pkgConfig: "libswscale",
            providers: [.apt(["libswscale-dev"]), .brew(["ffmpeg"])]
        ),
        .target(name: "VideoCodec", dependencies: ["MediaCore", "PixelBuffers", "CFFmpeg", "CFFmpegScale"]),
        // FFmpeg's libswresample, from the system.
        .systemLibrary(
            name: "CFFmpegResample",
            pkgConfig: "libswresample",
            providers: [.apt(["libswresample-dev"]), .brew(["ffmpeg"])]
        ),
        // FFmpeg's libavfilter, from the system.
        .systemLibrary(
            name: "CFFmpegFilter",
            pkgConfig: "libavfilter",
            providers: [.apt(["libavfilter-dev"]), .brew(["ffmpeg"])]
        ),
        .target(name: "AudioCodec", dependencies: ["MediaCore", "CFFmpeg", "CFFmpegResample", "CFFmpegFilter"]),
        // FFmpeg's libavformat, from the system.
        .systemLibrary(
            name: "CFFmpegFormat",
            pkgConfig: "libavformat",
            providers: [.apt(["libavformat-dev"]), .brew(["ffmpeg"])]
        ),
        .target(name: "MediaFiles", dependencies: ["MediaCore", "CFFmpegFormat"]),
        .target(name: "MediaPlayback", dependencies: ["MediaCore", "MediaFiles", "VideoCodec", "AudioCodec"]),
        // SDL3's C API, from PureSwift/SDL's `CSDL3`, which `SDL3Swift` brings.
        .target(name: "MediaSDL", dependencies: ["MediaCore", "MediaPlayback", .product(name: "SDL3Swift", package: "SDL")]),
        .testTarget(name: "MediaCoreTests", dependencies: ["MediaCore"]),
        .testTarget(name: "MovieFileTests", dependencies: ["MovieFile", "MediaFiles", "VideoCodec", "PixelBuffers"]),
        .testTarget(name: "PixelBuffersTests", dependencies: ["PixelBuffers"]),
        .testTarget(name: "MediaLogTests", dependencies: ["MediaLog", "VideoCodec"]),
        .testTarget(name: "VideoCodecTests", dependencies: ["VideoCodec"]),
        .testTarget(name: "AudioCodecTests", dependencies: ["AudioCodec"]),
        .testTarget(name: "MediaFilesTests", dependencies: ["MediaFiles", "VideoCodec", "AudioCodec"]),
        .testTarget(name: "MediaSDLTests", dependencies: ["MediaSDL", "MediaPlayback", "MediaFiles"]),
        .testTarget(name: "MediaPlaybackTests", dependencies: ["MediaPlayback", "MediaFiles", "VideoCodec", "AudioCodec", "PixelBuffers"]),
        // What a player does, by Apple's AVFoundation on its platforms and
        // by this package's on Linux.
        .testTarget(
            name: "AVFoundationConformanceTests",
            dependencies: ["MediaCore", "PixelBuffers", "VideoCodec", "AudioCodec", "MediaFiles"] + conformanceDependencies
        ),
    ] + appleTargets
)

// MARK: - Apple's media frameworks

// On Linux, `CoreAudioTypes`, `CoreVideo`, `CoreMedia`, `VideoToolbox`,
// `AudioToolbox`, `AVFoundation` and `AVKit` modules decode and play media with
// this package, shown by PureSwift/Cacao's SwiftUI, so sources that import
// them compile. On Apple's platforms they would clash with Apple's. Cacao
// needs Swift 6.4.
#if os(Linux)
var appleDependencies: [Package.Dependency] {
    [
        .package(url: "https://github.com/PureSwift/Cacao.git", from: "0.8.2"),
    ]
}
var appleProducts: [Product] {
    [
        .library(name: "CoreMIDI", targets: ["CoreMIDI"]),
        .library(name: "CoreAudioTypes", targets: ["CoreAudioTypes"]),
        .library(name: "CoreVideo", targets: ["CoreVideo"]),
        .library(name: "CoreMedia", targets: ["CoreMedia"]),
        .library(name: "VideoToolbox", targets: ["VideoToolbox"]),
        .library(name: "AudioToolbox", targets: ["AudioToolbox"]),
        .library(name: "AVFoundation", targets: ["AVFoundation"]),
        .library(name: "AVKit", targets: ["AVKit"]),
    ]
}
var conformanceDependencies: [Target.Dependency] { ["CoreMIDI", "CoreAudioTypes", "CoreVideo", "CoreMedia", "VideoToolbox", "AudioToolbox", "AVFoundation"] }
var appleTargets: [Target] {
    [
        // `AudioStreamBasicDescription` and the constants that describe
        // audio.
        .target(name: "CoreAudioTypes"),
        .target(name: "CoreMIDI", dependencies: ["MIDI"]),
        // `CVPixelBuffer` and its pool, over PixelBuffers, and the
        // CoreFoundation names Apple's media frameworks use.
        .target(name: "CoreVideo", dependencies: ["MediaCore", "PixelBuffers"]),
        // `CMTime`, `CMBlockBuffer`, `CMFormatDescription` and
        // `CMSampleBuffer`.
        .target(name: "CoreMedia", dependencies: ["MediaCore", "PixelBuffers", "CoreAudioTypes", "CoreVideo"]),
        // `VTDecompressionSession`, over VideoCodec.
        .target(name: "VideoToolbox", dependencies: ["MediaCore", "PixelBuffers", "VideoCodec", "CoreVideo", "CoreMedia"]),
        // `AudioConverter`, `AudioFile` and `ExtAudioFile`, over AudioCodec
        // and MediaFiles; and audio queues and units, which play through
        // MediaSDL.
        .target(name: "AudioToolbox", dependencies: ["CoreMIDI", "MediaCore", "MediaFiles", "AudioCodec", "MediaSDL", "CoreAudioTypes", "CoreVideo"]),
        // `AVPlayer`, which decodes on a thread of its own and publishes
        // pictures to one of Cacao's external surfaces.
        .target(
            name: "AVFoundation",
            dependencies: [
                "CoreMedia", "MediaCore", "PixelBuffers", "VideoCodec", "MediaPlayback", "MediaSDL",
                .product(name: "CacaoRender", package: "Cacao"),
            ]
        ),
        // `VideoPlayer`, the view that shows a player's surface.
        .target(
            name: "AVKit",
            dependencies: [
                "AVFoundation",
                .product(name: "Cacao", package: "Cacao"),
                .product(name: "CacaoRender", package: "Cacao"),
            ]
        ),
        .testTarget(
            name: "AVFoundationTests",
            dependencies: [
                "CoreMedia", "AVFoundation", "AVKit", "MediaCore", "PixelBuffers", "VideoCodec", "AudioCodec", "MediaFiles",
                "MediaPlayback",
                .product(name: "CacaoRender", package: "Cacao"),
                .product(name: "Cacao", package: "Cacao"),
                // To draw a player's surface with Cacao's SDL renderer.
                .product(name: "CacaoSDLRenderer", package: "Cacao"),
                .product(name: "SDL3Swift", package: "SDL"),
            ]
        ),
    ]
}
#else
var appleDependencies: [Package.Dependency] { [] }
var appleProducts: [Product] { [] }
var appleTargets: [Target] { [] }
var conformanceDependencies: [Target.Dependency] { [] }
#endif
