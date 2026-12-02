import AVFoundation
import CSDL3
import CacaoRender
import CacaoSDLRenderer
import Foundation
import Testing
import VideoCodec

/// A picture decoded on the GPU, drawn by Cacao's SDL renderer from the
/// GPU's own buffers, and read back: the whole of the path that copies
/// nothing, which needs a GPU that decodes with VA-API and an EGL that
/// imports its buffers. It runs with `MEDIA_TEST_VAAPI=1` only, on SDL's
/// offscreen video driver unless the environment names another.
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
        // SDL_WINDOW_OPENGL and SDL_WINDOW_HIDDEN.
        let window = try #require(SDL_CreateWindow("Media", 320, 240, SDL_WindowFlags(0x2 | 0x8)), "\(String(cString: SDL_GetError()))")
        defer { SDL_DestroyWindow(window) }
        // The renderer that imports dma-bufs.
        let renderer = try #require(SDL_CreateRenderer(window, "opengles2"), "\(String(cString: SDL_GetError()))")
        defer { SDL_DestroyRenderer(renderer) }

        // A picture that isn't black, as nothing drawn would be.
        let player = AVPlayer(url: movie.url)
        let item = try #require(player.currentItem)
        #expect(await eventually { item.status == .readyToPlay && player.surface.hasNewFrame })
        #expect(await player.seek(to: CMTime(value: 20, timescale: 30)))
        #expect(await eventually { player.surface.hasNewFrame })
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

        // What was drawn, as R, G, B, A bytes (ABGR8888, on a little-endian
        // machine).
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
        let expected = Movie.gray(ofFrame: 20)
        #expect(abs(red - expected) <= 10, "red \(red), not \(expected)")
        #expect(abs(green - expected) <= 10, "green \(green), not \(expected)")
        #expect(abs(blue - expected) <= 10, "blue \(blue), not \(expected)")
    }
}
