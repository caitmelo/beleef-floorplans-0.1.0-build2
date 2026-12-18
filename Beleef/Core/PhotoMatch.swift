import Foundation

/// A suggestion holds references only. Running the classifier cannot change the report.
struct PhotoMatch: Identifiable, Equatable {
    struct Tag {
        let label: String
        let score: Float
    }

    let id: UUID               // The exact room photo that produced this suggestion.
    let roomID: UUID
    let itemID: UUID
    let itemName: String
    let label: String
    private let group: Int

    // Complete, bounded label and item names. For example, a shower curtain cannot match
    // a shower. A bath still counts as a conflict in a room with no bath checklist row.
    private static let groups: [(labels: Set<String>, names: Set<String>)] = [
        (["toilet", "toilet seat"], ["toilet"]),
        (["shower", "shower head", "showerhead"], ["shower"]),
        (["bathtub", "bath tub"], ["bath", "bathtub"]),
        (["sink", "basin", "washbasin", "wash basin", "bathroom sink", "kitchen sink"],
         ["sink", "sink and taps", "basin", "basin and taps"]),
        (["dishwasher"], ["dishwasher"]),
        (["oven"], ["oven"]),
        (["cooktop", "stovetop"], ["cooktop"]),
        (["refrigerator"], ["fridge", "refrigerator"]),
        (["washing machine"], ["washing machine"]),
        (["wardrobe"], ["wardrobe"]),
        (["mirror"], ["mirror"]),
        (["window", "windows"], ["window", "windows"]),
        (["window blind", "window blinds"], ["blinds"]),
        (["door"], ["door", "door and frame", "front door and locks"]),
        (["garage door"], ["garage door"]),
        (["handrail"], ["handrail"])
    ]

    private static func key(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "_", with: " ").lowercased()
    }

    /// Heuristic filter, not calibrated probabilities. A weak competing fixture is enough
    /// to suppress a suggestion even if the competing item is absent from the checklist.
    static func suggest(photo: UUID, in room: SurveyRoom, tags: [Tag]) -> PhotoMatch? {
        guard available(photo, in: room), tags.allSatisfy({ $0.score.isFinite && $0.score >= 0 && $0.score <= 1 }) else {
            return nil
        }
        var selected: Int?
        var best: Tag?
        var labels = Set<String>()
        for tag in tags where tag.score >= 0.20 {
            let label = key(tag.label)
            guard let index = groups.firstIndex(where: { $0.labels.contains(label) }) else { continue }
            if let previous = selected, previous != index { return nil }
            selected = index
            labels.insert(label)
            if tag.score > (best?.score ?? 0) { best = tag }
        }
        guard let group = selected, let best, best.score >= 0.80,
              let item = uniqueItem(group, in: room) else { return nil }
        // A room-specific label must never silently switch fixture types.
        let target = key(item.name)
        if labels.contains("kitchen sink"), !["sink", "sink and taps"].contains(target) { return nil }
        if !labels.isDisjoint(with: ["basin", "washbasin", "wash basin", "bathroom sink"]),
           !["basin", "basin and taps"].contains(target) { return nil }
        return PhotoMatch(id: photo, roomID: room.id, itemID: item.id,
                          itemName: item.name, label: key(best.label), group: group)
    }

    private static func available(_ id: UUID, in room: SurveyRoom) -> Bool {
        room.photoIDs.filter { $0 == id }.count == 1
            && !room.items.contains { $0.photoIDs.contains(id) }
    }

    private static func uniqueItem(_ group: Int, in room: SurveyRoom) -> CheckItem? {
        let matches = room.items.filter { groups[group].names.contains(key($0.name)) }
        guard matches.count == 1, let item = matches.first,
              item.answers.contains(where: { $0 != .notInspected && $0 != .notApplicable }) else { return nil }
        return item
    }

    /// Call only after reviewing the same photo. Revalidate against the latest room so
    /// edits made during analysis cannot redirect the approval or erase another answer.
    func approve(in room: inout SurveyRoom) -> Bool {
        guard room.id == roomID, Self.available(id, in: room),
              let current = Self.uniqueItem(group, in: room),
              current.id == itemID, current.name == itemName,
              let index = room.items.firstIndex(where: { $0.id == itemID }) else { return false }
        room.photoIDs.removeAll { $0 == id }
        room.items[index].photoIDs.append(id)
        return true
    }
}
