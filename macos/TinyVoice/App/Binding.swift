import AppKit
import Carbon

struct Binding: Codable, Equatable {
    let title: String
    let key: Int
    let modifiers: Int

    static let presets = [
        Binding(title: "⌃⌥Space", key: kVK_Space, modifiers: controlKey | optionKey),
        Binding(title: "⌃⇧Space", key: kVK_Space, modifiers: controlKey | shiftKey),
        Binding(title: "⌥⇧D", key: kVK_ANSI_D, modifiers: optionKey | shiftKey)
    ]

    private static let functionKeys = [
        kVK_F1, kVK_F2, kVK_F3, kVK_F4, kVK_F5, kVK_F6, kVK_F7, kVK_F8, kVK_F9, kVK_F10,
        kVK_F11, kVK_F12, kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20
    ]

    static func capture(key: Int, flags: NSEvent.ModifierFlags, characters: String?) -> Binding? {
        let function = functionKeys.firstIndex(of: key)
        guard function != nil || !flags.intersection([.command, .control, .option]).isEmpty else { return nil }
        var title = ""
        var modifiers = 0
        if flags.contains(.control) { title += "⌃"; modifiers |= controlKey }
        if flags.contains(.option) { title += "⌥"; modifiers |= optionKey }
        if flags.contains(.shift) { title += "⇧"; modifiers |= shiftKey }
        if flags.contains(.command) { title += "⌘"; modifiers |= cmdKey }
        let labels = [kVK_Space: "Space", kVK_Return: "Return", kVK_Tab: "Tab",
                      kVK_Delete: "Delete", kVK_ForwardDelete: "Forward Delete", kVK_Escape: "Esc",
                      kVK_LeftArrow: "←", kVK_RightArrow: "→", kVK_UpArrow: "↑", kVK_DownArrow: "↓",
                      kVK_Home: "Home", kVK_End: "End", kVK_PageUp: "Page Up", kVK_PageDown: "Page Down"]
        if let function { title += "F\(function + 1)" }
        else if let label = labels[key] { title += label }
        else if let characters, !characters.isEmpty { title += characters.uppercased() }
        else { return nil }
        return Binding(title: title, key: key, modifiers: modifiers)
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.key == rhs.key && lhs.modifiers == rhs.modifiers
    }
}

struct ShortcutPress {
    enum Action { case start, stop }
    private var held = false

    mutating func handle(pressed: Bool, toggle: Bool, recording: Bool) -> Action? {
        guard pressed != held else { return nil }
        held = pressed
        if !pressed { return !toggle && recording ? .stop : nil }
        if recording { return toggle ? .stop : nil }
        return .start
    }
}
