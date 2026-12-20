import AMSMB2
import AVFoundation
import SwiftUI
import UniformTypeIdentifiers

final class NetworkMovie: NSObject, AVAssetResourceLoaderDelegate {
    let client: SMB2Manager
    let path: String
    let size: Int64

    init(client: SMB2Manager, path: String, size: Int64) {
        self.client = client
        self.path = path
        self.size = size
    }

    func asset() -> AVURLAsset {
        let url = URL(string: "frame-smb://stream")!.appendingPathComponent(path)
        let asset = AVURLAsset(url: url)
        asset.resourceLoader.setDelegate(self, queue: .main)
        return asset
    }

    func resourceLoader(_ resourceLoader: AVAssetResourceLoader, shouldWaitForLoadingOfRequestedResource request: AVAssetResourceLoadingRequest) -> Bool {
        if let info = request.contentInformationRequest {
            info.contentType = UTType(filenameExtension: (path as NSString).pathExtension.lowercased())?.identifier
            info.contentLength = size
            info.isByteRangeAccessSupported = true
        }
        Task { @MainActor in
            do {
                if let data = request.dataRequest {
                    var offset = data.currentOffset
                    let end = data.requestsAllDataToEndOfResource ? size : min(size, data.requestedOffset + Int64(data.requestedLength))
                    while offset < end && !request.isCancelled {
                        let range = offset..<min(end, offset + 1_048_576)
                        let bytes: Data = try await client.contents(atPath: path, range: range, progress: nil)
                        guard !request.isCancelled else { return }
                        guard !bytes.isEmpty else { throw URLError(.cannotDecodeContentData) }
                        data.respond(with: bytes)
                        offset += Int64(bytes.count)
                    }
                }
                if !request.isCancelled { request.finishLoading() }
            } catch {
                if !request.isCancelled { request.finishLoading(with: error) }
            }
        }
        return true
    }
}

final class Macs: NSObject, ObservableObject, NetServiceBrowserDelegate, NetServiceDelegate {
    private let browser = NetServiceBrowser()
    private var services: [NetService] = []
    @Published var hosts: [String: String] = [:]

    func start() {
        browser.delegate = self
        browser.searchForServices(ofType: "_smb._tcp.", inDomain: "local.")
    }

    func stop() {
        browser.stop()
        services.forEach { $0.stop() }
        services.removeAll()
        hosts.removeAll()
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didFind service: NetService, moreComing: Bool) {
        services.append(service)
        service.delegate = self
        service.resolve(withTimeout: 6)
    }

    func netServiceDidResolveAddress(_ sender: NetService) {
        if let host = sender.hostName {
            hosts[sender.name] = host.trimmingCharacters(in: CharacterSet(charactersIn: "."))
        }
    }

    func netServiceBrowser(_ browser: NetServiceBrowser, didRemove service: NetService, moreComing: Bool) {
        hosts.removeValue(forKey: service.name)
        services.removeAll { $0 == service }
    }
}

struct NetworkPicker: View {
    @Environment(\.dismiss) private var dismiss
    @StateObject private var macs = Macs()
    @AppStorage("smbHost") private var lastHost = ""
    @State private var host = ""
    @State private var username = ""
    @State private var password = ""
    @State private var client: SMB2Manager?
    @State private var shares: [String] = []
    @State private var share = ""
    @State private var path = ""
    @State private var folders: [String] = []
    @State private var movies: [NetworkMovie] = []
    @State private var busy = false
    @State private var error = ""
    let select: (String, [NetworkMovie]) -> Void

    var body: some View {
        VStack(spacing: 24) {
            Text("Browse Network Folder").font(.title2.bold())
            if !error.isEmpty { Text(error).font(.caption).multilineTextAlignment(.center) }
            if busy {
                ProgressView("Connecting…")
            } else if let client {
                Text(share.isEmpty ? host : share + path).lineLimit(1).truncationMode(.middle)
                List {
                    if share.isEmpty {
                        ForEach(shares, id: \.self) { name in
                            Button(name) { browse(client, name, "") }
                        }
                    } else {
                        if movies.isEmpty {
                            Text("No MP4, MOV or M4V videos in this folder")
                        } else {
                            Button("Play This Folder  ·  \(movies.count)") {
                                select(share + path, movies)
                                dismiss()
                            }
                        }
                        ForEach(folders, id: \.self) { name in
                            Button { browse(client, share, path + "/" + name) } label: {
                                Label(name, systemImage: "folder")
                            }
                        }
                    }
                    Button("Back") { back() }
                }
            } else {
                connection
            }
        }
        .pickerPanel(width: 1460)
        .onAppear {
            host = lastHost
            macs.start()
        }
        .onDisappear { macs.stop() }
        .onExitCommand { back() }
    }

    var connection: some View {
        HStack(alignment: .top, spacing: 72) {
            VStack(alignment: .leading, spacing: 24) {
                Text("Nearby computers").font(.headline)
                if macs.hosts.isEmpty {
                    Text("On your Mac, open System Settings → General → Sharing → File Sharing. Or enter its local address.").foregroundStyle(.secondary)
                }
                List(macs.hosts.keys.sorted(), id: \.self) { name in
                    Button(name) {
                        password = ""
                        host = macs.hosts[name] ?? ""
                    }
                }
            }
            .frame(width: 560)
            VStack(alignment: .leading, spacing: 26) {
                TextField("Mac name.local or IP address", text: $host)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                TextField("Username · blank for guest", text: $username)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                SecureField("Password", text: $password)
                Text("Use a trusted Mac. Passwords stay in memory for this session.").font(.caption)
                HStack(spacing: 36) {
                    Button("Connect") { connect() }.disabled(host.isEmpty)
                    Button("Cancel") { dismiss() }
                }
            }
        }
        .padding(.top, 30)
    }

    func connect() {
        let address = host.trimmingCharacters(in: .whitespacesAndNewlines)
        let value = address.lowercased().hasPrefix("smb://") ? address : "smb://" + address
        let credentials = URLCredential(user: username.isEmpty ? "guest" : username, password: password, persistence: .none)
        guard let url = URL(string: value), let name = url.host, !name.isEmpty,
              url.user == nil, url.password == nil, url.query == nil, url.fragment == nil,
              let server = SMB2Manager(url: url, credential: credentials) else {
            error = "Enter a server address, for example MacBook.local or smb://MacBook.local/Movies."
            return
        }
        server.timeout = 12
        error = ""
        busy = true
        Task {
            do {
                let parts = url.pathComponents.filter { $0 != "/" }
                if let direct = parts.first {
                    try await open(server, direct, parts.dropFirst().map { "/" + $0 }.joined())
                } else {
                    shares = try await server.listShares().map(\.name).sorted()
                    guard !shares.isEmpty else { throw URLError(.resourceUnavailable) }
                }
                client = server
                lastHost = address
                password = ""
            } catch {
                self.error = "Couldn’t connect. Check File Sharing and login, or enter smb://Mac.local/Share."
            }
            busy = false
        }
    }

    func browse(_ server: SMB2Manager, _ name: String, _ directory: String) {
        busy = true
        error = ""
        Task {
            do {
                try await open(server, name, directory)
            } catch {
                self.error = "Can’t open this folder. Check the Mac and your read permissions."
            }
            busy = false
        }
    }

    func open(_ server: SMB2Manager, _ name: String, _ directory: String) async throws {
        if share != name { try await server.connectShare(name: name) }
        let entries = try await server.contentsOfDirectory(atPath: directory)
        var children = [String]()
        var videos = [NetworkMovie]()
        for entry in entries {
            guard let file = entry[.nameKey] as? String, !file.hasPrefix("."),
                  !file.contains("/"), !file.contains("\\"), entry[.isSymbolicLinkKey] as? Bool != true else { continue }
            if entry[.isDirectoryKey] as? Bool == true {
                children.append(file)
            } else if Library.formats.contains((file as NSString).pathExtension.lowercased()),
                      let size = entry[.fileSizeKey] as? NSNumber, size.int64Value > 0 {
                videos.append(NetworkMovie(client: server, path: directory + "/" + file, size: size.int64Value))
            }
        }
        folders = children.sorted { $0.localizedStandardCompare($1) == .orderedAscending }
        movies = videos.sorted { $0.path.localizedStandardCompare($1.path) == .orderedAscending }
        path = directory
        share = name
    }

    func back() {
        error = ""
        if busy || client == nil {
            dismiss()
        } else if let client, !path.isEmpty {
            let parent = path.split(separator: "/").dropLast().map { "/" + $0 }.joined()
            browse(client, share, parent)
        } else if !share.isEmpty && !shares.isEmpty {
            share = ""
        } else {
            client = nil
            share = ""
            shares = []
        }
    }
}
