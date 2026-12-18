import SwiftUI
import UIKit

struct RoomInspectionView: View {
    @Binding var room: SurveyRoom
    let loadPhoto: (UUID) -> UIImage?
    let savePhoto: (Data) -> UUID?
    let saveClip: (Data, Double) -> UUID?
    @State private var adding = false
    @State private var remainingOnly = false
    @State private var openID: UUID?
    @State private var clipRoom: ClipRoom?
    @State private var matching = false

    private struct ClipRoom: Identifiable {
        let id: UUID
        let name: String
    }

    init(room: Binding<SurveyRoom>, loadPhoto: @escaping (UUID) -> UIImage?,
         savePhoto: @escaping (Data) -> UUID?, saveClip: @escaping (Data, Double) -> UUID?) {
        _room = room
        self.loadPhoto = loadPhoto
        self.savePhoto = savePhoto
        self.saveClip = saveClip
    }

    private var rows: [CheckItem] { remainingOnly ? room.items.filter(\.needsReview) : room.items }
    private var notInspected: Int { room.items.filter(\.isNotInspected).count }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                photoPanel
                checklist
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.paper)
        .foregroundStyle(Palette.ink)
        .tint(Palette.teal)
        .navigationTitle(room.name)
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: Binding(
            get: { openID != nil }, set: { if !$0 { openID = nil } }
        )) {
            if let id = openID {
                CheckReview(room: $room, first: id, loadPhoto: loadPhoto, savePhoto: savePhoto)
            }
        }
        .sheet(isPresented: $adding) { AddInspectionItem(room: $room) }
        .sheet(isPresented: $matching) { PhotoSuggestions(room: $room, loadPhoto: loadPhoto) }
        .sheet(item: $clipRoom) { target in
            ClipReviewView(roomName: target.name) { data, seconds in
                guard room.id == target.id else { return false }
                // The parent checks the exact room and persists the reference before returning
                // an ID. The binding seen by this sheet may still reflect its last render.
                return saveClip(data, seconds) != nil
            }
        }
    }

    private var photoPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Room photos").font(.headline)
            PhotoEvidence(room: $room, focusedItem: nil, loadPhoto: loadPhoto, savePhoto: savePhoto)
            if !room.photoIDs.isEmpty, !room.items.isEmpty {
                Button {
                    matching = true
                } label: {
                    Label("Find photo matches", systemImage: "viewfinder")
                        .font(.subheadline.weight(.semibold))
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
                .buttonStyle(.borderedProminent)
            }
            Button {
                clipRoom = ClipRoom(id: room.id, name: room.name)
            } label: {
                Label("Choose stills from a video", systemImage: "film")
                    .font(.subheadline.weight(.semibold))
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            TextField("Room notes", text: $room.note, axis: .vertical)
                .lineLimit(1...8)
                .textFieldStyle(.roundedBorder)
        }
        .inspectionCard()
    }

    private var checklist: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Condition").font(.title2.bold())
                Spacer()
                if notInspected > 0 {
                    Text("\(notInspected) not inspected")
                        .font(.footnote.weight(.medium)).foregroundStyle(.secondary)
                }
            }
            Picker("Show checks", selection: $remainingOnly) {
                Text("All (\(room.items.count))").tag(false)
                Text("To review (\(room.remaining))").tag(true)
            }
            .pickerStyle(.segmented)
            if rows.isEmpty {
                Text(room.items.isEmpty ? "Add the first item to inspect." : "No open checks in this room.")
                    .font(.subheadline).foregroundStyle(.secondary).padding(.vertical, 10)
            } else {
                VStack(spacing: 0) {
                    ForEach(rows) { item in
                        // The destination lives outside the filter, so a completed row can disappear safely.
                        Button {
                            openID = item.id
                        } label: {
                            InspectionSummaryRow(item: item)
                        }
                        .buttonStyle(.plain)
                        if item.id != rows.last?.id { Divider() }
                    }
                }
                .padding(.horizontal, 16)
                .background(.white, in: RoundedRectangle(cornerRadius: 18))
            }
            Button { adding = true } label: {
                Label("Add item", systemImage: "plus.circle")
                    .font(.headline).frame(maxWidth: .infinity, minHeight: 44)
            }
        }
    }
}

private struct InspectionSummaryRow: View {
    let item: CheckItem

    private var label: String {
        if item.needsEvidence { return "Add a note or photo" }
        if item.isNotInspected { return "Not inspected" }
        if item.answers.allSatisfy({ $0 == .notApplicable }) { return "Not applicable" }
        if !item.isAnswered {
            if item.answers.allSatisfy({ $0 == .unknown }) { return "Unanswered" }
            return "Partly answered"
        }
        if item.hasIssue { return "Issue recorded" }
        if item.answers.contains(.notInspected) { return "Partly inspected" }
        return "Answered"
    }

    private var icon: String {
        if item.needsReview { return "circle.dashed" }
        if item.hasIssue { return "exclamationmark.circle.fill" }
        if item.answers.contains(.notInspected) || item.answers.allSatisfy({ $0 == .notApplicable }) {
            return "minus.circle"
        }
        return "checkmark.circle.fill"
    }

    private var colour: Color {
        if item.hasIssue || item.needsEvidence { return Palette.amber }
        return icon == "checkmark.circle.fill" ? Palette.teal : .secondary
    }

    var body: some View {
        HStack(spacing: 12) {
            Image(systemName: icon).foregroundStyle(colour).imageScale(.large)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name).font(.body.weight(.semibold)).multilineTextAlignment(.leading)
                Text(label).font(.subheadline).foregroundStyle(colour)
            }
            Spacer(minLength: 0)
            if !item.photoIDs.isEmpty {
                Label("\(item.photoIDs.count)", systemImage: "photo")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Image(systemName: "chevron.right").font(.footnote.weight(.bold)).foregroundStyle(.secondary)
        }
        .padding(.vertical, 14)
        .contentShape(Rectangle())
        .accessibilityElement(children: .combine)
    }
}

private struct AddInspectionItem: View {
    @Binding var room: SurveyRoom
    @Environment(\.dismiss) private var dismiss
    @State private var name = ""
    @State private var working = false
    private var cleaned: String { name.trimmingCharacters(in: .whitespacesAndNewlines) }
    private var duplicate: Bool {
        room.items.contains { $0.name.localizedCaseInsensitiveCompare(cleaned) == .orderedSame }
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Item name", text: $name)
                if duplicate {
                    Text("Use a different name so photos go to the right item.")
                        .font(.footnote).foregroundStyle(Palette.amber)
                }
                Toggle("Include a working check", isOn: $working)
            }
            .navigationTitle("Add item")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add") {
                        room.items.append(CheckItem(name: cleaned, testsWorking: working))
                        dismiss()
                    }
                    .disabled(cleaned.isEmpty || duplicate)
                }
            }
            .tint(Palette.teal)
        }
        .presentationDetents([.medium, .large])
    }
}

private struct CheckReview: View {
    @Binding var room: SurveyRoom
    @State private var currentID: UUID
    @Environment(\.dismiss) private var dismiss
    let loadPhoto: (UUID) -> UIImage?
    let savePhoto: (Data) -> UUID?

    init(room: Binding<SurveyRoom>, first: UUID, loadPhoto: @escaping (UUID) -> UIImage?,
         savePhoto: @escaping (Data) -> UUID?) {
        _room = room
        _currentID = State(initialValue: first)
        self.loadPhoto = loadPhoto
        self.savePhoto = savePhoto
    }

    /// An attachment or a delayed text field update must stay on the item it was made for.
    private func binding(for item: CheckItem) -> Binding<CheckItem> {
        Binding {
            room.items.first { $0.id == item.id } ?? item
        } set: { updated in
            guard let index = room.items.firstIndex(where: { $0.id == item.id }),
                  updated.id == item.id else { return }
            room.items[index] = updated
        }
    }

    private var nextID: UUID? {
        guard let index = room.items.firstIndex(where: { $0.id == currentID }) else { return nil }
        let ordered = Array(room.items.dropFirst(index + 1)) + Array(room.items.prefix(index))
        return ordered.first(where: \.needsReview)?.id
    }

    var body: some View {
        Group {
            if let item = room.items.first(where: { $0.id == currentID }) {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        Text(item.name).font(.title.bold())
                        ConditionAnswers(item: binding(for: item))
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Evidence").font(.headline)
                            TextField("What did you see or test?", text: binding(for: item).note, axis: .vertical)
                                .lineLimit(2...10)
                                .textFieldStyle(.roundedBorder)
                            if item.needsEvidence {
                                Text("Add a note or attach a photo to support your answers.")
                                    .foregroundStyle(Palette.amber).font(.footnote)
                            }
                            Text("Photos attached to this item · \(item.photoIDs.count)")
                                .font(.subheadline.weight(.medium))
                            PhotoEvidence(room: $room, focusedItem: item.id,
                                          loadPhoto: loadPhoto, savePhoto: savePhoto)
                        }
                        .inspectionCard()
                    }
                    .padding(16)
                }
                .scrollDismissesKeyboard(.interactively)
                .id(item.id)
            } else {
                ContentUnavailableView("Item unavailable", systemImage: "questionmark.circle")
            }
        }
        .background(Palette.paper)
        .foregroundStyle(Palette.ink)
        .tint(Palette.teal)
        .navigationTitle(room.name)
        .navigationBarTitleDisplayMode(.inline)
        .safeAreaInset(edge: .bottom) {
            HStack(spacing: 12) {
                Text("\(room.remaining) to review").font(.subheadline.weight(.medium))
                Spacer()
                if let next = nextID {
                    Button("Next item") { currentID = next }
                        .buttonStyle(.borderedProminent)
                } else {
                    Button("Back to room") { dismiss() }
                        .buttonStyle(.borderedProminent)
                }
            }
            .controlSize(.large)
            .padding(.horizontal)
            .padding(.vertical, 10)
            .background(.regularMaterial)
        }
    }
}

private struct ConditionAnswers: View {
    @Binding var item: CheckItem

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            AnswerSelector(title: "Clean", value: $item.clean)
            AnswerSelector(title: "Undamaged", value: $item.undamaged)
            if item.testsWorking {
                AnswerSelector(title: "Working", value: $item.working)
                Text("Only answer Yes or No if you tested it.").font(.footnote)
            }
            Text("NI = Not inspected · N/A = Not applicable")
                .font(.footnote).foregroundStyle(.secondary)
            if !item.isAnswered {
                Button {
                    var updated = item
                    if updated.clean == .unknown { updated.clean = .notInspected }
                    if updated.undamaged == .unknown { updated.undamaged = .notInspected }
                    if updated.testsWorking, updated.working == .unknown { updated.working = .notInspected }
                    item = updated
                } label: {
                    Text("Mark unanswered checks here as NI")
                        .font(.subheadline.weight(.semibold)).frame(minHeight: 44)
                }
            }
        }
        .inspectionCard()
    }
}

private struct AnswerSelector: View {
    let title: String
    @Binding var value: Answer
    private let options: [Answer] = [.yes, .no, .notInspected, .notApplicable]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(title).font(.headline)
                Spacer()
                if value != .unknown {
                    Text(value.label).font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                }
            }
            HStack(spacing: 6) {
                ForEach(options, id: \.rawValue) { answer in
                    let selected = answer == value
                    let active = answer == .no ? Palette.amber : Palette.teal
                    Button {
                        value = selected ? .unknown : answer
                    } label: {
                        Text(answer == .yes || answer == .no ? answer.label : answer.short)
                            .font(.subheadline.bold())
                            .foregroundStyle(selected ? Color.white : Palette.ink)
                            .frame(maxWidth: .infinity, minHeight: 44)
                            .background(selected ? active : Palette.paper,
                                        in: RoundedRectangle(cornerRadius: 10))
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("\(title), \(answer.label)")
                    .accessibilityAddTraits(selected ? .isSelected : [])
                    .accessibilityHint(selected ? "Tap again to clear this answer" : "Choose this answer")
                }
            }
        }
    }
}

private extension View {
    func inspectionCard() -> some View {
        padding(16).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color.white, in: RoundedRectangle(cornerRadius: 18))
    }
}
