import SwiftUI
import AVFoundation
import PhotosUI
import UIKit
import Vision

/// This camera is only available from the report. During a scan, capture owns the camera.
struct InspectionMedia: View {
    let save: (Data) -> Bool
    @State private var picked: PhotosPickerItem?
    @State private var working = false
    @State private var showCamera = false
    @State private var error: String?

    init(save: @escaping (Data) -> Bool) { self.save = save }

    var body: some View {
        HStack(spacing: 12) {
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button(action: openCamera) {
                    Label("Camera", systemImage: "camera")
                        .frame(maxWidth: .infinity, minHeight: 32)
                }
            }
            PhotosPicker(selection: $picked, matching: .images) {
                Label("Photos", systemImage: "photo.on.rectangle")
                    .frame(maxWidth: .infinity, minHeight: 32)
            }
            if working { ProgressView() }
        }
        .buttonStyle(.bordered)
        .font(.subheadline.weight(.semibold))
        .disabled(working)
        .onChange(of: picked) { _, selection in
            guard let selection else { return }
            working = true
            Task { @MainActor in
                defer { picked = nil; working = false }
                do {
                    let data = try await selection.loadTransferable(type: Data.self)
                    guard let data, !data.isEmpty else {
                        error = "This image could not be opened. Try another photo."
                        return
                    }
                    attach(data)
                } catch {
                    self.error = "Could not load this image. Check that it is available on your phone."
                }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            InspectionCamera { result in
                showCamera = false
                switch result {
                case .cancelled: break
                case .failed: error = "The camera did not return a usable photo. Try again."
                case .image(let data): attach(data)
                }
            }
            .ignoresSafeArea()
        }
        .alert("Photo not added", isPresented: Binding(
            get: { error != nil }, set: { if !$0 { error = nil } }
        )) {
            Button("OK", role: .cancel) {}
        } message: { Text(error ?? "") }
    }

    private func attach(_ data: Data) {
        if !save(data) {
            error = "This photo could not be saved. Check free space and try again."
        }
    }

    private func openCamera() {
        working = true
        Task { @MainActor in
            let granted = await AVCaptureDevice.requestAccess(for: .video)
            working = false
            guard granted else {
                error = "Allow camera access in Settings, or select a photo from Photos."
                return
            }
            showCamera = true
        }
    }
}

private struct InspectionCamera: UIViewControllerRepresentable {
    enum Result {
        case image(Data), cancelled, failed
    }

    let complete: (Result) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(complete) }

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    final class Coordinator: NSObject, UINavigationControllerDelegate, UIImagePickerControllerDelegate {
        let complete: (Result) -> Void
        init(_ complete: @escaping (Result) -> Void) { self.complete = complete }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            complete(.cancelled)
        }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            guard let image = info[.originalImage] as? UIImage,
                  let data = image.jpegData(compressionQuality: 0.95) else {
                complete(.failed)
                return
            }
            complete(.image(data))
        }
    }
}

/// Text suggestions stay local in the preview until the inspector reviews and appends one.
enum LabelReader {
    static func suggestions(in data: Data) async throws -> [String] {
        try await Task.detached(priority: .userInitiated) {
            let request = VNRecognizeTextRequest()
            request.recognitionLevel = .accurate
            // Model and serial numbers should not be dictionary-corrected.
            request.usesLanguageCorrection = false
            try VNImageRequestHandler(data: data, options: [:]).perform([request])
            var seen = Set<String>()
            var lines: [String] = []
            for observation in request.results ?? [] {
                guard let candidate = observation.topCandidates(1).first else { continue }
                let line = candidate.string.trimmingCharacters(in: .whitespacesAndNewlines)
                if !line.isEmpty, seen.insert(line).inserted { lines.append(line) }
            }
            return Array(lines.prefix(30))
        }.value
    }
}
