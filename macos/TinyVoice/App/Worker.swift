import Foundation

struct Transcript: Decodable {
    let text: String
    let original: String
    let fallback: Bool
}

final class Worker {
    static func helper(_ name: String) -> URL {
        Bundle.main.bundleURL.appendingPathComponent("Contents/Helpers/" + name)
    }

    private let process = Process()
    private let input = Pipe()
    private let output = Pipe()

    func start(_ pcm: Data, model: String, language: String = "en", cleanup: Bool, finished: @escaping (Transcript?) -> Void) throws {
        process.executableURL = Self.helper("tinyvoice-core")
        var args = ["-pcm", "-json", "-model", model, "-lang", language, "-whisper", Self.helper("whisper-cli").path]
        if cleanup { args += ["-cleanup", Self.helper("apple-cleanup").path] }
        process.arguments = args
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        try process.run()
        DispatchQueue.global(qos: .userInitiated).async { [input] in
            let writer = input.fileHandleForWriting
            try? writer.write(contentsOf: pcm)
            try? writer.close()
        }
        DispatchQueue.global(qos: .userInitiated).async { [process, output] in
            let bytes = try? output.fileHandleForReading.readToEnd()
            process.waitUntilExit()
            let result = process.terminationStatus == 0 ? bytes.flatMap {
                try? JSONDecoder().decode(Transcript.self, from: $0)
            } : nil
            DispatchQueue.main.async { finished(result) }
        }
    }

    func cancel() {
        guard process.isRunning else { return }
        let pid = process.processIdentifier
        // Foundation normally creates a separate process group. Never signal
        // the host group. The Go worker also propagates SIGTERM through context.
        if pid > 1 && getpgid(pid) == pid { kill(-pid, SIGTERM) }
        else { process.terminate() }
    }
}
