import Foundation

enum RoomTemplate: String, CaseIterable, Identifiable {
    case entrance = "Entrance"
    case living = "Living"
    case dining = "Dining"
    case kitchen = "Kitchen"
    case bedroom = "Bedroom"
    case bathroom = "Bathroom"
    case ensuite = "Ensuite"
    case laundry = "Laundry"
    case toilet = "Toilet"
    case hall = "Hall"
    case stairs = "Stairs"
    case garage = "Garage"
    case balcony = "Balcony"
    case garden = "Winter garden"
    case alfresco = "Alfresco"
    case pool = "Pool"
    case study = "Study"
    case office = "Office"
    case other = "Other"
    var id: String { rawValue }

    var symbol: String {
        switch self {
        case .bedroom: return "bed.double"
        case .bathroom, .ensuite, .toilet: return "shower"
        case .kitchen: return "oven"
        case .dining: return "fork.knife"
        case .living: return "sofa"
        case .laundry: return "washer"
        case .entrance, .hall: return "door.left.hand.open"
        case .stairs: return "stairs"
        case .garage: return "car"
        case .balcony, .garden, .alfresco: return "leaf"
        case .pool: return "water.waves"
        case .office, .study: return "desktopcomputer"
        case .other: return "square.dashed"
        }
    }

    func makeRoom(named name: String? = nil) -> SurveyRoom {
        var fixed = ["Floor", "Walls", "Ceiling"]
        var moving = ["Door and frame", "Lights"]
        switch self {
        case .bathroom, .ensuite:
            fixed += ["Tiles and grout", "Mirror"]
            moving += ["Basin and taps", "Shower", "Toilet", "Ventilation"]
        case .kitchen:
            fixed += ["Bench and splashback"]
            moving += ["Sink and taps", "Cupboards", "Cooktop", "Oven", "Rangehood", "Dishwasher"]
        case .bedroom: moving += ["Windows", "Blinds", "Wardrobe"]
        case .laundry: moving += ["Tub and taps", "Cabinets", "Ventilation"]
        case .toilet: moving += ["Toilet", "Basin and taps"]
        case .stairs: fixed = ["Treads and risers", "Handrail", "Walls"]; moving = ["Lights"]
        case .pool: fixed = ["Surrounds", "Pool surface", "Fence"]; moving = ["Gate and latch"]
        case .balcony, .garden, .alfresco: fixed = ["Floor or paving", "Edges and railings"]; moving = ["Door", "Drainage"]
        case .garage: moving.append("Garage door")
        case .entrance: moving = ["Front door and locks", "Lights"]
        case .other: fixed = ["Surfaces"]; moving = []
        default: moving.append("Windows")
        }
        let items = fixed.map { CheckItem(name: $0) } + moving.map { CheckItem(name: $0, testsWorking: true) }
        return SurveyRoom(name: name ?? rawValue, items: items)
    }
}

enum FieldInput {
    static func clean(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    static func unique(_ proposed: String, among names: [String]) -> String {
        let root = clean(proposed)
        let taken = Set(names.map { clean($0).lowercased() })
        var number = 1, name = root
        while taken.contains(name.lowercased()) {
            number += 1
            name = "\(root) \(number)"
        }
        return name
    }

    /// Meter dials are transcribed, not silently rounded, reformatted or parsed as scientific notation.
    static func validReading(_ text: String) -> Bool {
        let s = clean(text)
        if s.isEmpty { return true }
        return s.range(of: #"^[0-9]{1,10}(?:\.[0-9]{1,4})?$"#, options: .regularExpression) != nil
    }

    static func metres(_ text: String) -> Double? {
        let s = clean(text)
        guard s.range(of: #"^[0-9]{1,3}(?:\.[0-9]{1,2})?$"#, options: .regularExpression) != nil,
              let value = Double(s), value > 0, value <= 200 else { return nil }
        return value
    }

    static func defaultLevel(_ index: Int) -> String {
        switch index {
        case 0: return "Ground floor"
        case 1: return "First floor"
        case 2: return "Second floor"
        case 3: return "Third floor"
        default: return "Level \(index)"
        }
    }
}

extension SurveyLevel {
    mutating func replaceScan(_ replacement: FieldScan) {
        if let current = scan, current.id != replacement.id {
            previousScans.insert(current, at: 0)
        }
        scan = replacement
    }
    mutating func restoreScan(id: UUID) {
        guard let index = previousScans.firstIndex(where: { $0.id == id }) else { return }
        let old = previousScans.remove(at: index)
        replaceScan(old)
    }
    var remaining: Int { rooms.reduce(0) { $0 + $1.remaining } }
}

extension Survey {
    var photoCount: Int { Set(rooms.flatMap(\.allPhotoIDs)).count }
    var issueCount: Int { items.filter(\.hasIssue).count }
    var missingRooms: Bool { levels.isEmpty || levels.contains { $0.rooms.isEmpty } }
    var planLevelCount: Int { levels.filter { $0.scan?.visible.contains(where: { $0.kind == .wall }) == true }.count }
    var reportLine: String {
        if rooms.isEmpty { return "Add rooms to start the inspection" }
        return "\(remaining) to review · \(notInspected) not inspected · \(issueCount) flagged"
    }

    /// Synthetic, deliberately independent of any supplied property.
    static func example() -> Survey {
        let lounge = RoomTemplate.living.makeRoom()
        let study = RoomTemplate.study.makeRoom()
        func line(_ a: Double, _ b: Double, _ c: Double, _ d: Double, _ kind: SegmentKind = .wall) -> Segment {
            Segment(kind: kind, start: PlanPoint(x: a, y: b), end: PlanPoint(x: c, y: d),
                    height: kind == .window ? 1.2 : (kind == .door ? 2.04 : 2.6),
                    base: kind == .window ? 0.9 : 0, confidence: .high)
        }
        let scan = FieldScan(segments: [
            line(0,0,7,0), line(7,0,7,3.3), line(7,3.3,4.3,3.3),
            line(4.3,0,4.3,4.8), line(4.3,4.8,0,4.8), line(0,4.8,0,0),
            line(4.3,2.0,4.3,2.9,.door), line(0.8,0,3.2,0,.window)
        ], roomAnchors: [lounge.id: PlanPoint(x: 2, y: 2.2), study.id: PlanPoint(x: 5.6, y: 1.65)])
        return Survey(address: "Practice apartment", levels: [
            SurveyLevel(name: "Ground floor", rooms: [lounge,study], scan: scan)
        ], isDemo: true)
    }
}

enum ReplayError: LocalizedError {
    case wrongFormat, tooLarge, invalid
    var errorDescription: String? {
        switch self {
        case .wrongFormat: return "Choose a geometry JSON made with the included replay tool."
        case .tooLarge: return "That file is too large. Choose a single scan part under 5 MB."
        case .invalid: return "This part contains invalid measurements or no usable wall. Nothing was added."
        }
    }
}

/// Legacy replays are segmented by the operator, never stitched or promoted to verified observations.
enum Replay {
    private struct Sample: Decodable {
        struct Line: Decodable {
            var kind: SegmentKind
            var start, end: PlanPoint
            var height, base: Double
            var confidence: Confidence
        }
        var schema: Int
        var segments: [Line]
        var warnings: [String]
    }
    static func decode(_ data: Data) throws -> FieldScan {
        guard data.count <= 5_000_000 else { throw ReplayError.tooLarge }
        guard let sample = try? JSONDecoder().decode(Sample.self, from: data), sample.schema == 1 else {
            throw ReplayError.wrongFormat
        }
        guard sample.segments.count <= 2048 else { throw ReplayError.tooLarge }
        let lines = sample.segments.map {
            Segment(kind: $0.kind, start: $0.start, end: $0.end, height: $0.height,
                    base: $0.base, confidence: $0.confidence)
        }
        guard lines.allSatisfy(\.isUsable), lines.contains(where: { $0.kind == .wall }) else {
            throw ReplayError.invalid
        }
        let warnings = ["Imported part only. Check the floor and coverage before using this drawing."] +
            sample.warnings.prefix(8).map { String($0.prefix(240)) }
        return FieldScan(segments: lines, warnings: warnings)
    }
}

extension Survey {
    var hasUniqueIDs: Bool {
        let all = levels.map(\.id) + rooms.map(\.id) + items.map(\.id)
        guard Set(all).count == all.count else { return false }
        for level in levels {
            for scan in (level.scan.map { [$0] } ?? []) + level.previousScans {
                if Set(scan.segments.map(\.id)).count != scan.segments.count { return false }
            }
        }
        return true
    }
}

extension SurveyRoom {
    var canRemoveWithoutDataLoss: Bool {
        allPhotoIDs.isEmpty && note.isEmpty && measuredLength == nil && measuredWidth == nil &&
            items.allSatisfy { !$0.hasEvidence && $0.answers.allSatisfy { $0 == .unknown } }
    }
}

extension Survey {
    /// A room change invalidates any previous item assignment. Require exactly one
    /// owner and the same source room the operator previewed. A room overview cannot
    /// inherit an assessment from the previous item.
    mutating func movePhoto(_ id: UUID, from sourceID: UUID, to destinationID: UUID) -> Bool {
        guard sourceID != destinationID, hasUniqueIDs else { return false }
        var count = 0
        var source: (level: Int, room: Int)?
        var destination: (level: Int, room: Int)?
        for l in levels.indices {
            for r in levels[l].rooms.indices {
                let room = levels[l].rooms[r]
                let occurrences = (room.photoIDs + room.items.flatMap(\.photoIDs)).filter { $0 == id }.count
                count += occurrences
                if room.id == sourceID && occurrences == 1 { source = (l,r) }
                if room.id == destinationID { destination = (l,r) }
            }
        }
        guard count == 1, let a = source, let b = destination else { return false }
        var old = levels[a.level].rooms[a.room]
        old.photoIDs.removeAll { $0 == id }
        for i in old.items.indices { old.items[i].photoIDs.removeAll { $0 == id } }
        levels[a.level].rooms[a.room] = old
        levels[b.level].rooms[b.room].photoIDs.append(id)
        return true
    }

    mutating func removeEmptyLevel(_ id: UUID) -> Bool {
        guard levels.count > 1, let i = levels.firstIndex(where: { $0.id == id }),
              levels[i].rooms.isEmpty, levels[i].scan == nil, levels[i].previousScans.isEmpty else { return false }
        levels.remove(at: i)
        return true
    }
}
