import AppKit
import AVFoundation

@main
final class TinyVoice: NSObject, NSApplicationDelegate, NSMenuDelegate {
    static func main() {
        signal(SIGPIPE, SIG_IGN)
        if CommandLine.arguments.dropFirst().first == "--self-test" {
            selfTest()
        }
        let app = NSApplication.shared
        let delegate = TinyVoice()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        withExtendedLifetime(delegate) { app.run() }
    }

    // Exercise the signed app's actual helper paths without a hotkey, paste,
    // clipboard access, microphone permission, or changes to preferences.
    private static func selfTest() -> Never {
        let args = CommandLine.arguments
        guard args.count >= 4, let data = FileManager.default.contents(atPath: args[3]) else { exit(2) }
        let worker = Worker()
        do {
            try worker.start(data, model: args[2], cleanup: args.contains("--cleanup")) { result in
                guard let result, !result.fallback, result.text.lowercased().contains("lazy dog") else { exit(1) }
                print("TinyVoice speech check passed")
                exit(0)
            }
        } catch { exit(1) }
        DispatchQueue.main.asyncAfter(deadline: .now() + 15) {
            worker.cancel()
            exit(1)
        }
        dispatchMain()
    }

    private let defaults = UserDefaults.standard
    private let shortcut = Shortcut()
    private let delivery = Delivery()
    private let menu = NSMenu()
    private var item: NSStatusItem!
    private var recording: Recording?
    private var worker: Worker?
    private var job: UUID?
    private var target: Target?
    private var timer: Timer?
    private var last: Transcript?
    private var shortcutReady = false
    private var press = ShortcutPress()
    private var message = ""
    private var timedOut = false
    private var toggleMode: Bool { defaults.bool(forKey: "toggleMode") }
    private var bindings: [Binding] {
        guard let data = defaults.data(forKey: "customShortcut"),
              let custom = try? JSONDecoder().decode(Binding.self, from: data),
              (0...127).contains(custom.key), custom.modifiers >= 0, custom.modifiers <= 0xffff
        else { return Binding.presets }
        return Binding.presets + [custom]
    }
    private var selection: Binding {
        let index = defaults.integer(forKey: "shortcut")
        let choices = bindings
        return choices.indices.contains(index) ? choices[index] : choices[0]
    }
    private var shortcutHint: String {
        guard shortcutReady else { return "Shortcut unavailable · choose another" }
        return toggleMode ? "Press " + selection.title + " to start or stop" : "Hold " + selection.title + " to dictate"
    }
    private static let languages = [
        ("auto", "Auto Detect (Experimental)"),
        ("en", "English"), ("fr", "French"), ("de", "German"), ("it", "Italian"),
        ("ja", "Japanese"), ("zh", "Mandarin Chinese"), ("pt", "Portuguese"), ("es", "Spanish"),
    ]
    private var language: String { defaults.string(forKey: "dictationLanguage") ?? "en" }
    private var modelKey: String { language == "en" ? "model" : "multilingualModel" }
    private var model: String {
        if let saved = defaults.string(forKey: modelKey) { return saved }
        let filename = "ggml-tiny-q5_1.bin"
        if let bundled = Bundle.main.url(forResource: "ggml-tiny-q5_1", withExtension: "bin") {
            return bundled.path
        }
        let local = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("TinyVoice/Models/" + filename)
        if FileManager.default.isReadableFile(atPath: local.path) { return local.path }
        return Bundle.main.bundleURL.deletingLastPathComponent().appendingPathComponent("Models/" + filename).path
    }
    private var hasModel: Bool { FileManager.default.isReadableFile(atPath: model) }
    private var cleanup: Bool {
        guard language == "en" else { return false }
        if #available(macOS 27, *) { return defaults.bool(forKey: "cleanup") }
        return false
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        menu.delegate = self
        menu.autoenablesItems = false
        item.menu = menu
        shortcut.action = { [weak self] pressed in self?.key(pressed) }
        shortcutReady = shortcut.register(selection)
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(sleeping(_:)),
            name: NSWorkspace.willSleepNotification, object: nil)
        status("")
    }

    func applicationWillTerminate(_ notification: Notification) {
        cancel()
        delivery.restore()
    }

    private func status(_ text: String) {
        message = text
        let icon: String
        if recording != nil { icon = "record.circle.fill" }
        else if job != nil { icon = "waveform" }
        else if !shortcutReady || !hasModel || !text.isEmpty { icon = "mic.badge.plus" }
        else { icon = "mic.fill" }
        let button = item.button
        button?.image = NSImage(systemSymbolName: icon, accessibilityDescription: "TinyVoice")
            ?? NSImage(systemSymbolName: "mic", accessibilityDescription: "TinyVoice")
        button?.contentTintColor = recording == nil ? nil : .systemRed
        button?.toolTip = "TinyVoice · " + (text.isEmpty ? shortcutHint : text)
    }

    private func row(_ title: String, _ action: Selector? = nil, in parent: NSMenu? = nil,
                     checked: Bool = false, enabled: Bool = true) -> NSMenuItem {
        let entry = NSMenuItem(title: title, action: action, keyEquivalent: "")
        entry.target = self
        entry.isEnabled = enabled && action != nil
        entry.state = checked ? .on : .off
        (parent ?? menu).addItem(entry)
        return entry
    }

    private func submenu(_ title: String) -> NSMenu {
        let child = NSMenu()
        child.autoenablesItems = false
        let entry = row(title)
        entry.submenu = child
        entry.isEnabled = job == nil
        return child
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()
        _ = row("TinyVoice · " + shortcutHint)
        if !message.isEmpty { _ = row(message) }
        if toggleMode && recording != nil { _ = row("Stop and transcribe", #selector(stopRecording)) }
        if job != nil { _ = row("Cancel dictation", #selector(cancel)) }
        if let last {
            _ = row("Copy transcript", #selector(copyText(_:)))
            if last.original != last.text { row("Copy original", #selector(copyText(_:))).tag = 1 }
            _ = row("Discard transcript", #selector(discard))
        }
        menu.addItem(.separator())
        let authorized = AVCaptureDevice.authorizationStatus(for: .audio) == .authorized
        _ = row(authorized ? "Microphone allowed" : "Allow microphone…", #selector(microphone),
                checked: authorized, enabled: !authorized)
        let trusted = AXIsProcessTrusted()
        _ = row(trusted ? "Auto-paste allowed" : "Allow Accessibility for auto-paste…", #selector(accessibility),
                checked: trusted, enabled: !trusted)
        menu.addItem(.separator())
        _ = row(hasModel ? "Model: " + URL(fileURLWithPath: model).lastPathComponent + "…" : "Choose speech model…",
                #selector(chooseModel), enabled: job == nil)
        if defaults.string(forKey: modelKey) != nil {
            _ = row("Use Default Speech Model", #selector(resetModel), enabled: job == nil)
        }
        let languages = submenu("Dictation Language")
        for (code, title) in Self.languages {
            row(title, #selector(selectLanguage(_:)), in: languages,
                checked: code == language).representedObject = code
        }
        let inputs = submenu("Microphone")
        let uid = defaults.string(forKey: "device")
        _ = row("System default", #selector(selectDevice(_:)), in: inputs, checked: uid == nil)
        for device in AVCaptureDevice.DiscoverySession(deviceTypes: [.microphone, .external],
                mediaType: .audio, position: .unspecified).devices {
            row(device.localizedName, #selector(selectDevice(_:)), in: inputs,
                checked: device.uniqueID == uid).representedObject = device.uniqueID
        }
        let keys = submenu("Shortcut")
        for (index, choice) in bindings.enumerated() {
            row(choice.title, #selector(selectKey(_:)), in: keys, checked: shortcutReady && choice == selection).tag = index
        }
        keys.addItem(.separator())
        _ = row("Record Custom Shortcut…", #selector(recordShortcut), in: keys)
        _ = row("Toggle recording", #selector(changeMode), checked: toggleMode, enabled: job == nil)
        if language != "en" {
            _ = row("Apple Intelligence cleanup is available for English dictation")
        } else if #available(macOS 27, *) {
            _ = row("Clean up speech with Apple Intelligence", #selector(toggleCleanup), checked: cleanup, enabled: job == nil)
        } else { _ = row("Speech cleanup requires macOS 27") }
        menu.addItem(.separator())
        row("Quit TinyVoice", #selector(quit)).keyEquivalent = "q"
    }

    @objc private func quit() { NSApp.terminate(nil) }
    @objc private func discard() { last = nil; status("") }
    @objc private func copyText(_ sender: NSMenuItem) {
        guard let last else { return }
        delivery.restore()
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(sender.tag == 1 ? last.original : last.text, forType: .string)
        status("Copied")
    }
    @objc private func selectDevice(_ sender: NSMenuItem) {
        defaults.set(sender.representedObject as? String, forKey: "device")
        status("")
    }
    private func select(_ binding: Binding) -> Bool {
        guard job == nil else { return false }
        if shortcutReady && binding == selection { return true }
        guard shortcut.register(binding) else { return false }
        if let index = Binding.presets.firstIndex(of: binding) {
            defaults.set(index, forKey: "shortcut")
        } else {
            defaults.set(try? JSONEncoder().encode(binding), forKey: "customShortcut")
            defaults.set(Binding.presets.count, forKey: "shortcut")
        }
        press = ShortcutPress()
        shortcutReady = true
        status("")
        return true
    }

    @objc private func selectKey(_ sender: NSMenuItem) {
        if !select(bindings[sender.tag]) { status("Shortcut unavailable") }
    }
    @objc private func recordShortcut() {
        guard job == nil else { return }
        shortcut.record(current: shortcutReady ? selection : nil, save: select)
        press = ShortcutPress()
    }
    @objc private func changeMode() {
        guard job == nil else { return }
        defaults.set(!toggleMode, forKey: "toggleMode")
        status("")
    }
    @objc private func stopRecording() { finish() }
    @objc private func toggleCleanup() {
        defaults.set(!cleanup, forKey: "cleanup")
        status(cleanup ? "Cleanup on · original used if unavailable" : "")
    }
    @objc private func selectLanguage(_ sender: NSMenuItem) {
        guard job == nil, let code = sender.representedObject as? String else { return }
        defaults.set(code, forKey: "dictationLanguage")
        status(hasModel ? "" : missingModelMessage)
    }
    private var missingModelMessage: String {
        "Install the default model with model.sh or choose a speech model in the menu"
    }
    @objc private func resetModel() {
        guard job == nil else { return }
        defaults.removeObject(forKey: modelKey)
        status(hasModel ? "" : missingModelMessage)
    }
    @objc private func chooseModel() {
        guard job == nil else { return }
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.message = language == "en" ? "Choose a local whisper.cpp GGML model (.bin)"
            : "Choose a multilingual whisper.cpp GGML model (.bin)"
        panel.canChooseDirectories = false
        guard panel.runModal() == .OK, let file = panel.url else { return }
        guard file.pathExtension.lowercased() == "bin" else { status("Select a .bin file"); return }
        if language != "en", file.lastPathComponent.lowercased().contains(".en") {
            status("Choose a multilingual model for this language")
            return
        }
        defaults.set(file.path, forKey: modelKey)
        status("")
    }
    @objc private func microphone() {
        if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined {
            AVCaptureDevice.requestAccess(for: .audio) { granted in
                DispatchQueue.main.async { self.status(granted ? self.shortcutHint : "Microphone access required") }
            }
        } else {
            NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Microphone")!)
        }
    }
    @objc private func accessibility() {
        let prompt = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        _ = AXIsProcessTrustedWithOptions([prompt: true] as CFDictionary)
    }

    private func key(_ pressed: Bool) {
        let mode = toggleMode
        guard let action = press.handle(pressed: pressed, toggle: mode, recording: recording != nil) else { return }
        if action == .stop { finish(); return }
        guard job == nil else { return }
        guard hasModel else { status(missingModelMessage); return }
        guard AVCaptureDevice.authorizationStatus(for: .audio) == .authorized else {
            status("Microphone access required")
            if AVCaptureDevice.authorizationStatus(for: .audio) == .notDetermined { microphone() }
            return
        }
        let input: AVCaptureDevice?
        if let uid = defaults.string(forKey: "device") {
            input = AVCaptureDevice(uniqueID: uid)
        } else {
            input = AVCaptureDevice.default(for: .audio)
        }
        guard let input else { status("Microphone missing · select another"); return }
        let id = UUID()
        let recorder = Recording()
        job = id
        last = nil
        timedOut = false
        recording = recorder
        status(mode ? "Recording · press " + selection.title + " to stop" : "Recording · release to transcribe")
        recorder.start(device: input) { [weak self] in
            guard let self, self.job == id else { return }
            self.cancel()
            self.status("Microphone interrupted · try again")
        }
        target = Target.current()
        let limit = Timer(timeInterval: Double(Recording.limit), repeats: false) { [weak self] _ in
            guard let self, self.job == id else { return }
            self.timedOut = true
            self.finish()
        }
        timer = limit
        RunLoop.main.add(limit, forMode: .common)
    }

    private func finish() {
        guard let recording, let id = job else { return }
        timer?.invalidate()
        self.recording = nil
        status(timedOut ? "Five-minute limit · transcribing" : "Transcribing…")
        recording.stop { [weak self] pcm in
            guard let self, self.job == id else { return }
            guard let pcm, pcm.count >= 6400,
                  pcm.withUnsafeBytes({ $0.bindMemory(to: Int16.self).contains { $0.magnitude > 64 } }) else {
                self.complete(nil, error: "No audio captured")
                return
            }
            let task = Worker()
            self.worker = task
            do {
                try task.start(pcm, model: self.model, language: self.language, cleanup: self.cleanup) { [weak self] result in
                    guard let self, self.job == id else { return }
                    self.complete(result, error: "No transcript · check audio and model")
                }
            } catch { self.complete(nil, error: "Unable to start dictation worker") }
        }
    }

    private func complete(_ result: Transcript?, error: String) {
        worker = nil
        job = nil
        defer { target = nil }
        guard let result, !result.text.isEmpty else { status(error); return }
        last = result
        var notes: [String] = []
        if timedOut { notes.append("Five-minute limit") }
        if result.fallback { notes.append("Cleanup skipped") }
        if !delivery.paste(result.text, into: target) { notes.append("Ready to copy") }
        status(notes.joined(separator: " · "))
    }

    @objc private func sleeping(_ notification: Notification) {
        press = ShortcutPress()
        cancel()
    }

    @objc private func cancel() {
        job = nil
        target = nil
        timer?.invalidate()
        recording?.stop { _ in }
        recording = nil
        worker?.cancel()
        worker = nil
        last = nil
        status("")
    }
}
