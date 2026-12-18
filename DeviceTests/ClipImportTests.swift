import XCTest
import UIKit
@testable import Beleef

final class ClipImportTests: XCTestCase {
    /// Original silent test pattern. A dot changes position every two seconds.
    /// H.264 stores 320 × 192 pixels and a 90° display transform. This exercises
    /// the production decoder after Photos supplies its file, without Photos UI.
    func testTwelveSecondMovieYieldsSixOrientedEvidenceCandidates() async throws {
        let bundle = Bundle(for: ClipImportTests.self)
        let url = try XCTUnwrap(bundle.url(forResource: "Clip12", withExtension: "mp4"))
        let batch = try await ClipReader.decode(url: url) { _ in }
        let expected: [Double] = [1, 3, 5, 7, 9, 11]
        XCTAssertEqual(batch.attempts, expected.count)
        XCTAssertEqual(batch.stills.count, expected.count)
        XCTAssertEqual(Set(batch.stills.map(\.jpeg)).count, expected.count)
        for (frame, requested) in zip(batch.stills, expected) {
            XCTAssertEqual(frame.actualTime, requested, accuracy: 0.25)
            XCTAssertEqual(frame.id, Int((frame.actualTime * 1000).rounded()))
            let image = try XCTUnwrap(UIImage(data: frame.jpeg)?.cgImage)
            XCTAssertEqual(image.width, 192)
            XCTAssertEqual(image.height, 320)
        }
    }

    func testCorruptMP4IdentifiesTrackFailure() async throws {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent(UUID().uuidString).appendingPathExtension("mp4")
        try Data("invalid video contents".utf8).write(to: url, options: .atomic)
        defer { try? FileManager.default.removeItem(at: url) }
        do {
            _ = try await ClipReader.decode(url: url) { _ in }
            XCTFail("An invalid movie must not appear to have yielded evidence.")
        } catch ClipError.track {
            // The readable file could not supply a video track.
        } catch {
            XCTFail("Unexpected import stage: \(error)")
        }
    }
}
