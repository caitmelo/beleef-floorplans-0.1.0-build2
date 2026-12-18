import SwiftUI
import UniformTypeIdentifiers

// The confirmation closes after a tap, even when the write fails.
struct GeometryImport {
    private(set) var pending: FieldScan?
    private(set) var needsRetry = false

    init(_ part: FieldScan? = nil) { pending = part }

    @MainActor
    mutating func save(to vault: SurveyVault, level: UUID, project: UUID) {
        guard let pending else { return }
        guard vault.record(pending, raw: nil, level: level, project: project) else {
            needsRetry = true
            return
        }
        self = GeometryImport()
    }
}

struct LevelWorkspace: View {
    @Binding var level: SurveyLevel
    let projectID: UUID
    let isDemo: Bool
    @EnvironmentObject private var vault: SurveyVault
    @State private var showingInspection = false
    @State private var moving: SurveyRoom?
    @State private var addingRooms = false
    @State private var capturing = false
    @State private var importing = false
    @State private var partImport = GeometryImport()
    @State private var restore: FieldScan?
    @State private var showConfirmation = false
    @State private var showRoom: UUID?
    @State private var editing: SurveyRoom?
    @State private var removing: SurveyRoom?

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if level.scan != nil {
                Picker("Floor task", selection: $showingInspection) {
                    Text("Plan").tag(false)
                    Text("Inspection").tag(true)
                }.pickerStyle(.segmented)
            }
            if level.rooms.isEmpty {
                Button { addingRooms = true } label: {
                    Label("Choose rooms on this floor", systemImage: "plus")
                }.buttonStyle(SolidAction())
                Text("Choose rooms before walking so photos have a destination. You can also capture walls only.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            if let scan = level.scan, !showingInspection {
                drawing(scan)
                Button {
                    showingInspection = true
                } label: {
                    Label("Review inspection", systemImage: "checklist")
                }.buttonStyle(SolidAction())
                if !isDemo { scanActions }
                if !level.previousScans.isEmpty { history }
            } else {
                if level.scan == nil && !isDemo { scanActions }
                if !level.rooms.isEmpty { roomsPanel }
            }
        }
        .sheet(isPresented: $addingRooms) { AddRooms(level: $level) }
        .sheet(item: $editing) { room in editRoom(room) }
        .sheet(item: $moving) { room in MoveEvidence(projectID: projectID, sourceID: room.id) }
        .navigationDestination(item: $showRoom) { roomID in
            if let room = level.rooms.first(where: { $0.id == roomID }) {
                inspection(room)
            } else {
                ContentUnavailableView("Room unavailable", systemImage: "house")
            }
        }
        .fullScreenCover(isPresented: $capturing) {
            CaptureScreen(levelName: level.name, rooms: level.rooms, onPhoto: { id, data in
                vault.walkPhoto(data, room: id, level: level.id, project: projectID)
            }, onFinish: { scan, raw in
                guard vault.record(scan, raw: raw, level: level.id, project: projectID) else { return false }
                capturing = false
                return true
            }, onCancel: { capturing = false })
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.json]) { result in
            do {
                let url = try result.get()
                let scoped = url.startAccessingSecurityScopedResource()
                defer { if scoped { url.stopAccessingSecurityScopedResource() } }
                if let size = try url.resourceValues(forKeys: [.fileSizeKey]).fileSize, size > 5_000_000 {
                    throw ReplayError.tooLarge
                }
                partImport = GeometryImport(try Replay.decode(Data(contentsOf: url, options: .mappedIfSafe)))
                showConfirmation = true
            } catch let error as CocoaError where error.code == .userCancelled {
                return
            } catch { vault.message = error.localizedDescription }
        }
        .confirmationDialog("Use this imported part on \(level.name)?", isPresented: $showConfirmation,
                            titleVisibility: .visible) {
            Button("Use this part") { savePart() }
            Button("Cancel", role: .cancel) { partImport = GeometryImport() }
        } message: { Text("This drawing is incomplete. Any current drawing stays in floor history. No rooms or levels will be added.") }
        .confirmationDialog("Restore this previous drawing?", isPresented: Binding(
            get: { restore != nil }, set: { if !$0 { restore = nil } }), titleVisibility: .visible, presenting: restore) { scan in
                Button("Restore drawing") { level.restoreScan(id: scan.id) }
                Button("Cancel", role: .cancel) {}
            } message: { _ in Text("The current drawing stays in history. Photos and the inspection are unchanged.") }
        .confirmationDialog("Remove this room and its blank checklist?", isPresented: Binding(
            get: { removing != nil }, set: { if !$0 { removing = nil } }), titleVisibility: .visible, presenting: removing) { room in
                Button("Remove room", role: .destructive) {
                    guard level.rooms.first(where: { $0.id == room.id })?.canRemoveWithoutDataLoss == true else { return }
                    level.rooms.removeAll { $0.id == room.id }
                    level.scan?.roomAnchors.removeValue(forKey: room.id)
                }
                Button("Cancel", role: .cancel) {}
            }
    }

    private func savePart() {
        partImport.save(to: vault, level: level.id, project: projectID)
    }

    @ViewBuilder private var scanActions: some View {
        if partImport.needsRetry {
            VStack(spacing: 8) {
                NoticeLine(message: "Import not saved. Your drawing is unchanged. Retry before leaving this floor or choose the file again later.")
                Button("Retry import") { savePart() }.buttonStyle(SolidAction())
                Button("Cancel import", role: .cancel) { partImport = GeometryImport() }
                    .frame(minHeight: 44)
            }.fieldCard()
        } else {
            scanOptions
        }
    }

    private var scanOptions: some View {
        VStack(spacing: 8) {
            if level.scan == nil {
                Button { capturing = true } label: {
                    Label("Scan " + level.name, systemImage: "viewfinder")
                }.buttonStyle(SolidAction())
            } else {
                Button { capturing = true } label: {
                    Label("Rescan this floor", systemImage: "viewfinder").frame(minHeight: 44)
                }
                Text("A saved rescan becomes the current drawing. You can restore the earlier one below.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
            Button("Import a saved geometry part") { importing = true }
                .font(.footnote.weight(.medium)).frame(minHeight: 44)
        }.frame(maxWidth: .infinity)
    }

    @ViewBuilder private func drawing(_ snapshot: FieldScan) -> some View {
        let scan = Binding<FieldScan>(get: { level.scan ?? snapshot }, set: { changed in
            guard level.scan?.id == changed.id else { return }
            level.scan = changed
        })
        VStack(alignment: .leading, spacing: 14) {
            FieldSection(title: "Floor plan", detail: "\(snapshot.pendingCount) to check")
            LevelPlanView(scan: scan, rooms: level.rooms)
            if !snapshot.roomAnchors.isEmpty {
                DisclosureGroup("Wall spans at room markers") {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Estimates between four intersecting walls. Open areas and uncertain boundaries need a manual check.")
                            .font(.footnote).foregroundStyle(.secondary)
                        ForEach(level.rooms.filter { snapshot.roomAnchors[$0.id] != nil }) { room in
                            Text(room.name).font(.subheadline.bold())
                            if let span = snapshot.span(at: room.id) {
                                Text("≈ " + span.label + " · " + span.source)
                                    .font(.footnote.monospacedDigit())
                            } else {
                                Text("No reliable four-wall span").font(.footnote).foregroundStyle(Palette.amber)
                            }
                        }
                    }.frame(maxWidth: .infinity, alignment: .leading).padding(.vertical, 8)
                }.font(.subheadline.weight(.medium))
            }
            let warnings = snapshot.warnings + snapshot.wallAudit
            if !warnings.isEmpty {
                DisclosureGroup {
                    ForEach(warnings.indices, id: \.self) { index in
                        NoticeLine(message: warnings[index]).padding(.top, 8)
                    }
                } label: {
                    Label("Review \(warnings.count) scan notes", systemImage: "exclamationmark.circle")
                        .font(.subheadline.bold()).foregroundStyle(Palette.amber)
                }
            }
        }.fieldCard(padding: 12)
    }

    private var roomsPanel: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                FieldSection(title: "Inspection")
                Button { addingRooms = true } label: {
                    Label("Add room", systemImage: "plus").font(.subheadline.bold()).frame(minHeight: 44)
                }
            }
            ForEach(level.rooms) { room in
                HStack(spacing: 0) {
                    Button {
                        showRoom = room.id
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(room.name).font(.headline)
                                Text("\(room.remaining) to review · \(room.allPhotoIDs.count) photos")
                                    .font(.subheadline).foregroundStyle(.secondary)
                                if let size = room.measuredSize {
                                    Text("Manual · \(size)").font(.footnote).foregroundStyle(Palette.teal)
                                }
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
                        }.frame(maxWidth: .infinity, minHeight: 50).contentShape(Rectangle())
                    }.buttonStyle(.plain)
                    Menu {
                        Button("Room details", systemImage: "pencil") { editing = room }
                        if !room.allPhotoIDs.isEmpty, (vault.model(projectID)?.rooms.count ?? 0) > 1 {
                            Button("Move a photo", systemImage: "arrow.right.square") { moving = room }
                        }
                        if room.canRemoveWithoutDataLoss {
                            Button("Remove blank room", systemImage: "trash", role: .destructive) { removing = room }
                        }
                    } label: {
                        Image(systemName: "ellipsis.circle").font(.title3).frame(width: 44, height: 44)
                    }.accessibilityLabel("Options for " + room.name)
                }.fieldCard(padding: 14)
            }
        }
    }

    private func editRoom(_ room: SurveyRoom) -> some View {
        RoomDetails(room: binding(room), reservedNames: level.rooms.filter { $0.id != room.id }.map(\.name))
    }

    private func binding(_ snapshot: SurveyRoom) -> Binding<SurveyRoom> {
        Binding(get: { level.rooms.first { $0.id == snapshot.id } ?? snapshot },
                set: { change in
                    guard let index = level.rooms.firstIndex(where: { $0.id == snapshot.id }),
                          change.id == snapshot.id else { return }
                    level.rooms[index] = change
                })
    }

    private func inspection(_ room: SurveyRoom) -> some View {
        RoomInspectionView(room: binding(room), loadPhoto: { id in
            vault.photo(id, in: projectID)
        }, savePhoto: { bytes in
            vault.savePhoto(bytes, in: projectID, origin: "Inspection photo")
        }, saveClip: { bytes, seconds in
            vault.attachRoomPhoto(bytes, room: room.id, level: level.id, project: projectID,
                                  origin: String(format: "Video frame · %.2f s", seconds))
        })
    }

    private var history: some View {
        DisclosureGroup("Earlier drawings (\(level.previousScans.count))") {
            ForEach(level.previousScans) { previous in
                Button { restore = previous } label: {
                    Label(previous.capturedAt.formatted(date: .abbreviated, time: .standard), systemImage: "arrow.uturn.backward")
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                }
            }
        }.fieldCard()
    }
}
