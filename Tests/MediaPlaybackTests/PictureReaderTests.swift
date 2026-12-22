import MediaCore
import MediaFiles
import MediaPlayback
import Testing
import VideoCodec

@Suite struct PictureReaderTests {

    /// Every picture, in many orders, exactly.
    private func readsEach(_ movie: TestMovie, count: Int) throws {
        let reader = try PictureReader(source: movie.source)
        let forward = Array(0..<count)
        for order in [forward, forward.reversed(), forward.map { $0 * 7 % count }, forward.map { ($0 * 11 + 3) % count }] {
            for index in order {
                let time = MediaTime.frame(Int64(index))
                let picture = try reader.picture(at: time)
                #expect(TestMovie.number(picture) == index && picture?.presentationTime == time)
                #expect(try reader.pictureTime(after: time) == (index + 1 < count ? .frame(Int64(index + 1)) : nil))
                #expect(try reader.pictureTime(before: time) == (index > 0 ? .frame(Int64(index - 1)) : nil))
            }
        }
        // Between two, and past either end.
        #expect(try TestMovie.number(reader.picture(at: MediaTime(value: 7 * 4 + 3, timescale: 120))) == 7)
        #expect(try reader.pictureTime(before: MediaTime(value: 7 * 4 + 3, timescale: 120)) == .frame(7))
        #expect(try TestMovie.number(reader.picture(at: MediaTime(value: 100, timescale: 1))) == count - 1)
        #expect(try TestMovie.number(reader.picture(at: MediaTime(value: -1, timescale: 1))) == 0)
        #expect(try reader.pictureTime(after: MediaTime(value: -1, timescale: 1)) == .zero)
        #expect(try reader.pictureTime(before: MediaTime(value: 100, timescale: 1)) == .frame(Int64(count - 1)))
        #expect(try reader.picture(at: .invalid) == nil && reader.pictureTime(after: .indefinite) == nil)
    }

    @Test func readsEachPicture() throws {
        try readsEach(TestMovie(count: 23), count: 23)
    }

    @Test func readsReorderedPictures() throws {
        try whereThereIsAnEncoder {
            let movie = try TestMovie(count: 30, codec: .h264, interval: 12, reorders: true)
            // Some are decoded before those shown before them.
            let samples = try MediaReader(source: movie.source)
            var times: [MediaTime] = []
            while let (_, sample) = try samples.nextSample() { times.append(sample.presentationTime) }
            #expect(times != times.sorted())
            try readsEach(movie, count: 30)
        }
    }

    @Test func readsOneKeyframeOnly() throws {
        try readsEach(TestMovie(count: 32, interval: 100), count: 32)
    }

    @Test(arguments: ["mov", "matroska"])
    func readsAVaryingRate(container: String) throws {
        // From a hundredth of a second to three seconds apart.
        let times = [0, 100, 110, 200, 900, 910, 3910, 4000, 4500].map { MediaTime(value: $0, timescale: 1000) }
        let reader = try PictureReader(source: TestMovie(times: times, interval: 4, container: container).source)
        for (index, time) in times.enumerated().reversed() {
            #expect(try TestMovie.number(reader.picture(at: time)) == index)
            #expect(try reader.pictureTime(after: time) == (index + 1 < times.count ? times[index + 1] : nil))
            #expect(try reader.pictureTime(before: time) == (index > 0 ? times[index - 1] : nil))
        }
        #expect(try TestMovie.number(reader.picture(at: MediaTime(value: 3909, timescale: 1000))) == 5)
        #expect(try TestMovie.number(reader.picture(at: MediaTime(value: 899, timescale: 1000))) == 3)
    }

    @Test func readsAStreamThatStartsLate() throws {
        // As MPEG-TS does, over a second after zero.
        let movie = try TestMovie(count: 12, codec: .mpeg2Video, container: "mpegts")
        let reader = try PictureReader(source: movie.source)
        let first = try #require(try reader.pictureTime(after: MediaTime(value: -1, timescale: 1)))
        #expect(try TestMovie.number(reader.picture(at: .zero)) == 0)
        var time = first, seen = [try TestMovie.number(reader.picture(at: first))]
        while let next = try reader.pictureTime(after: time) {
            seen.append(try TestMovie.number(reader.picture(at: next)))
            time = next
        }
        #expect(seen == Array(0..<12))
        #expect(try TestMovie.number(reader.picture(at: first)) == 0)
        #expect(try reader.pictureTime(before: first) == nil)
    }

    @Test func readsTheTrackAskedFor() throws {
        let movie = try TestMovie(count: 3, soundFrames: 800)
        #expect(try PictureReader(source: movie.source, track: 0).track.id == 0)
        #expect(throws: MediaFilesError.noSuchTrack(9)) { try PictureReader(source: movie.source, track: 9) }
        #expect(throws: MediaFilesError.self) { try PictureReader(source: movie.source, track: 1) }
        let silent = try TestMovie(times: [], soundFrames: 800)
        #expect(throws: MediaFilesError.self) { try PictureReader(source: silent.source) }
        // One picture is all there is, at any time.
        let one = try PictureReader(source: TestMovie(count: 1).source)
        #expect(try TestMovie.number(one.picture(at: .zero)) == 0 && one.pictureTime(after: .zero) == nil)
    }
}
