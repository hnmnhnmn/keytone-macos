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
    private struct Shared {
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
    private var idle: DispatchSourceTimer?

    // Render thread only.
    private var voices: [Voice] = []
    private var volume: Float = 0.74
    private var envelope: Float = 0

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
                if self.shared.withLockUnchecked({ -$0.lastPlay.timeIntervalSinceNow < 5 }) { self.start() }
            }
        }
        // A running engine keeps the Mac awake, so pause it when nobody is typing.
        let timer = DispatchSource.makeTimerSource(queue: queue)
        timer.schedule(deadline: .now() + 10, repeating: 10, leeway: .seconds(2))
        timer.setEventHandler { [weak self] in
            guard let self else { return }
            let stop = self.shared.withLockUnchecked { s -> Bool in
                guard s.running, -s.lastPlay.timeIntervalSinceNow > 30 else { return false }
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

    /// Load synchronously (self test).
    func selectNow(_ bank: String) -> Bool {
        select(bank)
        return queue.sync { samples[bank] != nil }
    }

    func play(_ key: Key, up: Bool = false) {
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
    }
}
