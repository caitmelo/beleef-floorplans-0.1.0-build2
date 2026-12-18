import SwiftUI

/// One existing level per viewer. All actions mutate only the review status or a user
/// label, so changing an answer never rewrites the measured endpoints.
struct LevelPlanView: View {
    @Binding var scan: FieldScan
    let rooms: [SurveyRoom]

    @State private var mode = DisplayMode.plan
    @State private var selected: UUID?
    @State private var placingRoom: UUID?
    @State private var reset = 0
    @State private var showingSegments = false

    private enum DisplayMode: String, CaseIterable {
        case plan = "2D plan"
        case model = "3D model"
    }

    private var hasDrawing: Bool {
        scan.segments.contains(where: \.appearsOnDrawing)
    }
    private var selectedIndex: Int? {
        guard let selected else { return nil }
        return scan.segments.firstIndex { $0.id == selected }
    }
    private var activeRoom: SurveyRoom? { rooms.first { $0.id == placingRoom } }
    private var candidates: [UUID] {
        scan.visible.filter { $0.kind != .wall && $0.review == .pending }.map(\.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                Picker("Drawing", selection: $mode) {
                    ForEach(DisplayMode.allCases, id: \.rawValue) { style in
                        Text(style.rawValue).tag(style)
                    }
                }
                .pickerStyle(.segmented)
                Button {
                    reset += 1
                } label: {
                    Image(systemName: "arrow.up.left.and.arrow.down.right")
                        .frame(width: 44, height: 44)
                        .background(.white, in: Circle())
                }
                .accessibilityLabel("Reset view")
            }
            .onChange(of: mode) { _, _ in
                selected = nil
                placingRoom = nil
            }

            if let room = activeRoom {
                HStack {
                    Text("Tap inside \(room.name) to place its name.")
                        .font(.subheadline.weight(.semibold))
                    Spacer(minLength: 8)
                    Button("Cancel") { placingRoom = nil }
                        .frame(minHeight: 44)
                }
                .padding(.horizontal, 12)
                .background(Palette.mint, in: RoundedRectangle(cornerRadius: 12))
            }
            canvas
                .frame(maxWidth: .infinity)
                .frame(height: 350)
                .clipShape(RoundedRectangle(cornerRadius: 18))
                .overlay(RoundedRectangle(cornerRadius: 18).stroke(Palette.ink.opacity(0.1), lineWidth: 1))

            if mode == .plan {
                if let i = selectedIndex {
                    detail(scan.segments[i], number: i + 1)
                }
                if hasDrawing {
                    Text("Tap a line for its length. Pinch to zoom.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
            } else if hasDrawing {
                Text("Drag to orbit. Pinch to zoom. The model shows measured surfaces. Teal panels mark confirmed features on the walls.")
                    .font(.footnote).foregroundStyle(.secondary)
            }

            controls
            if mode == .plan, activeRoom == nil, !candidates.isEmpty {
                let count = candidates.count
                Text("\(count) proposed \(count == 1 ? "feature stays" : "features stay") off the drawing until confirmed.")
                    .font(.footnote).foregroundStyle(Palette.amber)
                if candidates.contains(where: { $0 != selected }) {
                    Button {
                        let list = candidates
                        guard !list.isEmpty else { return }
                        let previous = list.firstIndex(where: { $0 == selected }) ?? -1
                        selected = list[(previous + 1) % list.count]
                        reset += 1
                    } label: {
                        Label(selected == nil ? "Check proposed features" : "Show next feature",
                              systemImage: "scope").frame(minHeight: 44)
                    }
                }
            }
            if hasDrawing {
                legend
            }
        }
        .tint(Palette.teal)
        .onChange(of: scan.id) { _, _ in
            selected = nil
            placingRoom = nil
            reset += 1
            showingSegments = false
            mode = .plan
        }
        .sheet(isPresented: $showingSegments) {
            SegmentBrowser(scan: scan) { id in
                showingSegments = false
                placingRoom = nil
                selected = id
                reset += 1
            }
        }
    }

    @ViewBuilder private var canvas: some View {
        if !hasDrawing && selectedIndex == nil {
            ContentUnavailableView("No visible surfaces", systemImage: "square.dashed",
                description: Text(scan.segments.isEmpty ? "Take another scan of this floor." : "Open Segments to review the saved readings."))
                .background(.white)
        } else if mode == .model {
            PlanOrbit(scan: scan, reset: reset)
        } else {
            PlanViewport(scan: scan, rooms: rooms, selected: selected, reset: reset) { hit, position in
                if let room = activeRoom {
                    guard let position else { return }
                    scan.roomAnchors[room.id] = position
                    placingRoom = nil
                } else {
                    selected = hit
                }
            }
        }
    }

    @ViewBuilder private var controls: some View {
        if mode == .plan {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { planActions }.fixedSize(horizontal: true, vertical: false)
                VStack(alignment: .leading, spacing: 8) { planActions }
            }
            .buttonStyle(.bordered)
            .controlSize(.large)
        } else if !candidates.isEmpty {
            Button("Review in 2D") { mode = .plan }.buttonStyle(.bordered)
        }
    }

    @ViewBuilder private var planActions: some View {
        Button {
            showingSegments = true
        } label: {
            Label("Segments", systemImage: "list.bullet")
        }
        .disabled(scan.segments.isEmpty)
        if !rooms.isEmpty && hasDrawing {
            Menu {
                ForEach(rooms) { room in
                    Button {
                        selected = nil
                        placingRoom = room.id
                        reset += 1
                    } label: {
                        Label(room.name, systemImage: scan.roomAnchors[room.id] == nil ? "mappin" : "pencil")
                    }
                }
                if rooms.contains(where: { scan.roomAnchors[$0.id] != nil }) {
                    Menu("Remove a label") {
                        ForEach(rooms.filter { scan.roomAnchors[$0.id] != nil }) { room in
                            Button(room.name, role: .destructive) {
                                placingRoom = nil
                                scan.roomAnchors[room.id] = nil
                            }
                        }
                    }
                }
            } label: {
                Label("Place name", systemImage: "mappin")
            }
        }
    }

    private var legend: some View {
        VStack(alignment: .leading, spacing: 5) {
            Text("Lengths are scan estimates in metres. Confirming a surface records its presence only.")
            if scan.visible.contains(where: { $0.kind == .wall && $0.hasWeakReading }) {
                Label("Amber walls need a closer check.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Palette.amber)
            }
            if mode == .plan && scan.visible.contains(where: { $0.kind != .wall && $0.review == .confirmed }) {
                Text("Teal features use dots for doors, double lines for windows and dashes for openings.")
            }
            if mode == .plan && !scan.roomAnchors.isEmpty {
                Text("A small teal dot marks a name that will not fit.")
            }
        }
        .foregroundStyle(.secondary)
        .font(.footnote)
    }

    private func detail(_ segment: Segment, number: Int) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("S\(number)  ·  \(segment.kind.rawValue.capitalized)")
                    .font(.headline)
                Spacer()
                Button {
                    selected = nil
                } label: {
                    Image(systemName: "xmark.circle.fill").font(.title3)
                        .frame(width: 44, height: 44)
                }
                .accessibilityLabel("Close segment")
            }
            Text(String(format: "%.2f m long  ×  %.2f m high", segment.length, segment.height))
                .font(.title3.weight(.semibold)).monospacedDigit()
            Text("Scan confidence: \(segment.confidence.rawValue)  ·  \(segment.review.rawValue.capitalized)")
                .font(.footnote).foregroundStyle(.secondary)
            if !segment.appearsOnDrawing && segment.kind != .wall {
                Text("The blue dashed line is a preview. It will stay off the exported drawing until confirmed.")
                    .font(.footnote).foregroundStyle(Palette.amber)
            }
            if segment.review == .excluded && segment.kind == .wall {
                Text("Blue dashes preview an excluded wall. Restore it to show the unchecked reading on the drawing.")
                    .font(.footnote)
            }
            VStack(alignment: .leading, spacing: 4) {
                if segment.review != .confirmed {
                    reviewButton("Confirm \(segment.kind.rawValue)", icon: "checkmark.circle", id: segment.id, answer: .confirmed)
                }
                if segment.review != .pending {
                    reviewButton(segment.review == .excluded ? "Restore for review" : "Mark unsure",
                                 icon: "arrow.uturn.backward", id: segment.id, answer: .pending)
                }
                if segment.review != .excluded {
                    reviewButton("Exclude from plan", icon: "eye.slash", id: segment.id, answer: .excluded)
                }
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(.white, in: RoundedRectangle(cornerRadius: 16))
    }

    private func reviewButton(_ title: String, icon: String, id: UUID, answer: SegmentReview) -> some View {
        Button {
            guard let i = scan.segments.firstIndex(where: { $0.id == id }), scan.segments[i].isUsable else { return }
            scan.segments[i].review = answer
            reset += 1
        } label: {
            Label(title, systemImage: icon)
                .font(.subheadline.weight(.semibold))
                .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        }
        .buttonStyle(.borderless)
    }
}

private struct SegmentBrowser: View {
    let scan: FieldScan
    let choose: (UUID) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var filter = Filter.all

    private enum Filter: String, CaseIterable {
        case all = "All"
        case proposed = "Features"
        case excluded = "Excluded"
    }

    private var indices: [Int] {
        scan.segments.indices.filter { i in
            let s = scan.segments[i]
            switch filter {
            case .all: return true
            case .proposed: return s.kind != .wall && s.review == .pending
            case .excluded: return s.review == .excluded
            }
        }
    }

    var body: some View {
        NavigationStack {
            List {
                Picker("Filter", selection: $filter) {
                    ForEach(Filter.allCases, id: \.rawValue) { option in Text(option.rawValue).tag(option) }
                }.pickerStyle(.segmented)
                if indices.isEmpty {
                    Text("Nothing here to review.").foregroundStyle(.secondary)
                }
                ForEach(indices, id: \.self) { i in
                    let s = scan.segments[i]
                    Button {
                        choose(s.id)
                    } label: {
                        HStack(spacing: 12) {
                            VStack(alignment: .leading, spacing: 4) {
                                Text("S\(i + 1)  ·  \(s.kind.rawValue.capitalized)")
                                    .font(.headline).foregroundStyle(Palette.ink)
                                Text(s.isUsable ? s.review.rawValue.capitalized : "Invalid reading")
                                    .font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            if s.isUsable {
                                Text(String(format: "%.2f m", s.length)).monospacedDigit()
                                Image(systemName: "chevron.right").font(.caption)
                            }
                        }
                    }
                    .disabled(!s.isUsable)
                }
            }
            .navigationTitle("Segments")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } }
            }
        }
    }
}
