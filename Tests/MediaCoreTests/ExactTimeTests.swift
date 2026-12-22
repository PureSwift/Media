@testable import MediaCore
import Testing

@Suite struct ExactTimeTests {

    private func exact(_ value: Int64, _ timescale: Int32) -> ExactTime {
        ExactTime(MediaTime(value: value, timescale: timescale))!
    }

    @Test func addsAndMultipliesInLowestTerms() {
        #expect(exact(1, 3) + exact(1, 6) == exact(1, 2))
        #expect(exact(1, 3) - exact(1, 2) == exact(-1, 6))
        #expect(exact(2, 3) * exact(3, 4) == exact(1, 2))
        #expect(exact(2, 3) / exact(-4, 9) == exact(-3, 2))
        #expect(exact(0, 30) == .zero)
        #expect(ExactTime(.indefinite) == nil && ExactTime(.positiveInfinity) == nil)
    }

    @Test func comparesWhatDoublesCant() {
        // A part in ten to the seventeenth apart.
        let a = exact(1_000_000_007, 2_147_483_647), b = exact(1_000_000_006, 2_147_483_645)
        #expect((a < b) == (1_000_000_007 * 2_147_483_645 < 1_000_000_006 * 2_147_483_647))
        #expect(a < b || b < a)
        #expect(exact(-1, 3) < .zero && exact(-1, 2) < exact(-1, 3))
        #expect(!(exact(2, 4) < exact(1, 2)))
        #expect(exact(1, 1) < exact(3, 2) && !(exact(3, 2) < exact(1, 1)))
    }

    @Test func roundsOnlyWhatAMediaTimeCantHold() {
        #expect(exact(1001, 30000).mediaTime == MediaTime(value: 1001, timescale: 30000))
        #expect(!exact(1001, 30000).mediaTime.hasBeenRounded)
        // The denominator is far past 31 bits.
        let fine = exact(1, 2_147_483_647) * exact(1, 2_147_483_629)
        #expect(fine > .zero)
        #expect(fine.mediaTime.hasBeenRounded && fine.mediaTime == .zero)
        #expect(fine.mediaTime(rounding: .up) == MediaTime(value: 1, timescale: 1_000_000_000))
        #expect(exact(7, 3).scaled(to: 10, .down) == 23)
        #expect(exact(7, 3).scaled(to: 10, .up) == 24)
        #expect(exact(-7, 3).scaled(to: 10, .down) == -24)
        #expect(exact(1, 2).scaled(to: 1, .nearest) == 1)
    }

    @Test func roundsPast128BitsInsteadOfTrapping() {
        var time = exact(1, 3)
        for prime in [2_147_483_647, 2_147_483_629, 2_147_483_587, 2_147_483_579, 2_147_483_563, 2_147_483_549] as [Int32] {
            time = time * exact(1_000_000_007, prime) * exact(Int64(prime), 1_000_000_009)
            time = time + exact(1, prime)
        }
        #expect(abs(time.seconds - 1.0 / 3) < 0.000_001)
    }
}
