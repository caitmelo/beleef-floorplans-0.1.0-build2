import SwiftUI

struct MoveEvidence: View {
    let projectID: UUID
    let sourceID: UUID
    @EnvironmentObject private var vault: SurveyVault
    @Environment(\.dismiss) private var dismiss
    @State private var selected: UUID?
    @State private var destination: UUID?
    @State private var error = false

    private var project: Survey? { vault.model(projectID) }
    private var source: SurveyRoom? { project?.rooms.first { $0.id == sourceID } }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if let source, let project {
                        Text("From " + source.name).font(.headline)
                        ScrollView(.horizontal, showsIndicators: false) {
                            LazyHStack {
                                ForEach(source.allPhotoIDs, id: \.self) { id in
                                    if let photo = vault.photo(id, in: projectID) {
                                        Button { selected = id } label: {
                                            Image(uiImage: photo).resizable().scaledToFill()
                                                .frame(width: 78, height: 78).clipped()
                                                .clipShape(RoundedRectangle(cornerRadius: 10))
                                                .overlay(RoundedRectangle(cornerRadius: 10)
                                                    .stroke(selected == id ? Palette.teal : Color.clear, lineWidth: 4))
                                        }.accessibilityLabel("Preview photo")
                                    }
                                }
                            }.padding(3)
                        }
                        if let selected, let image = vault.photo(selected, in: projectID) {
                            Image(uiImage: image).resizable().scaledToFit()
                                .frame(maxWidth: .infinity, maxHeight: 310)
                            if let item = source.items.first(where: { $0.photoIDs.contains(selected) }) {
                                NoticeLine(message: "This photo will leave " + item.name + ". Its answers and notes stay in place. Review them again.")
                            }
                            Picker("Move to", selection: $destination) {
                                Text("Choose another room").tag(nil as UUID?)
                                ForEach(project.levels) { level in
                                    ForEach(level.rooms.filter { $0.id != sourceID }) { room in
                                        Text(level.name + " · " + room.name).tag(Optional(room.id))
                                    }
                                }
                            }
                            .pickerStyle(.menu)
                            Button("Move to room photos") {
                                guard let destination, var current = vault.model(projectID),
                                      current.movePhoto(selected, from: sourceID, to: destination),
                                      vault.put(current, requireDurable: true) else { error = true; return }
                                dismiss()
                            }.buttonStyle(SolidAction()).disabled(destination == nil)
                        } else { Text("Choose a photo to move.").foregroundStyle(.secondary) }
                    }
                }.padding()
            }
            .background(Palette.paper)
            .navigationTitle("Move a photo")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } } }
            .alert("Photo not moved", isPresented: $error) {
                Button("OK") {}
            } message: { Text("Check available storage and confirm the original photo is still in this room.") }
        }
    }
}
