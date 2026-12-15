import AppKit
import Carbon

@main
struct DeliveryTests {
    static func wait(_ seconds: TimeInterval) {
        RunLoop.main.run(until: Date().addingTimeInterval(seconds))
    }

    static func withBoard(_ test: (NSPasteboard, PasteboardDelivery) -> Void) {
        let board = NSPasteboard.withUniqueName()
        defer { board.releaseGlobally() }
        test(board, PasteboardDelivery(board: board))
    }

    static func main() {
        let layouts: [(String, Int)] = [
            ("com.apple.keylayout.US", kVK_ANSI_V),
            ("com.apple.keylayout.Dvorak", kVK_ANSI_Period),
            ("com.apple.keylayout.DVORAK-QWERTYCMD", kVK_ANSI_V),
        ]
        for (id, expected) in layouts {
            let filter = [kTISPropertyInputSourceID as String: id] as CFDictionary
            let sources = TISCreateInputSourceList(filter, true).takeRetainedValue() as! [TISInputSource]
            precondition(sources.count == 1, "Missing keyboard layout: \(id)")
            precondition(PasteKey.keyCode(for: sources[0]) == CGKeyCode(expected), "Wrong paste key: \(id)")
        }
        print("US, Dvorak and Dvorak–QWERTY Command paste keys passed")

        withBoard { board, delivery in
            let rich = Data("{\\rtf1 original}".utf8)
            let item = NSPasteboardItem()
            precondition(item.setString("original", forType: .string))
            precondition(item.setData(rich, forType: .rtf))
            precondition(board.writeObjects([item]))
            var received = false
            precondition(delivery.write("transcript", received: { received }))
            // A recipient delayed beyond the old 450 ms timer must still read the transcript.
            wait(0.65)
            precondition(board.string(forType: .string) == "transcript")
            precondition(!delivery.write("next transcript", received: { true }))
            received = true
            wait(0.2)
            precondition(board.string(forType: .string) == "original")
            precondition(board.data(forType: .rtf) == rich)
        }

        withBoard { board, delivery in
            precondition(board.setString("original", forType: .string))
            var received = false
            precondition(delivery.write("unconfirmed transcript", received: { received }))
            wait(2.3)
            precondition(board.string(forType: .string) == "unconfirmed transcript")
            received = true
            delivery.restore()
            precondition(board.string(forType: .string) == "unconfirmed transcript")
        }

        for copied in ["new copy", "transcript"] {
            withBoard { board, delivery in
                precondition(board.setString("original", forType: .string))
                var received = false
                precondition(delivery.write("transcript", received: { received }))
                board.clearContents()
                precondition(board.setString(copied, forType: .string))
                received = true
                delivery.restore()
                precondition(board.string(forType: .string) == copied)
            }
        }

        withBoard { board, delivery in
            precondition(board.setString("original", forType: .string))
            precondition(!delivery.write("wrong target", received: { true }, permitted: { false }))
            precondition(board.string(forType: .string) == "original")
        }

        withBoard { board, delivery in
            precondition(board.setString("original", forType: .string))
            precondition(delivery.write("transcript", received: {
                // Copying during a slow Accessibility query must also win.
                board.clearContents()
                precondition(board.setString("copy during receipt", forType: .string))
                return true
            }))
            delivery.restore()
            precondition(board.string(forType: .string) == "copy during receipt")
        }

        withBoard { board, delivery in
            precondition(board.setString("original", forType: .string))
            precondition(!delivery.write("transcript", received: { true }, permitted: {
                board.clearContents()
                precondition(board.setString("copy during focus check", forType: .string))
                return true
            }))
            precondition(board.string(forType: .string) == "copy during focus check")
        }

        withBoard { board, delivery in
            precondition(delivery.write("transcript", received: { true }))
            delivery.restore()
            precondition(board.pasteboardItems?.isEmpty != false)
        }

        withBoard { board, delivery in
            let concealed = NSPasteboard.PasteboardType("org.nspasteboard.ConcealedType")
            let item = NSPasteboardItem()
            precondition(item.setString("secret", forType: .string))
            precondition(item.setData(Data(), forType: concealed))
            precondition(board.writeObjects([item]))
            precondition(!delivery.write("transcript", received: { true }))
            precondition(board.string(forType: .string) == "secret")
        }

        withBoard { board, delivery in
            let large = Data(repeating: 1, count: 4 * 1024 * 1024 + 1)
            precondition(board.setData(large, forType: .rtf))
            precondition(!delivery.write("transcript", received: { true }))
            precondition(board.data(forType: .rtf) == large)
        }
        print("Delayed/unconfirmed paste, copy races, focus refusal and clipboard preservation passed")
    }
}
