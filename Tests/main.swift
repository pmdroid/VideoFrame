import AVFoundation
import Foundation
import Network

let settingsData = try Data(contentsOf: URL(fileURLWithPath: "Frame/Settings.bundle/Root.plist"))
let settings = try PropertyListSerialization.propertyList(from: settingsData, format: nil) as! [String: Any]
let preferences = settings["PreferenceSpecifiers"] as! [[String: Any]]
precondition(preferences.compactMap { $0["Key"] as? String } == ["pictureFrame", "matColor", "shuffle"])
precondition(preferences[0]["DefaultValue"] as? String == "Medium")
precondition(preferences[1]["DefaultValue"] as? String == "Eggshell")
precondition(preferences[2]["DefaultValue"] as? Bool == false)

let library = Library(folder: URL(fileURLWithPath: CommandLine.arguments[1]))
try library.prepare()
let a = library.folder.appendingPathComponent("a.mov")
let b = library.folder.appendingPathComponent("b.mov")
precondition(Library.next(in: [URL](), after: nil, shuffle: false) == nil)
precondition(Library.next(in: [a], after: a, shuffle: true) == a)
precondition(Library.next(in: [a,b], after: b, shuffle: false) == a)
precondition(Library.next(in: [a,b], after: a, shuffle: true) == b)
precondition(Library.fadeDuration(30) == 0.8)
precondition(Library.fadeDuration(0.75) == 0.25)
precondition(Library.fadeDuration(0) == 0)
precondition(!library.fits(9 << 30))
let server = Receiver(library, address: Address(ip: .loopback, mask: IPv4Address("255.0.0.0")!), status: {
    print($0, server.pin)
    fflush(stdout)
}, added: { _ in })
func checkVideoOnly() async throws {
    let source = URL(fileURLWithPath: CommandLine.arguments[2])
    let audio = try await AVURLAsset(url: source).loadTracks(withMediaType: .audio)
    let composition = try await Library.videoOnly(AVURLAsset(url: source))
    let tracks = try await composition.load(.tracks)
    precondition(!audio.isEmpty && tracks.count == 1 && tracks.first?.mediaType == .video)
}
Task {
    do {
        try await checkVideoOnly()
        server.start()
    } catch {
        fatalError(error.localizedDescription)
    }
}
dispatchMain()
