import Darwin
import Foundation

/// What `keycut` sends: its arguments. The app parses and runs them.
public struct AgentRequest: Codable, Equatable, Sendable {
    public var args: [String]
    public init(args: [String]) { self.args = args }
}

/// What the app answers: the exit code and the text (or JSON) to print.
public struct AgentResponse: Codable, Equatable, Sendable {
    public var code: Int32
    public var output: String

    public init(_ code: AgentExit, _ output: String) {
        self.code = code.rawValue
        self.output = output
    }
}

public enum AgentExit: Int32, Sendable {
    case ok = 0, failed = 1, usage = 2, notRunning = 3, notFound = 4
}

/// The local channel between `keycut` and the running app: a Unix domain socket in KeyCut's data folder, mode 0600,
/// answering only this user (checked per connection). Never a network socket. One JSON request, one JSON response.
public enum AgentSocket {
    public static var defaultPath: String { KeyCutStore.defaultDirectory.appendingPathComponent("agent.sock").path }
    static let maxMessage = 4 << 20

    public enum Failure: Error, Equatable {
        case notRunning  // no socket, or a stale one nobody listens on
        case io(String)
    }

    /// The client side: connects, sends `request`, reads the answer.
    public static func send(_ request: AgentRequest, to path: String = defaultPath, timeout: Int = 300) throws -> AgentResponse {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Failure.io("socket: errno \(errno)") }
        defer { close(fd) }
        var addr = try address(path)
        let connected = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard connected == 0 else { throw Failure.notRunning }
        configure(fd, timeout: timeout)
        try writeAll(fd, JSONEncoder().encode(request))
        shutdown(fd, SHUT_WR)
        guard let response = try? JSONDecoder().decode(AgentResponse.self, from: readAll(fd)) else {
            throw Failure.io("no answer from KeyCut")
        }
        return response
    }

    /// The app side. Answers one connection at a time on its own queue; `handler` may block (it hops to the main actor).
    public final class Server: @unchecked Sendable {
        public let path: String
        private let fd: Int32
        private let source: DispatchSourceRead
        private let handler: @Sendable (AgentRequest) -> AgentResponse

        public init(path: String = AgentSocket.defaultPath, handler: @escaping @Sendable (AgentRequest) -> AgentResponse) throws {
            self.path = path
            self.handler = handler
            try FileManager.default.createDirectory(at: URL(fileURLWithPath: path).deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
            var addr = try AgentSocket.address(path)
            unlink(path)  // a socket left by an earlier run
            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
            guard fd >= 0 else { throw Failure.io("socket: errno \(errno)") }
            let bound = withUnsafePointer(to: &addr) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
            }
            guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 8) == 0 else {
                let e = errno
                close(fd)
                unlink(path)
                throw Failure.io("bind/listen: errno \(e)")
            }
            _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
            self.fd = fd
            source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: DispatchQueue(label: "com.padina.keycut.agent"))
            source.setEventHandler { [unowned self] in self.acceptOne() }
            source.setCancelHandler { close(fd) }
            source.resume()
        }

        deinit { stop() }

        public func stop() {
            guard !source.isCancelled else { return }
            source.cancel()
            unlink(path)
        }

        private func acceptOne() {
            let c = accept(fd, nil, nil)
            guard c >= 0 else { return }
            defer { close(c) }
            _ = fcntl(c, F_SETFL, fcntl(c, F_GETFL) & ~O_NONBLOCK)
            var uid = uid_t(), gid = gid_t()
            guard getpeereid(c, &uid, &gid) == 0, uid == getuid() else { return }  // this user only
            AgentSocket.configure(c, timeout: 10)
            let response: AgentResponse
            if let data = try? AgentSocket.readAll(c), let request = try? JSONDecoder().decode(AgentRequest.self, from: data) {
                response = handler(request)
            } else {
                response = AgentResponse(.usage, "keycut: the request could not be read")
            }
            try? AgentSocket.writeAll(c, JSONEncoder().encode(response))
        }
    }

    // MARK: plumbing

    static func address(_ path: String) throws -> sockaddr_un {
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { throw Failure.io("socket path too long: \(path)") }
        withUnsafeMutableBytes(of: &addr.sun_path) { buf in
            buf.copyBytes(from: bytes)
            buf[bytes.count] = 0
        }
        addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
        return addr
    }

    /// Timeouts both ways, and no SIGPIPE when the other side is gone (it would kill the app).
    static func configure(_ fd: Int32, timeout: Int) {
        var tv = timeval(tv_sec: timeout, tv_usec: 0)
        setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, socklen_t(MemoryLayout<timeval>.size))
        var one: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
    }

    static func readAll(_ fd: Int32) throws -> Data {
        var data = Data()
        var buffer = [UInt8](repeating: 0, count: 64 * 1024)
        while true {
            let n = read(fd, &buffer, buffer.count)
            if n == 0 { return data }
            if n < 0 {
                if errno == EINTR { continue }
                throw Failure.io("read: errno \(errno)")
            }
            data.append(buffer, count: n)
            guard data.count <= maxMessage else { throw Failure.io("message too large") }
        }
    }

    static func writeAll(_ fd: Int32, _ data: Data) throws {
        try data.withUnsafeBytes { (raw: UnsafeRawBufferPointer) in
            var offset = 0
            while offset < raw.count {
                let n = write(fd, raw.baseAddress! + offset, raw.count - offset)
                if n < 0 {
                    if errno == EINTR { continue }
                    throw Failure.io("write: errno \(errno)")
                }
                offset += n
            }
        }
    }
}
