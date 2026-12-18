import XCTest
import Foundation
#if SWIFT_PACKAGE
@testable import BeleefCore
#else
@testable import Beleef
#endif

final class PhotoMatchTests: XCTestCase {
    private let photo = UUID()
    private var bathroom: SurveyRoom {
        SurveyRoom(name: "Bath", items: [
            CheckItem(name: "Shower", testsWorking: true),
            CheckItem(name: "Basin and taps", testsWorking: true),
            CheckItem(name: "Toilet", testsWorking: true)
        ], photoIDs: [photo])
    }

    private func match(_ label: String, _ room: SurveyRoom, _ score: Float = 0.95) -> PhotoMatch? {
        PhotoMatch.suggest(photo: photo, in: room, tags: [.init(label: label, score: score)])
    }

    func testOnlyApprovalMovesEvidenceAndNoAnswersChange() throws {
        var room = bathroom
        let before = room
        let suggestion = try XCTUnwrap(match("wash_basin", room))
        XCTAssertEqual(room, before)
        XCTAssertEqual(suggestion.itemID, room.items[1].id)
        room.items[1].clean = .no
        room.items[0].note = "Keep this edit"
        XCTAssertTrue(suggestion.approve(in: &room))
        XCTAssertEqual(room.items[0].note, "Keep this edit")
        XCTAssertEqual(room.items[1].answers, [.no, .unknown, .unknown])
        XCTAssertTrue(room.photoIDs.isEmpty)
        XCTAssertEqual(room.items[1].photoIDs, [photo])
        XCTAssertTrue(room.items[0].photoIDs.isEmpty)
        XCTAssertFalse(suggestion.approve(in: &room))
        XCTAssertNil(match("sink", room))
    }

    func testCompetingFixtureRejectedEvenIfNoCorrespondingChecklistItem() {
        for label in ["sink", "toilet", "bathtub"] {
            let tags: [PhotoMatch.Tag] = [.init(label: "shower", score: 0.96), .init(label: label, score: 0.21)]
            XCTAssertNil(PhotoMatch.suggest(photo: photo, in: bathroom, tags: tags))
        }
    }

    func testFixtureSpecificTagsDoNotCrossBetweenKitchenAndBathroom() throws {
        let kitchen = SurveyRoom(name: "Kitchen", items: [CheckItem(name: "Sink and taps")], photoIDs: [photo])
        XCTAssertNil(match("kitchen_sink", bathroom))
        XCTAssertNil(match("bathroom_sink", kitchen))
        XCTAssertNotNil(match("kitchen_sink", kitchen))
        let tags: [PhotoMatch.Tag] = [.init(label: "kitchen_sink", score: 0.94),
                                     .init(label: "bathroom_sink", score: 0.45)]
        XCTAssertNil(PhotoMatch.suggest(photo: photo, in: kitchen, tags: tags))
    }

    func testRejectsUnrecognisedLabelsWeakScoresAndMalformedInput() {
        for label in ["shower curtain", "bathroom", "toilet brush", "my sink", ""] {
            XCTAssertNil(match(label, bathroom))
        }
        for score in [Float(-0.1), 0.79, 1.1, .infinity, .nan] {
            XCTAssertNil(match("shower", bathroom, score))
        }
    }

    func testNoCrossRoomAssignmentOrStaleApproval() throws {
        let room = bathroom
        let suggestion = try XCTUnwrap(match("shower", room))
        var another = room
        another.id = UUID()
        XCTAssertFalse(suggestion.approve(in: &another))
        var edited = room
        edited.items[0].name = "Other"
        XCTAssertFalse(suggestion.approve(in: &edited))
        var claimed = room
        claimed.items[1].photoIDs = [photo]
        XCTAssertNil(match("shower", claimed))
        XCTAssertFalse(suggestion.approve(in: &claimed))
        var removed = room
        removed.photoIDs = []
        XCTAssertFalse(suggestion.approve(in: &removed))
        XCTAssertNil(match("shower", removed))
    }

    func testDuplicateCandidatesAndSkippedItemsAreIgnored() {
        var room = bathroom
        room.items.append(CheckItem(name: "Basin"))
        XCTAssertNil(match("sink", room))
        room.items[0].clean = .notInspected
        room.items[0].undamaged = .notInspected
        room.items[0].working = .notInspected
        XCTAssertNil(match("shower", room))
        room.photoIDs.append(photo)
        XCTAssertNil(match("toilet", room))
    }
}
