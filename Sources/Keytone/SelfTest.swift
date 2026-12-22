import Foundation

/// `Keytone --selftest`: renders every bank offline and checks levels. Makes no sound.
func selfTest() -> Bool {
    let engine = SoundEngine(), frames = 6000
    let l = UnsafeMutablePointer<Float>.allocate(capacity: frames), r = UnsafeMutablePointer<Float>.allocate(capacity: frames)
    var failures: [String] = [], quietest: Float = 9, loudest: Float = 0
    func peak() -> (Float, Float) {
        engine.render(frames, l, r)
        return ((0..<frames).map { abs(l[$0]) }.max()!, (0..<frames).map { abs(r[$0]) }.max()!)
    }
    // Rendering directly, so keep the real engine out of it.
    engine.offline = true
    for bank in Catalog.shared.banks.keys.sorted() {
        guard engine.selectNow(bank) else { failures.append("\(bank): not loaded"); continue }
        for (id, up) in [(0, false), (0, true), (36, false), (49, false)] {
            engine.play(KeyMap.key(id), up: up)
            let p = peak()
            if max(p.0, p.1) < 0.005 { failures.append("\(bank): key \(id) up=\(up) silent") }
        }
        engine.play(KeyMap.key(0))
        let p = peak(), top = max(p.0, p.1)
        quietest = min(quietest, top); loudest = max(loudest, top)
        if top < 0.02 { failures.append("\(bank): silent") }
        if p.0 <= p.1 { failures.append("\(bank): A should lean left") }
        let tail = peak()
        if max(tail.0, tail.1) > 0 { failures.append("\(bank): voice did not end") }
    }
    for a in Ambience.all {
        let engine = SoundEngine()
        engine.offline = true
        guard engine.selectAmbienceNow(a.id) else { failures.append("\(a.id): not loaded"); continue }
        func level(_ seconds: Double) -> Float {
            var top: Float = 0
            for _ in 0..<Int(seconds * SoundEngine.rate / Double(frames)) {
                engine.render(frames, l, r)
                for f in 0..<frames { top = max(top, abs(l[f]), abs(r[f])) }
            }
            return top
        }
        if level(1) > 0 { failures.append("\(a.id): plays before typing") }
        engine.touch()
        let on = level(4)
        if on < 0.03 || on >= 1 { failures.append("\(a.id): level \(on)") }
        _ = level(12)
        if level(1) > 0 { failures.append("\(a.id): does not stop after typing") }
    }
    for b in Catalog.shared.boards where Catalog.preview(b.id).size.width == 0 { failures.append("\(b.id): no preview") }
    for language in L10n.languages {
        for key in L10n.Key.allCases where (L10n.table[language]?[key.rawValue] ?? "").isEmpty {
            failures.append("\(language): missing text \(key.rawValue)")
        }
    }
    print("languages \(L10n.languages.count), ambience \(Ambience.all.count), banks \(Catalog.shared.banks.count), boards \(Catalog.shared.boards.count), keys \(KeyMap.keys.count), peak \(quietest)...\(loudest)")
    print(failures.isEmpty ? "PASS" : "FAIL\n" + failures.joined(separator: "\n"))
    return failures.isEmpty
}

/// `Keytone --play`: plays a few keys through the real output and checks that the device consumed them.
func playTest() -> Bool {
    let engine = SoundEngine()
    guard engine.selectNow("red") else { return false }
    for id in [4, 14, 37, 37, 31, 49] {
        engine.play(KeyMap.key(id))
        Thread.sleep(forTimeInterval: 0.12)
    }
    Thread.sleep(forTimeInterval: 0.3)
    let ok = engine.isRunning && engine.isDrained
    print("running \(engine.isRunning), drained \(engine.isDrained)")
    return ok
}
