import Foundation

/// Bounded samples for review. Nothing about a room's condition can be concluded
/// from the presence or absence of one of these frames.
enum ClipTimes {
    static let maxDuration: Double = 30 * 60
    static let maxBytes = 512 * 1024 * 1024
    static let maxSamples = 12

    /// Use bin centres to avoid seeking to a movie's final, non-decodable endpoint.
    static func samples(seconds: Double) -> [Double] {
        guard seconds.isFinite, seconds > 0, seconds <= maxDuration else { return [] }
        let n = min(maxSamples, max(1, Int(ceil(seconds / 2))))
        return (0..<n).map { (Double($0) + 0.5) * seconds / Double(n) }
    }

    /// The decoder can return a different frame for a seek, especially for a
    /// variable-rate phone recording. Use the returned timestamp as the identity.
    static func milliseconds(actual seconds: Double) -> Int? {
        guard seconds.isFinite, seconds >= 0, seconds <= maxDuration else { return nil }
        return Int((seconds * 1_000).rounded())
    }

    static func label(milliseconds: Int) -> String {
        let tenths = max(0, milliseconds) / 100
        return String(format: "%02d:%02d.%d", tenths / 600, (tenths / 10) % 60, tenths % 10)
    }

    /// Mean local edge contrast. Only used to reorder the same thumbnails on
    /// request, never to discard images or decide whether a defect is present.
    static func contrast(_ gray: [UInt8], width: Int) -> Double {
        guard width > 1, gray.count / width >= 2, gray.count % width == 0 else { return 0 }
        var sum = 0.0
        for i in width..<gray.count where i % width != 0 {
            let p = Int(gray[i])
            sum += Double(abs(p - Int(gray[i - 1])) + abs(p - Int(gray[i - width])))
        }
        return sum / Double((width - 1) * (gray.count / width - 1))
    }
}
