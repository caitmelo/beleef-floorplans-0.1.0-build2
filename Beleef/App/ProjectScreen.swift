import SwiftUI
import PDFKit

struct ProjectScreen: View {
    @Binding var project: Survey
    @EnvironmentObject private var vault: SurveyVault
    @State private var chosen: UUID?
    @State private var details = false
    @State private var showAdd = false
    @State private var levelName = ""
    @State private var pdf: PreviewFile?
    @State private var preparing = false
    @State private var invalidName = false
    @State private var renameID: UUID?
    @State private var removeLevel: SurveyLevel?

    private var current: SurveyLevel? {
        project.levels.first { $0.id == chosen } ?? project.levels.first
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                header
                levelSelector
                if let level = current {
                    LevelWorkspace(level: levelBinding(level), projectID: project.id, isDemo: project.isDemo)
                        .id(level.id)
                }
                exportPanel
            }.padding(.horizontal, 16).padding(.bottom, 40)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.paper.ignoresSafeArea())
        .foregroundStyle(Palette.ink)
        .navigationTitle(project.isDemo ? "Practice" : "Property")
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Details") { details = true }
            }
        }
        .sheet(isPresented: $details) { PropertyDetails(project: $project) }
        .sheet(item: $pdf) { document in PDFPreview(url: document.url) }
        .alert("Add a floor", isPresented: $showAdd) {
            TextField("Floor name", text: $levelName)
            Button("Add") {
                let name = FieldInput.clean(levelName)
                guard !name.isEmpty,
                      !project.levels.contains(where: { $0.name.lowercased() == name.lowercased() }) else {
                    invalidName = true
                    return
                }
                let newLevel = SurveyLevel(name: name)
                project.levels.append(newLevel)
                chosen = newLevel.id
            }
            Button("Cancel", role: .cancel) { }
        } message: { Text("Only add a floor you want to survey.") }
        .alert("Rename floor", isPresented: Binding(get: { renameID != nil }, set: { if !$0 { renameID = nil } }),
               presenting: renameID) { id in
            TextField("Floor name", text: $levelName)
            Button("Rename") {
                let name = FieldInput.clean(levelName)
                guard !name.isEmpty, let index = project.levels.firstIndex(where: { $0.id == id }),
                      !project.levels.contains(where: { $0.id != id && $0.name.lowercased() == name.lowercased() }) else {
                    invalidName = true
                    return
                }
                project.levels[index].name = name
            }
            Button("Cancel", role: .cancel) {}
        } message: { _ in Text("Keep the same drawing and evidence.") }
        .confirmationDialog("Remove empty floor?", isPresented: Binding(
            get: { removeLevel != nil }, set: { if !$0 { removeLevel = nil } }),
            titleVisibility: .visible, presenting: removeLevel) { level in
                Button("Remove " + level.name, role: .destructive) {
                    if project.removeEmptyLevel(level.id), chosen == level.id { chosen = nil }
                }
                Button("Cancel", role: .cancel) {}
            }
        .alert("Use a different floor name", isPresented: $invalidName) {
            Button("OK") {}
        }
    }

    private var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(project.address).font(.title.bold()).tracking(-0.6)
                .fixedSize(horizontal: false, vertical: true)
            if project.isDemo {
                NoticeLine(message: "Practice data. Measurements and geometry are synthetic.")
            }
            VStack(alignment: .leading, spacing: 8) {
                Label("\(project.planLevelCount) of \(project.levels.count) floors with a drawing", systemImage: "square.stack.3d.up")
                    .font(.subheadline.weight(.medium))
                Label(project.reportLine, systemImage: "checklist")
                    .font(.subheadline)
                if project.missingRooms && !project.rooms.isEmpty {
                    NoticeLine(message: "At least one floor has no inspection rooms.")
                }
            }.fieldCard(padding: 14)
        }
    }

    private var levelSelector: some View {
        ScrollViewReader { reader in
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 8) {
                    ForEach(project.levels) { level in
                        let active = current?.id == level.id
                        Button { chosen = level.id } label: {
                            Text(level.name).font(.subheadline.bold())
                                .padding(.horizontal, 16).frame(minHeight: 44)
                                .background(active ? Palette.ink : Color.white, in: Capsule())
                                .foregroundStyle(active ? .white : Palette.ink)
                        }
                        .id(level.id)
                        .contextMenu {
                            Button("Rename floor", systemImage: "pencil") {
                                renameID = level.id
                                levelName = level.name
                            }
                            if project.levels.count > 1, level.scan == nil, level.rooms.isEmpty, level.previousScans.isEmpty {
                                Button("Remove empty floor", systemImage: "trash", role: .destructive) { removeLevel = level }
                            }
                        }
                        .accessibilityAddTraits(active ? .isSelected : [])
                    }
                    Button {
                        levelName = FieldInput.unique(FieldInput.defaultLevel(project.levels.count), among: project.levels.map(\.name))
                        showAdd = true
                    } label: {
                        Label("Add floor", systemImage: "plus")
                            .font(.subheadline.weight(.semibold)).padding(.horizontal, 12).frame(minHeight: 44)
                    }
                }
            }
            .onChange(of: chosen) { _, id in
                if let id { withAnimation { reader.scrollTo(id, anchor: .center) } }
            }
        }
    }

    private func levelBinding(_ previous: SurveyLevel) -> Binding<SurveyLevel> {
        Binding(get: { project.levels.first { $0.id == previous.id } ?? previous },
                set: { change in
                    guard let i = project.levels.firstIndex(where: { $0.id == previous.id }) else { return }
                    project.levels[i] = change
                })
    }

    private var exportPanel: some View {
        VStack(alignment: .leading, spacing: 12) {
            FieldSection(title: "Export", detail: "All floors")
            if project.items.isEmpty || !project.items.contains(where: { $0.answers.contains { $0 != .unknown } }) {
                NoticeLine(message: "No condition answers yet. Add an inspection before sharing a report.")
            } else if project.remaining > 0 {
                NoticeLine(message: "The report will show unresolved checks as a draft.")
            }
            Button {
                details = true
            } label: {
                HStack {
                    Image(systemName: "drop")
                    Text(project.waterReading.isEmpty ? "Inspector and water meter" : "Water reading · \(project.waterReading)")
                    Spacer()
                    Image(systemName: "pencil")
                }.font(.subheadline.weight(.medium)).frame(minHeight: 44)
            }
            Divider()
            Button { prepare(.plan) } label: {
                Label("Preview floor plan PDF", systemImage: "square.split.2x2")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.disabled(project.planLevelCount == 0 || preparing)
            Button { prepare(.inspection) } label: {
                Label("Preview inspection PDF", systemImage: "doc.text")
                    .frame(maxWidth: .infinity, minHeight: 44)
            }.disabled(project.rooms.isEmpty || preparing)
            if preparing { ProgressView("Preparing PDF…") }
        }.fieldCard()
    }

    private func prepare(_ kind: PDFKind) {
        guard !preparing else { return }
        preparing = true
        let snapshot = project
        Task { @MainActor in
            defer { preparing = false }
            await Task.yield()
            do {
                let url = try FieldPDF.export(snapshot, kind: kind) { vault.exportPhoto($0, in: snapshot.id) }
                pdf = PreviewFile(url: url)
            } catch { vault.message = error.localizedDescription }
        }
    }
}

private struct PreviewFile: Identifiable {
    let id = UUID()
    let url: URL
}

private struct PDFPreview: View {
    let url: URL
    @Environment(\.dismiss) private var dismiss
    var body: some View {
        NavigationStack {
            PDFPages(url: url)
                .navigationTitle("Review draft")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) { Button("Done") { dismiss() } }
                    ToolbarItem(placement: .primaryAction) {
                        ShareLink(item: url) { Label("Share", systemImage: "square.and.arrow.up") }
                    }
                }
        }
    }
}

private struct PDFPages: UIViewRepresentable {
    let url: URL
    func makeUIView(context: Context) -> PDFView {
        let view = PDFView()
        view.displayMode = .singlePageContinuous
        view.displayDirection = .vertical
        view.document = PDFDocument(url: url)
        view.autoScales = true
        return view
    }
    func updateUIView(_ uiView: PDFView, context: Context) {}
}
