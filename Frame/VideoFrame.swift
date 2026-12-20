import SwiftUI
import CoreImage.CIFilterBuiltins
import AVFoundation
import Photos

@main
struct VideoFrame: App {
    init() {
        let defaults = UserDefaults.standard
        let previous = defaults.string(forKey: "pictureFrame") ?? ""
        let widths = ["Hairline": PictureFrame.narrow, "Ivory": .narrow, "Walnut": .medium, "Deco": .medium, "Gilt": .wide]
        if let width = widths[previous] {
            defaults.set(width.rawValue, forKey: "pictureFrame")
        }
    }

    var body: some Scene {
        WindowGroup { Gallery() }
    }
}

final class Screen: UIView {
    override class var layerClass: AnyClass { AVPlayerLayer.self }

    var video: AVPlayerLayer { layer as! AVPlayerLayer }
}

final class Dissolve: UIView {
    private var visible: Screen?
    private var pending: Screen?
    private var readiness: NSKeyValueObservation?

    func show(_ player: AVPlayer, duration: Double) {
        readiness = nil
        pending?.removeFromSuperview()
        let next = Screen(frame: bounds)
        next.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        next.video.videoGravity = .resizeAspectFill
        next.video.player = player
        next.alpha = 0
        pending = next
        addSubview(next)
        readiness = next.video.observe(\.isReadyForDisplay, options: [.initial, .new]) { [weak self, weak next] layer, _ in
            guard layer.isReadyForDisplay else { return }
            DispatchQueue.main.async {
                guard let self, let next, self.pending === next else { return }
                self.readiness = nil
                self.pending = nil
                let previous = self.visible
                self.visible = next
                UIView.animate(withDuration: previous == nil ? 0 : duration) {
                    next.alpha = 1
                } completion: { _ in
                    previous?.video.player?.pause()
                    previous?.removeFromSuperview()
                }
            }
        }
    }

    func pause() {
        for case let screen as Screen in subviews { screen.video.player?.pause() }
    }

    func clear() {
        pause()
        readiness = nil
        pending = nil
        visible = nil
        subviews.forEach { $0.removeFromSuperview() }
    }
}

struct Film: UIViewRepresentable {
    let screen: Dissolve

    func makeUIView(context: Context) -> Dissolve {
        screen.clipsToBounds = true
        return screen
    }

    func updateUIView(_ view: Dissolve, context: Context) {}
}

@MainActor
final class GalleryModel: NSObject, ObservableObject, PHPhotoLibraryChangeObserver {
    let library = Library(folder: URL.cachesDirectory.appendingPathComponent("VideoFrame"))
    let screen = Dissolve()
    var player = AVPlayer()
    var boundary: Any?
    var paused = false
    @Published var clips: [Clip] = []
    @Published var current: Clip?
    @Published var albumID = UserDefaults.standard.string(forKey: "albumID")
    @Published var albumTitle = ""
    @Published var networkTitle: String?
    var usingUploads: Bool { albumID == nil && networkTitle == nil }
    @Published var fetching = false
    var photoRequest: PHImageRequestID?
    var albumVideos: PHFetchResult<PHAsset>?
    @Published var receiver: Receiver?
    @Published var status = "" {
        didSet {
            uploadCode = nil
            guard status.hasPrefix("http://") else { return }
            let filter = CIFilter.qrCodeGenerator()
            filter.message = Data(status.utf8)
            if let image = filter.outputImage {
                uploadCode = CIContext().createCGImage(image, from: image.extent)
            }
        }
    }
    private(set) var uploadCode: CGImage?
    @Published var error = ""
    var loading: Task<Void, Never>?
    var observation: NSKeyValueObservation?
    var session = UUID()
    var active = false

    override init() {
        super.init()
        if #unavailable(tvOS 27) {
            try? AVAudioSession.sharedInstance().setCategory(.ambient)
        }
    }

    func activate() {
        guard !active else { return }
        active = true
        do {
            try library.prepare()
        } catch {
            self.error = "Cache unavailable. Check TV storage."
            return
        }
        if networkTitle != nil {
            if !paused { resume() }
        } else {
            refresh()
        }
    }

    func stream(_ folder: String, _ videos: [NetworkMovie]) {
        close()
        if albumVideos != nil {
            PHPhotoLibrary.shared().unregisterChangeObserver(self)
            albumVideos = nil
        }
        networkTitle = folder
        error = ""
        clips = videos.map(Clip.network)
        play(clips.first)
    }

    func select(_ identifier: String?) {
        close()
        networkTitle = nil
        albumID = identifier
        UserDefaults.standard.set(identifier, forKey: "albumID")
        refresh()
    }

    func refresh() {
        error = ""
        if albumVideos != nil {
            PHPhotoLibrary.shared().unregisterChangeObserver(self)
            albumVideos = nil
        }
        if let albumID {
            albumTitle = "Photos"
            clips = []
            if !Albums.authorized {
                error = Albums.accessMessage
            } else {
                PHPhotoLibrary.shared().register(self)
                if let album = PHAssetCollection.fetchAssetCollections(withLocalIdentifiers: [albumID], options: nil).firstObject {
                    albumTitle = album.localizedTitle ?? "Photos"
                    let videos = Albums.videos(in: album)
                    albumVideos = videos
                    clips = (0..<videos.count).map { .photo(videos.object(at: $0)) }
                } else {
                    PHPhotoLibrary.shared().unregisterChangeObserver(self)
                }
                if clips.isEmpty { error = "Album empty or unavailable. Choose another album or TV uploads." }
            }
        } else {
            clips = library.files.map(Clip.upload)
        }
        if let current, clips.contains(current) {
            if !paused { resume() }
        } else {
            play(clips.first)
        }
    }

    nonisolated func photoLibraryDidChange(_ changeInstance: PHChange) {
        Task { @MainActor in
            guard active, let albumVideos, changeInstance.changeDetails(for: albumVideos) != nil else { return }
            refresh()
        }
    }

    func asset(for clip: Clip) async throws -> AVAsset {
        switch clip {
        case .upload(let url):
            return AVURLAsset(url: url)
        case .network(let movie):
            return movie.asset()
        case .photo(let photo):
            let options = PHVideoRequestOptions()
            options.isNetworkAccessAllowed = true
            return try await withCheckedThrowingContinuation { continuation in
                photoRequest = PHImageManager.default().requestAVAsset(forVideo: photo, options: options) { asset, _, info in
                    if let asset {
                        continuation.resume(returning: asset)
                    } else {
                        continuation.resume(throwing: info?[PHImageErrorKey] as? Error ?? CocoaError(.fileReadUnknown))
                    }
                }
            }
        }
    }

    func deactivate() {
        active = false
        close()
        screen.pause()
        UIApplication.shared.isIdleTimerDisabled = false
    }

    func open() {
        close()
        guard let address = Address.local() else {
            status = "Connect to Wi-Fi or Ethernet and retry"
            return
        }
        status = "Opening…"
        let id = session
        let server = Receiver(library, address: address, status: { [weak self] message in
            DispatchQueue.main.async {
                guard let self, self.session == id else { return }
                self.status = message
            }
        }, added: { [weak self] url in
            DispatchQueue.main.async {
                guard let self, self.active, self.usingUploads, !self.clips.contains(.upload(url)) else { return }
                self.clips.append(.upload(url))
                if self.current == nil { self.play(.upload(url)) }
            }
        })
        receiver = server
        server.start()
    }

    func close() {
        session = UUID()
        receiver?.stop()
        receiver = nil
        status = ""
    }

    func resume() {
        paused = false
        if player.currentItem != nil { player.play() }
    }

    func togglePlayback() {
        if paused {
            resume()
        } else {
            paused = true
            screen.pause()
        }
    }

    func play(_ clip: Clip?) {
        loading?.cancel()
        if let photoRequest {
            PHImageManager.default().cancelImageRequest(photoRequest)
            self.photoRequest = nil
        }
        fetching = false
        observation = nil
        if let boundary {
            player.removeTimeObserver(boundary)
            self.boundary = nil
        }
        current = clip
        paused = false
        let player = AVPlayer()
        player.isMuted = true
        self.player = player
        guard let clip else {
            screen.clear()
            return
        }
        loading = Task { [self] in
            do {
                if #available(tvOS 27, *), !player.disconnectedFromSystemAudio {
                    await withCheckedContinuation { continuation in
                        player.setDisconnectedFromSystemAudio(true) { continuation.resume() }
                    }
                    guard player.disconnectedFromSystemAudio else {
                        error = "Unable to disconnect system audio"
                        return
                    }
                }
                try Task.checkCancellation()
                fetching = !usingUploads
                let source = try await asset(for: clip)
                try Task.checkCancellation()
                photoRequest = nil
                let video = try await Library.videoOnly(source)
                let duration = try await video.load(.duration).seconds
                guard !Task.isCancelled else { return }
                fetching = false
                let fade = Library.fadeDuration(duration)
                let item = AVPlayerItem(asset: video)
                observation = item.observe(\.status, options: [.new]) { [weak self] item, _ in
                    if item.status == .failed {
                        DispatchQueue.main.async { self?.failed(item) }
                    }
                }
                player.replaceCurrentItem(with: item)
                screen.show(player, duration: fade)
                let start = CMTime(seconds: duration - fade, preferredTimescale: 600)
                boundary = player.addBoundaryTimeObserver(forTimes: [NSValue(time: start)], queue: .main) { [weak self, weak item] in
                    MainActor.assumeIsolated {
                        guard let self, let item, self.player.currentItem === item else { return }
                        self.next()
                    }
                }
                if active && !paused { player.play() }
            } catch {
                if !Task.isCancelled { skipFailedClip() }
            }
        }
    }

    func failed(_ item: AVPlayerItem) {
        guard player.currentItem === item else { return }
        skipFailedClip()
    }

    func skipFailedClip() {
        clips.removeAll { $0 == current }
        if networkTitle != nil {
            error = "Network video unavailable. Check the Mac and reopen the folder."
        } else {
            error = albumID == nil ? "Skipped an unplayable clip" : "Could not load video. Check iCloud Photos and your connection."
        }
        play(clips.first)
    }

    func next() {
        play(Library.next(in: clips, after: current, shuffle: UserDefaults.standard.bool(forKey: "shuffle")))
    }

    func clear() {
        guard usingUploads else { return }
        close()
        play(nil)
        do {
            for url in library.files { try FileManager.default.removeItem(at: url) }
            error = ""
        } catch {
            self.error = "Some copies could not be removed"
        }
        clips = library.files.map(Clip.upload)
        play(clips.first)
        open()
    }
}

extension View {
    @ViewBuilder func glassPanel() -> some View {
        let shape = RoundedRectangle(cornerRadius: 54, style: .continuous)
        if #available(tvOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }

    func pickerPanel(width: CGFloat) -> some View {
        frame(maxWidth: width, maxHeight: 690)
            .padding(56)
            .glassPanel()
            .presentationBackground(.clear)
    }
}

struct Gallery: View {
    @StateObject private var model = GalleryModel()
    @Environment(\.scenePhase) private var phase
    @State private var controls = false
    @AppStorage("pictureFrame") private var frame = PictureFrame.medium
    @AppStorage("matColor") private var matColor = MatColor.eggshell
    @State private var choosingAlbum = false
    @State private var choosingFolder = ProcessInfo.processInfo.arguments.contains("-browseNetworkFolder")
    @State private var confirm = false

    var body: some View {
        ZStack {
            frame == .none ? Color.black : matColor.color
            Film(screen: model.screen)
                .background(Color.black, ignoresSafeAreaEdges: [])
                .overlay {
                    if frame != .none {
                        Rectangle()
                            .stroke(.black.opacity(0.65), lineWidth: 20)
                            .padding(-10)
                            .blur(radius: 6)
                            .offset(y: 3)
                            .clipped()
                    }
                }
                .padding(frame.depth)
                .allowsHitTesting(false)
            if model.fetching && !controls && model.screen.subviews.isEmpty {
                ProgressView().padding(25).glassPanel()
            }
            if controls || model.current == nil {
                if model.current != nil {
                    panel.onExitCommand { hide() }
                } else {
                    panel
                }
            } else {
                Button { controls = true } label: {
                    Color.clear.frame(maxWidth: .infinity, maxHeight: .infinity).contentShape(Rectangle())
                }
                .buttonStyle(PlaybackButton())
                .accessibilityLabel("Show controls")
                .onExitCommand { controls = true }
            }
        }
        .ignoresSafeArea()
        .preferredColorScheme(.dark)
        .fullScreenCover(isPresented: $choosingAlbum) {
            AlbumPicker(model: model)
        }
        .fullScreenCover(isPresented: $choosingFolder) {
            NetworkPicker { title, videos in
                model.stream(title, videos)
                controls = false
            }
        }
        .onChange(of: phase, initial: true) {
            if phase == .active {
                model.activate()
                if model.current == nil { controls = true }
                UIApplication.shared.isIdleTimerDisabled = model.current != nil || model.receiver != nil
            } else { model.deactivate() }
        }
        .onChange(of: model.current) { updateSleep() }
        .onChange(of: model.receiver != nil) { updateSleep() }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemDidPlayToEndTime)) { note in
            if let item = note.object as? AVPlayerItem, item === model.player.currentItem { model.next() }
        }
        .onReceive(NotificationCenter.default.publisher(for: .AVPlayerItemFailedToPlayToEndTime)) { note in
            if let item = note.object as? AVPlayerItem { model.failed(item) }
        }
        .onPlayPauseCommand {
            if choosingAlbum || choosingFolder || model.player.currentItem == nil { return }
            if controls && model.current != nil { hide() }
            else { model.togglePlayback() }
        }
    }

    func updateSleep() {
        UIApplication.shared.isIdleTimerDisabled = phase == .active && (model.current != nil || model.receiver != nil)
    }

    func hide() {
        model.close()
        controls = false
        model.resume()
    }

    var panel: some View {
        VStack(spacing: 26) {
            Text("Video Frame").font(.title2.bold())
            if !model.usingUploads {
                Text(model.networkTitle ?? model.albumTitle).font(.title2).lineLimit(1)
            }
            if !model.status.isEmpty {
                if let receiver = model.receiver, model.status.hasPrefix("http://") {
                    HStack(spacing: 48) {
                        if let code = model.uploadCode {
                            Image(decorative: code, scale: 1)
                                .interpolation(.none)
                                .resizable()
                                .frame(width: 310, height: 310)
                                .padding(44)
                                .background(.white, in: RoundedRectangle(cornerRadius: 24))
                        }
                        VStack(alignment: .leading, spacing: 18) {
                            Text(model.uploadCode == nil ? "Open on the same network" : "Scan with your phone").font(.title2.bold())
                            Text("Use the same network as Apple TV.")
                            Text(model.status).font(.body.monospaced())
                            Text("Pairing code").font(.caption).padding(.top, 12)
                            Text(receiver.pin).font(.largeTitle.monospacedDigit().bold()).tracking(6)
                        }
                    }
                    Text("Keep this screen open until uploads finish. TV copies may expire.").font(.caption)
                } else {
                    Text(model.status)
                }
            }
            if !model.error.isEmpty { Text(model.error).multilineTextAlignment(.center) }
            if model.fetching { ProgressView("Loading video…") }
            if let current = model.current, let index = model.clips.firstIndex(of: current) {
                Text("Loop  ·  \(index + 1) of \(model.clips.count)  ·  Select to return from playback").font(.caption)
                HStack(spacing: 34) {
                    Button { hide() } label: { Label("Watch", systemImage: "play.fill") }
                    Button { model.next() } label: { Label("Next", systemImage: "forward.end.fill") }
                }
            }
            if model.receiver == nil {
                HStack(spacing: 34) {
                    Button { choosingAlbum = true } label: { Label("Choose Photos Album", systemImage: "photo.on.rectangle") }
                    Button { choosingFolder = true } label: { Label("Browse Network Folder", systemImage: "folder") }
                }
            }
            HStack(spacing: 34) {
                if model.receiver != nil {
                    Button("Close uploads") { model.close() }
                } else {
                    if !model.usingUploads {
                        Button("TV Uploads") { model.select(nil) }
                    } else {
                        Button { controls = true; model.open() } label: { Label("Open uploads", systemImage: "square.and.arrow.up") }
                        if model.current != nil || !model.error.isEmpty {
                            Button("Clear TV copies") { confirm = true }
                                .alert("Delete all cached uploads from this TV?", isPresented: $confirm) {
                                    Button("Delete", role: .destructive) { model.clear() }
                                    Button("Cancel", role: .cancel) {}
                                }
                        }
                    }
                }
            }
        }
        .padding(56)
        .glassPanel()
        .opacity(choosingAlbum || choosingFolder ? 0 : 1)
    }
}
