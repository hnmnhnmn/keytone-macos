import AVFoundation
import os

/// Low-latency sampler. A bank is 16 slices of 100 ms:
/// 0-7 normal keys, 8-11 releases, 12-13 wide keys, 14-15 space.
final class SoundEngine {
    static let rate = 44_100.0

    struct Voice {
        let data: UnsafeMutablePointer<Float>
        var pos: Double
        let end: Double
        let rate: Double
        let left, right: Float
    }
    private struct Sample { let data: UnsafeMutablePointer<Float>; let count: Int; let gain: Float }
    /// One background loop, freed when nothing plays it any more.
    private final class Loop {
        let left, right: UnsafeMutablePointer<Float>
        let count: Int
        init(count: Int) {
            self.count = count
            left = .allocate(capacity: count)
            right = .allocate(capacity: count)
        }
        deinit { left.deallocate(); right.deallocate() }
    }
    private struct Shared {
        var loop: Loop?
        var loopID = ""
        var loopVolume: Float = 0.5
        var loopAlways = false
        var loopOn = true
        var touched = false
        var pending: [Voice] = []
        var volume: Float = 0.74
        var sample: Sample?
        var bank = ""
        var lastPlay = Date.distantPast
        var running = false
    }

    var offline = false  // Self test: never start the real output.
    private let shared = OSAllocatedUnfairLock(uncheckedState: Shared())
    private let queue = DispatchQueue(label: "keytone.audio", qos: .userInteractive)
    private let engine = AVAudioEngine()
    private var samples: [String: Sample] = [:]  // Only used on `queue`. Never freed: voices may point at them.
    private var loadedLoop = ""  // Only used on `queue`.
    private var idle: DispatchSourceTimer?

    // Render thread only.
    private var voices: [Voice] = []
    private var volume: Float = 0.74
    private var envelope: Float = 0
    private var loop: Loop?
    private var loopPos = 0
    private var loopGain: Float = 0
    private var loopTarget: Float = 0
    private var loopAlways = false
    private var quiet = Int.max / 2  // Frames since the last key.

    init() {
        voices.reserveCapacity(64)
        let format = AVAudioFormat(standardFormatWithSampleRate: Self.rate, channels: 2)!
        let source = AVAudioSourceNode(format: format) { [unowned self] _, _, frames, list in
            let buffers = UnsafeMutableAudioBufferListPointer(list)
            render(Int(frames), buffers[0].mData!.assumingMemoryBound(to: Float.self),
                   buffers[1].mData!.assumingMemoryBound(to: Float.self))
            return noErr
        }
        engine.attach(source)
        engine.connect(source, to: engine.mainMixerNode, format: format)
        // Output device changed (headphones plugged in, AirPods connected, ...).
        NotificationCenter.default.addObserver(
            forName: .AVAudioEngineConfigurationChange, object: engine, queue: nil
        ) { [weak self] _ in
            self?.queue.async {
                guard let self else { return }
                self.engine.stop()
                self.engine.connect(self.engine.mainMixerNode, to: self.engine.outputNode, format: nil)
                self.shared.withLockUnchecked { $0.running = false }
                if self.shared.withLockUnchecked({ Self.constant($0) || -$0.lastPlay.timeIntervalSinceNow < 5 }) { self.start() }
            }
        }
        // A running engine keeps the Mac awake, so pause it when nobody is typing.
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 10, repeating: 10, leeway: .seconds(2))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let stop = self.shared.withLockUnchecked { s -> Bool in
                guard s.running, !Self.constant(s), -s.lastPlay.timeIntervalSinceNow > 30 else { return false }
                s.running = false
                return true
            }
            if stop { self.engine.pause() }
        }
        timer.resume()
        idle = timer
    }

    var isRunning: Bool { queue.sync { engine.isRunning } }
    var isDrained: Bool { shared.withLockUnchecked { $0.pending.isEmpty } }

    func setVolume(_ v: Float) { shared.withLockUnchecked { $0.volume = v } }

    func select(_ bank: String) {
        shared.withLockUnchecked { $0.bank = bank }
        queue.async { [self] in
            guard let sample = load(bank) else { return }
            shared.withLockUnchecked { if $0.bank == bank { $0.sample = sample } }
        }
    }

    private static func constant(_ s: Shared) -> Bool { s.loop != nil && s.loopAlways && s.loopOn && s.loopVolume > 0 }

    /// Background sound under the typing. Empty id: none. `always` keeps it on, otherwise it follows the keys.
    func setAmbience(_ id: String, volume: Float, always: Bool, on: Bool) {
        shared.withLockUnchecked { s in
            s.loopVolume = volume; s.loopAlways = always; s.loopOn = on
            if s.loopID != id { s.loopID = id }
        }
        queue.async { [self] in
            guard shared.withLockUnchecked({ $0.loopID == id }) else { return }
            if loadedLoop != id {
                loadedLoop = id
                let next = Ambience.all.first { $0.id == id }.flatMap(loadLoop)
                let old = shared.withLockUnchecked { s -> Loop? in
                    defer { s.loop = next }
                    return s.loop
                }
                // The audio thread may still hold the old one: let it go here, not there.
                if let old { queue.asyncAfter(deadline: .now() + 2) { withExtendedLifetime(old) {} } }
            }
            if !offline, shared.withLockUnchecked({ Self.constant($0) }) { start() }
        }
    }

    /// Let the background sound play for a moment, as if a key was pressed.
    func touch() {
        let wake = shared.withLockUnchecked { s -> Bool in
            guard s.loopOn, !s.loopID.isEmpty, s.loopVolume > 0 else { return false }
            s.touched = true
            s.lastPlay = Date()
            return !s.running
        }
        if wake && !offline { queue.async { self.start() } }
    }

    func selectAmbienceNow(_ id: String) -> Bool {
        setAmbience(id, volume: 1, always: false, on: true)
        return queue.sync { shared.withLockUnchecked { $0.loop != nil } }
    }

    private func loadLoop(_ a: Ambience) -> Loop? {
        let url = Catalog.resources.appendingPathComponent("ambience/\(a.id).m4a")
        let count = Int(a.seconds * Self.rate)
        guard let file = try? AVAudioFile(forReading: url), file.processingFormat.sampleRate == Self.rate,
              file.processingFormat.channelCount == 2, file.length >= Int64(a.start * Self.rate) + Int64(count),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(count))
        else {
            NSLog("Keytone: cannot load ambience \(a.id)")
            return nil
        }
        file.framePosition = Int64(a.start * Self.rate)
        let loop = Loop(count: count)
        var done = 0
        while done < count {
            guard (try? file.read(into: buffer, frameCount: AVAudioFrameCount(count - done))) != nil, buffer.frameLength > 0 else { return nil }
            let n = min(Int(buffer.frameLength), count - done)
            (loop.left + done).update(from: buffer.floatChannelData![0], count: n)
            (loop.right + done).update(from: buffer.floatChannelData![1], count: n)
            done += n
        }
        return loop
    }

    /// Load synchronously (self test).
    func selectNow(_ bank: String) -> Bool {
        select(bank)
        return queue.sync { samples[bank] != nil }
    }

    func play(_ key: Key, up: Bool = false) {
        if !up { touch() }
        let wake = shared.withLockUnchecked { s -> Bool in
            guard s.volume > 0, let sample = s.sample, s.pending.count < 32 else { return false }
            let voice = Self.voice(key, up: up, sample: sample)
            s.pending.append(voice)
            s.lastPlay = Date()
            return !s.running
        }
        if wake && !offline { queue.async { self.start() } }
    }

    private static func voice(_ key: Key, up: Bool, sample: Sample) -> Voice {
        let index = up ? 8 + (key.hash + .random(in: 0..<4)) % 4
            : key.space ? 14 + .random(in: 0..<2)
            : key.wide ? 12 + .random(in: 0..<2)
            : (key.hash + .random(in: 0..<3)) % 8
        let speed = (key.space ? 0.9 : key.wide ? 0.952 : 1) + Double(key.hash % 19 - 9) * 0.004
            + .random(in: -0.022...0.022) + (up ? 0.065 : 0)
        let gain = sample.gain * (up ? 0.32 : key.space ? 1.06 : 0.9) * .random(in: 0.94...1.05)
        let angle = (key.pan + 1) * .pi / 4
        let start = Double(index) * 0.1 * rate
        return Voice(data: sample.data, pos: start, end: min(start + 0.096 * rate, Double(sample.count - 1)),
                     rate: speed, left: gain * cos(angle), right: gain * sin(angle))
    }

    private func start() {
        guard !shared.withLockUnchecked({ $0.running }) else { return }
        lowerLatency()
        do {
            try engine.start()
            shared.withLockUnchecked { $0.running = true }
        } catch {
            shared.withLockUnchecked { $0.pending.removeAll() }
            NSLog("Keytone: audio failed to start: \(error)")
        }
    }

    private func lowerLatency() {
        var frames: UInt32 = 128
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyBufferFrameSize, mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain)
        AudioObjectSetPropertyData(engine.outputNode.auAudioUnit.deviceID, &address, 0, nil, 4, &frames)
    }

    private func load(_ bank: String) -> Sample? {
        if let hit = samples[bank] { return hit }
        let url = Catalog.resources.appendingPathComponent("audio/\(bank).wav")
        guard let file = try? AVAudioFile(forReading: url),
              let buffer = AVAudioPCMBuffer(pcmFormat: file.processingFormat, frameCapacity: AVAudioFrameCount(file.length)),
              (try? file.read(into: buffer)) != nil, file.processingFormat.sampleRate == Self.rate
        else {
            NSLog("Keytone: cannot load \(bank)")
            return nil
        }
        let count = Int(buffer.frameLength)
        let data = UnsafeMutablePointer<Float>.allocate(capacity: count)
        data.update(from: buffer.floatChannelData![0], count: count)
        let sample = Sample(data: data, count: count, gain: Catalog.shared.banks[bank]?.gain ?? 0.83)
        samples[bank] = sample
        return sample
    }

    func render(_ frames: Int, _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>) {
        // Never block the audio thread: if the lock is busy, pick the notes up in the next block.
        _ = shared.withLockIfAvailableUnchecked { s in
            for v in s.pending where voices.count < 64 { voices.append(v) }
            s.pending.removeAll(keepingCapacity: true)
            volume = s.volume
            if s.touched { quiet = 0; s.touched = false }
            loopTarget = s.loopOn ? s.loopVolume : 0
            loopAlways = s.loopAlways
            if loop !== s.loop {
                // Fade out before switching to another loop.
                if loop == nil || loopGain < 0.001 { loop = s.loop; loopPos = 0; loopGain = 0 } else { loopTarget = 0 }
            }
        }
        left.update(repeating: 0, count: frames)
        right.update(repeating: 0, count: frames)
        for i in voices.indices {
            var v = voices[i]
            for f in 0..<frames {
                if v.pos >= v.end { break }
                let n = Int(v.pos), t = Float(v.pos - Double(n))
                let x = v.data[n] + (v.data[n + 1] - v.data[n]) * t
                left[f] += x * v.left
                right[f] += x * v.right
                v.pos += v.rate
            }
            voices[i] = v
        }
        voices.removeAll { $0.pos >= $0.end }

        // Compressor like the web version: -8 dB threshold, 6:1, 2 ms attack, 80 ms release.
        let threshold: Float = 0.398, makeup: Float = 1.5
        for f in 0..<frames {
            let l = left[f] * volume, r = right[f] * volume
            let peak = max(abs(l), abs(r))
            envelope += (peak - envelope) * (peak > envelope ? 0.0113 : 0.000283)
            let gain = makeup * (envelope > threshold ? pow(envelope / threshold, -5 / 6) : 1)
            left[f] = max(-1, min(1, l * gain))
            right[f] = max(-1, min(1, r * gain))
        }
        renderLoop(frames, left, right)
    }

    /// Fades in with the first key and out again five seconds after the last one.
    private func renderLoop(_ frames: Int, _ left: UnsafeMutablePointer<Float>, _ right: UnsafeMutablePointer<Float>) {
        quiet += quiet < Int.max / 2 ? frames : 0
        guard let loop else { return }
        let target = loopAlways || quiet < Int(5 * Self.rate) ? loopTarget : 0
        if target == 0 && loopGain < 0.0005 { loopGain = 0; return }
        // Time constants: 0.35 s in, 0.9 s out, quicker when the loop was changed or turned off.
        let step: Float = target > loopGain ? 0.000065 : loopTarget == 0 ? 0.0002 : 0.000025
        for f in 0..<frames {
            loopGain += (target - loopGain) * step
            left[f] = max(-1, min(1, left[f] + loop.left[loopPos] * loopGain * 2))
            right[f] = max(-1, min(1, right[f] + loop.right[loopPos] * loopGain * 2))
            loopPos += 1
            if loopPos == loop.count { loopPos = 0 }
        }
    }
}
