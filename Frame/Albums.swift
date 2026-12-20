import Photos
import SwiftUI

enum Clip: Equatable {
    case upload(URL)
    case photo(PHAsset)
    case network(NetworkMovie)
}

enum Albums {
    static var authorized: Bool {
        let status = PHPhotoLibrary.authorizationStatus(for: .readWrite)
        return status == .authorized || status == .limited
    }

    static let accessMessage = "Allow Video Frame to access Photos in Apple TV Settings."

    static func videos(in album: PHAssetCollection) -> PHFetchResult<PHAsset> {
        let options = PHFetchOptions()
        options.predicate = NSPredicate(format: "mediaType == %d", PHAssetMediaType.video.rawValue)
        return PHAsset.fetchAssets(in: album, options: options)
    }

    static func choices() -> [PHAssetCollection] {
        let result = PHAssetCollection.fetchAssetCollections(with: .album, subtype: .any, options: nil)
        return (0..<result.count).map { result.object(at: $0) }
            .filter { videos(in: $0).count > 0 }
            .sorted { ($0.localizedTitle ?? "").localizedStandardCompare($1.localizedTitle ?? "") == .orderedAscending }
    }
}

struct AlbumPicker: View {
    @ObservedObject var model: GalleryModel
    @Environment(\.dismiss) var dismiss
    @State private var albums: [PHAssetCollection] = []
    @State private var message = "Looking for video albums…"

    var body: some View {
        VStack {
            Text("Choose a Photos album").font(.title2.bold())
            List {
                if albums.isEmpty {
                    Text(message)
                }
                ForEach(albums, id: \.localIdentifier) { album in
                    Button {
                        model.select(album.localIdentifier)
                        dismiss()
                    } label: {
                        HStack {
                            Text(album.localizedTitle ?? "Untitled album")
                            Spacer()
                            if model.albumID == album.localIdentifier {
                                Image(systemName: "checkmark")
                            }
                        }
                    }
                }
                Button("Cancel") { dismiss() }
            }
        }
        .pickerPanel(width: 1050)
        .task {
            if PHPhotoLibrary.authorizationStatus(for: .readWrite) == .notDetermined {
                _ = await PHPhotoLibrary.requestAuthorization(for: .readWrite)
            }
            guard Albums.authorized else {
                message = Albums.accessMessage
                return
            }
            albums = await Task.detached { Albums.choices() }.value
            message = "No video albums found. Turn on iCloud Photos for the default TV profile and add videos to an album in Photos."
        }
    }
}
