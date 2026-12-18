import SwiftUI
import UIKit

private struct EvidenceSelection: Identifiable {
    let id: UUID
}

/// A photo belongs to this room or a single check. Choosing an item always requires the
/// inspector to see the actual photo first. A photo by itself never changes an answer.
struct PhotoEvidence: View {
    @Binding var room: SurveyRoom
    let focusedItem: UUID?
    let loadPhoto: (UUID) -> UIImage?
    let savePhoto: (Data) -> UUID?
    @State private var selected: EvidenceSelection?

    init(room: Binding<SurveyRoom>, focusedItem: UUID?, loadPhoto: @escaping (UUID) -> UIImage?,
         savePhoto: @escaping (Data) -> UUID?) {
        _room = room
        self.focusedItem = focusedItem
        self.loadPhoto = loadPhoto
        self.savePhoto = savePhoto
    }

    private var ids: [UUID] {
        guard let item = room.items.first(where: { $0.id == focusedItem }) else { return room.allPhotoIDs }
        // Keep the selected item's photos first. All photos in this room remain available.
        let assigned = Set(item.photoIDs)
        return item.photoIDs + room.allPhotoIDs.filter { !assigned.contains($0) }
    }

    var body: some View {
        let targetRoom = room.id
        VStack(alignment: .leading, spacing: 10) {
            if !ids.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    LazyHStack(alignment: .top, spacing: 10) {
                        ForEach(ids, id: \.self) { id in
                            let owner = room.items.first { $0.photoIDs.contains(id) }
                            Button {
                                selected = EvidenceSelection(id: id)
                            } label: {
                                VStack(spacing: 6) {
                                    EvidenceThumbnail(id: id, loadPhoto: loadPhoto)
                                    Text(owner?.name ?? "Room")
                                        .font(.caption.weight(.medium)).lineLimit(1)
                                        .foregroundStyle(owner != nil && owner?.id == focusedItem ? Palette.teal : Color.secondary)
                                }
                                .frame(width: 92)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("View photo for \(owner?.name ?? room.name)")
                        }
                    }
                }
                Text("Tap a photo to review it or choose its item.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            InspectionMedia { data in
                // Guard against an asynchronous import finishing after its target was removed.
                guard room.id == targetRoom else { return false }
                if let focusedItem, !room.items.contains(where: { $0.id == focusedItem }) { return false }
                guard let id = savePhoto(data), room.id == targetRoom else { return false }
                if let focusedItem {
                    guard let i = room.items.firstIndex(where: { $0.id == focusedItem }) else { return false }
                    room.items[i].photoIDs.append(id)
                } else {
                    room.photoIDs.append(id)
                }
                return true
            }
        }
        .sheet(item: $selected) { photo in
            PhotoReview(room: $room, id: photo.id, focusedItem: focusedItem, loadPhoto: loadPhoto)
        }
    }
}

private struct EvidenceThumbnail: View {
    let id: UUID
    let loadPhoto: (UUID) -> UIImage?
    @State private var thumbnail: UIImage?

    var body: some View {
        ZStack {
            Color(uiColor: .secondarySystemFill)
            if let thumbnail {
                Image(uiImage: thumbnail).resizable().scaledToFill()
                    .frame(width: 92, height: 86).clipped()
            } else {
                Label("Missing", systemImage: "photo.badge.exclamationmark")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        .frame(width: 92, height: 86)
        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
        .task(id: id) {
            thumbnail = loadPhoto(id)?.preparingThumbnail(of: CGSize(width: 280, height: 280))
        }
    }
}

private struct PhotoReview: View {
    @Binding var room: SurveyRoom
    let id: UUID
    let focusedItem: UUID?
    let loadPhoto: (UUID) -> UIImage?
    @Environment(\.dismiss) private var dismiss
    @State private var image: UIImage?
    @State private var reading = false
    @State private var detected = [String]()
    @State private var chosenLine = ""
    @State private var message: String?
    @State private var confirmRemoval = false

    private var owner: CheckItem? { room.items.first { $0.photoIDs.contains(id) } }
    private var destination: String { owner?.name ?? room.name }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 18) {
                    if let image {
                        EvidencePreview(photo: image, maxHeight: 420)
                    } else {
                        ContentUnavailableView("Photo unavailable", systemImage: "photo")
                    }
                    VStack(alignment: .leading, spacing: 6) {
                        Text(room.name).font(.headline)
                        Text(owner.map { "Attached to \($0.name)" } ?? "Room photo")
                            .foregroundStyle(.secondary)
                    }
                    if image != nil {
                        assignments
                        Divider()
                        textRecognition
                    }
                    Divider()
                    Button("Remove from report", role: .destructive) { confirmRemoval = true }
                        .frame(minHeight: 44)
                        .confirmationDialog("Remove this photo from \(destination)?",
                                            isPresented: $confirmRemoval, titleVisibility: .visible) {
                            Button("Remove photo", role: .destructive) { remove() }
                        } message: { Text("The existing notes and answers will stay.") }
                }
                .padding()
            }
            .navigationTitle("Review photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
            .task(id: id) { image = loadPhoto(id) }
            .tint(Palette.teal)
        }
    }

    @ViewBuilder private var assignments: some View {
        if let item = room.items.first(where: { $0.id == focusedItem }), item.id != owner?.id {
            Button {
                move(to: item.id)
            } label: {
                Text(owner == nil ? "Attach to \(item.name)" : "Move from \(destination) to \(item.name)")
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            .buttonStyle(.borderedProminent)
        }
        if !room.items.isEmpty {
            Menu {
                ForEach(room.items) { item in
                    Button(item.name) { move(to: item.id) }
                        .disabled(owner?.id == item.id)
                }
                if owner != nil {
                    Divider()
                    Button("Keep as room photo") { move(to: nil) }
                }
            } label: {
                Label(owner == nil ? "Assign to item" : "Change item", systemImage: "arrow.right.arrow.left")
                    .frame(minHeight: 44)
            }
        }
    }

    @ViewBuilder private var textRecognition: some View {
        if detected.isEmpty {
            Button(action: readLabel) {
                Label("Read label text", systemImage: "text.viewfinder").frame(minHeight: 44)
            }
            .disabled(reading)
            if reading { ProgressView("Reading on this phone…") }
        } else {
            Text("Choose a line, then check it against the photo.").font(.subheadline)
            Menu("Choose text") {
                ForEach(detected, id: \.self) { line in
                    Button(line) { chosenLine = line }
                }
            }
            TextField("Check the text", text: $chosenLine, axis: .vertical)
                .textFieldStyle(.roundedBorder)
            Button("Add to \(destination) note") { addLine() }
                .buttonStyle(.borderedProminent)
                .disabled(chosenLine.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
        }
        if let message { Text(message).font(.footnote).foregroundStyle(.secondary) }
    }

    private func readLabel() {
        guard let data = image?.jpegData(compressionQuality: 0.95) else {
            message = "This image could not be read."
            return
        }
        reading = true
        message = nil
        Task { @MainActor in
            defer { reading = false }
            do {
                detected = try await LabelReader.suggestions(in: data)
                if detected.isEmpty { message = "No readable text found. Try a closer photo." }
            } catch {
                message = "The photo could not be analysed. Add your note by hand."
            }
        }
    }

    private func addLine() {
        let text = chosenLine.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty, room.allPhotoIDs.contains(id) else { return }
        if let index = room.items.firstIndex(where: { $0.photoIDs.contains(id) }) {
            let old = room.items[index].note
            room.items[index].note = old.isEmpty ? text : old + "\n" + text
        } else {
            let old = room.note
            room.note = old.isEmpty ? text : old + "\n" + text
        }
        chosenLine = ""
        message = "Added to \(destination)."
    }

    private func withoutPhoto() -> SurveyRoom {
        var updated = room
        updated.photoIDs.removeAll { $0 == id }
        for index in updated.items.indices {
            updated.items[index].photoIDs.removeAll { $0 == id }
        }
        return updated
    }

    private func move(to target: UUID?) {
        guard room.allPhotoIDs.contains(id) else { return }
        var updated = withoutPhoto()
        if let target {
            guard let index = updated.items.firstIndex(where: { $0.id == target }) else { return }
            updated.items[index].photoIDs.append(id)
        } else {
            updated.photoIDs.append(id)
        }
        room = updated
        dismiss()
    }

    private func remove() {
        room = withoutPhoto()
        dismiss()
    }
}

/// Always show the whole original frame first. Zooming never changes the saved photo.
struct EvidencePreview: View {
    let photo: UIImage
    let maxHeight: CGFloat
    @State private var expanded = false
    @State private var scale: CGFloat = 1
    @State private var baseScale: CGFloat = 1

    var body: some View {
        Button {
            scale = 1
            baseScale = 1
            expanded = true
        } label: {
            Image(uiImage: photo).resizable().scaledToFit()
                .frame(maxWidth: .infinity, maxHeight: maxHeight)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .overlay(alignment: .bottomTrailing) {
                    Image(systemName: "plus.magnifyingglass")
                        .foregroundStyle(.white).padding(9)
                        .background(.black.opacity(0.68), in: Circle()).padding(8)
                }
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Enlarge photo")
        .fullScreenCover(isPresented: $expanded) {
            VStack {
                HStack {
                    Button("Reset zoom") { scale = 1; baseScale = 1 }
                    Spacer()
                    Button("Done") { expanded = false }
                }
                .font(.headline).padding().tint(.white)
                GeometryReader { proxy in
                    ScrollView([.horizontal, .vertical]) {
                        Image(uiImage: photo).resizable().scaledToFit()
                            .frame(width: proxy.size.width * scale, height: proxy.size.height * scale)
                    }
                    .simultaneousGesture(MagnifyGesture()
                        .onChanged { gesture in
                            scale = min(6, max(1, baseScale * gesture.magnification))
                        }
                        .onEnded { _ in baseScale = scale }
                    )
                }
            }
            .background(Color.black.ignoresSafeArea())
        }
    }
}
