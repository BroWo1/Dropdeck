import Foundation
import Observation

/// Shared by Settings and the popover, so closing either doesn't restart a run.
@Observable
final class ScriptRunner {
    enum Status: Equatable {
        case running
        case finished(String)
        case failed(String)

        var message: String {
            switch self {
            case .running: "Running…"
            case .finished(let output): output.isEmpty ? "Done" : output
            case .failed(let error): error
            }
        }

        var isError: Bool {
            if case .failed = self { return true }
            return false
        }
    }

    private(set) var status: [UUID: Status] = [:]

    /// Spotlight awaits the same run as the card, including its timeout and error handling.
    @discardableResult
    func run(_ script: CustomScript) -> Task<Status, Never>? {
        guard script.isConfigured, status[script.id] != .running else { return nil }
        status[script.id] = .running
        return Task {
            let result = await Self.execute(script.source)
            status[script.id] = result
            return result
        }
    }

    func clear(_ id: UUID) {
        if status[id] != .running { status[id] = nil }
    }

    /// Pass source on stdin, never through a shell or the process argument list.
    @concurrent static func execute(_ source: String, timeout: TimeInterval = 60) async -> Status {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "AppleScript", "-"]
        let input = Pipe(), output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = output
        do {
            try process.run()
        } catch {
            return .failed(error.localizedDescription)
        }

        let stop = DispatchWorkItem {
            if process.isRunning { process.terminate() }
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + timeout, execute: stop)
        defer { stop.cancel() }
        DispatchQueue.global().async {
            let writer = input.fileHandleForWriting
            defer { try? writer.close() }
            try? writer.write(contentsOf: Data(source.utf8))
        }

        // Drain large results even after we have enough text for the UI.
        var result = Data()
        let reader = output.fileHandleForReading
        while let chunk = try? reader.read(upToCount: 8192), !chunk.isEmpty {
            result.append(chunk.prefix(4096 - result.count))
        }
        process.waitUntilExit()
        if process.terminationReason == .uncaughtSignal {
            return .failed("Script stopped or timed out.")
        }
        let message = String(decoding: result, as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines)
        if process.terminationStatus != 0 {
            return .failed(message.isEmpty ? "AppleScript failed." : message)
        }
        return .finished(message)
    }
}
