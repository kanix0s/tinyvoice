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
}

final class Delivery {
    private let board = NSPasteboard.general
    private var pending: (count: Int, items: [NSPasteboardItem])?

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
        pending = nil
        guard board.changeCount == saved.count else { return }
        board.clearContents()
        if !saved.items.isEmpty { board.writeObjects(saved.items) }
    }

    func paste(_ text: String, into target: Target?) -> Bool {
        restore()
        guard text.rangeOfCharacter(from: .controlCharacters) == nil,
              let target, target.stillFocused() else { return false }
        let before = board.changeCount
        guard let saved = snapshot(),
              let down = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: true),
              let up = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(kVK_ANSI_V), keyDown: false),
              target.stillFocused(), board.changeCount == before else { return false }
        board.clearContents()
        let ok = board.setString(text, forType: .string)
        pending = (board.changeCount, saved)
        guard ok else { restore(); return false }
        for event in [down, up] {
            event.flags = .maskCommand
            event.postToPid(target.pid)
        }
        let count = board.changeCount
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { [weak self] in
            if self?.pending?.count == count { self?.restore() }
        }
        return true
    }
}
