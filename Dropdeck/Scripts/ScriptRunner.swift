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

        /// Keep the card and tooltip small. Settings still shows the full message.
        var cardPreview: String {
            let text = message
            let preview = isError ? text.suffix(512) : text.prefix(512)
            if preview.utf8.count == text.utf8.count { return text }
            return isError ? "…\(preview)" : "\(preview)…"
        }

        var isError: Bool {
            if case .failed = self { return true }
            return false
        }
    }

    private(set) var status: [UUID: Status] = [:]
    private var draftRuns: [UUID: (script: CustomScript, status: Status)] = [:]

    func isRunning(_ id: UUID) -> Bool {
        status[id] == .running || draftRuns[id]?.status == .running
    }

    func draftStatus(for draft: CustomScript) -> Status? {
        guard let run = draftRuns[draft.id], run.script == draft else { return nil }
        return run.status
    }

    /// Spotlight awaits the same run as the card, including its timeout and error handling.
    @discardableResult
    func run(_ script: CustomScript, asDraft: Bool = false) -> Task<Status, Never>? {
        guard script.isConfigured, !isRunning(script.id) else { return nil }
        func publish(_ result: Status) {
            if asDraft {
                draftRuns[script.id] = (script, result)
            } else {
                status[script.id] = result
            }
        }
        publish(.running)
        return Task {
            let result = await Self.execute(script.source)
            publish(result)
            return result
        }
    }

    func clear(_ id: UUID) {
        if status[id] != .running { status[id] = nil }
        if draftRuns[id]?.status != .running { draftRuns[id] = nil }
    }

    /// Pass source on stdin, never through a shell or the process argument list.
    @concurrent static func execute(_ source: String, timeout: TimeInterval = 60) async -> Status {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-l", "AppleScript", "-"]
        let input = Pipe(), output = Pipe(), diagnostics = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = diagnostics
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

        // Both pipes must drain concurrently. A full log pipe can block the return value.
        let outputLimit = 8 * 1024 * 1024
        async let stdout = drain(output.fileHandleForReading, limit: outputLimit + 1)
        async let stderr = drain(diagnostics.fileHandleForReading, limit: 64 * 1024)
        let (result, log) = await (stdout, stderr)
        process.waitUntilExit()
        if process.terminationReason == .uncaughtSignal {
            return .failed("Script stopped or timed out.")
        }
        if process.terminationStatus != 0 {
            guard let log else { return .failed("AppleScript failed.") }
            // The retained tail can start inside a UTF-8 character.
            let tail = log.data.drop(while: { $0 & 0xc0 == 0x80 })
            let message = (log.overflow ? "… " : "") + String(decoding: tail, as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines)
            return .failed(message.isEmpty ? "AppleScript failed." : message)
        }
        guard let result else { return .failed("Couldn’t read the AppleScript result.") }
        // Remove only osascript's final LF. Spaces and additional newlines belong to the caller.
        let bytes = result.data.dropLast(result.data.last == 10 ? 1 : 0)
        guard !result.overflow, bytes.count <= outputLimit else {
            return .failed("AppleScript output exceeded 8 MiB. Return a smaller result.")
        }
        return .finished(String(decoding: bytes, as: UTF8.self))
    }

    /// Keep the tail so a verbose script can't push its final error out of view.
    private nonisolated static func drain(_ reader: FileHandle, limit: Int) async -> (data: Data, overflow: Bool)? {
        await withCheckedContinuation { continuation in
            DispatchQueue.global().async {
                defer { try? reader.close() }
                var data = Data()
                var overflow = false
                do {
                    while let chunk = try reader.read(upToCount: 16384), !chunk.isEmpty {
                        data.append(chunk)
                        if data.count > limit {
                            overflow = true
                            data.removeFirst(data.count - limit)
                        }
                    }
                    continuation.resume(returning: (data, overflow))
                } catch {
                    continuation.resume(returning: nil)
                }
            }
        }
    }
}
