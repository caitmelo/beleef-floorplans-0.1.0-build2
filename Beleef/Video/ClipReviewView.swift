import UIKit
import PhotosUI
import SwiftUI

@MainActor
private final class ClipReviewModel: ObservableObject {
    enum State {
        case waiting
        case working(ClipStep)
        case failed(String)
        case ready([ClipStill], attempts: Int)
    }

    @Published private(set) var state: State = .waiting
    private var runID: UUID?
    private var worker: Task<Void, Never>?
    private var timeout: Task<Void, Never>?
    private(set) var source: PhotosPickerItem?

    func start(_ item: PhotosPickerItem) {
        stop()
        let id = UUID()
        runID = id
        source = item
        state = .working(.copying)
        // No work may write into the UI of a new import, even if a provider
        // or media decoder finishes after the user cancels or retries.
        worker = Task { [weak self] in
            do {
                let batch = try await ClipReader.read(item) { [weak self] step in
                    guard let self, self.runID == id else { return }
                    self.state = .working(step)
                }
                guard let self, self.runID == id else { return }
                self.complete(.ready(batch.stills, attempts: batch.attempts))
            } catch {
                guard let self, self.runID == id else { return }
                let message = (error as? ClipError)?.message ?? "Video import stopped. Try a different clip."
                self.complete(.failed(message))
            }
        }
        timeout = Task { [weak self] in
            do { try await Task.sleep(nanoseconds: 90_000_000_000) } catch { return }
            guard let self, self.runID == id, case .working(let step) = self.state else { return }
            let reason: String
            switch step {
            case .copying: reason = "Photos took too long to provide the video."
            case .opening: reason = "Opening the video track timed out."
            case .sampling: reason = "Reading the stills timed out."
            }
            self.stop()
            self.state = .failed(reason + " Retry with a shorter clip saved on this device.")
        }
    }

    private func complete(_ next: State) {
        runID = nil
        timeout?.cancel()
        timeout = nil
        worker = nil
        state = next
    }

    func stop() {
        worker?.cancel()
        complete(.waiting)
    }
}

@MainActor
struct ClipReviewView: View {
    let roomName: String
    private let onSave: (Data, Double) -> Bool
    @Environment(\.dismiss) private var dismiss
    @StateObject private var model = ClipReviewModel()
    @State private var selectedVideo: PhotosPickerItem?
    @State private var saved: Set<Int> = []
    @State private var saveFailed: Int?
    @State private var detailFirst = false

    init(roomName: String, onSave: @escaping (Data, Double) -> Bool) {
        self.roomName = roomName
        self.onSave = onSave
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text(roomName)
                        .font(.title2.bold())
                        .foregroundStyle(Palette.ink)
                        .accessibilityAddTraits(.isHeader)
                    content
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding()
            }
            .background(Palette.paper.ignoresSafeArea())
            .navigationTitle("Video stills")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") {
                        model.stop()
                        dismiss()
                    }
                }
            }
            .tint(Palette.teal)
            .onChange(of: selectedVideo) { _, value in
                guard let value else { return }
                selectedVideo = nil
                saved.removeAll()
                saveFailed = nil
                model.start(value)
            }
        }
        .onDisappear { model.stop() }
    }

    @ViewBuilder private var content: some View {
        switch model.state {
        case .waiting:
            Text("Pick a video, then save only the stills that show this room. Your inspection answers stay unchanged.")
            videoPicker("Choose video")
            Text("Up to 30 minutes and 512 MB. Only the stills you save are added to this room.")
                .font(.footnote)
                .foregroundStyle(.secondary)
        case .working(let step):
            HStack(spacing: 12) {
                ProgressView()
                Text(step.title).font(.headline)
            }
            Button("Cancel import") { model.stop() }
                .buttonStyle(.bordered)
                .controlSize(.large)
        case .failed(let message):
            Label("No stills imported", systemImage: "exclamationmark.triangle")
                .font(.headline)
                .foregroundStyle(Palette.amber)
            Text(message)
            if let source = model.source {
                Button("Retry this video") { model.start(source) }
                    .buttonStyle(.bordered)
                    .controlSize(.large)
            }
            videoPicker("Choose another video")
        case .ready(let frames, let attempts):
            Text(saved.isEmpty ? "No stills saved yet" : "\(saved.count) saved to \(roomName)")
                .font(.headline)
                .foregroundStyle(Palette.teal)
            Text("\(frames.count) stills from \(attempts) sample times. Check the room and subject before saving. No condition is confirmed by a photo alone.")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if frames.count > 1 {
                Picker("Sort stills", selection: $detailFirst) {
                    Text("Time").tag(false)
                    Text("Contrast").tag(true)
                }
                .pickerStyle(.segmented)
            }
            let ordered = detailFirst ? frames.sorted {
                $0.detail == $1.detail ? $0.id < $1.id : $0.detail > $1.detail
            } : frames
            LazyVStack(spacing: 16) {
                ForEach(ordered) { frame in
                    stillCard(frame)
                }
            }
            videoPicker("Choose another video")
        }
    }

    private func videoPicker(_ title: String) -> some View {
        PhotosPicker(selection: $selectedVideo, matching: .videos, preferredItemEncoding: .current) {
            Label(title, systemImage: "film")
                .font(.headline)
                .frame(maxWidth: .infinity, minHeight: 34)
        }
        .buttonStyle(.borderedProminent)
        .controlSize(.large)
    }

    private func stillCard(_ frame: ClipStill) -> some View {
        VStack(spacing: 10) {
            if let image = UIImage(data: frame.jpeg) {
                Image(uiImage: image)
                    .resizable()
                    .scaledToFit()
                    .frame(maxHeight: 430)
                    .frame(maxWidth: .infinity)
                    .accessibilityLabel("Still at \(frame.time)")
                HStack {
                    Text(frame.time)
                        .font(.body.monospacedDigit())
                    Spacer()
                    if saved.contains(frame.id) {
                        Label("Saved", systemImage: "checkmark.circle.fill")
                            .foregroundStyle(Palette.teal)
                            .frame(minHeight: 44)
                    } else {
                        Button("Save still") {
                            if onSave(frame.jpeg, frame.actualTime) {
                                saved.insert(frame.id)
                                if saveFailed == frame.id { saveFailed = nil }
                            } else {
                                saveFailed = frame.id
                            }
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.large)
                        .accessibilityHint("Adds this still to \(roomName)")
                    }
                }
                if saveFailed == frame.id {
                    Text("Couldn’t save this still. Check storage and try again.")
                        .font(.footnote)
                        .foregroundStyle(Palette.amber)
                }
            } else {
                Text("The still at \(frame.time) couldn’t be displayed.")
                    .foregroundStyle(Palette.amber)
            }
        }
        .padding(12)
        .background(.white, in: RoundedRectangle(cornerRadius: 18))
    }
}
