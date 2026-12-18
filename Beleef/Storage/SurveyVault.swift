import Foundation
import SwiftUI
import ImageIO
import UIKit

/// The UUID is the storage boundary. A repeated address or room name never joins two inspections.
@MainActor
final class SurveyVault: ObservableObject {
    @Published private(set) var surveys: [Survey] = []
    @Published private(set) var writeFailures: Set<UUID> = []
    @Published private(set) var loadNotice: String?
    @Published var message: String?
    private var origins: [UUID: String] = [:]
    private let fm = FileManager.default
    private let cache = NSCache<NSString, UIImage>()
    private let root: URL

    init(root: URL? = nil) {
        self.root = root ?? URL.applicationSupportDirectory.appending(path: "BeleefFresh/v1", directoryHint: .isDirectory)
        cache.totalCostLimit = 36 * 1024 * 1024
        do {
            try fm.createDirectory(at: self.root, withIntermediateDirectories: true)
            let entries = try fm.contentsOfDirectory(at: self.root, includingPropertiesForKeys: nil)
            var failures = 0
            for folder in entries {
                guard let id = UUID(uuidString: folder.lastPathComponent) else { continue }
                let url = folder.appendingPathComponent("survey.json")
                do {
                    let model = try JSONDecoder().decode(Survey.self, from: Data(contentsOf: url))
                    guard model.id == id, model.hasUniqueIDs else { failures += 1; continue }
                    surveys.append(model)
                } catch {
                    failures += 1
                }
            }
            if failures > 0 {
                loadNotice = "\(failures) saved projects could not be opened. Their folders were left intact."
            }
            surveys.sort { $0.updatedAt > $1.updatedAt }
        } catch {
            loadNotice = "Local storage could not be opened. Check available space and unlock this device."
        }
    }

    private func directory(_ id: UUID) -> URL { root.appendingPathComponent(id.uuidString, isDirectory: true) }
    private func save(_ data: Data, name: String, in id: UUID) throws {
        let folder = directory(id)
        try fm.createDirectory(at: folder, withIntermediateDirectories: true)
        try data.write(to: folder.appendingPathComponent(name), options: [.atomic, .completeFileProtectionUnlessOpen])
    }

    func model(_ id: UUID) -> Survey? { surveys.first { $0.id == id } }
    func binding(_ initial: Survey) -> Binding<Survey> {
        Binding(get: { self.model(initial.id) ?? initial },
                set: { [weak self] updated in
                    guard let self, self.model(initial.id) != nil, updated.id == initial.id else { return }
                    self.put(updated)
                })
    }

    @discardableResult
    func put(_ value: Survey, requireDurable: Bool = false) -> Bool {
        var project = value
        project.updatedAt = Date()
        let used = Set(project.rooms.flatMap(\.allPhotoIDs))
        project.photoOrigins = project.photoOrigins.filter { used.contains($0.key) }
        for id in used where origins[id] != nil { project.photoOrigins[id] = origins[id] }
        var written = true
        do {
            try save(try JSONEncoder().encode(project), name: "survey.json", in: project.id)
            if writeFailures.contains(project.id) { writeFailures.remove(project.id) }
        } catch {
            // A capture remains on its review screen for retry. Never switch the active
            // drawing or append a walkthrough still if its reference could not be saved.
            if requireDurable { return false }
            writeFailures.insert(project.id)
            written = false
        }
        if let i = surveys.firstIndex(where: { $0.id == project.id }) {
            surveys[i] = project
        } else {
            surveys.insert(project, at: 0)
        }
        return written
    }

    func retry() {
        for id in Array(writeFailures) {
            if let survey = model(id) { put(survey) }
        }
    }

    func delete(_ id: UUID) {
        do {
            let folder = directory(id)
            if fm.fileExists(atPath: folder.path) { try fm.removeItem(at: folder) }
            surveys.removeAll { $0.id == id }
            writeFailures.remove(id)
            cache.removeAllObjects()
        } catch { message = "Could not delete the project. Try again after checking storage." }
    }

    /// Decode only the first image and re-encode oriented pixels. Never copy EXIF/GPS metadata.
    func savePhoto(_ data: Data, in project: UUID, origin: String) -> UUID? {
        guard model(project) != nil, data.count < 100_000_000,
              let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        let options: [CFString: Any] = [kCGImageSourceCreateThumbnailFromImageAlways: true,
                                       kCGImageSourceCreateThumbnailWithTransform: true,
                                       kCGImageSourceThumbnailMaxPixelSize: 2400]
        guard let cg = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary),
              let jpeg = UIImage(cgImage: cg).jpegData(compressionQuality: 0.90) else { return nil }
        let id = UUID()
        do {
            try save(jpeg, name: id.uuidString + ".jpg", in: project)
            origins[id] = origin
            return id
        } catch { return nil }
    }

    func photo(_ id: UUID, in project: UUID) -> UIImage? {
        let url = directory(project).appendingPathComponent(id.uuidString + ".jpg")
        let key = url.path as NSString
        guard fm.isReadableFile(atPath: url.path) else { cache.removeObject(forKey: key); return nil }
        if let image = cache.object(forKey: key) { return image }
        guard let image = UIImage(contentsOfFile: url.path) else { return nil }
        cache.setObject(image, forKey: key, cost: Int(image.size.width * image.size.height * 4))
        return image
    }

    func walkPhoto(_ bytes: Data, room: UUID, level: UUID, project: UUID) -> Bool {
        attachRoomPhoto(bytes, room: room, level: level, project: project, origin: "Walkthrough") != nil
    }

    func attachRoomPhoto(_ bytes: Data, room: UUID, level: UUID, project: UUID, origin: String) -> UUID? {
        guard var updated = model(project),
              let l = updated.levels.firstIndex(where: { $0.id == level }),
              let r = updated.levels[l].rooms.firstIndex(where: { $0.id == room }),
              let id = savePhoto(bytes, in: project, origin: origin) else { return nil }
        updated.levels[l].rooms[r].photoIDs.append(id)
        guard put(updated, requireDurable: true) else {
            try? fm.removeItem(at: directory(project).appendingPathComponent(id.uuidString + ".jpg"))
            origins[id] = nil
            return nil
        }
        return id
    }

    func exportPhoto(_ id: UUID, in project: UUID) -> UIImage? {
        UIImage(contentsOfFile: directory(project).appendingPathComponent(id.uuidString + ".jpg").path)
    }

    func record(_ scan: FieldScan, raw: Data?, level: UUID, project: UUID) -> Bool {
        guard var updated = model(project), let i = updated.levels.firstIndex(where: { $0.id == level }),
              scan.visible.contains(where: { $0.kind == .wall }) else {
            message = "No usable wall or matching floor. Your earlier drawing was kept."
            return false
        }
        if let raw {
            do { try save(raw, name: "original-" + scan.id.uuidString + ".json", in: project) }
            catch {
                message = "The original capture could not be stored. Check storage before continuing."
                return false
            }
        }
        updated.levels[i].replaceScan(scan)
        guard put(updated, requireDurable: true) else {
            if raw == nil { message = "Could not save this floor. Your previous drawing was kept." }
            return false
        }
        return true
    }
}
