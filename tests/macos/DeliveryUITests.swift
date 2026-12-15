import AppKit
import Carbon

// Uses only a dedicated child window; never types into a user's application.
@main
struct DeliveryUITests {
    static func host() -> Never {
        let app = NSApplication.shared
        app.setActivationPolicy(.regular)
        let mainMenu = NSMenu()
        let editItem = NSMenuItem()
        let editMenu = NSMenu(title: "Edit")
        editMenu.addItem(withTitle: "Paste", action: #selector(NSText.paste(_:)), keyEquivalent: "v")
        editItem.submenu = editMenu
        mainMenu.addItem(editItem)
        app.mainMenu = mainMenu
        let window = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 480, height: 240),
                              styleMask: [.titled], backing: .buffered, defer: false)
        window.title = "TinyVoice delivery checks"
        let text = NSTextView(frame: NSRect(x: 20, y: 120, width: 440, height: 100))
        text.string = "before 🌍 after"
        let second = NSTextField(frame: NSRect(x: 20, y: 70, width: 440, height: 24))
        second.stringValue = "second field"
        let secure = NSSecureTextField(frame: NSRect(x: 20, y: 20, width: 440, height: 24))
        window.contentView!.addSubview(text)
        window.contentView!.addSubview(second)
        window.contentView!.addSubview(secure)
        window.makeKeyAndOrderFront(nil)
        app.activate(ignoringOtherApps: true)
        window.makeFirstResponder(text)
        text.setSelectedRange(NSRange(location: 7, length: 2))
        FileHandle.standardInput.readabilityHandler = { handle in
            let data = handle.availableData
            guard !data.isEmpty else { exit(0) }
            DispatchQueue.main.async {
                switch String(decoding: data, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) {
                case "second": window.makeFirstResponder(second)
                case "secure": window.makeFirstResponder(secure)
                default: exit(2)
                }
                print("ready")
                fflush(stdout)
            }
        }
        DispatchQueue.main.async {
            print("ready")
            fflush(stdout)
        }
        withExtendedLifetime(window) { app.run() }
        exit(0)
    }

    static func main() throws {
        if CommandLine.arguments.contains("--host") { host() }
        guard AXIsProcessTrusted() else {
            print("SKIP live Accessibility checks: test runner needs Accessibility permission")
            exit(77)
        }
        let originalApp = NSWorkspace.shared.frontmostApplication
        let child = Process()
        child.executableURL = URL(fileURLWithPath: CommandLine.arguments[0]).standardizedFileURL
        child.arguments = ["--host"]
        let input = Pipe(), output = Pipe()
        child.standardInput = input
        child.standardOutput = output
        try child.run()
        defer {
            kill(child.processIdentifier, SIGCONT)
            child.terminate()
            child.waitUntilExit()
            originalApp?.activate(options: [])
        }
        func ready() throws {
            let bytes = try output.fileHandleForReading.read(upToCount: 6)
            precondition(bytes == Data("ready\n".utf8))
            RunLoop.main.run(until: Date().addingTimeInterval(0.15))
        }
        try ready()
        guard let target = Target.current(), target.pid == child.processIdentifier else {
            preconditionFailure("Child text area was not focused")
        }
        precondition(target.selection?.location == 7 && target.selection?.length == 2)
        guard let received = target.receipt(for: "hello") else { preconditionFailure("Missing paste receipt") }
        precondition(!received())
        precondition(AXUIElementSetAttributeValue(target.field, kAXSelectedTextAttribute as CFString,
                                                "hello" as CFString) == .success)
        precondition(received(), "UTF-16 selection replacement was not observed in the actual text view")

        kill(child.processIdentifier, SIGSTOP)
        let start = Date()
        let stoppedReceipt = received()
        let fieldElapsed = Date().timeIntervalSince(start)
        let rootStart = Date()
        let stoppedTarget = Target.current()
        let rootElapsed = Date().timeIntervalSince(rootStart)
        kill(child.processIdentifier, SIGCONT)
        precondition(!stoppedReceipt && stoppedTarget == nil)
        precondition(fieldElapsed < 1 && rootElapsed < 1, "Unresponsive target exceeded bounded AX waits")

        try input.fileHandleForWriting.write(contentsOf: Data("second\n".utf8))
        try ready()
        precondition(!target.stillFocused(), "Moving to another field must prevent paste")
        try input.fileHandleForWriting.write(contentsOf: Data("secure\n".utf8))
        try ready()
        precondition(Target.current() == nil, "Secure fields must not receive paste")
        print("Live UTF-16 receipt, unresponsive target, focus change and secure-field checks passed")
    }
}
