import AppKit
import Carbon

@main
struct ShortcutTests {
    static func main() throws {
        for toggle in [false, true] {
            var press = ShortcutPress()
            func send(_ down: Bool, _ recording: Bool) -> ShortcutPress.Action? {
                press.handle(pressed: down, toggle: toggle, recording: recording)
            }
            precondition(send(false, false) == nil)
            precondition(send(true, false) == .start)
            precondition(send(true, true) == nil)
            if toggle {
                precondition(send(false, true) == nil)
                precondition(send(true, true) == .stop)
                precondition(send(true, false) == nil)
            } else {
                precondition(send(false, true) == .stop)
            }
            precondition(send(false, false) == nil)
            precondition(send(true, false) == .start)
            // A release after cancellation must never restart the microphone.
            precondition(send(false, false) == nil)
        }

        precondition(Binding.capture(key: kVK_ANSI_A, flags: [], characters: "a") == nil)
        precondition(Binding.capture(key: kVK_ANSI_A, flags: .shift, characters: "a") == nil)
        precondition(Binding.capture(key: kVK_F8, flags: [], characters: nil)?.title == "F8")
        let presets: [(Int, NSEvent.ModifierFlags)] = [
            (kVK_Space, [.control, .option]), (kVK_Space, [.control, .shift]), (kVK_ANSI_D, [.option, .shift])
        ]
        for (index, keys) in presets.enumerated() {
            let capture = Binding.capture(key: keys.0, flags: keys.1, characters: "d")
            precondition(capture == Binding.presets[index])
            precondition(capture?.title == Binding.presets[index].title)
        }
        let custom = Binding.capture(key: kVK_ANSI_J, flags: [.shift, .command], characters: "j")!
        let restored = try JSONDecoder().decode(Binding.self, from: JSONEncoder().encode(custom))
        precondition(restored == custom && restored.title == "⇧⌘J")
        print("Shortcut and recording mode checks passed")
    }
}
