// The caller holds the unit lock. Events are relative to the first frame
// of the next slice. A later event supersedes the rest of an active ramp.
struct DeviceGain {
    private struct Change {
        let frame: Int64
        let duration: Int64
        let start, end: Float
    }

    var value: Float
    private var clock: Int64 = 0
    private var pending: [Change] = []
    private var active: Change?

    init(value: Float = 1) { self.value = value }

    mutating func reset() {
        pending.removeAll(keepingCapacity: true)
        active = nil
        clock = 0
    }

    mutating func schedule(_ event: AudioUnitParameterEvent) {
        switch event.eventType {
        case .parameterEvent_Immediate:
            let change = event.eventValues.immediate
            enqueue(offset: Int64(change.bufferOffset), duration: 0, start: change.value, end: change.value)
        case .parameterEvent_Ramped:
            let ramp = event.eventValues.ramp
            enqueue(offset: Int64(ramp.startBufferOffset), duration: ramp.durationInFrames,
                    start: ramp.startValue, end: ramp.endValue)
        }
    }

    mutating func enqueue(offset: Int64, duration: UInt32, start: Float, end: Float) {
        let change = Change(frame: clock + offset, duration: Int64(duration), start: start, end: end)
        // Pop from the end without shifting the other events on the audio thread.
        let index = pending.firstIndex { $0.frame <= change.frame } ?? pending.endIndex
        pending.insert(change, at: index)
    }

    mutating func next() -> Float {
        while let change = pending.last, change.frame <= clock {
            active = pending.removeLast()
        }
        if let change = active {
            let elapsed = clock - change.frame
            if elapsed >= change.duration {
                value = change.end
                active = nil
            } else {
                value = change.start + (change.end - change.start) * Float(elapsed) / Float(change.duration)
            }
        }
        clock += 1
        return value
    }
}
