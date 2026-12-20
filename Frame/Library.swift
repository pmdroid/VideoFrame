import AVFoundation
import Foundation

struct Library {
    let folder: URL
    static let formats = ["mov", "mp4", "m4v"]

    var files: [URL] {
        let entries = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
        return (entries ?? []).filter { !$0.lastPathComponent.hasPrefix("incoming-") && Self.formats.contains($0.pathExtension) }.sorted { $0.lastPathComponent < $1.lastPathComponent }
    }

    static func fadeDuration(_ seconds: Double) -> Double {
        min(0.8, max(0, seconds / 3))
    }

    static func next<T: Equatable>(in clips: [T], after current: T?, shuffle: Bool) -> T? {
        guard let current, let index = clips.firstIndex(of: current) else { return clips.first }
        if shuffle && clips.count > 1 {
            return clips.filter { $0 != current }.randomElement()
        }
        return clips[(index + 1) % clips.count]
    }

    func prepare() throws {
        let manager = FileManager.default
        try manager.createDirectory(at: folder, withIntermediateDirectories: true)
        for url in try manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) where url.lastPathComponent.hasPrefix("incoming-") {
            try? manager.removeItem(at: url)
        }
    }

    func fits(_ bytes: Int) -> Bool {
        let used = files.reduce(0) { $0 + ((try? $1.resourceValues(forKeys: [.fileSizeKey]).fileSize) ?? 0) }
        let free = try? folder.resourceValues(forKeys: [.volumeAvailableCapacityKey]).volumeAvailableCapacity
        return used + bytes <= 8 << 30 && (free ?? 0) > bytes + (256 << 20)
    }

    static func videoOnly(_ asset: AVAsset) async throws -> AVComposition {
        let composition = AVMutableComposition()
        guard let source = try await asset.loadTracks(withMediaType: .video).first,
              let video = composition.addMutableTrack(withMediaType: .video, preferredTrackID: kCMPersistentTrackID_Invalid)
        else { throw CocoaError(.fileReadCorruptFile) }
        let (range, transform) = try await source.load(.timeRange, .preferredTransform)
        try video.insertTimeRange(range, of: source, at: .zero)
        video.preferredTransform = transform
        return composition
    }

    static func playable(_ url: URL) async -> Bool {
        let asset = AVURLAsset(url: url)
        do {
            guard try await asset.load(.isPlayable), try await asset.load(.duration).seconds.isFinite else { return false }
            return try await !asset.loadTracks(withMediaType: .video).isEmpty
        } catch {
            return false
        }
    }
}
