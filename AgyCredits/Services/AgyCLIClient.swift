import Foundation
import OSLog

enum QuotaError: Error, Equatable {
    case cliNotFound(searchedPath: String?)
    case notAuthenticated
    case commandFailed(exitCode: Int32, message: String?)
    case timedOut
    case decoding
    case emptyQuota

    var errorDescription: String? {
        switch self {
        case .cliNotFound(let path):
            if let path, !path.isEmpty {
                return "Agy CLI not found at \(path)."
            }
            return "Agy CLI not found. Install 'agy' or set its path in Settings."
        case .notAuthenticated:
            return "Not signed in to Agy. Run 'agy login' in Terminal."
        case .commandFailed(let exitCode, let message):
            if let message, !message.isEmpty {
                return "Agy CLI error (\(exitCode)): \(message)"
            }
            return "Agy CLI exited with status \(exitCode). Retrying later."
        case .timedOut:
            return "Agy CLI timed out. Retrying later."
        case .decoding:
            return "Unexpected JSON output from Agy CLI."
        case .emptyQuota:
            return "No quota data returned by Agy CLI."
        }
    }

    /// Whether waiting and retrying with backoff is worthwhile for this error.
    var isRetryable: Bool {
        switch self {
        case .commandFailed, .timedOut:
            return true
        case .cliNotFound, .notAuthenticated, .decoding, .emptyQuota:
            return false
        }
    }
}

extension QuotaError: LocalizedError {
    var localizedDescription: String { errorDescription ?? "Unknown error." }
}

struct ProcessOutput: Sendable {
    let exitCode: Int32
    let stdout: Data
    let stderr: Data
}

protocol ProcessRunning: Sendable {
    func run(
        executableURL: URL,
        arguments: [String],
        environment: [String: String],
        timeout: TimeInterval
    ) async throws -> ProcessOutput
}

struct FoundationProcessRunner: ProcessRunning {
    func run(
        executableURL: URL,
        arguments: [String],
        environment: [String: String],
        timeout: TimeInterval
    ) async throws -> ProcessOutput {
        let process = Process()
        process.executableURL = executableURL
        process.arguments = arguments
        process.environment = environment

        let stdoutPipe = Pipe()
        let stderrPipe = Pipe()
        process.standardOutput = stdoutPipe
        process.standardError = stderrPipe

        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                let lock = NSLock()
                var resumed = false

                func resumeOnce(_ result: Result<ProcessOutput, Error>) {
                    lock.lock()
                    defer { lock.unlock() }
                    guard !resumed else { return }
                    resumed = true
                    continuation.resume(with: result)
                }

                let timeoutItem = DispatchWorkItem {
                    if process.isRunning {
                        process.terminate()
                    }
                    resumeOnce(.failure(QuotaError.timedOut))
                }

                process.terminationHandler = { finishedProcess in
                    timeoutItem.cancel()
                    let stdoutData = stdoutPipe.fileHandleForReading.readDataToEndOfFile()
                    let stderrData = stderrPipe.fileHandleForReading.readDataToEndOfFile()
                    resumeOnce(.success(ProcessOutput(
                        exitCode: finishedProcess.terminationStatus,
                        stdout: stdoutData,
                        stderr: stderrData
                    )))
                }

                do {
                    try process.run()
                    DispatchQueue.global(qos: .utility).asyncAfter(
                        deadline: .now() + timeout,
                        execute: timeoutItem
                    )
                } catch {
                    timeoutItem.cancel()
                    resumeOnce(.failure(error))
                }
            }
        } onCancel: {
            if process.isRunning {
                process.terminate()
            }
        }
    }
}

protocol QuotaFetching: Sendable {
    func fetchQuota(cliPath: String?) async throws -> QuotaSnapshot
}

/// Invokes `agy usage --json` and decodes the account quota snapshot.
struct AgyCLIClient: QuotaFetching {
    static let defaultTimeout: TimeInterval = 20

    private static let logger = Logger(
        subsystem: "com.agy.credits",
        category: "AgyCLI"
    )

    private let runner: ProcessRunning
    private let timeout: TimeInterval
    private let pathResolver: @Sendable (String?) -> URL?

    init(
        runner: ProcessRunning = FoundationProcessRunner(),
        timeout: TimeInterval = AgyCLIClient.defaultTimeout,
        pathResolver: @escaping @Sendable (String?) -> URL? = { AgyCLIClient.resolveCLIPath(customPath: $0) }
    ) {
        self.runner = runner
        self.timeout = timeout
        self.pathResolver = pathResolver
    }

    static func resolveCLIPath(
        customPath: String?,
        fileManager: FileManager = .default,
        environment: [String: String] = ProcessInfo.processInfo.environment
    ) -> URL? {
        let trimmed = customPath?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        if !trimmed.isEmpty {
            let expanded = NSString(string: trimmed).expandingTildeInPath
            guard fileManager.isExecutableFile(atPath: expanded) else { return nil }
            return URL(fileURLWithPath: expanded)
        }

        let home = environment["HOME"] ?? NSHomeDirectory()
        var candidates = [
            "\(home)/.local/bin/agy",
            "/opt/homebrew/bin/agy",
            "/usr/local/bin/agy",
            "/usr/bin/agy",
        ]

        if let pathEnv = environment["PATH"] {
            for directory in pathEnv.split(separator: ":") {
                let candidate = "\(directory)/agy"
                if !candidates.contains(candidate) {
                    candidates.append(candidate)
                }
            }
        }

        for candidate in candidates where fileManager.isExecutableFile(atPath: candidate) {
            return URL(fileURLWithPath: candidate)
        }
        return nil
    }

    static func childEnvironment(
        base: [String: String] = ProcessInfo.processInfo.environment
    ) -> [String: String] {
        var env = base
        let home = env["HOME"] ?? NSHomeDirectory()
        env["HOME"] = home

        let extraPaths = [
            "\(home)/.local/bin",
            "/opt/homebrew/bin",
            "/usr/local/bin",
            "/usr/bin",
            "/bin",
        ]
        let existing = (env["PATH"] ?? "")
            .split(separator: ":")
            .map(String.init)
        var merged: [String] = []
        for path in extraPaths + existing where !path.isEmpty && !merged.contains(path) {
            merged.append(path)
        }
        env["PATH"] = merged.joined(separator: ":")
        return env
    }

    func fetchQuota(cliPath: String? = nil) async throws -> QuotaSnapshot {
        let trimmedCustom = cliPath?.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let executableURL = pathResolver(trimmedCustom) else {
            Self.logger.error("Could not locate agy CLI executable")
            throw QuotaError.cliNotFound(
                searchedPath: (trimmedCustom?.isEmpty == false) ? trimmedCustom : nil
            )
        }

        Self.logger.info(
            "Running \(executableURL.path, privacy: .public) usage --json"
        )

        let output: ProcessOutput
        do {
            output = try await runner.run(
                executableURL: executableURL,
                arguments: ["usage", "--json"],
                environment: Self.childEnvironment(),
                timeout: timeout
            )
        } catch is CancellationError {
            Self.logger.debug("agy usage request cancelled")
            throw CancellationError()
        } catch let quotaError as QuotaError {
            Self.logger.error("agy usage failed: \(quotaError.localizedDescription, privacy: .public)")
            throw quotaError
        } catch {
            Self.logger.error("Failed to launch agy CLI: \(error.localizedDescription, privacy: .public)")
            throw QuotaError.cliNotFound(searchedPath: executableURL.path)
        }

        if output.exitCode != 0 {
            let stderrText = String(data: output.stderr, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let stdoutText = String(data: output.stdout, encoding: .utf8)?
                .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
            let combined = "\(stderrText)\n\(stdoutText)".lowercased()

            if Self.looksLikeAuthError(combined) {
                Self.logger.error("agy usage reported authentication required")
                throw QuotaError.notAuthenticated
            }

            let summary = Self.firstMeaningfulLine(from: stderrText)
                ?? Self.firstMeaningfulLine(from: stdoutText)
            Self.logger.error(
                "agy usage exited with \(output.exitCode, privacy: .public): \(summary ?? "", privacy: .public)"
            )
            throw QuotaError.commandFailed(exitCode: output.exitCode, message: summary)
        }

        let decoded: QuotaResponse
        do {
            decoded = try JSONDecoder().decode(QuotaResponse.self, from: output.stdout)
        } catch {
            Self.logger.error("Failed to decode agy usage JSON output")
            throw QuotaError.decoding
        }

        if let status = decoded.status, status.uppercased() != "SUCCESS" {
            let detail = decoded.response?.trimmingCharacters(in: .whitespacesAndNewlines)
            if let detail, Self.looksLikeAuthError(detail.lowercased()) {
                throw QuotaError.notAuthenticated
            }
            throw QuotaError.commandFailed(exitCode: 1, message: detail)
        }

        guard let snapshot = decoded.snapshot, !snapshot.allBuckets.isEmpty else {
            Self.logger.error("agy usage returned no quota buckets")
            throw QuotaError.emptyQuota
        }

        Self.logger.info("Decoded \(snapshot.allBuckets.count, privacy: .public) quota buckets")
        return snapshot
    }

    private static func looksLikeAuthError(_ text: String) -> Bool {
        let markers = [
            "not logged in",
            "agy login",
            "unauthenticated",
            "unauthorized",
            "sign in",
            "login required",
        ]
        return markers.contains { text.contains($0) }
    }

    private static func firstMeaningfulLine(from text: String) -> String? {
        for rawLine in text.split(separator: "\n") {
            let line = rawLine.trimmingCharacters(in: .whitespacesAndNewlines)
            if line.isEmpty { continue }
            // Skip verbose glog info lines (e.g. "I1224 ...")
            if line.first == "I", line.dropFirst().prefix(4).allSatisfy(\.isNumber) {
                continue
            }
            return line
        }
        return nil
    }
}
