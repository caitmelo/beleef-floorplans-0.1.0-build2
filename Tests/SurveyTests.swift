import Foundation
import XCTest
#if SWIFT_PACKAGE
@testable import BeleefCore
#else
@testable import Beleef
#endif

final class SurveyTests: XCTestCase {
    func testExplicitStoreysAndReversibleRescanKeepIndependentObservations() throws {
        var project = Survey.example()
        project.levels.append(SurveyLevel(name: "Upper"))
        let previous = try XCTUnwrap(project.levels[0].scan)
        let room = project.levels[0].rooms[0].id
        let replacement = FieldScan(segments: [previous.segments[0]])
        project.levels[0].replaceScan(replacement)
        XCTAssertEqual(project.levels.count, 2)
        XCTAssertNil(project.levels[1].scan)
        XCTAssertEqual(project.levels[0].previousScans.first, previous)
        XCTAssertEqual(project.levels[0].rooms[0].id, room)
        project.levels[0].restoreScan(id: previous.id)
        XCTAssertEqual(project.levels[0].scan, previous)
        XCTAssertEqual(project.levels[0].previousScans.first, replacement)
    }

    func testPresenceDoesNotUpgradeLowConfidenceOrRewriteWall() {
        var segment = Segment(kind: .wall, start: .init(x: 1, y: 2), end: .init(x: 4, y: 6), height: 2.5, confidence: .low)
        XCTAssertTrue(segment.appearsOnDrawing)
        XCTAssertTrue(segment.hasWeakReading)
        segment.review = .confirmed
        XCTAssertTrue(segment.hasWeakReading)
        XCTAssertEqual(segment.length, 5, accuracy: 0.00001)
        segment.review = .excluded
        XCTAssertFalse(segment.appearsOnDrawing)
        XCTAssertEqual(segment.start, PlanPoint(x: 1, y: 2))
    }

    func testNoImpliedOpeningsOrGlass() {
        for kind in [SegmentKind.window, .door, .opening] {
            var segment = Segment(kind: kind, start: .init(x: 0, y: 0), end: .init(x: 1, y: 0), height: 2, confidence: .high)
            XCTAssertFalse(segment.appearsOnDrawing)
            segment.review = .confirmed
            XCTAssertTrue(segment.appearsOnDrawing)
            segment.review = .excluded
            XCTAssertFalse(segment.appearsOnDrawing)
        }
    }

    func testGapDoesNotGenerateAClosingWallOrDimensions() {
        let walls = [
            Segment(kind: .wall, start: .init(x: 0,y: 0), end: .init(x: 3,y: 0), height: 3),
            Segment(kind: .wall, start: .init(x: 3,y: 0), end: .init(x: 3,y: 5), height: 3)
        ]
        let scan = FieldScan(segments: walls)
        XCTAssertEqual(scan.wallAudit.count, 1)
        XCTAssertEqual(scan.segments, walls)
        XCTAssertNil(RoomTemplate.alfresco.makeRoom().measuredSize)
    }

    func testReviewCountsAreConsistentWithExplicitNI() {
        var project = Survey(address: "Test", levels: [SurveyLevel(name: "Ground", rooms: [
            SurveyRoom(name: "Hall", items: [CheckItem(name: "Front door", testsWorking: true)])
        ])])
        let original = project.items[0]
        var row = original
        XCTAssertEqual(project.remaining, 1)
        row.clean = .notInspected
        row.undamaged = .notInspected
        XCTAssertTrue(row.needsReview)
        row.working = .notInspected
        project.levels[0].rooms[0].items[0] = row
        XCTAssertEqual(project.notInspected, 1)
        XCTAssertEqual(project.remaining, 0)
        XCTAssertEqual(project.rooms[0].remaining, 0)
        XCTAssertEqual(project.issueCount, 0)
        XCTAssertTrue(project.reportLine.contains("1 not inspected"))
        project.levels[0].rooms[0].items[0] = original
        XCTAssertEqual(project.remaining, 1)
        XCTAssertEqual(project.notInspected, 0)
    }

    func testRoomPhotoIsNotProofOfItemCondition() {
        var room = SurveyRoom(name: "Kitchen", items: [CheckItem(name: "Floor", clean: .yes, undamaged: .no)], photoIDs: [UUID()])
        XCTAssertEqual(room.remaining, 1)
        XCTAssertTrue(room.items[0].needsEvidence)
        room.items[0].note = "   "
        XCTAssertEqual(room.remaining, 1)
        room.items[0].note = "Scratch visible beside the island."
        XCTAssertEqual(room.remaining, 0)
        XCTAssertTrue(room.items[0].hasIssue)
        XCTAssertEqual(room.items[0].working, .unknown)
    }

    func testTemplatesAreQuestionsOnly() {
        for kind in RoomTemplate.allCases {
            let room = kind.makeRoom()
            XCTAssertFalse(room.items.isEmpty)
            XCTAssertEqual(room.remaining, room.items.count)
            XCTAssertTrue(room.items.allSatisfy { $0.answers.allSatisfy { $0 == .unknown } })
        }
    }

    func testManualWaterAndRoomPlacementPersist() throws {
        var project = Survey.example()
        project.waterReading = "123.45"
        project.levels[0].rooms[0].measuredLength = 3.42
        project.levels[0].rooms[0].measuredWidth = 4.27
        let stored = try JSONDecoder().decode(Survey.self, from: JSONEncoder().encode(project))
        XCTAssertEqual(stored, project)
        XCTAssertEqual(stored.waterReading, "123.45")
        XCTAssertEqual(stored.rooms[0].measuredSize, "3.42 × 4.27 m")
        XCTAssertEqual(stored.levels[0].scan?.roomAnchors.count, 2)
    }

    func testManualInputRejectsGuessesAndInvalidFormats() {
        for v in ["0", "123.45", "", "00012.0"] { XCTAssertTrue(FieldInput.validReading(v)) }
        for v in ["1e4", "3/4", "12.3.4", "-1", "NaN", "1,234", "12.34567", "12m"] {
            XCTAssertFalse(FieldInput.validReading(v))
        }
        for v in ["0", "3.555", "1e3", "201", "-2.0"] { XCTAssertNil(FieldInput.metres(v)) }
        XCTAssertEqual(FieldInput.metres(" 3.42 "), 3.42)
    }

    func testReplayCannotSmuggleLevelsConfirmationsOrStableIDs() throws {
        let source = #"{"schema":1,"levels":[{"name":"Imaginary"}],"segments":[{"kind":"wall","start":{"x":0,"y":0},"end":{"x":3,"y":4},"height":2.5,"base":0,"confidence":"low","review":"confirmed"}],"warnings":[]}"#
        let raw = Data(source.utf8)
        let scan = try Replay.decode(raw)
        XCTAssertEqual(scan.segments.count, 1)
        XCTAssertEqual(scan.segments[0].length, 5)
        XCTAssertEqual(scan.segments[0].review, .pending)
        XCTAssertFalse(scan.warnings.isEmpty)
        XCTAssertNotEqual(try Replay.decode(raw).segments[0].id, scan.segments[0].id)
        XCTAssertThrowsError(try Replay.decode(Data(source.replacingOccurrences(of: "2.5", with: "-2").utf8)))
        XCTAssertThrowsError(try Replay.decode(Data(source.replacingOccurrences(of: "wall", with: "window").utf8)))
    }

    func testDuplicateIdentityIsRejectedEvenWhenNamesAreDifferent() {
        var project = Survey.example()
        let duplicate = project.rooms[0]
        project.levels[0].rooms.append(duplicate)
        XCTAssertFalse(project.hasUniqueIDs)
        XCTAssertEqual(FieldInput.unique("Bedroom", among: ["bedroom", "Bedroom 2"]), "Bedroom 3")
    }
}

extension SurveyTests {
    func testSpansHaveTraceableSupportsAndNoOpenPlanSplits() throws {
        let level = try XCTUnwrap(Survey.example().levels.first)
        var scan = try XCTUnwrap(level.scan)
        let room = level.rooms[0].id
        let span = try XCTUnwrap(scan.span(at: room))
        XCTAssertEqual(span.long, 4.8, accuracy: 1e-6)
        XCTAssertEqual(span.short, 4.3, accuracy: 1e-6)
        XCTAssertEqual(span.supports.count, 4)
        scan.roomAnchors[UUID()] = PlanPoint(x: 0.5,y: 1.5)
        XCTAssertNil(scan.span(at: room))
    }

    func testWeakWallsAndWarningsSuppressSpansEvenAfterConfirmingPresence() throws {
        let level = try XCTUnwrap(Survey.example().levels.first)
        var scan = try XCTUnwrap(level.scan)
        let room = level.rooms[1].id
        XCTAssertNotNil(scan.span(at: room))
        scan.segments[0].confidence = .low
        scan.segments[0].review = .confirmed
        XCTAssertNil(scan.span(at: room))
        scan.segments[0].confidence = .high
        scan.warnings.append("Tracking weakened")
        XCTAssertNil(scan.span(at: room))
    }
}

extension SurveyTests {
    func testReassignPhotoRetainsNoteAndRequiresReviewWhenEvidenceMoved() {
        var project = Survey.example()
        let id = UUID(), from = project.rooms[0].id, to = project.rooms[1].id
        project.levels[0].rooms[0].items[0].photoIDs = [id]
        project.levels[0].rooms[0].items[0].clean = .yes
        project.levels[0].rooms[0].items[0].undamaged = .no
        project.levels[0].rooms[0].note = "Room note"
        XCTAssertFalse(project.items[0].needsReview)
        XCTAssertTrue(project.movePhoto(id, from: from, to: to))
        XCTAssertEqual(project.rooms[1].photoIDs, [id])
        XCTAssertEqual(project.rooms[0].note, "Room note")
        XCTAssertTrue(project.rooms[0].allPhotoIDs.isEmpty)
        XCTAssertTrue(project.items[0].needsReview)
        XCTAssertEqual(project.items[0].undamaged, .no)
        XCTAssertTrue(project.rooms[1].items.allSatisfy { !$0.isAnswered })
        XCTAssertFalse(project.movePhoto(id, from: from, to: to))
    }

    func testOnlyUnneededEmptyLevelCanBeRemoved() {
        var project = Survey.example()
        let id = project.levels[0].id
        let other = SurveyLevel(name: "Extra")
        project.levels.append(other)
        XCTAssertFalse(project.removeEmptyLevel(id))
        XCTAssertTrue(project.removeEmptyLevel(other.id))
        XCTAssertEqual(project.levels.count, 1)
        XCTAssertEqual(project.levels.first?.id, id)
    }
}
