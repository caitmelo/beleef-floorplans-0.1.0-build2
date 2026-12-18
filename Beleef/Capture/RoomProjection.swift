#if canImport(RoomPlan) && !targetEnvironment(simulator) && !targetEnvironment(macCatalyst)
import Foundation
import simd
@preconcurrency import RoomPlan

/// Pins are explicit user actions taken at a stable AR camera position.
/// The room index identifies the coordinate frame to check after the merge.
struct CapturePin {
    var roomID: UUID
    var part: Int
    var point: PlanPoint
}

struct CaptureDraft {
    var scan: FieldScan
    /// The original RoomPlan results, before any StructureBuilder merge.
    var roomJSON: Data
    /// The zero-based source room when the operator elects to keep just one.
    var onlyPart: Int?
}

enum CaptureProblem: LocalizedError {
    case separateFloors, noStraightWalls, registration
    var errorDescription: String? {
        switch self {
        case .separateFloors:
            return "RoomPlan detected multiple levels. Scan one floor at a time, stopping before the stairs."
        case .noStraightWalls:
            return "No usable straight walls were found. Point at a wall, then slowly follow its corners."
        case .registration:
            return "These rooms could not be joined safely. Start a fresh floor scan, keeping the doorway in view between rooms."
        }
    }
}

/// The only source of a line on the draft is a surface returned by RoomPlan.
/// No corner snapping, wall extensions, glass inference or automatic floor creation.
enum RoomProjection {
    typealias Surface = CapturedRoom.Surface

    static func build(rooms originals: [CapturedRoom], pins originalPins: [CapturePin],
                      warnings: [String], onlyPart: Int? = nil) async throws -> CaptureDraft {
        let rooms: [CapturedRoom]
        let pins: [CapturePin]
        var notices = warnings
        if let part = onlyPart {
            guard originals.indices.contains(part) else { throw CaptureProblem.registration }
            // Recovery is explicit. No other observation enters the 2D or 3D draft.
            rooms = [originals[part]]
            pins = originalPins.filter { $0.part == part }.map {
                CapturePin(roomID: $0.roomID, part: 0, point: $0.point)
            }
            notices.append("Partial floor. Only room scan \(part + 1) of \(originals.count) is drawn. Other rooms are omitted.")
        } else {
            rooms = originals
            // Last deliberate pin wins when the user moves a label between rooms.
            var seen = Set<UUID>()
            pins = originalPins.reversed().filter { seen.insert($0.roomID).inserted }
        }
        guard let first = rooms.first else { throw CaptureProblem.noStraightWalls }
        guard Set(rooms.map(\.story)).count == 1 else { throw CaptureProblem.separateFloors }
        // Even recovery drafts retain ALL pre-merge CapturedRooms, in capture order.
        let json = try JSONEncoder().encode(originals)
        let walls: [Surface], doors: [Surface], windows: [Surface], openings: [Surface]
        if rooms.count == 1 {
            walls = first.walls
            doors = first.doors
            windows = first.windows
            openings = first.openings
        } else {
            let structure: CapturedStructure
            do {
                structure = try await StructureBuilder(options: []).capturedStructure(from: rooms)
            } catch {
                throw CaptureProblem.registration
            }
            guard structure.rooms.count == rooms.count else { throw CaptureProblem.registration }
            walls = structure.walls
            doors = structure.doors
            windows = structure.windows
            openings = structure.openings
        }

        let groups: [(SegmentKind, [Surface])] = [
            (.wall, walls), (.door, doors), (.opening, openings), (.window, windows)
        ]
        let stories = Set(groups.flatMap { $0.1.map(\.story) })
        guard stories.count <= 1 else { throw CaptureProblem.separateFloors }
        var scan = FieldScan(warnings: notices)
        var curved = 0
        var invalid = 0
        var irregular = 0
        var identifiers = Set<UUID>()
        for (kind, surfaces) in groups {
            for surface in surfaces {
                // A chord is not the measured boundary of an arc.
                guard surface.curve == nil else { curved += 1; continue }
                guard var line = segment(surface, kind: kind) else { invalid += 1; continue }
                // Keep all usable observations, even if two carry the same framework identifier.
                if !identifiers.insert(line.id).inserted { line.id = UUID() }
                // Height details (e.g. a raked ceiling) stay in the source JSON.
                let corners = surface.polygonCorners
                if !corners.isEmpty, corners.count != 4 || corners.contains(where: {
                    abs(abs($0.y) - surface.dimensions.y / 2) > 0.01
                }) { irregular += 1 }
                scan.segments.append(line)
            }
        }
        guard let floorY = scan.segments.filter({ $0.kind == .wall }).map(\.base).min() else {
            throw CaptureProblem.noStraightWalls
        }
        for i in scan.segments.indices { scan.segments[i].base -= floorY }
        if curved > 0 { scan.warnings.append("Curved surfaces left out of this drawing: \(curved). Check these in person.") }
        if invalid > 0 { scan.warnings.append("Invalid or tilted surfaces left out: \(invalid). Check for gaps.") }
        if irregular > 0 { scan.warnings.append("Some surfaces have irregular outlines. The 3D view uses their bounding heights.") }

        // A room label is not a calculated room centre. Only retain a human-placed pin
        // when the input and output wall frames agree. Never move it to the nearest room.
        for pin in pins {
            guard rooms.indices.contains(pin.part), pin.point.isFinite else { continue }
            let source = rooms[pin.part]
            guard rooms.count == 1 || frameAgrees(source: source, final: walls) else { continue }
            scan.roomAnchors[pin.roomID] = pin.point
        }
        if scan.roomAnchors.count != pins.count {
            scan.warnings.append("Some labels could not be aligned after joining rooms. Place them on the plan.")
        }
        return CaptureDraft(scan: scan, roomJSON: json, onlyPart: onlyPart)
    }

    private static func segment(_ surface: Surface, kind: SegmentKind) -> Segment? {
        let m = surface.transform
        let half = surface.dimensions.x * 0.5
        let height = Double(surface.dimensions.y)
        // Only vertical planes can be represented by this floor's 2D segments.
        guard half.isFinite, half > 0, abs(m.columns.1.y) >= 0.995 else { return nil }
        let a = m * SIMD4<Float>(-half, 0, 0, 1)
        let b = m * SIMD4<Float>(half, 0, 0, 1)
        let confidence: Confidence
        switch surface.confidence {
        case .high: confidence = .high
        case .medium: confidence = .medium
        case .low: confidence = .low
        @unknown default: confidence = .unknown
        }
        let line = Segment(id: surface.identifier, kind: kind,
                           start: PlanPoint(x: Double(a.x), y: Double(a.z)),
                           end: PlanPoint(x: Double(b.x), y: Double(b.z)),
                           height: height, base: Double(m.columns.3.y) - height / 2,
                           confidence: confidence, review: .pending)
        return line.isUsable ? line : nil
    }

    private static func frameAgrees(source: CapturedRoom, final: [Surface]) -> Bool {
        var matchingWalls = 0
        for wall in source.walls where wall.curve == nil {
            guard let other = final.first(where: { $0.identifier == wall.identifier }),
                  let a = segment(wall, kind: .wall), let b = segment(other, kind: .wall) else { continue }
            let forward = max(a.start.distance(to: b.start), a.end.distance(to: b.end))
            let reverse = max(a.start.distance(to: b.end), a.end.distance(to: b.start))
            // A registration guard for labels, not a survey accuracy guarantee.
            guard min(forward, reverse) <= 0.10 else { return false }
            matchingWalls += 1
        }
        return matchingWalls >= 2
    }
}
#endif
