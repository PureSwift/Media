import AudioToolbox
import Foundation
import Testing

/// What Apple's `AUParameter`s and their tree do, by Apple's AudioToolbox
/// on its platforms, and by this package's on Linux.
@Suite(.serialized) struct AudioUnitParameterConformanceTests {

    private let cutoff = AUParameterTree.createParameter(
        withIdentifier: "cut", name: "Cutoff Frequency", address: 5, min: 10, max: 1000, unit: .hertz, unitName: nil,
        flags: [.flag_IsReadable, .flag_IsWritable], valueStrings: nil, dependentParameters: [7])
    private let mode = AUParameterTree.createParameter(
        withIdentifier: "mode", name: "Mode", address: 7, min: 0, max: 2, unit: .indexed, unitName: nil, flags: [],
        valueStrings: ["Off", "Low", "High"], dependentParameters: nil)

    private func tree() -> AUParameterTree {
        AUParameterTree.createTree(withChildren: [AUParameterTree.createGroup(withIdentifier: "flt", name: "Filter", children: [cutoff, mode])])
    }

    @Test func itIsFoundByItsAddressAndPath() {
        #expect(cutoff.keyPath == "cut")
        let tree = tree()
        #expect(cutoff.keyPath == "flt.cut")
        #expect(tree.allParameters.map(\.address) == [5, 7])
        #expect(tree.parameter(withAddress: 5) === cutoff)
        #expect(tree.parameter(withAddress: 6) == nil)
    }

    @Test func itsValueIsAsText() {
        #expect(cutoff.unitName == "Hz")
        // Its names are for what shows it to use.
        var value: AUValue = 1
        #expect(mode.string(fromValue: &value) == "1")
        #expect(mode.valueStrings == ["Off", "Low", "High"])
        // Nothing reads text but the audio unit.
        #expect(mode.value(from: "High") == 0)
        #expect(cutoff.value(from: "123.5") == 0)
        value = 440.123456
        #expect(cutoff.string(fromValue: &value) == "440.123")
    }

    @Test func itKeepsWhatItsGiven() {
        // It doesn't hold it to its range.
        cutoff.value = 5000
        #expect(cutoff.value == 5000)
    }

    @Test func theAudioUnitHasItsValues() {
        let tree = tree()
        let values = Log()
        tree.implementorValueObserver = { parameter, value in values.add("\(parameter.identifier) \(value)") }
        tree.implementorValueProvider = { _ in 77 }
        cutoff.value = 100
        #expect(values.all == ["cut 100.0"])
        #expect(cutoff.value == 77)
        tree.implementorStringFromValueCallback = { _, value in "S\(value!.pointee)" }
        var value: AUValue = 9
        #expect(cutoff.string(fromValue: &value) == "S9.0")
    }

    @Test func observersHearOfOthersChanges() async throws {
        let tree = tree()
        let (mine, others) = (Log(), Log())
        let token = tree.token(byAddingParameterObserver: { address, value in mine.add("\(address) \(value)") })
        let other = cutoff.token(byAddingParameterObserver: { address, value in others.add("\(address) \(value)") })
        cutoff.setValue(300, originator: token)
        for _ in 0..<40 where others.all.isEmpty || mine.all.isEmpty { try await Task.sleep(nanoseconds: 50_000_000) }
        #expect(others.all == ["5 300.0"])
        // Not of its own, but of what depends on it.
        #expect(mine.all == ["7 0.0"])
        cutoff.removeParameterObserver(other)
        tree.removeParameterObserver(token)
        cutoff.value = 400
        try await Task.sleep(nanoseconds: 100_000_000)
        #expect(others.all.count == 1)
    }

    @Test func aGroupIsMadeFromATemplate() {
        let parameter = AUParameterTree.createParameter(
            withIdentifier: "p", name: "P", address: 0, min: 0, max: 1, unit: .generic, unitName: nil, flags: [], valueStrings: nil,
            dependentParameters: nil)
        let template = AUParameterTree.createGroupTemplate([parameter])
        let one = AUParameterTree.createGroup(fromTemplate: template, identifier: "one", name: "One", addressOffset: 100)
        let two = AUParameterTree.createGroup(fromTemplate: template, identifier: "two", name: "Two", addressOffset: 200)
        let tree = AUParameterTree.createTree(withChildren: [one, two])
        #expect(tree.allParameters.map(\.address) == [100, 200])
        #expect(tree.allParameters.map(\.keyPath) == ["one.p", "two.p"])
    }
}

private final class Log: @unchecked Sendable {

    private let lock = NSLock()
    private var entries: [String] = []

    var all: [String] { lock.withLock { entries } }

    func add(_ entry: String) { lock.withLock { entries.append(entry) } }
}
