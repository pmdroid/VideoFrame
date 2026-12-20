import Foundation
import Network

struct Address {
    let ip: IPv4Address
    let mask: IPv4Address

    static func local() -> Address? {
        var first: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&first) == 0, let first else { return nil }
        defer { freeifaddrs(first) }
        var cursor: UnsafeMutablePointer<ifaddrs>? = first
        while let item = cursor?.pointee {
            cursor = item.ifa_next
            guard String(cString: item.ifa_name).hasPrefix("en"),
                  let addr = item.ifa_addr, addr.pointee.sa_family == AF_INET,
                  let mask = item.ifa_netmask else { continue }
            func ipv4(_ pointer: UnsafeMutablePointer<sockaddr>) -> IPv4Address {
                let value = UnsafeRawPointer(pointer).load(as: sockaddr_in.self).sin_addr
                return IPv4Address(withUnsafeBytes(of: value) { Data($0) })!
            }
            return Address(ip: ipv4(addr), mask: ipv4(mask))
        }
        return nil
    }

    func accepts(_ endpoint: NWEndpoint) -> Bool {
        guard case let .hostPort(.ipv4(peer), _) = endpoint else { return false }
        return (0..<4).allSatisfy { (peer.rawValue[$0] ^ ip.rawValue[$0]) & mask.rawValue[$0] == 0 }
    }
}

final class Receiver {
    let pin = String(Int.random(in: 10000000...99999999))
    let library: Library
    let address: Address
    let status: (String) -> Void
    let added: (URL) -> Void
    private let queue = DispatchQueue(label: "Frame.receiver")
    private var listener: NWListener?
    private var requests: [ObjectIdentifier: Request] = [:]
    private var attempts = 0
    private var closed = false

    init(_ library: Library, address: Address, status: @escaping (String) -> Void, added: @escaping (URL) -> Void) {
        self.library = library
        self.address = address
        self.status = status
        self.added = added
    }

    func start() {
        queue.async { [self] in
            do {
                let parameters = NWParameters.tcp
                parameters.requiredLocalEndpoint = .hostPort(host: .ipv4(address.ip), port: .any)
                let server = try NWListener(using: parameters)
                listener = server
                server.stateUpdateHandler = { [weak self] state in
                    guard let self, !self.closed else { return }
                    switch state {
                    case .ready:
                        if let port = self.listener?.port {
                            self.status("http://\(self.address.ip):\(port)")
                        }
                    case .failed, .waiting:
                        self.status("Check network and reopen uploads")
                        self.stop()
                    default: break
                    }
                }
                server.newConnectionHandler = { [weak self] connection in
                    guard let self, !self.closed, self.address.accepts(connection.endpoint), self.requests.count < 8 else {
                        connection.cancel()
                        return
                    }
                    let request = Request(connection, self)
                    self.requests[ObjectIdentifier(request)] = request
                    connection.start(queue: self.queue)
                    request.read()
                }
                server.start(queue: queue)
            } catch {
                status("Unable to open uploads")
            }
        }
    }

    func stop() {
        queue.async { [self] in
            closed = true
            listener?.cancel()
            for request in Array(requests.values) { request.finish() }
        }
    }

    private final class Request: @unchecked Sendable {
        let connection: NWConnection
        unowned let owner: Receiver
        var buffer = Data()
        var remaining = 0
        var file: FileHandle?
        var staging: URL?
        let timeout: DispatchSourceTimer
        var finished = false

        init(_ connection: NWConnection, _ owner: Receiver) {
            self.connection = connection
            self.owner = owner
            timeout = DispatchSource.makeTimerSource(queue: owner.queue)
            timeout.setEventHandler { [weak self] in self?.finish() }
            timeout.resume()
        }

        func finish() {
            guard !finished else { return }
            finished = true
            timeout.cancel()
            connection.cancel()
            try? file?.close()
            if let staging { try? FileManager.default.removeItem(at: staging) }
            owner.requests[ObjectIdentifier(self)] = nil
        }

        func reply(_ code: Int, _ message: String, html: Bool = false) {
            let type = html ? "text/html" : "text/plain"
            let header = "HTTP/1.1 \(code) Result\r\nContent-Type: \(type); charset=utf-8\r\nContent-Length: \(message.utf8.count)\r\nCache-Control: no-store\r\nX-Frame-Options: DENY\r\nConnection: close\r\n\r\n"
            connection.send(content: Data((header + message).utf8), completion: .contentProcessed { [weak self] _ in self?.finish() })
        }

        func read() {
            timeout.schedule(deadline: .now() + 45)
            connection.receive(minimumIncompleteLength: 1, maximumLength: 131072) { [weak self] data, _, complete, error in
                guard let self, !self.finished else { return }
                guard let data, !data.isEmpty, error == nil else { return self.finish() }
                do {
                    try self.consume(data, complete)
                } catch {
                    self.reply(507, "Could not save. Check TV storage.")
                }
            }
        }

        func consume(_ data: Data, _ complete: Bool) throws {
            var body = data
            if file == nil {
                buffer.append(data)
                guard let delimiter = buffer.range(of: Data("\r\n\r\n".utf8)) else {
                    if buffer.count > 16384 || complete { return finish() }
                    return read()
                }
                guard delimiter.lowerBound <= 16384,
                      let raw = String(data: buffer[..<delimiter.lowerBound], encoding: .utf8) else { return finish() }
                let lines = raw.components(separatedBy: "\r\n")
                if lines.first == "GET / HTTP/1.1", let page = Bundle.main.url(forResource: "index", withExtension: "html") {
                    return reply(200, try String(contentsOf: page, encoding: .utf8), html: true)
                }
                guard let ext = Library.formats.first(where: { lines.first == "POST /video.\($0) HTTP/1.1" }) else {
                    return reply(404, "Unknown path")
                }
                var headers: [String:String] = [:]
                for line in lines.dropFirst() {
                    let parts = line.split(separator: ":", maxSplits: 1)
                    guard parts.count == 2 else { return reply(400, "Invalid header") }
                    let key = parts[0].lowercased()
                    guard headers[key] == nil else { return reply(400, "Duplicate header") }
                    headers[key] = parts[1].trimmingCharacters(in: .whitespaces)
                }
                guard owner.attempts < 5 else { return reply(429, "Reopen uploads on TV") }
                guard headers["x-frame-code"] == owner.pin else {
                    owner.attempts += 1
                    if owner.attempts == 5 { owner.status("Locked · reopen uploads") }
                    return reply(403, "Check TV code")
                }
                guard headers["transfer-encoding"] == nil, let count = Int(headers["content-length"] ?? ""), (1...(2 << 30)).contains(count) else {
                    return reply(413, "Invalid size")
                }
                guard !owner.requests.values.contains(where: { $0.staging != nil }) else { return reply(409, "Upload in progress") }
                guard owner.library.fits(count) else { return reply(507, "Insufficient space or 8 GiB limit reached") }
                let url = owner.library.folder.appendingPathComponent("incoming-\(UUID()).\(ext)")
                try Data().write(to: url)
                staging = url
                file = try FileHandle(forWritingTo: url)
                remaining = count
                body = buffer[delimiter.upperBound...]
                buffer = Data()
                if headers["expect"]?.lowercased() == "100-continue" {
                    connection.send(content: Data("HTTP/1.1 100 Continue\r\n\r\n".utf8), completion: .idempotent)
                }
            }
            guard body.count <= remaining else { return reply(400, "Invalid length") }
            try file?.write(contentsOf: body)
            remaining -= body.count
            if remaining > 0 {
                if complete { return finish() }
                return read()
            }
            try file?.close()
            file = nil
            guard let staging else { return finish() }
            let queue = owner.queue
            Task { [weak self] in
                let valid = await Library.playable(staging)
                queue.async { [weak self] in
                    guard let self, !self.finished else { return }
                    guard valid else { return self.reply(415, "Unsupported video") }
                    let name = "\(Date().timeIntervalSince1970)-\(UUID()).\(staging.pathExtension)"
                    let url = self.owner.library.folder.appendingPathComponent(name)
                    do {
                        try FileManager.default.moveItem(at: staging, to: url)
                        self.staging = nil
                        self.owner.added(url)
                        self.reply(201, "Added")
                    } catch {
                        self.reply(507, "Save failed")
                    }
                }
            }
        }
    }
}
