import AVFoundation
import CSDL3
import CacaoRender
import CacaoSDLRenderer
import Foundation
import MediaCore
import PixelBuffers
import Testing
import VideoCodec

/// A picture decoded on the GPU, drawn by Cacao's SDL renderer from the
/// GPU's own buffers, and read back: the whole of the path that copies
/// nothing, which needs a GPU that decodes with VA-API and an EGL that
/// imports its buffers. It runs with `MEDIA_TEST_VAAPI=1` only, on SDL's
/// offscreen video driver unless the environment names another: on a
/// display (`SDL_VIDEO_DRIVER=wayland`), its window is shown, and each
/// picture put on it.
@MainActor
@Suite(.serialized) struct GPUFrameDrawingTests {

    @Test func aPictureInTheGPUsBuffersIsDrawn() async throws {
        guard ProcessInfo.processInfo.environment["MEDIA_TEST_VAAPI"] == "1" else { return }
        let movie = try Movie(codec: .h264, width: 320, height: 240)

        // A hint, not the environment: SDL reads the environment once, and
        // a player in another test may have started SDL already.
        if getenv("SDL_VIDEO_DRIVER") == nil {
            SDL_SetHint("SDL_VIDEO_DRIVER", "offscreen")
        }
        // SDL_INIT_VIDEO.
        try #require(SDL_InitSubSystem(SDL_InitFlags(0x20)), "\(String(cString: SDL_GetError()))")
        defer { SDL_QuitSubSystem(SDL_InitFlags(0x20)) }
        let window = try #require(SDL_CreateWindow("Media", 320, 240, windowFlags), "\(String(cString: SDL_GetError()))")
        defer { SDL_DestroyWindow(window) }
        // The renderer that imports dma-bufs.
        let renderer = try #require(SDL_CreateRenderer(window, "opengles2"), "\(String(cString: SDL_GetError()))")
        defer { SDL_DestroyRenderer(renderer) }
        let context = SDL_GL_GetCurrentContext()

        // A picture that isn't black, as nothing drawn would be.
        let player = AVPlayer(url: movie.url)
        let item = try #require(player.currentItem)
        #expect(await away(from: window, context) { await eventually { item.status == .readyToPlay && player.surface.hasNewFrame } })
        #expect(await away(from: window, context) { await player.seek(to: CMTime(value: 20, timescale: 30)) })
        #expect(await away(from: window, context) { await eventually { player.surface.hasNewFrame } })
        try #require(player.surface.usesPlanarFrames, "the picture isn't in the GPU's buffers")
        #expect(item.isHardwareDecoded)

        let host = HostRenderer(renderer: renderer)
        let frame = CGRect(x: 0, y: 0, width: 320, height: 240)
        let list = DisplayList(items: [
            DisplayList.Item(frame: frame, identity: 1, version: 1, value: .content(.external(ExternalContent(surface: player.surface)))),
        ])
        host.render(list, size: frame.size, scale: 1)
        // The compositor imported it, and didn't ask for pixels instead.
        #expect(player.surface.acceptsPlanarFrames)
        #expect(player.surface.usesPlanarFrames)

        try expect(frame: 20, drawnBy: renderer)
        #expect(host.externalImports == 1)

        // Sought to, each picture is the one drawn.
        for index in stride(from: 4, to: 28, by: 3) {
            #expect(await away(from: window, context) { await player.seek(to: CMTime(value: CMTimeValue(index), timescale: 30)) })
            #expect(await away(from: window, context) { await eventually { player.surface.hasNewFrame } })
            host.render(list, size: frame.size, scale: 1)
            try expect(frame: index, drawnBy: renderer)
        }

        // Played, the decoder draws into the same few surfaces again and
        // again: their buffers are imported once each, not with every
        // picture, and each shows the picture now in it, which is lighter
        // than the one before.
        #expect(await away(from: window, context) { await player.seek(to: .zero) })
        #expect(await away(from: window, context) { await eventually { player.surface.hasNewFrame } })
        host.render(list, size: frame.size, scale: 1)
        let before = host.externalImports
        var shown = 0, last = try gray(drawnBy: renderer)
        player.play()
        let end = Date(timeIntervalSinceNow: 10)
        while item.currentTime() < CMTime(value: 28, timescale: 30), Date() < end {
            guard player.surface.hasNewFrame else {
                try await away(from: window, context) { try await Task.sleep(nanoseconds: 2_000_000) }
                continue
            }
            host.render(list, size: frame.size, scale: 1)
            let gray = try gray(drawnBy: renderer)
            #expect(gray >= last, "a picture as dark as \(gray) after one of \(last)")
            if gray > last { shown += 1 }
            last = gray
        }
        player.pause()
        #expect(player.surface.usesPlanarFrames)
        let imports = host.externalImports - before
        print("GPU pictures played: \(shown), imports: \(imports)")
        #expect(shown >= 10, "only \(shown) pictures were drawn")
        #expect(imports < shown, "\(imports) imports for \(shown) pictures")
    }

    /// The matrices and ranges video comes in, which the GPU converts by.
    nonisolated static let colors: [ColorInfo] = [
        ColorInfo(primaries: .bt709, transferFunction: .bt709, matrix: .bt709, range: .video),
        ColorInfo(primaries: .smpte170M, transferFunction: .smpte170M, matrix: .smpte170M, range: .video),
        ColorInfo(primaries: .bt709, transferFunction: .bt709, matrix: .bt709, range: .full),
        ColorInfo(primaries: .smpte170M, transferFunction: .smpte170M, matrix: .smpte170M, range: .full),
    ]

    /// Colors drawn from the GPU's buffers are the colors the converter
    /// makes of the same picture in software: the GPU converts luma and
    /// chroma with the picture's own matrix and range.
    @Test(arguments: colors) func colorsAreConvertedAsThePictureSays(_ color: ColorInfo) async throws {
        guard ProcessInfo.processInfo.environment["MEDIA_TEST_VAAPI"] == "1" else { return }
        let (width, height) = (384, 240)
        let movie = try Movie(codec: .h264, width: width, height: height, color: color, stripes: Movie.stripes)
        // In software, from the picture before it was encoded.
        let expected = try PixelConverter(to: .bgra8)
            .convert(Movie.picture(of: Movie.stripes, width: width, height: height, color: color))

        if getenv("SDL_VIDEO_DRIVER") == nil {
            SDL_SetHint("SDL_VIDEO_DRIVER", "offscreen")
        }
        try #require(SDL_InitSubSystem(SDL_InitFlags(0x20)), "\(String(cString: SDL_GetError()))")
        defer { SDL_QuitSubSystem(SDL_InitFlags(0x20)) }
        let window = try #require(
            SDL_CreateWindow("Media", Int32(width), Int32(height), windowFlags), "\(String(cString: SDL_GetError()))"
        )
        defer { SDL_DestroyWindow(window) }
        let renderer = try #require(SDL_CreateRenderer(window, "opengles2"), "\(String(cString: SDL_GetError()))")
        defer { SDL_DestroyRenderer(renderer) }
        let context = SDL_GL_GetCurrentContext()

        let player = AVPlayer(url: movie.url)
        let item = try #require(player.currentItem)
        #expect(await away(from: window, context) { await eventually { item.status == .readyToPlay && player.surface.hasNewFrame } })
        try #require(player.surface.usesPlanarFrames, "the picture isn't in the GPU's buffers")
        let host = HostRenderer(renderer: renderer)
        let frame = CGRect(x: 0, y: 0, width: width, height: height)
        let list = DisplayList(items: [
            DisplayList.Item(frame: frame, identity: 1, version: 1, value: .content(.external(ExternalContent(surface: player.surface)))),
        ])
        host.render(list, size: frame.size, scale: 1)
        #expect(player.surface.usesPlanarFrames)

        let read = try #require(SDL_RenderReadPixels(renderer, nil), "\(String(cString: SDL_GetError()))")
        defer { SDL_DestroySurface(read) }
        let pixels = try #require(SDL_ConvertSurface(read, SDL_PIXELFORMAT_ABGR8888))
        defer { SDL_DestroySurface(pixels) }
        let base = try #require(pixels.pointee.pixels)
        for (index, stripe) in Movie.stripes.enumerated() {
            let column = Movie.middle(ofStripe: index, of: Movie.stripes.count, width: width)
            let offset = height / 2 * Int(pixels.pointee.pitch) + column * 4
            let drawn = (0..<3).map { Int(base.load(fromByteOffset: offset + $0, as: UInt8.self)) }
            // B, G, R, A in memory.
            let wanted: [Int] = expected.withPlane(0) { plane in
                let at = height / 2 * expected.planes[0].bytesPerRow + column * 4
                return [Int(plane[at + 2]), Int(plane[at + 1]), Int(plane[at])]
            }
            for (channel, name) in ["red", "green", "blue"].enumerated() {
                #expect(
                    abs(drawn[channel] - wanted[channel]) <= 4,
                    "\(stripe) in \(color.matrix), \(color.range): \(name) \(drawn[channel]), not \(wanted[channel])"
                )
            }
        }
        show(renderer)
    }

    /// Whether SDL has a display to show a window on, not its offscreen
    /// driver.
    private var hasDisplay: Bool {
        SDL_GetCurrentVideoDriver().map { String(cString: $0) != "offscreen" } ?? false
    }

    /// SDL_WINDOW_OPENGL, and SDL_WINDOW_HIDDEN where there's no display.
    private var windowFlags: SDL_WindowFlags {
        SDL_WindowFlags(hasDisplay ? 0x2 : 0x2 | 0x8)
    }

    /// Puts what was drawn, and has been read back, on the display.
    private func show(_ renderer: OpaquePointer) {
        if hasDisplay { SDL_RenderPresent(renderer) }
    }

    /// Waits away from the GL context. A test doesn't keep to one thread,
    /// even on the main actor: it may go on after a wait in another, and a
    /// context is current in one thread at a time. So it's let go of before
    /// each wait, and taken up after it, in the thread the test goes on in.
    private func away<Result>(
        from window: OpaquePointer, _ context: SDL_GLContext?, _ wait: () async throws -> Result
    ) async rethrows -> Result {
        SDL_GL_MakeCurrent(window, nil)
        defer { SDL_GL_MakeCurrent(window, context) }
        return try await wait()
    }

    /// Reads back what was drawn: the red at its centre.
    private func gray(drawnBy renderer: OpaquePointer) throws -> Int {
        let read = try #require(SDL_RenderReadPixels(renderer, nil), "\(String(cString: SDL_GetError()))")
        defer { SDL_DestroySurface(read) }
        let pixels = try #require(SDL_ConvertSurface(read, SDL_PIXELFORMAT_ABGR8888))
        defer { SDL_DestroySurface(pixels) }
        let base = try #require(pixels.pointee.pixels)
        let offset = Int(pixels.pointee.h) / 2 * Int(pixels.pointee.pitch) + Int(pixels.pointee.w) / 2 * 4
        let gray = Int(base.load(fromByteOffset: offset, as: UInt8.self))
        show(renderer)
        return gray
    }

    /// Reads back what was drawn, and expects the gray of a picture of the
    /// movie at its centre.
    private func expect(frame index: Int, drawnBy renderer: OpaquePointer) throws {
        // R, G, B, A bytes (ABGR8888, on a little-endian machine).
        let read = try #require(SDL_RenderReadPixels(renderer, nil), "\(String(cString: SDL_GetError()))")
        defer { SDL_DestroySurface(read) }
        let pixels = try #require(SDL_ConvertSurface(read, SDL_PIXELFORMAT_ABGR8888))
        defer { SDL_DestroySurface(pixels) }
        let base = try #require(pixels.pointee.pixels)
        let offset = Int(pixels.pointee.h) / 2 * Int(pixels.pointee.pitch) + Int(pixels.pointee.w) / 2 * 4
        let (red, green, blue) = (
            Int(base.load(fromByteOffset: offset, as: UInt8.self)),
            Int(base.load(fromByteOffset: offset + 1, as: UInt8.self)),
            Int(base.load(fromByteOffset: offset + 2, as: UInt8.self))
        )
        let expected = Movie.gray(ofFrame: index)
        #expect(abs(red - expected) <= 10, "picture \(index): red \(red), not \(expected)")
        #expect(abs(green - expected) <= 10, "picture \(index): green \(green), not \(expected)")
        #expect(abs(blue - expected) <= 10, "picture \(index): blue \(blue), not \(expected)")
        show(renderer)
    }
}
