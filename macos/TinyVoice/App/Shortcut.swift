import AppKit
import Carbon

final class Shortcut {
    var action: ((Bool) -> Void)?
    private var handler: EventHandlerRef?
    private var hotkey: EventHotKeyRef?

    init() {
        let events = [kEventHotKeyPressed, kEventHotKeyReleased].map {
            EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
        }
        InstallEventHandler(GetApplicationEventTarget(), { _, event, context in
            guard let event, let context else { return OSStatus(eventNotHandledErr) }
            let owner = Unmanaged<Shortcut>.fromOpaque(context).takeUnretainedValue()
            owner.action?(GetEventKind(event) == UInt32(kEventHotKeyPressed))
            return noErr
        }, events.count, events, Unmanaged.passUnretained(self).toOpaque(), &handler)
    }

    func register(_ binding: Binding) -> Bool {
        guard handler != nil else { return false }
        var replacement: EventHotKeyRef?
        let status = RegisterEventHotKey(UInt32(binding.key), UInt32(binding.modifiers),
                                         EventHotKeyID(signature: 0x54564F49, id: 1),
                                         GetApplicationEventTarget(), 0, &replacement)
        guard status == noErr else { return false }
        if let hotkey { UnregisterEventHotKey(hotkey) }
        hotkey = replacement
        return true
    }

    // Only observe events in the recorder window. Keep the previous binding
    // registered until a replacement succeeds, including on conflict or cancel.
    func record(current: Binding?, save: (Binding) -> Bool) {
        let panel = ShortcutPanel()
        let previous = action
        action = { pressed in
            if pressed, let current { panel.show(current) }
        }
        defer { action = previous }
        NSApp.activate(ignoringOtherApps: true)
        panel.center()
        defer { panel.orderOut(nil) }
        while NSApp.runModal(for: panel) == .OK {
            if let candidate = panel.candidate, save(candidate) { return }
            panel.show(nil, error: "Shortcut unavailable. Try another.")
        }
    }

    deinit {
        if let hotkey { UnregisterEventHotKey(hotkey) }
        if let handler { RemoveEventHandler(handler) }
    }
}

// Dispatch at the panel boundary so Command combinations are captured before
// standard menu equivalents or default-button handling can consume them.
private final class ShortcutPanel: NSPanel {
    private let label = NSTextField(labelWithString: "Waiting for shortcut…")
    private let saveButton = NSButton(title: "Save", target: nil, action: #selector(accept))
    private(set) var candidate: Binding?

    init() {
        super.init(contentRect: NSRect(x: 0, y: 0, width: 372, height: 168),
                   styleMask: [.titled], backing: .buffered, defer: false)
        title = "Record a shortcut"
        isFloatingPanel = true
        let hint = NSTextField(wrappingLabelWithString:
            "Press a key with Control, Option or Command, or use a function key. Press Escape to cancel.")
        hint.frame = NSRect(x: 20, y: 103, width: 332, height: 46)
        label.frame = NSRect(x: 12, y: 65, width: 348, height: 32)
        label.alignment = .center
        label.font = .systemFont(ofSize: 16, weight: .medium)
        let cancel = NSButton(title: "Cancel", target: self, action: #selector(dismiss))
        cancel.frame = NSRect(x: 168, y: 14, width: 94, height: 32)
        saveButton.target = self
        saveButton.isEnabled = false
        saveButton.keyEquivalent = "\r"
        saveButton.frame = NSRect(x: 262, y: 14, width: 94, height: 32)
        for view in [hint, label, cancel, saveButton] { contentView?.addSubview(view) }
    }

    func show(_ binding: Binding?, error: String = "Add Control, Option or Command") {
        candidate = binding
        label.stringValue = binding?.title ?? error
        saveButton.isEnabled = binding != nil
    }

    override func sendEvent(_ event: NSEvent) {
        guard event.type == .keyDown else { super.sendEvent(event); return }
        guard !event.isARepeat else { return }
        if event.modifierFlags.intersection([.command, .control, .option, .shift]).isEmpty {
            if event.keyCode == kVK_Escape { dismiss(); return }
            if event.keyCode == kVK_Return && candidate != nil { accept(); return }
        }
        show(Binding.capture(key: Int(event.keyCode), flags: event.modifierFlags,
                             characters: event.characters(byApplyingModifiers: [])))
    }

    @objc private func accept() { NSApp.stopModal(withCode: .OK) }
    @objc private func dismiss() { NSApp.stopModal(withCode: .cancel) }
}
