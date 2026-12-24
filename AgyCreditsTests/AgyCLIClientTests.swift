import XCTest

private final class MockProcessRunner: ProcessRunning, @unchecked Sendable {
    var result: Result<ProcessOutput, Error>
    private(set) var capturedExecutable: URL?
    private(set) var capturedArguments: [String]?

    init(result: Result<ProcessOutput, Error>) {
        self.result = result
    }

    func run(
        executableURL: URL,
        arguments: [String],
        environment: [String: String],
        timeout: TimeInterval
    ) async throws -> ProcessOutput {
        capturedExecutable = executableURL
        capturedArguments = arguments
        return try result.get()
    }
}

final class AgyCLIClientTests: XCTestCase {
    private let validJSON = """
    {
      "status": "SUCCESS",
      "command": {
        "name": "usage",
        "data": {
          "groups": [
            {
              "name": "Gemini Models",
              "buckets": [
                {
                  "id": "gemini-weekly",
                  "name": "Weekly Limit Remaining",
                  "window": "weekly",
                  "remaining_fraction": 0.42
                }
              ]
            }
          ]
        }
      }
    }
    """

    func testRunsUsageWithJSONFlagAndDecodesSnapshot() async throws {
        let runner = MockProcessRunner(
            result: .success(ProcessOutput(exitCode: 0, stdout: Data(validJSON.utf8), stderr: Data()))
        )
        let client = AgyCLIClient(
            runner: runner,
            pathResolver: { _ in URL(fileURLWithPath: "/usr/local/bin/agy") }
        )

        let snapshot = try await client.fetchQuota()

        XCTAssertEqual(runner.capturedExecutable?.path, "/usr/local/bin/agy")
        XCTAssertEqual(runner.capturedArguments, ["usage", "--json"])
        XCTAssertEqual(snapshot.lowestBucket?.remainingPercent, 42)
    }

    func testMissingExecutableThrowsCLINotFound() async {
        let runner = MockProcessRunner(
            result: .success(ProcessOutput(exitCode: 0, stdout: Data(), stderr: Data()))
        )
        let client = AgyCLIClient(runner: runner, pathResolver: { _ in nil })

        do {
            _ = try await client.fetchQuota(cliPath: "/bad/path/agy")
            XCTFail("Expected cliNotFound")
        } catch let error as QuotaError {
            XCTAssertEqual(error, .cliNotFound(searchedPath: "/bad/path/agy"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testAuthErrorInStderrMapsToNotAuthenticated() async {
        let runner = MockProcessRunner(
            result: .success(ProcessOutput(
                exitCode: 1,
                stdout: Data(),
                stderr: Data("Error: not logged in. Run agy login first.".utf8)
            ))
        )
        let client = AgyCLIClient(
            runner: runner,
            pathResolver: { _ in URL(fileURLWithPath: "/usr/local/bin/agy") }
        )

        do {
            _ = try await client.fetchQuota()
            XCTFail("Expected notAuthenticated")
        } catch let error as QuotaError {
            XCTAssertEqual(error, .notAuthenticated)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testNonZeroExitCodeMapsToCommandFailed() async {
        let runner = MockProcessRunner(
            result: .success(ProcessOutput(
                exitCode: 2,
                stdout: Data(),
                stderr: Data("connection refused".utf8)
            ))
        )
        let client = AgyCLIClient(
            runner: runner,
            pathResolver: { _ in URL(fileURLWithPath: "/usr/local/bin/agy") }
        )

        do {
            _ = try await client.fetchQuota()
            XCTFail("Expected commandFailed")
        } catch let error as QuotaError {
            XCTAssertEqual(error, .commandFailed(exitCode: 2, message: "connection refused"))
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testMalformedJSONMapsToDecodingError() async {
        let runner = MockProcessRunner(
            result: .success(ProcessOutput(exitCode: 0, stdout: Data("not json".utf8), stderr: Data()))
        )
        let client = AgyCLIClient(
            runner: runner,
            pathResolver: { _ in URL(fileURLWithPath: "/usr/local/bin/agy") }
        )

        do {
            _ = try await client.fetchQuota()
            XCTFail("Expected decoding error")
        } catch let error as QuotaError {
            XCTAssertEqual(error, .decoding)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }

    func testEmptyGroupsMapsToEmptyQuota() async {
        let emptyJSON = #"{"status":"SUCCESS","command":{"name":"usage","data":{"groups":[]}}}"#
        let runner = MockProcessRunner(
            result: .success(ProcessOutput(exitCode: 0, stdout: Data(emptyJSON.utf8), stderr: Data()))
        )
        let client = AgyCLIClient(
            runner: runner,
            pathResolver: { _ in URL(fileURLWithPath: "/usr/local/bin/agy") }
        )

        do {
            _ = try await client.fetchQuota()
            XCTFail("Expected emptyQuota error")
        } catch let error as QuotaError {
            XCTAssertEqual(error, .emptyQuota)
        } catch {
            XCTFail("Unexpected error: \(error)")
        }
    }
}
