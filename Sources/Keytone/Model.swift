import AppKit
import ServiceManagement

@Observable @MainActor
final class Model {
    static let shared = Model()

    let engine = SoundEngine()
    private(set) var board: Board
    private(set) var bank: String
    private(set) var granted = false
    private(set) var asked = false
    private(set) var demo = false
    var enabled: Bool { didSet { save(enabled, "enabled"); gate.set(enabled, releases); setAmbience() } }
    var releases: Bool { didSet { save(releases, "releases"); gate.set(enabled, releases) } }
    var volume: Double { didSet { save(volume, "volume"); engine.setVolume(Float(volume)) } }
    /// Background sound id. Empty: none.
    var ambience: String { didSet { save(ambience, "ambience"); setAmbience(); engine.touch() } }
    var ambienceVolume: Double { didSet { save(ambienceVolume, "ambienceVolume"); setAmbience(); engine.touch() } }
    var ambienceTyping: Bool { didSet { save(ambienceTyping, "ambienceTyping"); setAmbience() } }
    var loginError: String?
    /// Empty follows macOS.
    var language: String { didSet { save(language, "language") } }

    func text(_ key: L10n.Key) -> String { L10n.text(key, language.isEmpty ? L10n.system : language) }

    private let gate = Gate()
    private var monitor: KeyMonitor!
    private var demoTask: Task<Void, Never>?

    /// Settings read from the keyboard thread.
    final class Gate: @unchecked Sendable {
        private let lock = NSLock()
        private var on = true, up = true
        func set(_ on: Bool, _ up: Bool) { lock.withLock { self.on = on; self.up = up } }
        func allows(up isUp: Bool) -> Bool { lock.withLock { on && (!isUp || up) } }
    }

    private init() {
        let d = UserDefaults.standard, catalog = Catalog.shared
        d.register(defaults: ["enabled": true, "releases": true, "volume": 0.74, "ambienceVolume": 0.5, "ambienceTyping": true])
        let board = catalog.boards.first { $0.id == d.string(forKey: "board") } ?? catalog.boards[0]
        self.board = board
        let saved = d.string(forKey: "bank") ?? ""
        bank = board.banks.contains(saved) ? saved : board.banks[0]
        let chosen = d.string(forKey: "language") ?? ""
        language = L10n.languages.contains(chosen) ? chosen : ""
        enabled = d.bool(forKey: "enabled")
        releases = d.bool(forKey: "releases")
        volume = d.double(forKey: "volume")
        let loop = d.string(forKey: "ambience") ?? ""
        ambience = Ambience.all.contains { $0.id == loop } ? loop : ""
        ambienceVolume = d.double(forKey: "ambienceVolume")
        ambienceTyping = d.bool(forKey: "ambienceTyping")
        engine.setVolume(Float(volume))
        engine.select(bank)
        setAmbience()
        gate.set(enabled, releases)
        let engine = engine, gate = gate
        monitor = KeyMonitor { code, up in
            if gate.allows(up: up) { engine.play(KeyMap.key(code), up: up) }
        }
        granted = monitor.start()
        if !granted {
            forgetOldAccess()
            Task {
                while !granted {
                    try? await Task.sleep(for: .seconds(1))
                    granted = monitor.start()
                }
            }
        }
    }

    private func setAmbience() {
        engine.setAmbience(ambience, volume: Float(ambienceVolume), always: !ambienceTyping, on: enabled)
    }

    private func save(_ value: Any, _ key: String) { UserDefaults.standard.set(value, forKey: key) }

    func select(_ board: Board, bank: String? = nil, preview: Bool = true) {
        self.board = board
        self.bank = bank ?? board.banks[0]
        save(board.id, "board")
        save(self.bank, "bank")
        engine.select(self.bank)
        if preview { play("hello") }
    }

    func toggleDemo() {
        if demo { demoTask?.cancel(); demo = false } else { play("the quick brown fox jumps over the lazy dog\n") }
    }

    private func play(_ text: String) {
        demoTask?.cancel()
        demo = true
        demoTask = Task {
            for c in text {
                let code = c == " " ? "Space" : c == "\n" ? "Enter" : "Key" + c.uppercased()
                guard let key = KeyMap.keys.values.first(where: { $0.code == code }) else { continue }
                try? await Task.sleep(for: .milliseconds(.random(in: 45...95)))
                if Task.isCancelled { return }
                engine.play(key)
                try? await Task.sleep(for: .milliseconds(.random(in: 40...65)))
                if Task.isCancelled { return }
                if releases { engine.play(key, up: true) }
            }
            demo = false
        }
    }

    /// After an update macOS still lists the old build as on, but blocks the new one. Remove that dead entry
    /// so the next request adds this build. Only runs when this build has no access, not on the first launch, and only for this app.
    private func forgetOldAccess() {
        guard UserDefaults.standard.bool(forKey: "launched"), let id = Bundle.main.bundleIdentifier else { return }
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/usr/bin/tccutil")
        p.arguments = ["reset", "ListenEvent", id]
        p.standardOutput = FileHandle.nullDevice
        p.standardError = FileHandle.nullDevice
        do { try p.run(); p.waitUntilExit() } catch { NSLog("Keytone: tccutil failed: \(error)") }
    }

    func requestAccess() {
        // The first call shows the system prompt. Later calls do nothing, so open Settings.
        if asked || !CGRequestListenEventAccess() {
            if asked {
                NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")!)
            }
        }
        asked = true
    }

    func relaunch() {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        p.arguments = ["-c", "sleep 0.6; /usr/bin/open \"$0\"", Bundle.main.bundlePath]
        try? p.run()
        NSApp.terminate(nil)
    }

    private(set) var launchAtLogin = SMAppService.mainApp.status == .enabled

    func setLaunchAtLogin(_ on: Bool) {
        do {
            if on { try SMAppService.mainApp.register() } else { try SMAppService.mainApp.unregister() }
            loginError = nil
        } catch { loginError = error.localizedDescription }
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    /// On by default, once, and only for an installed copy (not one opened from the disk image).
    func setLoginDefault() {
        guard Bundle.main.bundlePath.contains("/Applications/"), !UserDefaults.standard.bool(forKey: "loginSet") else { return }
        save(true, "loginSet")
        if !launchAtLogin { setLaunchAtLogin(true) }
    }
}
