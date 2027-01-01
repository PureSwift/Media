# Media

Multimedia library for Swift: time-based media for Linux first, building on
any platform Swift does.

| Target | What it is |
| --- | --- |
| `MIDI` | Swift MIDI 1 messages, clients, ports and virtual endpoints. |
| `MediaCore` | Media time and time ranges, timelines edited from pieces of files, media and codec types, color, format descriptions, and sample buffers: the values the other targets pass around. No dependencies. |
| `MovieFile` | The structure of QuickTime movie files: atoms, tracks, edit lists, sample descriptions and sample tables, read, changed and written. No FFmpeg. |
| `PixelBuffers` | Pictures in memory or in GPU buffers shared as dma-bufs, in packed and planar formats (BGRA, RGBA, NV12, I420, P010, gray, and the rest of FFmpeg's in memory), with their color, and pools that reuse them. |
| `VideoCodec` | Decoding coded video (H.264, HEVC, AV1, VP8, VP9, MPEG-4, MPEG-2, MPEG-1, H.261, H.263, VC-1, Theora, JPEG, ProRes, DV, the older ones of QuickTime files such as Cinepak, Sorenson Video and Animation, uncompressed, and PNG, TIFF, BMP and GIF) to pixel buffers, and encoding pixel buffers, on FFmpeg's libavcodec; converting pictures between formats and sizes, on libswscale. |
| `AudioCodec` | Decoding coded audio (AAC, Opus, MP3, MP2, FLAC, Vorbis, AC-3, E-AC-3, ALAC, AMR, IMA 4:1, µ-law, A-law, MACE, QDesign Music, PureVoice) to linear PCM in any layout, rate and channels, encoding PCM, and playing PCM faster or slower, at the same pitch or not, on libavcodec, libswresample and libavfilter. |
| `MediaFiles` | Reading tracks of sample buffers from files and streams (MP4, MOV, Matroska and WebM, MPEG-TS, HLS, Ogg, WAV, raw DV…) and still pictures', seeking, and writing them to files; their tags, artwork, chapters and tracks' attributes; from and to memory too, on FFmpeg's libavformat. |
| `MediaPlayback` | Playing a file, a stream or a timeline: its pictures in step with its sound, following the sound's output, or the host's clock without one, with pausing, seeking, and playing faster, slower or backward; decoding one picture at a time; and writing a timeline to a file. |
| `MediaLog` | How much FFmpeg logs, and where it goes. |
| `MediaSDL` | `SDLAudioOutput`: a player's sound through SDL3's audio streams, from PureSwift/SDL, as Cacao uses; `SDLAudioRenderer`, which asks a closure for PCM as SDL needs it; and `SDLAudioRecorder`, which gives one what a device records. |
| `CoreAudioTypes`, `CoreVideo`, `CoreMedia`, `VideoToolbox`, `AudioToolbox`, `AVFoundation`, `AVKit` (Linux only) | The parts of Apple's that decode and play media: `CVPixelBuffer` and its pools, `CMTime`, `CMSampleBuffer`, `CMBlockBuffer` and `CMFormatDescription`, `VTDecompressionSession`, `VTCompressionSession`, `VTPixelTransferSession` and `VTPixelRotationSession`, `AudioConverter`, `AudioFormat`, `AudioFile` and `ExtAudioFile`, `AudioFileStream`, `AudioQueue`, `AudioUnit`, `AUGraph` and `AUAudioUnit`, `MusicSequence` and `MusicPlayer`, `AVPlayer` and `AVPlayerItem`, and the `VideoPlayer` view for [Cacao](https://github.com/PureSwift/Cacao)'s SwiftUI, so sources that import them compile. |

## MIDI

Use the Swift `MIDI` product for virtual endpoints and Linux ALSA
sequencer devices. Channels are numbered 0 through 15. Virtual endpoints
deliver on the sender's thread. ALSA input runs on the receive thread.

```swift
import MIDI

let client = MIDIClient(name: "Editor")
defer { client.close() }
let synth = try client.makeDestination(name: "Preview") { messages in
    for message in messages { print(message.bytes) }
}
let output = try client.makeOutputPort(name: "Playback")
try output.send(.noteOn(60, velocity: 96), to: synth)
try output.send(.noteOff(60), to: synth)
```

For the other direction, call `makeInputPort(name:receive:)`, connect the
input to a source with `connect(to:)`, then call `publish(_:)` on the source.
Keep the client and ports alive while using them. Closing a client closes
its ports and endpoints. Discovery through `MIDIClient.sources` and
`MIDIClient.destinations` does not keep virtual endpoints alive.

On Linux, these same lists include ALSA ports. `MIDIClient.devices` groups
them by sequencer client, and `MIDIClient.deviceChanges()` streams discovery
snapshots after hotplug. Save `persistentIdentifier` when a
device has a Linux hardware path. For software ports use device and port names
as selection hints. ALSA assigns session-local client numbers and can reuse them. ALSA support
requires libasound and access to `/dev/snd/seq`.

For scheduled ALSA output, set `timeStamp` to a deadline based on
`MIDIClient.hostTime` in nanoseconds. A destination's `flush()` cancels its
queued output. `MIDIMessage.systemExclusive` and `MIDIMessage.timingClock`
construct MIDI 1 SysEx and clock messages.

On Linux, the separate `CoreMIDI` product maps numeric handles and packet
lists onto these Swift clients and ports. Use `MusicSequenceSetMIDIEndpoint`
to play a sequence through a virtual destination. Use
`MIDIUniversalPacket` with `makeEventSource`, `makeEventDestination` and
`makeEventInputPort` for virtual Universal MIDI Packet routing. Choose a
matching `.midi1` or `.midi2` protocol on the endpoints. ALSA ports use
the MIDI 1 byte API.

## MediaCore

`MediaTime` is a whole number of units of `1 / timescale` seconds, exact
across scales:

```swift
let frame = MediaTime(value: 1, timescale: 30)
let sample = MediaTime(value: 1, timescale: 48000)
let sum = frame + sample                  // 1601/48000, exact
let rounded = frame.converted(to: 1000)   // 33/1000, rounded
```

A `SampleBuffer` carries one frame of video, or packets or PCM frames of
audio: their bytes in a `BlockBuffer` (shared, not copied, and able to wrap
another library's memory), or a decoded picture; their `FormatDescription`;
their `SampleTiming`; and flags such as `.sync` for a keyframe.

A `MediaTimeline` is what an editor makes: tracks of segments, each a range
of a file's track over a range of the timeline, or empty time. It's a value,
which opens no files, and its edits are exact however many there are:

```swift
var timeline = try MediaReader(url: "movie.mov").timeline
timeline.delete(MediaTimeRange(start: cut, duration: length))
timeline.insert(range, of: other, at: MediaTime(value: 5, timescale: 1)) // tracks in step
timeline.scale(range, to: twiceAsLong)                                   // half as fast
timeline.insertEmpty(at: .zero, duration: pause)
```

A segment's range and rate say where in the file each of its times is
(`sourceTime(at:)`), and `timeline[track: id]` edits a track on its own. The
file is a `MediaSource`: a URL, bytes in memory, or any `ByteSource`.

## MovieFile

`MovieDescription` is a QuickTime movie's header, or an MP4 file's that
isn't fragmented: its tracks, with their edits and sample tables, and its
user data. It doesn't decode what's in them; `MediaFiles` and the codecs do.

```swift
import MovieFile

let file = try Data(contentsOf: url, options: .mappedIfSafe)
var movie = try MovieDescription(bytes: file)
let samples = movie.tracks[0].media.samples
let (offset, size, _) = try samples.location(ofSample: 1)!

movie.tracks.removeLast()
movie.userData = [Atom(.movieText("nam"), texts: [MovieText(bytes: Data("Title".utf8))])]
try Data(movie.flattened(from: file)).write(to: output)   // its header first
```

Every length is checked, so a damaged file throws a `MovieFileError`. Atoms
it has no type for are kept, and written back. It doesn't read compressed
movie headers (`cmov`), and doesn't flatten fragmented or encrypted movies,
or those whose samples are in other files.

## PixelBuffers

```swift
let pool = PixelBufferPool(width: 1920, height: 1080, format: .nv12)
let picture = pool.makeBuffer(color: .bt709)
picture.withMutablePlane(0) { luma in
    // Write the luma plane: picture.planes[0].bytesPerRow apart.
}
```

A buffer from a pool returns its memory to the pool when the last reference
to it goes. A decoder's own frames can be wrapped without copying
(`planesNoCopy:release:`), and a GPU buffer is described by its dma-bufs
(`DMABuffer`), which the buffer then owns.

## VideoCodec

```swift
let decoder = try VideoDecoder(format: track.format)   // with its avcC or hvcC
for sample in samples {                                // in decode order
    for picture in try decoder.decode(sample) {        // in presentation order
        show(picture.image as! PixelBuffer, at: picture.presentationTime)
    }
}
let rest = try decoder.finish()
```

A decoded picture's pixels are libavcodec's own frame, wrapped, not copied,
and freed when the pixel buffer goes; its color and timing come with it. A
picture in a format this library has no name for, such as 4:4:4 or 10-bit
4:2:0, comes in FFmpeg's (`PixelFormat(ffmpegName: "yuv444p")`), which
`PixelConverter` converts like any other.
A codec is a `CodecType`, the four characters a QuickTime file has for it,
and `name` what it's called: `CodecType.sorensonVideo3` is `SVQ3`, "Sorenson
Video 3". Those whose kinds have codes of their own, such as ProRes, DV and
Motion JPEG, are read as the kind the file says. Whether one can be decoded
or encoded is up to the FFmpeg installed.

Pictures of a palette's colors, as GIF's and Graphics' are, come as `.bgra8`,
and black and white ones as `.gray8`. Alpha is straight, not premultiplied.

`VideoEncoder` takes pixel buffers in presentation order and gives coded
samples in decode order, with a `format` that holds the codec's
configuration record, as a file's track needs. Not every codec takes every
pixel format: `VideoEncoder.pixelFormats(for:)` says which it does, and
`pixelFormat(for:nearest:)` which is the closest to one. Give it the frame
rate where it's known, for its bit rate and an H.264 stream's level; else it
goes by the timescale:

```swift
let source = PixelFormat.bgra8
let encoder = try VideoEncoder(settings: .init(
    codec: .proRes4444, width: 1920, height: 1080,     // with its alpha
    pixelFormat: VideoEncoder.pixelFormat(for: .proRes4444, nearest: source)!,
    timescale: 30000, frameRate: 30000.0 / 1001
))
```

On Linux, a decoder decodes on VA-API where the GPU can, and in software
where it can't:

```swift
let decoder = try VideoDecoder(format: format, options: .init(hardware: .vaapi(), exportsDMABuffers: true))
```

Its pictures are then NV12 (or P010) in the GPU's own dma-bufs, to show
without copying, holding their surface until they go; without
`exportsDMABuffers`, they're copied into memory. Each says which of the
decoder's surfaces it's on (`DMABuffer.identifier`), so a viewer imports a
surface once, not with every picture drawn into it.

`PixelConverter` makes a picture again in another format or size, with the
picture's own matrix and range: a decoder's YUV as the BGRA a view shows.

```swift
let converter = try PixelConverter(to: .bgra8)          // or width:height: to scale
let shown = try converter.convert(picture)              // from a pool
```

## AudioCodec

```swift
let decoder = try AudioDecoder(format: track.format,   // with its magic cookie
                               options: .init(layout: .float32, sampleRate: 48000))
for sample in samples {
    for pcm in try decoder.decode(sample) {            // sampleCount frames each
        play(pcm.data!, at: pcm.presentationTime)
    }
}

let encoder = try AudioEncoder(settings: .init(codec: .aac, sampleRate: 48000, channelLayout: .stereo))
let packets = try encoder.encode(pcm) + encoder.finish()
```

The decoder gives PCM converted by libswresample to the layout, rate and
channels asked for, or the audio's own. The encoder takes PCM in buffers of
any size and layout, and cuts it into the codec's frames; its `format` holds
the magic cookie a file's track needs.

`AudioTempo` makes interleaved float PCM last longer or shorter without
changing its pitch, with libavfilter's atempo, from a thirty-second of its
rate to thirty-two times; with `preservesPitch: false`, its pitch goes up and
down with the rate, as a tape's does:

```swift
let tempo = try AudioTempo(sampleRate: 48000, channelCount: 2, rate: 1.5)
let faster = try tempo.process(pcm) // and tempo.finish(), at the end
```

## MediaFiles

```swift
let reader = try MediaReader(url: "movie.mp4")          // or an http(s) URL
let video = reader.tracks.first { $0.format.mediaType == .video }!
try reader.select(tracks: [video.id])
try reader.seek(to: MediaTime(value: 10, timescale: 1)) // to the keyframe before
while let (_, sample) = try reader.nextSample() {       // in decode order
    // Decode with VideoDecoder(format:), from video.format.
}

let writer = try MediaWriter(url: "out.mkv")            // container from the extension
let track = try writer.addTrack(.video(encoder.format), timescale: 30)
for sample in samples { try writer.write(sample, to: track) }
try writer.finish()
```

A sample read is libavformat's packet, wrapped, not copied. A sample written
is copied, and libavformat interleaves the tracks. A track's codec is the one
libavcodec finds, not the file's tag for it (MP4 tags MPEG-2 as MPEG-4), and
its pixel aspect ratio is the file's, as an MP4's `pasp`, over the codec's.

`MediaReader(source:)` reads from memory (`.data(bytes)`) or a `ByteSource` of
your own, and `MediaWriter(inMemory: "mp4")` writes there: its `data` is the
file, once it's finished.

A still picture's file (JPEG, PNG, TIFF, BMP, or a GIF of one picture) has a
track of one picture, and `isStill` says so. It lasts a twenty-fifth of a
second unless its source says how long; an animated GIF has its own times:

```swift
let source = MediaSource.url("title.png").showing(for: MediaTime(value: 5, timescale: 1))
let title = try MediaReader(source: source).timeline   // five seconds
```

A reader has the file's `tags`, `artwork` and `chapters`, and each track its
tags, disposition, display matrix, sizes, bit rate, sample count and volume,
where the file says. A writer takes them before the first sample:

```swift
for tag in reader.tags where tag.name == "title" { print(tag.key, tag.language ?? "", tag.text ?? "") }

try writer.setTags([MediaTag(key: "title", value: .text("Holiday"))])
try writer.setArtwork([MediaArtwork(data: jpeg, mimeType: "image/jpeg")])
try writer.setChapters([MediaChapter(title: "One", range: range)])
```

An MP4 or QuickTime file's tags are read from its own boxes, as libavformat
gives them all the same names: each has the file's key and its key space
(user data, QuickTime metadata or iTunes), and `name` is the one they share.
Other files' are as libavformat has them, which doesn't tell ID3 from APE in an
MP3. In writing, libavformat decides which tags a container keeps, and in
which key space: an MP4 or QuickTime file has any key only when some of its
tags are `.quickTimeMetadata`. It writes no artwork to a QuickTime file, nor
how loud a track is, so `MediaWriter` puts these in the file's movie box
itself, once libavformat has finished it: artwork as QuickTime metadata, and
`TrackOptions.volume`, from 0, where 1 is full volume, in MP4 files too.

## MediaPlayback

```swift
let player = try Player(url: "movie.mkv", audioOutput: try SDLAudioOutput())
player.play()
// For each frame drawn:
if let picture = try player.update()?.image as? PixelBuffer {
    draw(picture)
}
player.seek(to: MediaTime(value: 30, timescale: 1))
```

`update` reads and decodes as far as playback needs, keeps half a second of
sound queued, and returns the latest picture due. Time follows the sound the
output reports played, or the host's clock when there's no sound, or once
it ends.

`seek(to:)` shows the picture at its time exactly, decoding from the
keyframe before it. `seek(to:toleranceBefore:)` starts at that keyframe
instead, where it's within the tolerance, and `currentTime` is then where it
landed.

`setRate` plays from a thirty-second of the media's own rate to thirty-two
times it, and backward at those rates, below zero, its sound reversed,
while playing or paused. Backward, the pictures from a keyframe on are
decoded in software and shown last to first; played to its start, it has
ended, and `hasMoreToPlay` says whether `play` goes on from where it is or
starts again from the other end. The sound keeps its pitch, unless
`Player.Options.preservesPitch` or `setPreservesPitch` says it goes with the
rate, and what was queued at the old rate is queued again at the new one, so
the change is heard at once:

```swift
try player.setRate(1.5)
try player.setPreservesPitch(false)
```

`volume`, from 0 to 1, and `isMuted` set the output's `gain`, which it applies
as it plays, so a change is heard at once; SDL's stream has one.

Pictures are decoded in software unless the player's options say otherwise;
on Linux, a player can decode on VA-API, as a `VideoDecoder` does:

```swift
let options = Player.Options(videoDecoder: .init(hardware: .vaapi()))
let player = try Player(url: "movie.mkv", options: options)
```

A `MediaTimeline` plays the same way, `Player(timeline:)`, its enabled tracks
of sound mixed. `TimelineReader` decodes one without playing it: the picture
at any time, and any stretch of its sound. `TimelineExporter` writes one to a
file, passing a track's samples through where its edits allow, and encoding
it again where they don't:

```swift
let exporter = TimelineExporter(timeline)
try exporter.addTracks(to: writer)
while try exporter.writeNext() { show(exporter.progress) }
try writer.finish()
```

`PictureReader` gives a file's picture at any time exactly, and when the next
and the one before show, for stepping through it:

```swift
let pictures = try PictureReader(source: .url("movie.mp4"))
let picture = try pictures.picture(at: time)
let next = try pictures.pictureTime(after: time)
```

## MediaLog

FFmpeg writes what it has to say to the standard error. `MediaLog` says how
much, or takes it instead, for the whole process:

```swift
import MediaLog

MediaLog.level = .error                                 // or .quiet, for none
MediaLog.setHandler { level, message in log(message) }  // nil sends it back there
```

## Apple's names

All that Apple's CoreAudioTypes, CoreMedia, CoreVideo, VideoToolbox and
AudioToolbox declare for Swift is declared here on Linux, with the names, types and values of the macOS 27
SDK. What they take of frameworks that Linux hasn't is declared beside them,
as much of it as they use:

- CoreGraphics' `CGColorSpace`, `CGBitmapInfo` and `CGImage` say what a
  picture's colors and pixels are, for `CVImageBufferGetColorSpace` and
  `VTCreateCGImageFromCVPixelBuffer`. They draw nothing, and a color space
  has an ICC profile only if it was made from one.
- An `IOSurface` is this process's memory, which the buffers and textures
  over it share. Another process can't look it up.
- OpenGL's contexts are EGL's: a `CGLContextObj` is an `EGLContext`, and a
  `CVOpenGLTextureCache` is made while one of its display's is current. Its
  textures are copies of the pictures, where Apple's share their memory;
  they're rectangles for OpenGL, and 2D for OpenGL ES, as on an iPhone.
- Metal has no device here. `MTLDevice`, `MTLTexture` and `MTLBuffer` are
  protocols with what CoreVideo's caches use, for a package that has a
  device to conform its own to.
- The busses of an `AUAudioUnitBusArray` are observed by an object that says
  it's an `NSKeyValueObserver`, as Linux's `NSObject` isn't one.
- Objective-C's optional members aren't: those of `AUMessageChannel` have
  defaults that do nothing, and are called without a `?`.

Some of what's declared has nothing to do it here, and says so as Apple's
does where a Mac can't: `VTFrameProcessor`'s sessions don't start, no component
has an icon, OpenGL's buffers aren't made, as macOS makes none, and HDR
metadata and RAW processing sessions aren't made. Each part below says
where what it does differs.

Swift's enums with C's raw values are a byte here, where C's are four. The
structures that hold them have C's layout, but one set or got as a property
by its address should have `MemoryLayout.size(ofValue:)` as its size, not
4.

## CoreVideo and CoreMedia

On Linux, sources written against Apple's CoreVideo and CoreMedia compile
and do as Apple's do: their C functions, with Apple's names, status codes and
keys, and CoreMedia's Swift methods.

```swift
import CoreMedia

var picture: CVPixelBuffer?
CVPixelBufferCreate(nil, 1920, 1080, kCVPixelFormatType_420YpCbCr8BiPlanarVideoRange, nil, &picture)
let format = try CMVideoFormatDescription(imageBuffer: picture!)
let sample = try CMSampleBuffer(
    imageBuffer: picture!, formatDescription: format,
    sampleTiming: CMSampleTimingInfo(duration: CMTime(value: 1, timescale: 30), presentationTimeStamp: .zero, decodeTimeStamp: .invalid)
)
```

A `CVPixelBuffer` is made in any format Apple describes, or a program
registers, laid out as Apple's are, with their extended pixels, alignment
and planes; in the formats `PixelBuffers` has too (BGRA, gray, NV12, I420
and P010, in video or full range) it holds a `PixelBuffer`. Its pixels are
reached only while it's locked. A
`CMBlockBuffer` joins blocks of memory and references to other buffers
without copying, and a `CMSampleBuffer` holds one, or a picture, with each
sample's time and size. As Foundation on Linux has no CoreFoundation types
that Swift's bridge to, `CFDictionary` and the rest are Foundation's
classes: `NSDictionary`, `NSString` and the like.

A `CVDisplayLink` calls back for each picture by the host's clock, as
there's no display's to ask.

CoreMedia has the rest of Apple's too: clocks and timebases with their
timers, buffer queues and their triggers, memory pools, metadata's
identifiers and data types, tags, and format descriptions read from and
written to a movie's sample descriptions. macOS 26's `CMReadySampleBuffer`,
`CMReadOnlyDataBlockBuffer` and `CMMutableDataBlockBuffer` are values, as
Apple's are: changing one doesn't change its copies.

Where they differ from Apple's:

- `CMTime` and `CMTimeRange` are `MediaCore`'s `MediaTime` and
  `MediaTimeRange`, which add up, compare and round as Apple's do.
  `CMTime(seconds:preferredTimescale:)` drops what its timescale can't
  hold, as Apple's does; `MediaTime(seconds:timescale:)` gives the nearest.
- A display has no genlock signal here, so `CMClock.genlockClock` is nil.
- `init(referencing:)`, which wraps an object of CoreFoundation's, isn't
  declared, as there are none.

## VideoToolbox

On Linux, a `VTDecompressionSession` decodes a track's sample buffers on
`VideoDecoder`, for any codec it decodes, configured by the description's
`avcC`, `hvcC`, `av1C` or `vpcC`:

```swift
import VideoToolbox

var session: VTDecompressionSession?
VTDecompressionSessionCreate(
    allocator: nil, formatDescription: description, decoderSpecification: nil,
    imageBufferAttributes: [kCVPixelBufferPixelFormatTypeKey: kCVPixelFormatType_32BGRA] as CFDictionary,
    outputCallback: nil, decompressionSessionOut: &session
)
VTDecompressionSessionDecodeFrame(session!, sampleBuffer: sample, flags: [], infoFlagsOut: nil) { status, flags, image, time, duration in
    // A BGRA picture, with its sample's time.
}
```

Each picture comes in a pixel buffer from the session's pool: bi-planar
4:2:0 in the stream's range by default, as Apple's H.264 and HEVC decoders
give, or the format and size the attributes ask for, with the stream's
color attached. As with Apple's, the session's properties include
`RealTime`, `ThreadCount` and its `PixelBufferPool`, and a decoder
specification that enables hardware decodes with VA-API.

Where it differs from Apple's: Apple's gives each picture before
`DecodeFrame` returns, in decode order, but libavcodec holds back the
pictures of a stream that reorders them, as many as the stream says, and
gives them in presentation order, the last when the session finishes its
delayed frames, after which its next picture must be a keyframe. A sample
that gives no picture is called back with Apple's code for bad data once a
later picture, or the end, shows that it gave none. MPEG-4 Part 2, whose
configuration Apple's descriptions keep in an `esds`, isn't decoded, and
`VTIsHardwareDecodeSupported` is false.

A `VTCompressionSession` encodes pixel buffers to H.264 on `VideoEncoder`
with libx264, as Apple's software encoder gives them:

```swift
var session: VTCompressionSession?
VTCompressionSessionCreate(
    allocator: nil, width: 1280, height: 720, codecType: kCMVideoCodecType_H264, encoderSpecification: nil,
    imageBufferAttributes: nil, compressedDataAllocator: nil, outputCallback: nil, refcon: nil,
    compressionSessionOut: &session
)
VTSessionSetProperty(session!, key: kVTCompressionPropertyKey_MaxKeyFrameInterval, value: NSNumber(value: 60))
VTCompressionSessionEncodeFrame(
    session!, imageBuffer: pixelBuffer, presentationTimeStamp: time, duration: .invalid,
    frameProperties: nil, infoFlagsOut: nil
) { status, flags, sample in
    // An H.264 sample, in decode order.
}
VTCompressionSessionCompleteFrames(session!, untilPresentationTimeStamp: .invalid)
```

Samples come asynchronously, in decode order, as NAL units each after its
length, described by an `avcC`, with each picture's time and duration and
the decode time Apple gives, and marked as Apple marks them: keyframes as
depending on no other picture, other pictures as not sync samples, and
pictures no other is predicted from as such. Pictures of any format or
size are converted to the session's; its pool gives bi-planar 4:2:0. Its
properties include `AllowFrameReordering`, `AllowTemporalCompression`,
`MaxKeyFrameInterval`, `AverageBitRate`, `ProfileLevel` (Baseline, Main or
High), the color ones and `NumberOfPendingFrames`, and a frame's
`ForceKeyFrame` option.

Where it differs from Apple's: it encodes H.264 only, other codecs giving
`kVTCouldNotFindVideoEncoderErr`; properties take effect from the start of
the next stream, its first picture or the first after `CompleteFrames`,
which gives every sample held back whatever the time it's given, and after
which the next picture is a keyframe; and it encodes in software only, so
`UsingHardwareAcceleratedVideoEncoder` isn't a property.

A `VTPixelTransferSession` copies a picture from one pixel buffer to
another, in the destination's format and at its size, on `PixelConverter`:

```swift
var session: VTPixelTransferSession?
VTPixelTransferSessionCreate(allocator: nil, pixelTransferSessionOut: &session)
VTSessionSetProperty(session!, key: kVTPixelTransferPropertyKey_ScalingMode, value: kVTScalingMode_Letterbox)
VTPixelTransferSessionTransferImage(session!, from: decoded, to: bgra)
```

It converts between BGRA, gray, and 8- and 10-bit 4:2:0 in either range,
with Apple's matrices: YUV without one attached is taken to be BT.709, RGB
is made YUV with the `DestinationYCbCrMatrix` property, or BT.709, and the
destination tagged with it, and YUV of one matrix is made YUV of another.
The source's attachments that propagate go to the destination, which keeps
its own, and RGB made from YUV or gray is tagged as opaque. `ScalingMode`
stretches the source, crops it to its clean aperture, or fits it, in
proportion, between black bars.

Where it differs from Apple's: Apple's takes its scaling mode once, at its
first transfer, but this one at each; the destination's primaries,
transfer function, ICC profile, clean aperture and pixel aspect ratio, and
the downsampling mode, are kept as properties but not applied; and it
scales bilinearly, so edges between colors come out a little softer.

A `VTPixelRotationSession` turns and flips pictures as its properties say,
but not those of the packed 4:2:2 formats that share color between pixels;
a `VTMotionEstimationSession` finds where each block of a picture came from
in another; and a `VTMultiPassStorage` has a `VTCompressionSession` encode
in several passes, each learning from the last.

## AudioToolbox

On Linux, an `AudioConverter` converts audio from one stream description
to another, as Apple's does: linear PCM between sample formats, layouts,
rates and channels; coded audio, such as AAC, MP3, FLAC, Opus or ALAC, to
PCM on `AudioDecoder`; and PCM to AAC on `AudioEncoder`:

```swift
import AudioToolbox

var converter: AudioConverterRef?
AudioConverterNew(&pcm, &aac, &converter)
var packets: UInt32 = 1
AudioConverterFillComplexBuffer(converter!, { _, ioPackets, ioData, _, userData in
    // Point ioData's buffers at the PCM there is, and say how many frames.
    return noErr
}, userData, &packets, &bufferList, &packetDescriptions)
```

`FillComplexBuffer` asks its input for what it needs, and gives what it
converted, with the input's error, if it fails; `ConvertBuffer` and
`ConvertComplexBuffer` convert PCM of the same rate in one go. As with
Apple's:
- Samples are scaled by their bits, and floats rounded half away from zero
  and clipped.
- Channels are mapped, not mixed: each output channel is its input's of the
  same number, or silent, or mono's, as the `ChannelMap` property says.
- A change of rate lines up with its input, and gives as many frames as its
  length makes at the new rate; without priming, by the `PrimeMethod`
  property, it keeps pace from the start, late by its filter's delay.
- AAC is primed with 2112 frames, at Apple's bit rates, its cookie the
  elementary stream descriptor Apple's gives; a decoder takes that cookie,
  or none, and gives back the priming.

Where it differs from Apple's: it encodes AAC only, other codecs giving
`kAudioConverterErr_FormatNotSupported`; its input callback is a Swift
function, sendable, rather than a C one, which non-capturing closures
convert to alike; and it changes rate with libswresample, so its samples
differ from Apple's by a little.

### Audio files

`AudioFile` reads and writes WAVE, AIFF and AIFC, CAF, and M4A or MPEG-4
of AAC or Apple Lossless, laid out as Apple's are: the audio at 4096 bytes,
after filler, a CAF's packet table after it, an M4A's priming and length
in an `iTunSMPB` tag and an edit list. It reads any other file FFmpeg
knows, such as MP3 or FLAC, its packets held in memory. Packets of linear
PCM are written anywhere up to the end; packets that vary, at the end,
described.

`ExtAudioFile` reads and writes them as linear PCM of the client's format,
through `AudioConverter`:

```swift
var file: ExtAudioFileRef?
ExtAudioFileOpenURL(url as CFURL, &file)
var client = AudioStreamBasicDescription(/* 48 kHz stereo floats */)
ExtAudioFileSetProperty(file!, kExtAudioFileProperty_ClientDataFormat, UInt32(MemoryLayout.size(ofValue: client)), &client)
var frames: UInt32 = 4096
ExtAudioFileRead(file!, &frames, &bufferList)
```

As with Apple's:
- AAC is read without its priming and remainder, as long as its packet
  table says, and seeks land on the frame, in the file's frames, whatever
  the client's rate.
- Channels of linear PCM are mapped, not mixed, mono to the first only past
  stereo; stereo AAC read as mono is mixed, at -3 dB a side.
- AAC written is primed with 2112 frames, its packet table and cookie as
  Apple's encoder writes them, the peak rate unsaid, and Apple's reads it
  back frame for frame; this reads Apple's.

A program's own chunks are kept in WAVE, AIFF and CAF files
(`AudioFileSetUserData`), a file can be read and written through functions
(`AudioFileOpenWithCallbacks`), and `AudioFileGetGlobalInfo` says which
types, extensions and formats there are. A WAVE, AIFF or CAF file with
chunks this doesn't know is written to without losing them.

Where it differs from Apple's: the chunks a file is read by, such as its
format, can't be set as a program's own, which spoils a file with Apple's;
it writes MP3, ADTS, FLAC and the like not
at all, and linear PCM in an MPEG-4 not; it opens an MPEG-4 to read only;
and an M4A's audio starts at 4096 bytes, where Apple's leaves more room.

### Audio file streams

`AudioFileStream` parses a file's bytes as they come, such as from a
network, for an `AudioQueue` or `AudioConverter` to play: it tells of each
property as it's found, then gives the packets that are whole:

```swift
var stream: AudioFileStreamID?
AudioFileStreamOpen(player, { _, stream, property, _ in
    // At kAudioFileStreamProperty_ReadyToProducePackets, make a queue of
    // the stream's DataFormat, with its MagicCookieData.
}, { _, byteCount, packetCount, bytes, descriptions in
    // Copy the packets into the queue's buffers.
}, 0, &stream)
AudioFileStreamParseBytes(stream!, UInt32(data.count), bytes, [])
```

It parses WAVE, AIFF and AIFC, CAF, MPEG-4, ADTS and MP3, with the
properties, packets, offsets and results that Apple's gives, in the same
order. As with Apple's, an MPEG-4 file's description, and a CAF's packet
table, must come before its audio, or it gives
`kAudioFileStreamError_NotOptimized`; `AudioFile` and `ExtAudioFile` here
write them after it. `AudioFileStreamSeek` gives the offset to ask for the
next bytes from, estimated for ADTS and MP3.

`AudioFormatGetProperty` says what a format's packets are, its name, what
its cookie describes, and what can be encoded and decoded here.

Where they differ from Apple's: it doesn't parse FLAC, AC-3, AMR or LOAS;
ADTS of HE-AAC is described as the plain AAC it's made of; an MP3 is parsed
however few bytes come at once, and its gaps told when it's mono too, where
Apple's loses its place or says nothing; packets may be grouped otherwise
after a discontinuity; and `AudioFormat` has none of the properties of
channel layouts but `ChannelLayoutFromESDS`.

### Audio queues

An `AudioQueue` plays buffers in turn through SDL, calling back as it's
done with each:

```swift
var queue: AudioQueueRef?
AudioQueueNewOutput(&pcm, { userData, queue, buffer in
    // Fill the buffer again, and enqueue it.
}, userData, nil, nil, 0, &queue)
var buffer: AudioQueueBufferRef?
AudioQueueAllocateBuffer(queue!, 16384, &buffer)
// Fill buffer.pointee.mAudioData, and set its mAudioDataByteSize.
AudioQueueEnqueueBuffer(queue!, buffer!, 0, nil)
AudioQueueStart(queue!, nil)
```

It plays linear PCM, and coded audio with packet descriptions, calling
back on a thread of its own, a run loop, or a dispatch queue. As with
Apple's:
- Stopping at once, resetting and disposing call back for every buffer
  queued before they return; stopping otherwise plays what's queued first.
- `IsRunning`'s listeners are told as it starts and stops. Paused, it's
  still running, and its time holds.
- `AudioQueueOfflineRender` renders what's queued into a buffer instead,
  in any format of PCM, and gives what there is when that runs out.

`AudioQueueNewInput` makes a queue that records instead, from SDL's default
device, and `AudioQueueProcessingTapNew` has a function hear or change what
a queue plays.

Where it differs from Apple's: the play rate, pitch and pan are kept but not applied; a
volume is heard as between 0 and 1; buffers of coded audio aren't
trimmed; and pausing, resetting or stopping a queue that renders offline
does as it would playing, where Apple's varies.

### Audio units

The output units, `DefaultOutput`, `SystemOutput`, `HALOutput` and
`GenericOutput`, and the `AUConverter`, are found with
`AudioComponentFindNext`. They pull from a render callback, and convert
from the input's format to the output's. The first three play through SDL
once started; the others render when `AudioUnitRender` asks:

```swift
var description = AudioComponentDescription(
    componentType: kAudioUnitType_Output, componentSubType: kAudioUnitSubType_DefaultOutput,
    componentManufacturer: kAudioUnitManufacturer_Apple, componentFlags: 0, componentFlagsMask: 0
)
var unit: AudioUnit?
AudioComponentInstanceNew(AudioComponentFindNext(nil, &description)!, &unit)
var callback = AURenderCallbackStruct(inputProc: render, inputProcRefCon: context)
AudioUnitSetProperty(unit!, kAudioUnitProperty_SetRenderCallback, kAudioUnitScope_Input, 0, &callback,
                     UInt32(MemoryLayout.size(ofValue: callback)))
AudioUnitInitialize(unit!)
AudioOutputUnitStart(unit!)
```

As with Apple's, the callback renders straight into the caller's buffers
when nothing converts, and is asked for as many frames as the output's
make at the input's rate. Units connect to each other, by themselves or in
an `AUGraph`. Where it differs: there are no other units of Apple's, such as
mixers, effects, instruments or `RemoteIO`, nor a choice of device.

A program's own units are found beside them once registered, whether made
of C functions, with `AudioComponentRegister`, or a subclass of
`AUAudioUnit`:

```swift
AUAudioUnit.registerSubclass(Echo.self, as: description, name: "Demo: Echo", version: 1)
let unit = try AUAudioUnit(componentDescription: description)
unit.parameterTree?.parameter(withAddress: 0)?.value = 0.5
try unit.allocateRenderResources()
let render = unit.renderBlock
```

An `AUAudioUnit` of any component has its parameters, busses, presets and
state, and hears of what's scheduled, as Apple's. Codecs (`AudioCodec`) and
file types (`AudioFileComponent`) are called through their components too,
for those a program registers; there are none built in. Where they differ
from Apple's: `AUAudioUnit(componentDescription:options:)`, with its
options given, always makes a plain `AUAudioUnit` that works the unit, and
not the subclass that was registered.

### Music

A `MusicSequence` holds tracks of notes and other events, edits them, and
reads and writes standard MIDI files; a `MusicPlayer` plays it, to the units
of an `AUGraph` or a program's callback:

```swift
var sequence: MusicSequence?
NewMusicSequence(&sequence)
MusicSequenceFileLoad(sequence!, url as CFURL, .midiType, [])
var player: MusicPlayer?
NewMusicPlayer(&player)
MusicPlayerSetSequence(player!, sequence)
MusicPlayerStart(player!)
```

A `CAClock` tells beats, bars, seconds and SMPTE times from each other as it
runs, and follows MIDI clock and time code given to it. Sound banks (DLS
and SoundFont) are read for their instruments. Where they differ from
Apple's: sequences require an instrument graph or a virtual MIDI
destination to produce output. External MIDI clock following is unavailable.
A clock's tempo map applies past its first entry, where Apple's clock
goes by that alone.

System sounds (`AudioServicesPlaySystemSound`) play through SDL, the alert
the desktop's own where it's installed.

## AVKit

On Linux, sources written against Apple's AVKit compile, and show a player's
pictures in a Cacao app:

```swift
import AVKit
import SwiftUI

struct Movie: View {

    @State private var player = AVPlayer(url: URL(fileURLWithPath: "movie.mp4"))

    var body: some View {
        VideoPlayer(player: player)
            .onAppear { player.play() }
    }
}
```

`AVPlayer` opens and decodes its item on a thread of its own, and publishes
each picture to one of Cacao's external surfaces, converted to BGRA; its
sound goes to SDL's default playback device. `VideoPlayer` fits the pictures
to the view, with a play and pause button, the time, a scrubber, a mute
button and a volume slider.

It decodes on the GPU, with VA-API, where there's one that decodes the video,
and in software where there isn't; `MEDIA_HARDWARE_DECODING=0` in the
environment keeps to software. Pictures decoded on the GPU are published in
its own buffers, as NV12 dma-bufs, which Cacao's OpenGL ES 2 renderer shows
without copying; where the compositor can't import them, the player goes back
to copying each into memory and converting it.

Unlike Apple's, there is no key-value observing: a periodic time observer
tells where playback is, the item's `didPlayToEndTimeNotification` when it
ends, and streams what changes, each giving its value as it is and then every
change: the player's `timeControlStatusUpdates`, `rateUpdates` and
`currentItemUpdates`, and the item's `statusUpdates`.

```swift
for await status in item.statusUpdates where status == .readyToPlay {
    print("lasts", item.duration.seconds)
    break
}
```

An asset says what's in it before it's played, with `load`: how long it
lasts, whether it can be played, and its tracks, each with its kind, the
size of its pictures, how many a second, and when it plays:

```swift
let asset = AVURLAsset(url: url)
let (duration, tracks) = try await asset.load(.duration, .tracks)
for track in try await asset.loadTracks(withMediaType: .video) {
    print(try await track.load(.naturalSize), try await track.load(.nominalFrameRate))
}
```

An item says what it can do once it's ready: `canPlayReverse` and the
rest, and `seekableTimeRanges` and `loadedTimeRanges`, which are all of it
for a file. It's sought with `seek(to:)` like its player; sought before a
player plays it, it starts there.

`step(byCount:)` pauses and moves by pictures, forward or back, to where
each starts and no further than the item's start or end; sound alone moves
a quarter of a second a step, as Apple's does. Pictures are counted by the
video's frame rate. Apple's steps by pictures only while a layer or an
output shows them; this player always has a surface they go to.

`forwardPlaybackEndTime` ends playing before the item's own end, and
`reversePlaybackEndTime` backward after its start: there the player does as
at the item's end, a queue goes on, and the notification is posted. Seeking
and stepping go past them. An end time past the item's end counts as none;
Apple's player's time runs on to it.

`AVPlayerItem.timeJumpedNotification` is posted when an item's time moves
other than by playing: when it's ready, when a seek or a step moves it, and
when it pauses at its end.

An item's `tracks` are its asset's, once it's ready, each an
`AVPlayerItemTrack`. Disabling the track of pictures the player shows
leaves a clear pixel in their place, and the track of sound it plays,
silence; the item plays on as it did.

Of several tracks of sound, the asset's `loadMediaSelectionGroup(for:
.audible)` gives one option a track, by language, and the item's
`select(_:in:)` chooses which is played, or none; playing, it goes on from
where it is, without opening the media again. `Player` takes the same
choice in its options, and `selectSound(_:)` changes it: the track the file
has play, another, or none.

`AVQueuePlayer` plays items one after another, and `AVPlayerLooper` one over
and over in it; an item that can't be played is passed over, its `status`
failed, and after the last the player still waits to play, so that one put
into the queue plays at once, as Apple's does. The next item is opened a second before its turn, and its
sound queued behind the last of the sound before it, on the same stream, so
one follows the other without a gap; its first picture is shown within a few
milliseconds of that. Where the two don't share a sample rate and channels,
or the first has no sound, or its pictures go on after its sound, the next
item's sound starts on a stream of its own when its turn comes:

```swift
let player = AVQueuePlayer(items: [first, second])
player.insert(third, after: nil)
player.play()
```

`AVPlayer.rateDidChangeNotification` is posted as Apple's is. `seek(to:)` is
exact. As with Apple's, `play` at an item's end plays nothing, and with
`actionAtItemEnd` set to `.none` the item's time runs on past its end; the
view's play button starts an item that has ended from its beginning. A seek given a `toleranceBefore`
lands on the keyframe at or before its time when that's within the
tolerance, which is sooner done, as scrubbing wants; none lands after its
time. An item plays at a thirty-second of its
own rate to thirty-two times it (`rate`, `defaultRate`, `playImmediately(atRate:)`),
its sound at the same pitch. As Apple's, `rate` and `volume` say what they
were given, and one outside what can be played is played as the nearest
within. A rate below zero plays backward, its sound reversed, to the item's
start, where it pauses, or its time runs on with `actionAtItemEnd` of
`.none`, as Apple's does. `volume` and
`isMuted` are kept from one item to the next.

The `AVFoundationConformanceTests` run the same tests of an asset, an item,
a player, a queue and a looper, with sound and without, of pixel, block
and sample buffers and format descriptions, and of decompression sessions, against Apple's AVFoundation on its platforms and against this
package's on Linux, so that neither says what the other doesn't do. Where
this package's still differs, the test says so, as a known issue on Linux.

## Building

Swift 6.0 or later. On Apple platforms, macOS 15, iOS 18, tvOS 18, watchOS 11
or visionOS 2, for the standard library's `Mutex`.

```sh
swift build
swift test
```

On Linux, the package also takes [Cacao](https://github.com/PureSwift/Cacao),
for `AVFoundation` and `AVKit`, which needs Swift 6.4 and Cairo, fontconfig
and FreeType (`libcairo2-dev libfontconfig-dev libfreetype-dev`).

`VideoCodec` needs FFmpeg's libavcodec, libavutil and libswscale (7 or later)
where pkg-config finds them, `MediaFiles` libavformat too, `AudioCodec`
libswresample and libavfilter, and `MediaSDL` SDL 3: `apt install libavcodec-dev libavformat-dev libavutil-dev
libswscale-dev libswresample-dev libavfilter-dev libsdl3-dev` on Debian and Ubuntu (SDL 3.2 or later),
`brew install ffmpeg sdl3` on macOS. Without root, Debian's packages
can be unpacked instead (`apt-get download libavcodec-dev libavformat-dev
libavutil-dev libswresample-dev`, then `dpkg -x` each), with `PKG_CONFIG_PATH` set to their
`pkgconfig` folder and its paths pointed there.
