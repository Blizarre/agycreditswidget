import XCTest

final class QuotaResponseTests: XCTestCase {
    func testDecodesFullAgyUsageResponse() throws {
        let json = """
        {
          "conversation_id": "",
          "status": "SUCCESS",
          "response": "Gemini Models\\tWeekly Limit Remaining\\t37%\\t2026-12-26T23:55:42Z",
          "command": {
            "name": "usage",
            "data": {
              "description": "Within each group, models share a weekly limit and a 5-hour limit.",
              "groups": [
                {
                  "name": "Gemini Models",
                  "description": "Gemini Neon, Gemini Helium",
                  "buckets": [
                    {
                      "id": "gemini-weekly",
                      "name": "Weekly Limit Remaining",
                      "window": "weekly",
                      "remaining_fraction": 0.36711937189102173,
                      "reset_time": "2026-12-26T23:55:42Z"
                    },
                    {
                      "id": "gemini-5h",
                      "name": "Five Hour Limit Remaining",
                      "window": "5h",
                      "remaining_fraction": 0.9147946238517761,
                      "reset_time": "2026-12-24T13:00:08Z"
                    }
                  ]
                },
                {
                  "name": "Claude and GPT models",
                  "buckets": [
                    {
                      "id": "3p-5h",
                      "name": "Five Hour Limit Remaining",
                      "window": "5h",
                      "remaining_fraction": 1
                    }
                  ]
                }
              ]
            }
          }
        }
        """

        let response = try JSONDecoder().decode(QuotaResponse.self, from: Data(json.utf8))
        let snapshot = try XCTUnwrap(response.snapshot)

        XCTAssertEqual(response.status, "SUCCESS")
        XCTAssertEqual(snapshot.groups.count, 2)
        XCTAssertEqual(snapshot.allBuckets.count, 3)
        XCTAssertEqual(snapshot.lowestBucket?.id, "gemini-weekly")
        XCTAssertEqual(snapshot.lowestBucket?.remainingPercent, 37)
        XCTAssertNotNil(snapshot.groups[0].buckets[0].resetTime)
        XCTAssertNil(snapshot.groups[1].buckets[0].resetTime)
    }

    func testMissingCommandDataReturnsNilSnapshot() throws {
        let json = #"{"status":"SUCCESS"}"#

        let response = try JSONDecoder().decode(QuotaResponse.self, from: Data(json.utf8))

        XCTAssertNil(response.snapshot)
    }

    func testClampsOutOfRangeFraction() throws {
        let json = """
        {
          "status": "SUCCESS",
          "command": {
            "name": "usage",
            "data": {
              "groups": [
                {
                  "name": "Test",
                  "buckets": [
                    {
                      "id": "over",
                      "name": "Over",
                      "remaining_fraction": 1.25
                    },
                    {
                      "id": "under",
                      "name": "Under",
                      "remaining_fraction": -0.5
                    }
                  ]
                }
              ]
            }
          }
        }
        """

        let response = try JSONDecoder().decode(QuotaResponse.self, from: Data(json.utf8))
        let snapshot = try XCTUnwrap(response.snapshot)

        XCTAssertEqual(snapshot.allBuckets[0].remainingFraction, 1.0)
        XCTAssertEqual(snapshot.allBuckets[1].remainingFraction, 0.0)
    }
}
