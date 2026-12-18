import XCTest
import UIKit
import PDFKit
@testable import Beleef

final class BeleefDeviceTests: XCTestCase {
    private func directory() throws -> URL {
        let base = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: base, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: base) }
        return base
    }

    @MainActor
    func testColdLoadAndExactRoomPhotoOwnership() async throws {
        let root = try directory()
        let vault = SurveyVault(root: root)
        var model = Survey.example()
        model.waterReading = "123.45"
        XCTAssertTrue(vault.put(model))
        let data = UIGraphicsImageRenderer(size: CGSize(width: 50, height: 50)).jpegData(withCompressionQuality: 0.9) {
            UIColor.orange.setFill()
            $0.fill(CGRect(x: 0, y: 0, width: 50, height: 50))
        }
        let level = model.levels[0]
        XCTAssertFalse(vault.walkPhoto(data, room: UUID(), level: level.id, project: model.id))
        XCTAssertTrue(vault.walkPhoto(data, room: level.rooms[1].id, level: level.id, project: model.id))
        let second = SurveyVault(root: root)
        let loaded = try XCTUnwrap(second.model(model.id))
        XCTAssertEqual(loaded.waterReading, "123.45")
        XCTAssertEqual(loaded.photoCount, 1)
        XCTAssertTrue(loaded.rooms[0].allPhotoIDs.isEmpty)
        let id = try XCTUnwrap(loaded.rooms[1].photoIDs.first)
        XCTAssertNotNil(second.photo(id, in: loaded.id))
        XCTAssertNil(second.photo(id, in: UUID()))
        XCTAssertTrue(loaded.items.allSatisfy { !$0.isAnswered })
    }

    @MainActor
    func testFailedWriteRetainsPreviousPlan() async throws {
        let root = try directory()
        let vault = SurveyVault(root: root)
        let model = Survey.example()
        XCTAssertTrue(vault.put(model))
        let original = try XCTUnwrap(model.levels[0].scan)
        let url = root.appendingPathComponent(model.id.uuidString).appendingPathComponent("survey.json")
        // Only disturb this test's randomly named temporary directory.
        let backup = root.appendingPathComponent("original.json")
        try FileManager.default.moveItem(at: url, to: backup)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        let data = Data("""
        {"schema":1,"warnings":[],"segments":[{"kind":"wall","start":{"x":0,"y":0},
        "end":{"x":3,"y":0},"height":2.5,"base":0,"confidence":"high"}]}
        """.utf8)
        let newScan = try Replay.decode(data)
        XCTAssertFalse(vault.record(newScan, raw: nil, level: model.levels[0].id, project: model.id))
        XCTAssertEqual(vault.model(model.id)?.levels[0].scan, model.levels[0].scan)
        XCTAssertTrue(vault.model(model.id)?.levels[0].previousScans.isEmpty == true)

        // Exercise the same confirmation and retry logic as LevelWorkspace.
        vault.message = nil
        var part = GeometryImport(newScan)
        part.save(to: vault, level: model.levels[0].id, project: model.id)
        XCTAssertNotNil(vault.message)
        XCTAssertTrue(part.needsRetry)
        XCTAssertEqual(part.pending, newScan)
        XCTAssertEqual(vault.model(model.id)?.levels, model.levels)

        try FileManager.default.removeItem(at: url)
        try FileManager.default.moveItem(at: backup, to: url)
        vault.message = nil
        part.save(to: vault, level: model.levels[0].id, project: model.id)
        XCTAssertFalse(part.needsRetry)
        XCTAssertNil(part.pending)
        XCTAssertNil(vault.message)
        let reopened = try XCTUnwrap(SurveyVault(root: root).model(model.id))
        XCTAssertEqual(reopened.levels.count, 1)
        let floor = try XCTUnwrap(reopened.levels.first)
        XCTAssertEqual(floor.scan?.id, newScan.id)
        XCTAssertEqual(floor.scan?.segments, newScan.segments)
        XCTAssertEqual(floor.previousScans.map(\.id), [original.id])
        XCTAssertEqual(floor.rooms, model.levels[0].rooms)
    }

    @MainActor
    func testConditionPDFUsesSeparatedHeadingsWaterAndNI() async throws {
        let row = CheckItem(name: "Front door", testsWorking: true, clean: .notInspected,
                            undamaged: .notInspected, working: .notInspected)
        let hall = SurveyRoom(name: "Entrance hall", items: [row])
        let model = Survey(address: "Synthetic test", levels: [SurveyLevel(name: "Ground", rooms: [hall])],
                           waterReading: "123.45")
        let url = try FieldPDF.export(model, kind: .inspection) { _ in nil }
        defer { try? FileManager.default.removeItem(at: url) }
        let pdf = try XCTUnwrap(PDFDocument(url: url))
        let page = try XCTUnwrap(pdf.page(at: 0))
        let text = try XCTUnwrap(page.string)
        XCTAssertTrue(text.contains("123.45"))
        XCTAssertTrue(text.contains("Front door"))
        XCTAssertTrue(text.contains("DRAFT"))
        func bounds(_ title: String) throws -> CGRect {
            let selected = try XCTUnwrap(pdf.findString(title, withOptions: []).first)
            return selected.bounds(for: page)
        }
        let clean = try bounds("Clean")
        let undamaged = try bounds("Undamaged")
        let working = try bounds("Working")
        XCTAssertGreaterThan(clean.width, 0)
        XCTAssertGreaterThan(undamaged.minX, clean.maxX)
        XCTAssertGreaterThan(working.minX, undamaged.maxX)
        let door = try bounds("Front door")
        let marks = pdf.findString("NI", withOptions: []).filter {
            abs($0.bounds(for: page).midY - door.midY) < 5
        }
        XCTAssertEqual(marks.count, 3)
    }

    @MainActor
    func testMissingOrAmbiguousEvidenceCannotExport() async throws {
        let missing = UUID()
        var model = Survey.example()
        model.levels[0].rooms[0].photoIDs = [missing]
        XCTAssertThrowsError(try FieldPDF.export(model, kind: .inspection) { _ in nil })
        model.levels[0].rooms[1].items[0].photoIDs = [missing]
        XCTAssertThrowsError(try FieldPDF.export(model, kind: .inspection) { _ in nil })
    }

    @MainActor
    func testPlanScheduleOmitsProposedWindows() async throws {
        var project = Survey.example()
        let url = try FieldPDF.export(project, kind: .plan) { _ in nil }
        defer { try? FileManager.default.removeItem(at: url) }
        let first = try XCTUnwrap(PDFDocument(url: url))
        XCTAssertGreaterThanOrEqual(first.pageCount, 2)
        let index = try XCTUnwrap(project.levels[0].scan?.segments.firstIndex { $0.kind == .window })
        XCTAssertFalse(first.page(at: 1)?.string?.contains("Window") ?? true)
        project.levels[0].scan?.segments[index].review = .confirmed
        let revisedURL = try FieldPDF.export(project, kind: .plan) { _ in nil }
        defer { try? FileManager.default.removeItem(at: revisedURL) }
        let revised = try XCTUnwrap(PDFDocument(url: revisedURL))
        XCTAssertTrue(revised.page(at: 1)?.string?.contains("Window") == true)
    }
}
