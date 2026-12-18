import SwiftUI
import UIKit
#if canImport(RoomPlan) && !targetEnvironment(simulator) && !targetEnvironment(macCatalyst)
@preconcurrency import RoomPlan
#endif

/// Each presentation belongs to exactly one user-selected level. The parent
/// commits the returned draft and dismisses the cover, or handles cancellation.
@MainActor
struct CaptureScreen: View {
    let levelName: String
    let rooms: [SurveyRoom]
    let onPhoto: (UUID, Data) -> Bool
    let onFinish: (FieldScan, Data?) -> Bool
    let onCancel: () -> Void

    init(levelName: String, rooms: [SurveyRoom],
         onPhoto: @escaping (UUID, Data) -> Bool,
         onFinish: @escaping (FieldScan, Data?) -> Bool,
         onCancel: @escaping () -> Void) {
        self.levelName = levelName
        self.rooms = rooms
        self.onPhoto = onPhoto
        self.onFinish = onFinish
        self.onCancel = onCancel
    }

    #if canImport(RoomPlan) && !targetEnvironment(simulator) && !targetEnvironment(macCatalyst)
    @StateObject private var walk = FloorWalk()
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.openURL) private var openURL
    @State private var selectedID: UUID?
    @State private var autoEnabled = false
    @State private var confirmCancel = false
    @State private var saveFailed = false

    private var selected: SurveyRoom? { rooms.first { $0.id == selectedID } }

    var body: some View {
        VStack(spacing: 0) {
            header
            ZStack {
                if let camera = walk.preview {
                    RoomPreview(view: camera)
                        .onAppear { walk.startIfNeeded() }
                        .allowsHitTesting(false)
                        .clipped()
                }
                switch walk.stage {
                case .requesting, .processing:
                    VStack(spacing: 14) {
                        ProgressView()
                        Text(walk.status).font(.headline)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Palette.paper)
                case .walking, .between:
                    VStack {
                        Spacer()
                        guidance.padding(12)
                    }
                case .failed:
                    failure
                case .review:
                    if let draft = walk.draft { review(draft) }
                case .closed: EmptyView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .clipped()

            if walk.stage == .walking || walk.stage == .between {
                ViewThatFits(in: .vertical) {
                    controls.fixedSize(horizontal: false, vertical: true)
                    ScrollView { controls }.frame(maxHeight: 240)
                }
                .layoutPriority(1)
                .background(.white)
            }
        }
        .background(Palette.paper)
        .foregroundStyle(Palette.ink)
        .tint(Palette.teal)
        .interactiveDismissDisabled()
        .task {
            await walk.prepare()
            while !Task.isCancelled {
                walk.tick()
                walk.autoPhoto(room: autoEnabled && scenePhase == .active && !confirmCancel ? selected : nil,
                               save: onPhoto)
                do { try await Task.sleep(nanoseconds: 250_000_000) }
                catch { break }
            }
        }
        .onChange(of: walk.stage) { _, stage in
            if stage == .between { selectedID = nil }
            if stage != .review { saveFailed = false }
        }
        .onChange(of: scenePhase) { _, phase in walk.sceneChanged(phase) }
        .onDisappear { walk.close() }
        .confirmationDialog("Discard this floor scan?", isPresented: $confirmCancel, titleVisibility: .visible) {
            Button("Discard scan", role: .destructive) { cancel() }
            Button("Go back", role: .cancel) {}
        } message: {
            Text("Photos already saved to rooms will stay in the inspection.")
        }
    }

    private var header: some View {
        HStack(spacing: 12) {
            Button {
                if walk.stage == .requesting || (walk.stage == .failed && !walk.canKeepPrior) { cancel() }
                else { confirmCancel = true }
            } label: {
                Image(systemName: "xmark").frame(width: 44, height: 44)
            }
            .accessibilityLabel("Close scanner")
            .disabled(walk.savingPhoto)
            Text(levelName).font(.headline).lineLimit(1)
            Spacer()
            Label("\(walk.photoCount)", systemImage: "photo.on.rectangle").font(.subheadline.monospacedDigit())
                .accessibilityLabel("\(walk.photoCount) photos saved during this scan")
        }
        .padding(.trailing, 18)
        .padding(.leading, 4)
        .padding(.vertical, 5)
    }

    private var guidance: some View {
        VStack(spacing: 5) {
            Label(walk.status, systemImage: walk.stable ? "viewfinder" : "hand.raised")
                .font(.subheadline.weight(.medium))
            if !walk.feedback.isEmpty {
                Text(walk.feedback).font(.footnote.bold())
            } else if walk.waitingForPhoto && autoEnabled && selected != nil {
                Text("Hold still for a room photo.").font(.footnote.bold())
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, 14).padding(.vertical, 10)
        .foregroundStyle(.white)
        .background(.black.opacity(0.75), in: RoundedRectangle(cornerRadius: 14))
    }

    private var controls: some View {
        VStack(spacing: 10) {
            if walk.stage == .between {
                Text("Rooms captured: \(walk.completed) · Save at floor end").font(.subheadline.bold())
                Button {
                    walk.startNext()
                } label: {
                    Text("Start next room")
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .background(Palette.teal, in: RoundedRectangle(cornerRadius: 14))
                        .foregroundStyle(.white)
                }
                .disabled(!walk.stable)
                .opacity(walk.stable ? 1 : 0.55)
                Button {
                    Task { await walk.finish() }
                } label: {
                    Text("Finish floor").frame(maxWidth: .infinity, minHeight: 44)
                }
            } else {
                if !rooms.isEmpty {
                    HStack(spacing: 10) {
                        Menu {
                            ForEach(rooms) { room in
                                Button {
                                    selectedID = room.id
                                } label: {
                                    if room.id == selectedID { Label(room.name, systemImage: "checkmark") }
                                    else { Text(room.name) }
                                }
                            }
                            Button("Clear selection") { selectedID = nil }
                        } label: {
                            HStack {
                                Text(selected?.name ?? "Choose room").lineLimit(1)
                                Spacer(minLength: 4)
                                Image(systemName: "chevron.up.chevron.down").font(.caption.bold())
                            }
                            .font(.callout.bold()).padding(.horizontal, 12)
                            .frame(minHeight: 44)
                            .background(Palette.paper, in: RoundedRectangle(cornerRadius: 12))
                        }
                        .disabled(walk.savingPhoto)
                        Button {
                            if let selected { walk.pin(selected) }
                        } label: {
                            Label("Pin here", systemImage: "mappin").font(.callout.bold()).frame(minHeight: 44)
                        }
                        .accessibilityHint("Places the room label at your current position.")
                        .disabled(selected == nil || !walk.stable)
                    }
                    Toggle("Auto photo once per selected room", isOn: $autoEnabled)
                        .font(.footnote)
                } else {
                    Text("Add rooms to the inspection to record photos. You can still capture the plan.")
                        .font(.footnote)
                }
                HStack(spacing: 10) {
                    if !rooms.isEmpty {
                        Button {
                            if let selected { walk.photograph(selected, save: onPhoto) }
                        } label: {
                            Group {
                                if walk.savingPhoto { ProgressView() }
                                else { Image(systemName: "camera.fill").font(.title3) }
                            }
                            .frame(width: 54, height: 50)
                            .background(Palette.mint, in: RoundedRectangle(cornerRadius: 14))
                        }
                        .accessibilityLabel("Take a photo for \(selected?.name ?? "selected room")")
                        .disabled(selected == nil || !walk.stable || walk.savingPhoto)
                    }
                    Button {
                        walk.stopRoom(finishFloor: false)
                    } label: {
                        Text("Next room").frame(maxWidth: .infinity, minHeight: 50)
                            .background(Palette.paper, in: RoundedRectangle(cornerRadius: 14))
                    }
                    Button {
                        walk.stopRoom(finishFloor: true)
                    } label: {
                        Text("Finish floor").frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(.white)
                            .background(Palette.teal, in: RoundedRectangle(cornerRadius: 14))
                    }
                }
                .buttonStyle(.plain)
                .font(.subheadline.bold())
                .disabled(!walk.stable || walk.savingPhoto)
                .opacity(walk.stable && !walk.savingPhoto ? 1 : 0.55)
            }
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
    }

    private var failure: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: "viewfinder").font(.largeTitle).foregroundStyle(Palette.amber)
                Text(walk.canKeepPrior ? "Review captured rooms" : "Scan unavailable").font(.title.bold())
                Text(walk.status)
                if walk.denied, let url = URL(string: UIApplication.openSettingsURLString) {
                    Button("Open Settings") { openURL(url) }
                }
                if walk.canKeepPrior {
                    Button(walk.projectionFailed ? "Retry processing" : "Keep finished rooms only") {
                        Task { await walk.finish() }
                    }
                    .buttonStyle(.borderedProminent)
                    if walk.completed > 1 {
                        Text("Recover a single room").font(.headline)
                        Text("Choose one scan to preview as a partial floor. Its drawing will only show that room. The source data for all completed rooms will be kept with the draft.")
                            .font(.subheadline)
                        ForEach(0..<walk.completed, id: \.self) { index in
                            Button {
                                Task { await walk.finish(onlyPart: index) }
                            } label: {
                                HStack {
                                    Text(walk.roomDescription(index, names: rooms))
                                    Spacer()
                                    Image(systemName: "chevron.right")
                                }
                                .frame(minHeight: 44)
                                .padding(.horizontal, 12)
                                .background(.white, in: RoundedRectangle(cornerRadius: 12))
                            }
                        }
                    }
                }
                Button("Back to property") {
                    if walk.canKeepPrior { confirmCancel = true } else { cancel() }
                }
                .buttonStyle(.bordered)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(24)
        }
    }

    private func review(_ draft: CaptureDraft) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Image(systemName: "square.dashed").font(.largeTitle).foregroundStyle(Palette.teal)
                Text(draft.onlyPart == nil ? "Floor draft ready" : "Partial floor draft").font(.title.bold())
                PlanViewport(scan: draft.scan, rooms: rooms, selected: nil, reset: 0) { _, _ in }
                    .frame(height: 220)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                let wallCount = draft.scan.segments.filter { $0.kind == .wall }.count
                Text("\(wallCount) wall segments · \(walk.photoCount) photos")
                    .font(.headline)
                Text("Check the walls, openings and labels on the plan before sharing. Photos still need your inspection notes.")
                ForEach(Array(draft.scan.warnings.enumerated()), id: \.offset) { _, warning in
                    Label(warning, systemImage: "exclamationmark.triangle").foregroundStyle(Palette.amber)
                }
                if saveFailed {
                    Label("The draft could not be saved. Keep it open, check storage and retry.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Palette.amber)
                }
                Button {
                    if onFinish(draft.scan, draft.roomJSON) {
                        walk.close()
                    } else {
                        saveFailed = true
                    }
                } label: {
                    Text(saveFailed ? "Retry saving" : (draft.onlyPart == nil ? "Save floor draft" : "Save partial floor"))
                        .font(.headline)
                        .frame(maxWidth: .infinity, minHeight: 50)
                }
                .buttonStyle(.borderedProminent)
                if draft.onlyPart != nil {
                    Button("Choose another room scan") { walk.chooseAgain() }
                        .frame(maxWidth: .infinity, minHeight: 44)
                }
                Button("Discard scan", role: .destructive) { confirmCancel = true }
                    .frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(24)
        }
    }

    private func cancel() {
        walk.close()
        onCancel()
    }
    #else
    var body: some View {
        ContentUnavailableView {
            Label("A LiDAR iPhone is needed", systemImage: "viewfinder")
        } description: {
            Text("Try the sample plan or add inspection photos on this device. Live scanning needs a supported iPhone.")
        } actions: {
            Button("Back to property", action: onCancel).buttonStyle(.borderedProminent)
        }
        .tint(Palette.teal)
    }
    #endif
}

#if canImport(RoomPlan) && !targetEnvironment(simulator) && !targetEnvironment(macCatalyst)
private struct RoomPreview: UIViewRepresentable {
    let view: RoomCaptureView
    func makeUIView(context: Context) -> RoomCaptureView { view }
    func updateUIView(_ uiView: RoomCaptureView, context: Context) {}
}
#endif
