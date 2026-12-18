import SwiftUI

struct NewProperty: View {
    let create: (Survey) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var floors = 1
    @State private var initialRooms: [SurveyRoom] = []

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    TextField("Address or project name", text: $address).textContentType(.fullStreetAddress)
                    Stepper("Floors to scan: \(floors)", value: $floors, in: 1...20)
                } header: { Text("Property") } footer: {
                    Text("Unsure? Start with one. You can add floors later. The scanner cannot create extra floors.")
                }
                Section {
                    RoomChoices(rooms: $initialRooms)
                } header: { Text("Ground floor rooms") }
                footer: {
                    Text("Choose only rooms you know are here. Each gets its own inspection checklist. You can edit this list later.")
                }
            }
            .safeAreaInset(edge: .bottom) {
                Button("Create property") {
                    var levels = (0..<floors).map { SurveyLevel(name: FieldInput.defaultLevel($0)) }
                    levels[0].rooms = initialRooms
                    create(Survey(address: FieldInput.clean(address), levels: levels))
                }
                .buttonStyle(SolidAction()).disabled(FieldInput.clean(address).isEmpty).padding().background(.bar)
            }
            .navigationTitle("New property")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .scrollDismissesKeyboard(.interactively)
        }
    }
}

private struct RoomChoices: View {
    @Binding var rooms: [SurveyRoom]

    var body: some View {
        if !rooms.isEmpty {
            ForEach(rooms) { room in
                HStack {
                    Text(room.name).font(.body.weight(.medium))
                    Spacer()
                    Button {
                        rooms.removeAll { $0.id == room.id }
                    } label: {
                        Image(systemName: "minus.circle").frame(width: 44, height: 44)
                    }
                    .buttonStyle(.borderless).accessibilityLabel("Remove " + room.name)
                }
            }
        }
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 124), spacing: 8)], spacing: 8) {
            ForEach(RoomTemplate.allCases) { template in
                Button {
                    let proposed = FieldInput.unique(template.rawValue, among: rooms.map(\.name))
                    rooms.append(template.makeRoom(named: proposed))
                } label: {
                    Label(template.rawValue, systemImage: template.symbol)
                        .font(.subheadline.weight(.medium))
                        .frame(maxWidth: .infinity, minHeight: 46, alignment: .leading)
                        .padding(.horizontal, 9)
                        .background(Palette.mint.opacity(0.62), in: RoundedRectangle(cornerRadius: 12))
                }
                .buttonStyle(.plain).foregroundStyle(Palette.teal)
            }
        }
        .padding(.vertical, 5)
    }
}

struct AddRooms: View {
    @Binding var level: SurveyLevel
    @Environment(\.dismiss) private var dismiss
    @State private var additions: [SurveyRoom] = []

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    RoomChoices(rooms: $additions)
                } header: { Text(level.name) }
                footer: { Text("Tap a room type again to add another. Rename rooms in Room details.") }
            }
            .navigationTitle("Add rooms")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Add \(additions.count)") {
                        var list = level.rooms
                        for var room in additions {
                            let base = RoomTemplate.allCases.first {
                                $0.rawValue == room.name || room.name.hasPrefix($0.rawValue + " ")
                            }?.rawValue ?? room.name
                            room.name = FieldInput.unique(base, among: list.map(\.name))
                            list.append(room)
                        }
                        level.rooms = list
                        dismiss()
                    }.disabled(additions.isEmpty)
                }
            }
        }
    }
}

struct PropertyDetails: View {
    @Binding var project: Survey
    @Environment(\.dismiss) private var dismiss
    @State private var address: String
    @State private var inspector: String
    @State private var water: String
    @State private var notes: String

    init(project: Binding<Survey>) {
        _project = project
        let value = project.wrappedValue
        _address = State(initialValue: value.address)
        _inspector = State(initialValue: value.inspector)
        _water = State(initialValue: value.waterReading)
        _notes = State(initialValue: value.notes)
    }

    var body: some View {
        NavigationStack {
            Form {
                Section("Property") {
                    TextField("Address", text: $address, axis: .vertical)
                    TextField("Inspector name", text: $inspector)
                }
                Section {
                    TextField("Reading, for example 123.45", text: $water).keyboardType(.decimalPad)
                    if !FieldInput.validReading(water) {
                        NoticeLine(message: "Use digits and a decimal point, up to four decimal places.")
                    }
                } header: { Text("Water meter · start of tenancy") }
                footer: { Text("Enter the number you read from the meter. Leave it blank if you haven't checked it.") }
                Section("Inspection notes") {
                    TextField("Access, limitations or other notes", text: $notes, axis: .vertical).lineLimit(3...12)
                }
            }
            .navigationTitle("Property details").navigationBarTitleDisplayMode(.inline)
            .scrollDismissesKeyboard(.interactively)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var updated = project
                        updated.address = FieldInput.clean(address)
                        updated.inspector = FieldInput.clean(inspector)
                        updated.waterReading = FieldInput.clean(water)
                        updated.notes = FieldInput.clean(notes)
                        project = updated
                        dismiss()
                    }.disabled(FieldInput.clean(address).isEmpty || !FieldInput.validReading(water))
                }
            }
        }
    }
}

struct RoomDetails: View {
    @Binding var room: SurveyRoom
    let reservedNames: [String]
    @State private var name: String
    @State private var length: String
    @State private var width: String
    @Environment(\.dismiss) private var dismiss

    init(room: Binding<SurveyRoom>, reservedNames: [String]) {
        _room = room
        self.reservedNames = reservedNames
        _name = State(initialValue: room.wrappedValue.name)
        _length = State(initialValue: room.wrappedValue.measuredLength.map { String(format: "%.2f", $0) } ?? "")
        _width = State(initialValue: room.wrappedValue.measuredWidth.map { String(format: "%.2f", $0) } ?? "")
    }

    private var validSize: Bool {
        (FieldInput.clean(length).isEmpty && FieldInput.clean(width).isEmpty) ||
        (FieldInput.metres(length) != nil && FieldInput.metres(width) != nil)
    }
    private var taken: Bool {
        reservedNames.contains { $0.lowercased() == FieldInput.clean(name).lowercased() }
    }
    var body: some View {
        NavigationStack {
            Form {
                Section("Room name") {
                    TextField("Room name", text: $name)
                    if taken { NoticeLine(message: "A room on this floor already has that name.") }
                }
                Section {
                    LabeledContent("Length (m)") {
                        TextField("Optional", text: $length).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    LabeledContent("Width (m)") {
                        TextField("Optional", text: $width).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                    }
                    if !validSize {
                        NoticeLine(message: "Enter both positive measurements in metres, up to two decimal places. Or clear both.")
                    }
                } header: { Text("Measured by hand") }
                footer: { Text("Use a tape or laser. These labels keep their source and leave the scan geometry unchanged.") }
            }
            .navigationTitle("Room details").navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") {
                        var changed = room
                        changed.name = FieldInput.clean(name)
                        changed.measuredLength = FieldInput.metres(length)
                        changed.measuredWidth = FieldInput.metres(width)
                        room = changed
                        dismiss()
                    }.disabled(!validSize || taken || FieldInput.clean(name).isEmpty)
                }
            }
        }
    }
}
