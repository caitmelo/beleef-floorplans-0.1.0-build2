import SwiftUI
import UIKit
import Vision

/// One bounded batch per request. Classification is local, sequential and best-effort.
/// No write occurs while classifying. The inspector must preview and approve each match.
struct PhotoSuggestions: View {
    @Binding var room: SurveyRoom
    let loadPhoto: (UUID) -> UIImage?
    @Environment(\.dismiss) private var dismiss
    @State private var progress = 0
    @State private var failures = 0
    @State private var ready = false
    @State private var matches = [PhotoMatch]()
    @State private var approved = 0
    @State private var skipped = 0
    @State private var changed = false
    @State private var stopped = false
    // Freeze the request identity and denominator across redraws as approvals move photos.
    @State private var initialRoomID: UUID
    @State private var photos: [UUID]
    @State private var hasMore: Bool

    init(room: Binding<SurveyRoom>, loadPhoto: @escaping (UUID) -> UIImage?) {
        _room = room
        self.loadPhoto = loadPhoto
        _initialRoomID = State(initialValue: room.wrappedValue.id)
        let source = room.wrappedValue.photoIDs
        _photos = State(initialValue: Array(source.suffix(12).reversed()))
        _hasMore = State(initialValue: source.count > 12)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(room.name).font(.title2.bold())
                    if room.id != initialRoomID {
                        Text("This room changed. Close the review and select a room again.")
                            .foregroundStyle(Palette.amber)
                    } else if !ready {
                        ProgressView(value: Double(progress), total: Double(max(photos.count, 1)))
                        Text("Checking photo \(min(progress + 1, photos.count)) of \(photos.count) on this phone…")
                    } else if let suggestion = matches.first {
                        review(suggestion)
                    } else {
                        summary
                    }
                    if hasMore {
                        Text("Only the latest 12 unassigned room photos are checked. You can still attach any photo by hand.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding()
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .background(Palette.paper)
            .foregroundStyle(Palette.ink)
            .navigationTitle("Photo matches")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(ready ? "Done" : "Cancel") { stopped = true; dismiss() }
                }
            }
            .task { await findMatches() }
        }
        .tint(Palette.teal)
    }

    @ViewBuilder private func review(_ match: PhotoMatch) -> some View {
        Text("\(matches.count) to review").font(.subheadline).foregroundStyle(.secondary)
        if let photo = loadPhoto(match.id) {
            EvidencePreview(photo: photo, maxHeight: 370).id(match.id)
            Text("Can you see this item?").font(.headline)
            Text("The phone suggested “\(match.label)”. Attaching this photo leaves all answers unchanged.")
                .font(.subheadline).foregroundStyle(.secondary)
            Button {
                guard matches.first == match else { return }
                var current = room
                if match.approve(in: &current) {
                    room = current
                    approved += 1
                } else {
                    changed = true
                }
                matches.removeFirst()
            } label: {
                Label("Attach to \(match.itemName)", systemImage: "paperclip")
                    .frame(maxWidth: .infinity, minHeight: 36)
            }
            .buttonStyle(.borderedProminent)
        } else {
            Text("This photo is no longer available. It cannot be attached.")
                .foregroundStyle(Palette.amber)
        }
        Button {
            guard matches.first == match else { return }
            skipped += 1
            matches.removeFirst()
        } label: {
            Text("Skip").frame(maxWidth: .infinity, minHeight: 36)
        }
        .buttonStyle(.bordered)
    }

    @ViewBuilder private var summary: some View {
        if changed {
            Text("A photo or item changed during review. Check its assignment manually.")
                .foregroundStyle(Palette.amber)
        }
        if approved + skipped > 0 {
            Text("\(approved) attached · \(skipped) skipped").font(.headline)
        } else if failures == photos.count {
            Text("No photos could be analysed.").font(.headline)
        } else {
            Text("No clear item match found.").font(.headline)
        }
        if failures > 0 {
            Text("Could not process \(failures) of \(photos.count) photos. Check that each image opens on this phone.")
                .foregroundStyle(Palette.amber)
        }
        Text("You can tap a room photo and assign it to an item yourself. No condition answers were changed.")
            .font(.subheadline)
    }

    @MainActor private func findMatches() async {
        guard !ready else { return }
        for id in photos {
            guard !Task.isCancelled, !stopped, room.id == initialRoomID else { return }
            defer { progress += 1 }
            guard let data = loadPhoto(id)?.jpegData(compressionQuality: 0.90) else {
                failures += 1
                continue
            }
            do {
                let labels = try await Self.classify(data)
                guard !Task.isCancelled, !stopped, room.id == initialRoomID else { return }
                if let proposal = PhotoMatch.suggest(photo: id, in: room, tags: labels) {
                    matches.append(proposal)
                }
            } catch {
                failures += 1
            }
        }
        ready = true
    }

    nonisolated private static func classify(_ data: Data) async throws -> [PhotoMatch.Tag] {
        try await Task.detached(priority: .userInitiated) {
            let request = VNClassifyImageRequest()
            try VNImageRequestHandler(data: data, options: [:]).perform([request])
            return (request.results ?? []).map { PhotoMatch.Tag(label: $0.identifier, score: $0.confidence) }
        }.value
    }
}
