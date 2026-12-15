import AppKit
import Carbon

private func attribute(_ element: AXUIElement, _ name: String) -> CFTypeRef? {
    var value: CFTypeRef?
    guard AXUIElementCopyAttributeValue(element, name as CFString, &value) == .success else { return nil }
    return value
}

struct Target {
    let pid: pid_t
    let field: AXUIElement
    let selection: CFRange?

    static func current() -> Target? {
        guard AXIsProcessTrusted(), !IsSecureEventInputEnabled(),
              let app = NSWorkspace.shared.frontmostApplication, app.processIdentifier != getpid() else { return nil }
        let root = AXUIElementCreateApplication(app.processIdentifier)
        AXUIElementSetMessagingTimeout(root, 0.15)
        guard let item = attribute(root, kAXFocusedUIElementAttribute),
              CFGetTypeID(item) == AXUIElementGetTypeID() else { return nil }
        let field = item as! AXUIElement
        AXUIElementSetMessagingTimeout(field, 0.15)
        guard let role = attribute(field, kAXRoleAttribute) as? String,
              [kAXTextFieldRole, kAXTextAreaRole, kAXComboBoxRole].contains(role),
              attribute(field, kAXSubroleAttribute) as? String != kAXSecureTextFieldSubrole,
              attribute(field, kAXEnabledAttribute) as? Bool != false,
              attribute(field, "AXEditable") as? Bool != false else { return nil }
        var selection: CFRange?
        if let value = attribute(field, kAXSelectedTextRangeAttribute),
           CFGetTypeID(value) == AXValueGetTypeID() {
            var range = CFRange()
            if AXValueGetValue(value as! AXValue, .cfRange, &range) { selection = range }
        }
        return Target(pid: app.processIdentifier, field: field, selection: selection)
    }

    func stillFocused() -> Bool {
        guard let now = Self.current() else { return false }
        return now.pid == pid && CFEqual(now.field, field)
            && now.selection?.location == selection?.location && now.selection?.length == selection?.length
    }

    // Accessibility ranges use UTF-16 offsets, not Swift character counts.
    // A changed value matching the insertion is evidence that paste was read.
    func receipt(for text: String) -> (() -> Bool)? {
        guard let selection, let value = attribute(field, kAXValueAttribute) as? String else { return nil }
        let original = value as NSString
        guard selection.location >= 0, selection.location <= original.length,
              selection.length >= 0, selection.length <= original.length - selection.location else { return nil }
        let expected = original.replacingCharacters(
            in: NSRange(location: selection.location, length: selection.length), with: text)
        guard expected != value else { return nil }
        return { attribute(field, kAXValueAttribute) as? String == expected }
    }
}

// Translate with Command held: Dvorak and Dvorak–QWERTY Command differ here.
enum PasteKey {
    static func current() -> CGKeyCode? {
        keyCode(for: TISCopyCurrentKeyboardLayoutInputSource().takeRetainedValue())
    }

    static func keyCode(for source: TISInputSource) -> CGKeyCode? {
        guard let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData) else { return nil }
        let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
        let layout = UnsafeRawPointer(CFDataGetBytePtr(data)!).assumingMemoryBound(to: UCKeyboardLayout.self)
        for key in UInt16(0)..<128 {
            var dead: UInt32 = 0
            var length = 0
            var character: UniChar = 0
            let status = UCKeyTranslate(layout, key, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8),
                UInt32(LMGetKbdType()), OptionBits(kUCKeyTranslateNoDeadKeysMask),
                &dead, 1, &length, &character)
            if status == noErr, length == 1, character == 0x76 || character == 0x56 {
                return CGKeyCode(key)
            }
        }
        return nil
    }
}

final class PasteboardDelivery {
    private let board: NSPasteboard
    private var pending: (count: Int, items: [NSPasteboardItem], received: () -> Bool)?

    init(board: NSPasteboard = .general) { self.board = board }

    // Preserve every representation or leave the clipboard alone. Skip large
    // clipboards and password-manager items rather than keeping a partial copy.
    private func snapshot() -> [NSPasteboardItem]? {
        var saved: [NSPasteboardItem] = []
        var budget = 4 * 1024 * 1024
        for source in board.pasteboardItems ?? [] {
            if source.types.contains(NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")) { return nil }
            let item = NSPasteboardItem()
            for type in source.types {
                guard let data = source.data(forType: type), data.count <= budget,
                      item.setData(data, forType: type) else { return nil }
                budget -= data.count
            }
            saved.append(item)
        }
        return saved
    }

    func restore() {
        guard let saved = pending else { return }
        guard board.changeCount == saved.count else { pending = nil; return }
        guard saved.received() else { return }
        guard board.changeCount == saved.count else { pending = nil; return }
        pending = nil
        board.clearContents()
        if !saved.items.isEmpty { board.writeObjects(saved.items) }
    }

    func write(_ text: String, received: @escaping () -> Bool, permitted: () -> Bool = { true }) -> Bool {
        restore()
        // Do not replace a transcript while its paste is still outstanding.
        guard pending == nil else { return false }
        let before = board.changeCount
        guard let saved = snapshot(), permitted(), board.changeCount == before else { return false }
        board.clearContents()
        guard board.setString(text, forType: .string) else {
            board.clearContents()
            if !saved.isEmpty { board.writeObjects(saved) }
            return false
        }
        let count = board.changeCount
        pending = (count, saved, received)
        poll(count: count, remaining: 20)
        return true
    }

    private func poll(count: Int, remaining: Int) {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
            guard let self, self.pending?.count == count else { return }
            self.restore()
            guard self.pending?.count == count else { return }
            if remaining > 1 { self.poll(count: count, remaining: remaining - 1) }
            else {
                // No receipt: leave the transcript in place, never restore on a timer.
                self.pending = nil
            }
        }
    }
}

final class Delivery {
    private let clipboard = PasteboardDelivery()

    func restore() { clipboard.restore() }

    func paste(_ text: String, into target: Target?) -> Bool {
        guard text.rangeOfCharacter(from: .controlCharacters) == nil,
              let target, target.stillFocused(), let key = PasteKey.current(),
              let down = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: key, keyDown: false) else { return false }
        let received = target.receipt(for: text) ?? { false }
        guard clipboard.write(text, received: received, permitted: target.stillFocused) else { return false }
        for event in [down, up] {
            event.flags = .maskCommand
            event.postToPid(target.pid)
        }
        return true
    }
}
