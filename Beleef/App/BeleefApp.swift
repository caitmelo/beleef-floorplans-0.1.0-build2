import SwiftUI

@main
struct BeleefApp: App {
    @StateObject private var vault = SurveyVault()

    var body: some Scene {
        WindowGroup {
            ProjectLibrary().environmentObject(vault)
                .preferredColorScheme(.light)
                .tint(Palette.teal)
        }
    }
}

private struct ProjectLibrary: View {
    @EnvironmentObject private var vault: SurveyVault
    @State private var path: [UUID] = []
    @State private var creating = false
    @State private var deleting: Survey?
    @State private var keyword = ""

    private var properties: [Survey] {
        let search = FieldInput.clean(keyword)
        return vault.surveys.filter { search.isEmpty || $0.address.localizedCaseInsensitiveContains(search) }
            .sorted { $0.updatedAt > $1.updatedAt }
    }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    HStack(spacing: 12) {
                        MarkIcon()
                        Text("Beleef").font(.system(size: 32, weight: .bold, design: .rounded)).tracking(-1.2)
                        Spacer()
                        Menu {
                            Button("Open practice apartment", systemImage: "square.on.square") { openExample() }
                            Button("New property", systemImage: "plus") { creating = true }
                        } label: {
                            Image(systemName: "ellipsis.circle").font(.title2).frame(width: 44, height: 44)
                        }.accessibilityLabel("More actions")
                    }
                    if let note = vault.loadNotice { NoticeLine(message: note) }
                    if vault.surveys.isEmpty {
                        welcome
                    } else {
                        Button { creating = true } label: { Label("New property", systemImage: "plus") }
                            .buttonStyle(SolidAction())
                        if vault.surveys.count > 4 || !keyword.isEmpty {
                            TextField("Find a property", text: $keyword).textFieldStyle(.roundedBorder)
                        }
                        FieldSection(title: "Properties", detail: "On this iPhone")
                        if properties.isEmpty { Text("No matching properties").foregroundStyle(.secondary) }
                        ForEach(properties) { survey in
                            NavigationLink(value: survey.id) {
                                ProjectRow(survey: survey)
                            }.buttonStyle(.plain)
                            .contextMenu {
                                Button("Delete property", systemImage: "trash", role: .destructive) { deleting = survey }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .background(Palette.paper.ignoresSafeArea())
            .foregroundStyle(Palette.ink)
            .navigationBarHidden(true)
            .navigationDestination(for: UUID.self) { id in
                if let initial = vault.model(id) {
                    ProjectScreen(project: vault.binding(initial))
                        .toolbar(.visible, for: .navigationBar)
                } else {
                    ContentUnavailableView("Property unavailable", systemImage: "house")
                }
            }
            .sheet(isPresented: $creating) {
                NewProperty { project in
                    vault.put(project)
                    creating = false
                    path.append(project.id)
                }
            }
            .confirmationDialog("Delete this property and all its local scans and photos?",
                                isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                                titleVisibility: .visible, presenting: deleting) { survey in
                Button("Delete property", role: .destructive) { vault.delete(survey.id) }
                Button("Cancel", role: .cancel) {}
            }
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            if !vault.writeFailures.isEmpty {
                HStack {
                    Text("Changes are in memory only. Check storage before closing.")
                    Spacer()
                    Button("Retry") { vault.retry() }.fontWeight(.bold)
                }.font(.footnote).padding(12).background(Color.orange.opacity(0.18))
            }
        }
        .alert("Check this project", isPresented: Binding(get: { vault.message != nil }, set: { if !$0 { vault.message = nil } })) {
            Button("OK") { vault.message = nil }
        } message: { Text(vault.message ?? "") }
    }

    private var welcome: some View {
        VStack(alignment: .leading, spacing: 18) {
            VStack(alignment: .leading, spacing: 22) {
                Image(systemName: "viewfinder").font(.system(size: 34, weight: .medium))
                    .foregroundStyle(Palette.mint)
                Text("Walk through.\nBring back a plan.")
                    .font(.system(size: 32, weight: .bold, design: .rounded)).tracking(-0.8)
                    .fixedSize(horizontal: false, vertical: true)
                Text("Scan one floor at a time. Save photos to the room you choose, then review the plan and inspection together.")
                    .foregroundStyle(.white.opacity(0.84))
                    .fixedSize(horizontal: false, vertical: true)
            }
            .padding(24).frame(maxWidth: .infinity, alignment: .leading)
            .foregroundStyle(.white).background(Palette.ink, in: RoundedRectangle(cornerRadius: 24))
            Button { creating = true } label: { Label("New property", systemImage: "plus") }
                .buttonStyle(SolidAction())
            FieldSection(title: "Try it first")
            Button { openExample() } label: {
                HStack(spacing: 14) {
                    if let sample = Survey.example().levels.first?.scan { FloorMiniature(scan: sample) }
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Practice apartment").font(.headline)
                        Text("Explore a sample plan and checklist without using the camera.")
                            .font(.subheadline).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.footnote.bold())
                }.fieldCard()
            }.buttonStyle(.plain)
            Label("Projects are stored locally. Share only the files you choose.", systemImage: "lock")
                .font(.footnote).foregroundStyle(.secondary).padding(.horizontal, 4)
        }
    }

    private func openExample() {
        if let existing = vault.surveys.first(where: { $0.isDemo }) { path.append(existing.id); return }
        let example = Survey.example()
        vault.put(example)
        path.append(example.id)
    }
}

private struct ProjectRow: View {
    let survey: Survey
    var body: some View {
        HStack(spacing: 14) {
            if let scan = survey.levels.compactMap(\.scan).first {
                FloorMiniature(scan: scan)
            } else {
                Image(systemName: "house").font(.title2).foregroundStyle(Palette.teal)
                    .frame(width: 64, height: 70).background(Palette.paper, in: RoundedRectangle(cornerRadius: 14))
            }
            VStack(alignment: .leading, spacing: 6) {
                Text(survey.address).font(.headline).lineLimit(2)
                Text(survey.isDemo ? "Practice only" : survey.updatedAt.formatted(date: .abbreviated, time: .shortened))
                    .font(.footnote).foregroundStyle(.secondary)
                Text("\(survey.planLevelCount)/\(survey.levels.count) floors scanned · \(survey.photoCount) photos")
                    .font(.footnote.weight(.medium)).foregroundStyle(Palette.teal)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(.caption.bold()).foregroundStyle(.secondary)
        }.fieldCard(padding: 14)
    }
}
