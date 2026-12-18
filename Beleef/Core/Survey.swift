import Foundation
#if SWIFT_PACKAGE
import FieldRules
#endif

struct PlanPoint: Codable, Equatable, Hashable {
    var x: Double
    var y: Double
    var isFinite: Bool { x.isFinite && y.isFinite }
    func distance(to p: PlanPoint) -> Double { hypot(x - p.x, y - p.y) }
}

enum SegmentKind: String, Codable, CaseIterable {
    case wall, window, door, opening
}

enum Confidence: String, Codable, CaseIterable {
    case low, medium, high, unknown
}

enum SegmentReview: String, Codable, CaseIterable {
    case pending, confirmed, excluded
}

struct Segment: Codable, Identifiable, Equatable {
    var id = UUID()
    var kind: SegmentKind
    var start: PlanPoint
    var end: PlanPoint
    var height: Double
    var base: Double = 0
    var confidence: Confidence = .unknown
    var review: SegmentReview = .pending
    var length: Double { start.distance(to: end) }
    var isUsable: Bool {
        bl_usable(start.x, start.y, end.x, end.y, base, height) != 0
    }
}

struct FieldScan: Codable, Equatable, Identifiable {
    var id = UUID()
    var capturedAt = Date()
    var segments: [Segment] = []
    var roomAnchors: [UUID: PlanPoint] = [:]
    var warnings: [String] = []
    var visible: [Segment] { segments.filter { $0.isUsable && $0.review != .excluded } }
    var pendingCount: Int { visible.filter { $0.review == .pending }.count }
}

enum Answer: String, Codable, CaseIterable {
    case unknown, yes, no, notInspected, notApplicable
    fileprivate var ruleCode: Int32 {
        switch self {
        case .unknown: return 0
        case .yes: return 1
        case .no: return 2
        case .notInspected: return 3
        case .notApplicable: return 4
        }
    }
    var label: String {
        switch self {
        case .unknown: return "Unanswered"
        case .yes: return "Yes"
        case .no: return "No"
        case .notInspected: return "Not inspected"
        case .notApplicable: return "Not applicable"
        }
    }
    var short: String {
        switch self {
        case .unknown: return "—"
        case .yes: return "Y"
        case .no: return "N"
        case .notInspected: return "NI"
        case .notApplicable: return "N/A"
        }
    }
}

struct CheckItem: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var testsWorking: Bool = false
    var clean: Answer = .unknown
    var undamaged: Answer = .unknown
    var working: Answer = .unknown
    var note = ""
    var photoIDs: [UUID] = []
    var answers: [Answer] { [clean, undamaged] + (testsWorking ? [working] : []) }
    private var review: BLReview {
        bl_review(clean.ruleCode, undamaged.ruleCode, working.ruleCode, testsWorking ? 1 : 0, hasEvidence ? 1 : 0)
    }
    var isNotInspected: Bool { review.all_ni != 0 }
    var isAnswered: Bool { review.answered != 0 }
    var hasIssue: Bool { review.issue != 0 }
    var hasEvidence: Bool { !photoIDs.isEmpty || !note.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    var needsEvidence: Bool { review.needs_evidence != 0 }
    var needsReview: Bool { !isAnswered || needsEvidence }
}

struct SurveyRoom: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var items: [CheckItem] = []
    var photoIDs: [UUID] = []
    var note = ""
    var measuredLength: Double?
    var measuredWidth: Double?
    var measuredSize: String? {
        guard let length = measuredLength, let width = measuredWidth,
              length.isFinite, width.isFinite, length > 0, width > 0 else { return nil }
        return String(format: "%.2f × %.2f m", length, width)
    }
    var remaining: Int { items.filter(\.needsReview).count }
    var allPhotoIDs: [UUID] {
        var seen = Set<UUID>()
        return (photoIDs + items.flatMap(\.photoIDs)).filter { seen.insert($0).inserted }
    }
}

struct SurveyLevel: Codable, Identifiable, Equatable {
    var id = UUID()
    var name: String
    var rooms: [SurveyRoom] = []
    var scan: FieldScan?
    var previousScans: [FieldScan] = []
}

struct Survey: Codable, Identifiable, Equatable {
    var id = UUID()
    var address: String
    var createdAt = Date()
    var updatedAt = Date()
    var levels: [SurveyLevel] = []
    var inspector = ""
    var waterReading = ""
    var notes = ""
    var isDemo = false
    var photoOrigins: [UUID: String] = [:]
    var rooms: [SurveyRoom] { levels.flatMap(\.rooms) }
    var items: [CheckItem] { rooms.flatMap(\.items) }
    var remaining: Int { items.filter(\.needsReview).count }
    var notInspected: Int { items.filter(\.isNotInspected).count }
}

extension FieldScan {
    /// Diagnostic only. In a real property a freestanding wall can legitimately end.
    /// Limit wall counts before calling the quadratic check on a large scan.
    var wallAudit: [String] {
        let walls = visible.filter { $0.kind == .wall }.map {
            BLWall(ax: $0.start.x, ay: $0.start.y, bx: $0.end.x, by: $0.end.y)
        }
        guard !walls.isEmpty else { return ["No usable walls. Capture this level again."] }
        guard walls.count <= 2048 else { return ["Too many walls for the quick geometry check. Review manually."] }
        let count = Int32(walls.count)
        return walls.withUnsafeBufferPointer { buffer in
            let open = bl_open_ends(buffer.baseAddress, count, 0.10)
            let duplicates = bl_duplicate_pairs(buffer.baseAddress, count, 0.04)
            var result: [String] = []
            if open > 0 { result.append("\(open) wall ends are over 10 cm from another wall. Check for gaps or freestanding walls.") }
            if duplicates > 0 { result.append("\(duplicates) possible duplicate wall pairs. Both endpoints are within 4 cm.") }
            return result
        }
    }
}

extension Segment {
    var appearsOnDrawing: Bool {
        isUsable && review != .excluded && (kind == .wall || review == .confirmed)
    }
    var hasWeakReading: Bool {
        confidence == .low || confidence == .unknown
    }
}

struct ObservedSpan: Equatable {
    let long: Double
    let short: Double
    let supports: [Int]
    var label: String { String(format: "%.2f × %.2f m", long, short) }
    var source: String { supports.map { "S\($0)" }.joined(separator: ", ") }
}

extension FieldScan {
    /// Two perpendicular spans through the marker. A pin does not establish a room boundary.
    /// Omit results when the model cannot support a single, enclosed rectangular wall set.
    func span(at roomID: UUID) -> ObservedSpan? {
        guard let point = roomAnchors[roomID], point.isFinite, roomAnchors.count <= 2048,
              abs(point.x) <= 10000, abs(point.y) <= 10000, warnings.isEmpty else { return nil }
        let walls = segments.enumerated().filter { $0.element.kind == .wall && $0.element.review != .excluded }
        guard (4...2048).contains(walls.count), walls.allSatisfy({ $0.element.isUsable }) else { return nil }
        let lines = walls.map { entry in
            let s = entry.element
            return BLWall(ax: s.start.x, ay: s.start.y, bx: s.end.x, by: s.end.y)
        }
        let others = roomAnchors.filter { $0.key != roomID }.values.flatMap { [$0.x, $0.y] }
        var result = BLSpan()
        let ok = lines.withUnsafeBufferPointer { buffer in
            others.withUnsafeBufferPointer { markers in
                bl_spans(buffer.baseAddress, Int32(buffer.count), point.x, point.y, markers.baseAddress,
                         Int32(markers.count / 2), &result) == 1
            }
        }
        guard ok else { return nil }
        let hits = [result.plus_u, result.minus_u, result.plus_v, result.minus_v].map { walls[Int($0)] }
        guard hits.allSatisfy({ !$0.element.hasWeakReading && $0.element.height >= 1.5 }),
              let minBase = hits.map({ $0.element.base }).min(),
              hits.allSatisfy({ $0.element.base - minBase <= 0.15 }) else { return nil }
        return ObservedSpan(long: max(result.along, result.across), short: min(result.along, result.across),
                            supports: hits.map { $0.offset + 1 }.sorted())
    }
}
