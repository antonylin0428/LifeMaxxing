import XCTest
@testable import LifeMaxxing

/// Decoding tests for the Personal Goal models against literal JSON shaped
/// exactly like the backend lambdas' real responses (listPersonalGoals,
/// checkInPersonalGoal, undoPersonalGoalCheckIn) - these exist specifically
/// to catch a field-name mismatch between the two sides, since nothing else
/// in this codebase exercises that round trip end to end.
final class PersonalGoalsTests: XCTestCase {

    private let decoder = JSONDecoder()

    func testDecodesAnActiveGoalWithNoCheckInYet() throws {
        let json = """
        {
          "goalId": "abc-123",
          "title": "Learn guitar",
          "description": "Learn to play three complete songs confidently.",
          "status": "active",
          "order": 0,
          "milestones": [],
          "lastCheckInDate": null,
          "createdAt": "2026-01-01T00:00:00.000Z",
          "updatedAt": "2026-01-01T00:00:00.000Z",
          "checkedInToday": false,
          "todayNote": null
        }
        """.data(using: .utf8)!

        let goal = try decoder.decode(PersonalGoal.self, from: json)
        XCTAssertEqual(goal.goalId, "abc-123")
        XCTAssertEqual(goal.title, "Learn guitar")
        XCTAssertEqual(goal.status, .active)
        XCTAssertFalse(goal.checkedInToday)
        XCTAssertNil(goal.todayNote)
        XCTAssertNil(goal.lastCheckInDate)
    }

    func testDecodesAGoalWithNoDescription() throws {
        let json = """
        {
          "goalId": "abc-123", "title": "Read more books", "description": null,
          "status": "achieved", "order": 2, "milestones": [], "lastCheckInDate": "2026-01-02",
          "createdAt": "2026-01-01T00:00:00.000Z", "updatedAt": "2026-01-02T00:00:00.000Z",
          "checkedInToday": true, "todayNote": "Finished chapter 4"
        }
        """.data(using: .utf8)!

        let goal = try decoder.decode(PersonalGoal.self, from: json)
        XCTAssertNil(goal.description)
        XCTAssertEqual(goal.status, .achieved)
        XCTAssertEqual(goal.todayNote, "Finished chapter 4")
    }

    func testDecodesAGoalWithMilestones() throws {
        let json = """
        {
          "goalId": "abc-123", "title": "Learn guitar", "description": null,
          "status": "active", "order": 0,
          "milestones": [
            {"id": "m1", "title": "Learn basic chords", "completed": true},
            {"id": "m2", "title": "Play a full song", "completed": false}
          ],
          "lastCheckInDate": "2026-01-01",
          "createdAt": "2026-01-01T00:00:00.000Z", "updatedAt": "2026-01-01T00:00:00.000Z",
          "checkedInToday": false, "todayNote": null
        }
        """.data(using: .utf8)!

        let goal = try decoder.decode(PersonalGoal.self, from: json)
        XCTAssertEqual(goal.milestones.count, 2)
        XCTAssertEqual(goal.milestones[0].completed, true)
        let progress = try XCTUnwrap(goal.milestoneProgress)
        XCTAssertEqual(progress.completed, 1)
        XCTAssertEqual(progress.total, 2)
    }

    func testListResponseDecodesMultipleGoals() throws {
        let json = """
        { "goals": [
          {"goalId":"a","title":"Build my app","description":null,"status":"active","order":0,
           "milestones":[],"lastCheckInDate":"2026-01-01",
           "createdAt":"2026-01-01T00:00:00.000Z","updatedAt":"2026-01-01T00:00:00.000Z",
           "checkedInToday":true,"todayNote":null},
          {"goalId":"b","title":"Learn guitar","description":null,"status":"archived","order":1,
           "milestones":[],"lastCheckInDate":null,
           "createdAt":"2026-01-01T00:00:00.000Z","updatedAt":"2026-01-01T00:00:00.000Z",
           "checkedInToday":false,"todayNote":null}
        ]}
        """.data(using: .utf8)!

        let response = try decoder.decode(PersonalGoalsListResponse.self, from: json)
        XCTAssertEqual(response.goals.count, 2)
        XCTAssertEqual(response.goals[0].status, .active)
        XCTAssertEqual(response.goals[1].status, .archived)
    }

    /// The reward object is only present the moment a check-in actually
    /// earns the category's once-daily XP - the shape must decode straight
    /// into the existing CompleteTaskResult used everywhere else in the app.
    func testCheckInResponseWithRewardDecodesIntoExistingCompleteTaskResult() throws {
        let json = """
        {
          "goalId": "abc-123", "date": "2026-01-01", "note": "Practiced for 20 minutes.",
          "checkedIn": true,
          "reward": {
            "finalXPAwarded": 10, "newTotalXP": 110, "newStreak": 1, "newMultiplier": 1.0,
            "newRank": "LOW_TIER_NORMIE_2", "rankChanged": true,
            "categoryXPRemainingToday": 45, "totalXPRemainingToday": 115
          }
        }
        """.data(using: .utf8)!

        let response = try decoder.decode(PersonalGoalCheckInResponse.self, from: json)
        XCTAssertEqual(response.checkedIn, true)
        XCTAssertEqual(response.note, "Practiced for 20 minutes.")
        let reward = try XCTUnwrap(response.reward)
        XCTAssertEqual(reward.finalXPAwarded, 10)
        XCTAssertEqual(reward.rankChanged, true)
    }

    /// A second goal checked in the same day earns no additional XP -
    /// `reward` must decode cleanly as nil, not fail to decode.
    func testCheckInResponseWithNoRewardDecodesRewardAsNil() throws {
        let json = """
        { "goalId": "def-456", "date": "2026-01-01", "note": null, "checkedIn": true, "reward": null }
        """.data(using: .utf8)!

        let response = try decoder.decode(PersonalGoalCheckInResponse.self, from: json)
        XCTAssertNil(response.reward)
        XCTAssertNil(response.note)
    }

    func testUndoResponseDecodesXPReconciledFlag() throws {
        let json = """
        { "goalId": "abc-123", "date": "2026-01-01", "checkedIn": false, "xpReconciled": true }
        """.data(using: .utf8)!

        let response = try decoder.decode(PersonalGoalUndoCheckInResponse.self, from: json)
        XCTAssertFalse(response.checkedIn)
        XCTAssertTrue(response.xpReconciled)
    }

    func testHistoryResponseDecodesCheckInsNewestFirst() throws {
        let json = """
        { "goalId": "abc-123", "checkIns": [
          {"date":"2026-01-03","note":"Session 3","createdAt":"2026-01-03T00:00:00.000Z","updatedAt":"2026-01-03T00:00:00.000Z"},
          {"date":"2026-01-01","note":null,"createdAt":"2026-01-01T00:00:00.000Z","updatedAt":"2026-01-01T00:00:00.000Z"}
        ], "hasMore": false, "nextBefore": null }
        """.data(using: .utf8)!

        let response = try decoder.decode(PersonalGoalHistoryResponse.self, from: json)
        XCTAssertEqual(response.checkIns.count, 2)
        XCTAssertEqual(response.checkIns[0].date, "2026-01-03")
        XCTAssertNil(response.checkIns[1].note)
        XCTAssertFalse(response.hasMore)
    }

    func testHistoryResponseDecodesPaginationCursor() throws {
        let json = """
        { "goalId": "abc-123", "checkIns": [], "hasMore": true, "nextBefore": "2026-01-01" }
        """.data(using: .utf8)!

        let response = try decoder.decode(PersonalGoalHistoryResponse.self, from: json)
        XCTAssertTrue(response.hasMore)
        XCTAssertEqual(response.nextBefore, "2026-01-01")
    }

    func testHeatmapResponseDecodesAggregateStats() throws {
        let json = """
        {
          "goalId": "abc-123", "dates": ["2026-01-01", "2026-01-03"],
          "totalProgressDays": 2, "progressDaysThisWeek": 2, "progressDaysThisMonth": 2,
          "lastProgressDate": "2026-01-03"
        }
        """.data(using: .utf8)!

        let response = try decoder.decode(PersonalGoalHeatmapResponse.self, from: json)
        XCTAssertEqual(response.dates.count, 2)
        XCTAssertEqual(response.totalProgressDays, 2)
        XCTAssertEqual(response.lastProgressDate, "2026-01-03")
    }

    // MARK: - Category rules stay unaffected by this feature

    func testPersonalGoalsCategoryRemainsAlwaysOnNotOptional() {
        XCTAssertFalse(CategoryId.personalGoals.isOptional)
    }

    // MARK: - Milestone progress fraction

    func testMilestoneProgressIsNilWhenNoMilestonesExist() {
        let goal = PersonalGoal(
            goalId: "a", title: "Learn guitar", description: nil, status: .active, order: 0,
            milestones: [], lastCheckInDate: nil,
            createdAt: "2026-01-01T00:00:00.000Z", updatedAt: "2026-01-01T00:00:00.000Z",
            checkedInToday: false, todayNote: nil)
        XCTAssertNil(goal.milestoneProgress)
    }

    func testMilestoneProgressCountsOnlyCompletedOnes() {
        let goal = PersonalGoal(
            goalId: "a", title: "Learn guitar", description: nil, status: .active, order: 0,
            milestones: [
                PersonalGoalMilestone(id: "1", title: "Chords", completed: true),
                PersonalGoalMilestone(id: "2", title: "Song", completed: false),
                PersonalGoalMilestone(id: "3", title: "Perform live", completed: true),
            ],
            lastCheckInDate: nil,
            createdAt: "2026-01-01T00:00:00.000Z", updatedAt: "2026-01-01T00:00:00.000Z",
            checkedInToday: false, todayNote: nil)
        let progress = try? XCTUnwrap(goal.milestoneProgress)
        XCTAssertEqual(progress?.completed, 2)
        XCTAssertEqual(progress?.total, 3)
    }

    // MARK: - "Last progress" relative-date label

    func testLastProgressLabelIsNilWhenCheckedInToday() {
        XCTAssertNil(PersonalGoalDateMath.lastProgressLabel(
            lastCheckInDate: "2026-01-05", checkedInToday: true, today: "2026-01-05"))
    }

    func testLastProgressLabelIsNilWhenNeverCheckedIn() {
        XCTAssertNil(PersonalGoalDateMath.lastProgressLabel(
            lastCheckInDate: nil, checkedInToday: false, today: "2026-01-05"))
    }

    func testLastProgressLabelSaysYesterdayForOneDayGap() {
        XCTAssertEqual(PersonalGoalDateMath.lastProgressLabel(
            lastCheckInDate: "2026-01-04", checkedInToday: false, today: "2026-01-05"),
            "Last progress: Yesterday")
    }

    func testLastProgressLabelSaysDaysAgoForLargerGaps() {
        XCTAssertEqual(PersonalGoalDateMath.lastProgressLabel(
            lastCheckInDate: "2026-01-01", checkedInToday: false, today: "2026-01-05"),
            "Last progress: 4 days ago")
    }

    func testLastProgressLabelSpansAMonthBoundaryCorrectly() {
        XCTAssertEqual(PersonalGoalDateMath.lastProgressLabel(
            lastCheckInDate: "2026-01-30", checkedInToday: false, today: "2026-02-02"),
            "Last progress: 3 days ago")
    }

    // MARK: - Month grid (heatmap) correctness

    func testMonthGridPadsLeadingAndTrailingBlanksToFullWeeks() {
        // January 2026 starts on a Thursday (weekday 5) and has 31 days.
        let cells = PersonalGoalDateMath.monthGrid(year: 2026, month: 1)
        XCTAssertEqual(cells.count % 7, 0)
        XCTAssertEqual(cells.filter { $0.day != nil }.count, 31)
        XCTAssertNil(cells.first?.day)
    }

    func testMonthGridHandlesFebruaryLeapYearLength() {
        let cells = PersonalGoalDateMath.monthGrid(year: 2028, month: 2)
        XCTAssertEqual(cells.filter { $0.day != nil }.count, 29)
    }
}
