import Foundation

/// Newline-delimited JSON over a Unix domain socket in Application Support.
/// The menu-bar app listens; the `loopa` CLI connects.
enum IPCIO {
    static func unixAddress(path: String) -> sockaddr_un {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        withUnsafeMutableBytes(of: &addr.sun_path) { dest in
            for i in 0..<min(bytes.count, dest.count - 1) {
                dest[i] = bytes[i]
            }
        }
        return addr
    }

    static func disableSigpipe(_ fd: Int32) {
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
    }

    static func readLine(from fd: Int32, maxBytes: Int = 65_536) -> String? {
        var data = Data()
        var buf = [UInt8](repeating: 0, count: 4096)
        while data.count < maxBytes {
            let n = recv(fd, &buf, buf.count, 0)
            if n <= 0 { break }
            data.append(contentsOf: buf[0..<n])
            if buf[0..<n].contains(0x0A) { break }
        }
        guard !data.isEmpty else { return nil }
        if let newline = data.firstIndex(of: 0x0A) {
            data = data.prefix(upTo: newline)
        }
        return String(data: data, encoding: .utf8)
    }

    static func writeLine(_ object: [String: Any], to fd: Int32) {
        guard var raw = try? JSONSerialization.data(withJSONObject: object) else { return }
        raw.append(0x0A)
        raw.withUnsafeBytes { (ptr: UnsafeRawBufferPointer) in
            var offset = 0
            while offset < raw.count {
                let n = send(fd, ptr.baseAddress!.advanced(by: offset), raw.count - offset, 0)
                if n <= 0 { break }
                offset += n
            }
        }
    }
}

/// Server side — runs inside the menu-bar app.
final class SocketServer {
    private var listenFD: Int32 = -1
    private let queue = DispatchQueue(label: "loopa.ipc.server")
    private var handler: (([String: Any]) -> [String: Any])?

    /// `handler` is invoked on the socket queue; it is responsible for hopping
    /// to the main queue for state access (blocking work like sync must stay
    /// off main, so the hop can't happen here).
    ///
    /// Returns false when the socket could not be created — the caller must
    /// surface that, because without it agent hooks cannot reach the app.
    @discardableResult
    func start(path: String, handler: @escaping ([String: Any]) -> [String: Any]) -> Bool {
        self.handler = handler
        // Safe to clear unconditionally: the process-level flock in main.swift
        // guarantees no other live Loopa owns this path, so anything here is
        // a leftover from a crash.
        unlink(path)
        listenFD = socket(AF_UNIX, SOCK_STREAM, 0)
        guard listenFD >= 0 else { return false }
        IPCIO.disableSigpipe(listenFD)
        var addr = IPCIO.unixAddress(path: path)
        let len = socklen_t(MemoryLayout<sockaddr_un>.size)
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.bind(listenFD, sa, len) == 0
            }
        }
        guard bound, Darwin.listen(listenFD, 8) == 0 else {
            close(listenFD)
            listenFD = -1
            return false
        }
        queue.async { [weak self] in self?.acceptLoop() }
        return true
    }

    private func acceptLoop() {
        while listenFD >= 0 {
            let client = accept(listenFD, nil, nil)
            if client < 0 {
                if errno == EINTR { continue }
                break
            }
            IPCIO.disableSigpipe(client)
            handle(client: client)
        }
    }

    private func handle(client: Int32) {
        defer { close(client) }
        guard let line = IPCIO.readLine(from: client),
              let raw = line.data(using: .utf8),
              let request = try? JSONSerialization.jsonObject(with: raw) as? [String: Any] else {
            IPCIO.writeLine(["ok": false, "message": "Bad request"], to: client)
            return
        }
        let response = handler?(request) ?? ["ok": false, "message": "No handler"]
        IPCIO.writeLine(response, to: client)
    }

    func stop() {
        if listenFD >= 0 {
            close(listenFD)
            listenFD = -1
        }
        unlink(Persistence.socketURL.path)
    }
}

/// Client side — used by the CLI (and for single-instance detection).
enum LoopaIPC {
    static func send(_ request: [String: Any], timeoutSeconds: Int = 15) -> [String: Any]? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }
        IPCIO.disableSigpipe(fd)
        var tv = timeval(tv_sec: timeoutSeconds, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var addr = IPCIO.unixAddress(path: Persistence.socketURL.path)
        let len = socklen_t(MemoryLayout<sockaddr_un>.size)
        let connected = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                Darwin.connect(fd, sa, len) == 0
            }
        }
        guard connected else { return nil }
        IPCIO.writeLine(request, to: fd)
        guard let line = IPCIO.readLine(from: fd),
              let data = line.data(using: .utf8) else { return nil }
        return (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
    }

    static func ping() -> Bool {
        (send(["command": "ping"], timeoutSeconds: 1)?["ok"] as? Bool) == true
    }
}
