import Foundation
import Network
import UniformTypeIdentifiers

final class LocalServer {
    private let root: URL
    private let queue = DispatchQueue(label: "dev.acops.weblet.http")
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private let headerLimit = 16 * 1024
    private let fileLimit = 64 * 1024 * 1024

    init(root: URL) { self.root = root.resolvingSymlinksInPath().standardizedFileURL }

    func start(onReady: @escaping (Result<URL, Error>) -> Void) {
        queue.async {
            do {
                let parameters = NWParameters.tcp
                parameters.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: .any)
                parameters.requiredInterfaceType = .loopback
                let listener = try NWListener(using: parameters, on: .any)
                self.listener = listener
                listener.stateUpdateHandler = { [weak self, weak listener] state in
                    guard let self, let listener, self.listener === listener else { return }
                    switch state {
                    case .ready:
                        if let port = listener.port,
                           let url = URL(string: "http://127.0.0.1:\(port.rawValue)/") {
                            DispatchQueue.main.async { onReady(.success(url)) }
                        }
                    case .failed(let error):
                        self.shutdown()
                        DispatchQueue.main.async { onReady(.failure(error)) }
                    default: break
                    }
                }
                listener.newConnectionHandler = { [weak self] connection in
                    guard let self, self.connections.count < 32 else { connection.cancel(); return }
                    self.accept(connection)
                }
                listener.start(queue: self.queue)
            } catch {
                DispatchQueue.main.async { onReady(.failure(error)) }
            }
        }
    }

    func stop() { queue.async { self.shutdown() } }

    private func shutdown() {
        listener?.cancel()
        listener = nil
        for connection in connections.values { connection.cancel() }
        connections.removeAll()
    }

    private func accept(_ connection: NWConnection) {
        let key = ObjectIdentifier(connection)
        connections[key] = connection
        connection.stateUpdateHandler = { [weak self] state in
            switch state {
            case .failed(_), .cancelled: self?.connections.removeValue(forKey: key)
            default: break
            }
        }
        connection.start(queue: queue)
        queue.asyncAfter(deadline: .now() + 20) { [weak self, weak connection] in
            if let connection, self?.connections[key] != nil { connection.cancel() }
        }
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 4096) { [weak self] data, _, complete, error in
            guard let self else { connection.cancel(); return }
            guard error == nil else { connection.cancel(); return }
            var incoming = buffer
            if let data { incoming.append(data) }
            let delimiter = Data([13, 10, 13, 10])
            if let range = incoming.range(of: delimiter) {
                guard range.lowerBound <= self.headerLimit,
                      let header = String(data: incoming.prefix(range.lowerBound), encoding: .utf8) else {
                    self.reply(connection, status: "400 Bad Request"); return
                }
                self.handle(header, connection: connection)
            } else if incoming.count > self.headerLimit {
                self.reply(connection, status: "431 Request Header Fields Too Large")
            } else if complete {
                connection.cancel()
            } else {
                self.receive(connection, buffer: incoming)
            }
        }
    }

    private func handle(_ header: String, connection: NWConnection) {
        let lines = header.components(separatedBy: "\r\n")
        let parts = lines.first?.split(separator: " ") ?? []
        guard parts.count == 3, ["HTTP/1.0", "HTTP/1.1"].contains(String(parts[2])) else {
            reply(connection, status: "400 Bad Request"); return
        }
        let method = String(parts[0])
        guard method == "GET" || method == "HEAD" else {
            reply(connection, status: "405 Method Not Allowed", extra: "Allow: GET, HEAD\r\n"); return
        }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            guard let colon = line.firstIndex(of: ":") else { reply(connection, status: "400 Bad Request"); return }
            let key = line[..<colon].lowercased()
            let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
            guard headers[key] == nil else { reply(connection, status: "400 Bad Request"); return }
            headers[key] = value
        }
        guard let port = listener?.port?.rawValue, headers["host"] == "127.0.0.1:\(port)" else {
            reply(connection, status: "403 Forbidden"); return
        }
        if let site = headers["sec-fetch-site"], site == "cross-site" || site == "same-site" {
            reply(connection, status: "403 Forbidden"); return
        }
        if let origin = headers["origin"], origin != "http://127.0.0.1:\(port)" {
            reply(connection, status: "403 Forbidden"); return
        }
        let target = String(parts[1])
        let raw = target.components(separatedBy: "?")[0]
        guard raw.hasPrefix("/"), !raw.hasPrefix("//"),
              let path = raw.removingPercentEncoding,
              !path.contains("\\"), !path.unicodeScalars.contains(where: { $0.value < 32 || $0.value == 127 }) else {
            reply(connection, status: "400 Bad Request"); return
        }
        let components = path.split(separator: "/").map(String.init)
        guard components.allSatisfy({ !$0.hasPrefix(".") }) else {
            reply(connection, status: "403 Forbidden"); return
        }
        var file = root
        for component in components { file.appendPathComponent(component) }
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: file.path, isDirectory: &isDirectory), isDirectory.boolValue {
            // Preserve relative URL resolution for directory index pages.
            if !raw.hasSuffix("/") {
                reply(connection, status: "301 Moved Permanently", extra: "Location: \(raw)/\r\n", head: method == "HEAD"); return
            }
            let html = file.appendingPathComponent("index.html")
            file = FileManager.default.fileExists(atPath: html.path) ? html : file.appendingPathComponent("index.htm")
        }
        let resolved = file.resolvingSymlinksInPath().standardizedFileURL
        guard resolved.path.hasPrefix(root.path + "/") else { reply(connection, status: "403 Forbidden"); return }
        guard let values = try? resolved.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey]),
              values.isRegularFile == true, let size = values.fileSize else {
            reply(connection, status: "404 Not Found", head: method == "HEAD"); return
        }
        guard size <= fileLimit else { reply(connection, status: "413 Content Too Large", head: method == "HEAD"); return }
        if method == "HEAD" {
            reply(connection, status: "200 OK", type: mime(resolved), head: true, length: size)
        } else {
            guard let data = try? Data(contentsOf: resolved, options: .mappedIfSafe) else {
                reply(connection, status: "500 Internal Server Error"); return
            }
            reply(connection, status: "200 OK", type: mime(resolved), body: data)
        }
    }

    private func mime(_ url: URL) -> String {
        switch url.pathExtension.lowercased() {
        case "html", "htm": return "text/html; charset=utf-8"
        case "js", "mjs": return "text/javascript; charset=utf-8"
        case "css": return "text/css; charset=utf-8"
        case "json", "map": return "application/json"
        case "wasm": return "application/wasm"
        case "svg": return "image/svg+xml"
        case "woff": return "font/woff"
        case "woff2": return "font/woff2"
        default: return UTType(filenameExtension: url.pathExtension)?.preferredMIMEType ?? "application/octet-stream"
        }
    }

    private func reply(_ connection: NWConnection, status: String, type: String = "text/plain; charset=utf-8", body: Data = Data(), extra: String = "", head: Bool = false, length: Int? = nil) {
        let header = "HTTP/1.1 \(status)\r\nContent-Type: \(type)\r\nContent-Length: \(length ?? body.count)\r\nConnection: close\r\nCache-Control: no-store\r\nX-Content-Type-Options: nosniff\r\nCross-Origin-Resource-Policy: same-origin\r\n\(extra)\r\n"
        connection.send(content: Data(header.utf8), completion: .contentProcessed { error in
            if error != nil || head || body.isEmpty { connection.cancel(); return }
            connection.send(content: body, completion: .contentProcessed { _ in connection.cancel() })
        })
    }
}
