import AVFoundation
import CoreTransferable
import Foundation
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum ClipError: Error {
    case transfer, tooLarge, copy, track, invalidDuration, tooLong, noFrames

    var message: String {
        switch self {
        case .transfer:
            return "Photos couldn’t supply the movie. Check it plays on this device or choose another video."
        case .tooLarge:
            return "This file exceeds 512 MB. Trim a shorter section in Photos and try again."
        case .copy:
            return "The temporary copy failed. Check free storage and try again."
        case .track:
            return "The movie was copied, but its video track couldn’t be opened. Try a different clip."
        case .invalidDuration:
            return "The movie opened, but its duration isn’t available. Try a trimmed copy."
        case .tooLong:
            return "Choose a video up to 30 minutes long. You can trim it in Photos."
        case .noFrames:
            return "The video opened, but no stills could be decoded. Try a shorter clip or add photos directly."
        }
    }
}

/// Photos' file URL expires at the end of the transfer closure. Keep a private
/// file through all seeks and remove it even if a cancelled transfer arrives late.
private final class LocalClip: Transferable {
    let url: URL
    private init(url: URL) { self.url = url }
    deinit { try? FileManager.default.removeItem(at: url) }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .movie) { received in
            try Task.checkCancellation()
            let input = received.file
            let bytes = try input.resourceValues(forKeys: [.fileSizeKey]).fileSize
            guard let bytes, bytes > 0 else { throw ClipError.transfer }
            guard bytes <= ClipTimes.maxBytes else { throw ClipError.tooLarge }
            let ext = input.pathExtension.isEmpty ? "mov" : input.pathExtension
            let output = FileManager.default.temporaryDirectory
                .appendingPathComponent("BeleefClip-" + UUID().uuidString)
                .appendingPathExtension(ext)
            do {
                try FileManager.default.copyItem(at: input, to: output)
                try FileManager.default.setAttributes([.protectionKey: FileProtectionType.complete], ofItemAtPath: output.path)
                return LocalClip(url: output)
            } catch {
                try? FileManager.default.removeItem(at: output)
                throw ClipError.copy
            }
        }
    }
}

struct ClipStill: Identifiable, Sendable {
    let id: Int // Actual movie time in milliseconds
    let actualTime: Double
    let jpeg: Data
    let detail: Double
    var time: String { ClipTimes.label(milliseconds: id) }
}

enum ClipStep: Sendable {
    case copying, opening, sampling(Int, Int)

    var title: String {
        switch self {
        case .copying: return "Getting the video from Photos…"
        case .opening: return "Checking the video track…"
        case let .sampling(n, total): return "Reading still \(n) of \(total)…"
        }
    }
}

enum ClipReader {
    /// No captioning, room detection, or changes to report answers are performed here.
    static func read(_ item: PhotosPickerItem, update: @escaping @MainActor @Sendable (ClipStep) -> Void)
        async throws -> (stills: [ClipStill], attempts: Int) {
        let clip: LocalClip
        do {
            guard let value = try await item.loadTransferable(type: LocalClip.self) else { throw ClipError.transfer }
            clip = value
        } catch let error as ClipError {
            throw error
        } catch {
            throw ClipError.transfer
        }
        // Keep ownership while the asset is being read asynchronously.
        defer { withExtendedLifetime(clip) {} }
        return try await decode(url: clip.url, update: update)
    }

    /// File-based entry point shared by the Photos workflow and native tests.
    /// The caller retains ownership of the URL throughout the decode.
    static func decode(url: URL, update: @escaping @MainActor @Sendable (ClipStep) -> Void)
        async throws -> (stills: [ClipStill], attempts: Int) {
        try Task.checkCancellation()
        await update(.opening)
        let asset = AVURLAsset(url: url)
        let duration: CMTime
        let video: AVAssetTrack
        do {
            let videoTracks = try await asset.loadTracks(withMediaType: .video)
            guard let first = videoTracks.first else { throw ClipError.track }
            video = first
        } catch {
            throw ClipError.track
        }
        do {
            duration = try await asset.load(.duration)
        } catch {
            throw ClipError.invalidDuration
        }
        try Task.checkCancellation()
        let seconds = duration.seconds
        guard seconds.isFinite, seconds > 0 else { throw ClipError.invalidDuration }
        guard seconds <= ClipTimes.maxDuration else { throw ClipError.tooLong }
        let times = ClipTimes.samples(seconds: seconds)
        let decoder = AVAssetImageGenerator(asset: asset)
        decoder.appliesPreferredTrackTransform = true
        // Applying a rotation may swap width and height. A square bound on
        // the longer side avoids upscaling small clips or cropping portraits.
        var limit: CGFloat = 1440
        if let native = try? await video.load(.naturalSize) {
            let longest = max(native.width, native.height)
            if longest.isFinite, longest >= 1 { limit = min(limit, longest) }
        }
        decoder.maximumSize = CGSize(width: limit, height: limit)
        var stills = [ClipStill]()
        var used = Set<Int>()
        for (index, seconds) in times.enumerated() {
            try Task.checkCancellation()
            await update(.sampling(index + 1, times.count))
            let time = CMTime(seconds: seconds, preferredTimescale: 60_000)
            // Allow nearby frames on variable-rate recordings. A decoder may
            // return the same frame twice, so show each actual time only once.
            let tolerance = CMTime(seconds: 0.25, preferredTimescale: 600)
            decoder.requestedTimeToleranceBefore = tolerance
            decoder.requestedTimeToleranceAfter = tolerance
            let result: (image: CGImage, actualTime: CMTime)
            do {
                result = try await decoder.image(at: time)
            } catch {
                try Task.checkCancellation()
                decoder.requestedTimeToleranceBefore = .positiveInfinity
                decoder.requestedTimeToleranceAfter = .positiveInfinity
                guard let retry = try? await decoder.image(at: time) else { continue }
                result = retry
            }
            try Task.checkCancellation()
            guard let stamp = ClipTimes.milliseconds(actual: result.actualTime.seconds),
                  !used.contains(stamp),
                  let jpeg = autoreleasepool(invoking: { UIImage(cgImage: result.image).jpegData(compressionQuality: 0.91) })
            else { continue }
            used.insert(stamp)
            stills.append(ClipStill(id: stamp, actualTime: result.actualTime.seconds, jpeg: jpeg, detail: contrast(of: result.image)))
        }
        try Task.checkCancellation()
        guard !stills.isEmpty else { throw ClipError.noFrames }
        return (stills.sorted { $0.id < $1.id }, times.count)
    }

    private static func contrast(of image: CGImage) -> Double {
        let side = 96
        var values = [UInt8](repeating: 0, count: side * side)
        values.withUnsafeMutableBytes { storage in
            guard let context = CGContext(data: storage.baseAddress, width: side, height: side,
                                          bitsPerComponent: 8, bytesPerRow: side,
                                          space: CGColorSpaceCreateDeviceGray(),
                                          bitmapInfo: CGImageAlphaInfo.none.rawValue) else { return }
            context.interpolationQuality = .medium
            context.draw(image, in: CGRect(x: 0, y: 0, width: CGFloat(side), height: CGFloat(side)))
        }
        return ClipTimes.contrast(values, width: side)
    }
}
