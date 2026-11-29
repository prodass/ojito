import Foundation
import Synchronization

final class UnixSocketListener: @unchecked Sendable {
    enum Failure: Error, Equatable {
        case pathTooLong
        case socket(Int32)
    }

    static let readSize = 64 * 1024
    static let maxLineSize = 1 << 20
    static let writeTimeout = timeval(tv_sec: 10, tv_usec: 0)
    static let filePrefix = "mcp-"
    static let fileSuffix = ".sock"
    private static let live = Mutex<Set<String>>([])
    static let stagingPrefix = ".mcp-"

    private static func bind(_ fd: Int32, to path: String) -> Bool {
        var address = sockaddr_un()
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }
        return withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        } == 0
    }

    static func removeOrphans(in directory: URL, fileManager: FileManager = .default) {
        guard let names = try? fileManager.contentsOfDirectory(atPath: directory.path(percentEncoded: false)) else { return }
        let live = live.withLock { $0 }
        for name in names where name.hasPrefix(stagingPrefix) {
            let staging = directory.appending(path: name).path(percentEncoded: false)
            unlink(staging + "/s")
            rmdir(staging)
        }
        for name in names where name.hasPrefix(filePrefix) && name.hasSuffix(fileSuffix) {
            let path = directory.appending(path: name).path(percentEncoded: false)
            guard !live.contains(path),
                  (try? fileManager.attributesOfItem(atPath: path)[.type] as? FileAttributeType) == .typeSocket
            else { continue }
            unlink(path)
        }
    }

    let path: String
    let lines: AsyncStream<Data>

    private let continuation: AsyncStream<Data>.Continuation
    private let allowedUID: uid_t
    private let queue = DispatchQueue(label: "ojito.agent.mcp-socket")
    private let writeQueue = DispatchQueue(label: "ojito.agent.mcp-socket.write")
    private let listenSource: any DispatchSourceRead
    private var peer: Int32 = -1
    private var peerSource: (any DispatchSourceRead)?
    private var acceptedOnce = false
    private var pending = Data()
    private var closed = false

    init(directory: URL, allowedUID: uid_t = getuid()) throws {
        let id = UUID().uuidString.prefix(8).lowercased()
        let path = directory.appending(path: Self.filePrefix + id + Self.fileSuffix).path(percentEncoded: false)
        let staging = directory.appending(path: Self.stagingPrefix + id).path(percentEncoded: false)
        let temporary = staging + "/s"
        let capacity = MemoryLayout.size(ofValue: sockaddr_un().sun_path)
        guard path.utf8.count < capacity, temporary.utf8.count < capacity else { throw Failure.pathTooLong }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Failure.socket(errno) }
        func fail() -> Failure {
            let code = errno
            Darwin.close(fd)
            unlink(temporary)
            rmdir(staging)
            unlink(path)
            return Failure.socket(code)
        }
        guard mkdir(staging, 0o700) == 0, Self.bind(fd, to: temporary), chmod(temporary, 0o600) == 0,
              rename(temporary, path) == 0, rmdir(staging) == 0,
              listen(fd, 1) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0
        else { throw fail() }

        self.path = path
        self.allowedUID = allowedUID
        Self.live.withLock { _ = $0.insert(path) }
        (lines, continuation) = AsyncStream.makeStream(of: Data.self)
        listenSource = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        listenSource.setEventHandler { [weak self] in self?.acceptPending(fd) }
        listenSource.setCancelHandler { Darwin.close(fd) }
        listenSource.resume()
    }

    deinit {
        teardown()
    }

    func send(_ line: Data) {
        queue.async { [weak self] in
            guard let self, peer >= 0 else { return }
            let fd = dup(peer)
            guard fd >= 0 else { return }
            let payload = line + Data([0x0A])
            writeQueue.async { Self.writeAll(payload, to: fd) }
        }
    }

    private static func writeAll(_ data: Data, to fd: Int32) {
        defer { Darwin.close(fd) }
        data.withUnsafeBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            var offset = 0
            while offset < buffer.count {
                let written = write(fd, base + offset, buffer.count - offset)
                if written > 0 {
                    offset += written
                } else if written < 0, errno == EINTR {
                    continue
                } else {
                    return
                }
            }
        }
    }

    func close() {
        queue.sync { teardown() }
    }

    private func teardown() {
        guard !closed else { return }
        closed = true
        listenSource.cancel()
        peerSource?.cancel()
        peerSource = nil
        unlink(path)
        Self.live.withLock { _ = $0.remove(path) }
        continuation.finish()
    }

    private func acceptPending(_ fd: Int32) {
        while true {
            let client = accept(fd, nil, nil)
            guard client >= 0 else { return }
            guard !acceptedOnce, Self.peerUID(client) == allowedUID else {
                Darwin.close(client)
                continue
            }
            acceptedOnce = true
            var noSigPipe: Int32 = 1
            setsockopt(client, SOL_SOCKET, SO_NOSIGPIPE, &noSigPipe, socklen_t(MemoryLayout<Int32>.size))
            var timeout = Self.writeTimeout
            setsockopt(client, SOL_SOCKET, SO_SNDTIMEO, &timeout, socklen_t(MemoryLayout<timeval>.size))
            _ = fcntl(client, F_SETFL, fcntl(client, F_GETFL) & ~O_NONBLOCK)
            peer = client
            let source = DispatchSource.makeReadSource(fileDescriptor: client, queue: queue)
            source.setEventHandler { [weak self] in self?.readPeer(client) }
            source.setCancelHandler { [weak self] in
                Darwin.close(client)
                self?.peer = -1
            }
            peerSource = source
            source.resume()
        }
    }

    private func readPeer(_ client: Int32) {
        var buffer = [UInt8](repeating: 0, count: Self.readSize)
        let count = read(client, &buffer, buffer.count)
        guard count > 0 else {
            if count < 0, errno == EINTR || errno == EAGAIN { return }
            dropPeer()
            return
        }
        pending.append(contentsOf: buffer[0..<count])
        while let newline = pending.firstIndex(of: 0x0A) {
            let line = pending[pending.startIndex..<newline]
            pending.removeSubrange(pending.startIndex...newline)
            if !line.isEmpty { continuation.yield(Data(line)) }
        }
        if pending.count > Self.maxLineSize { dropPeer() }
    }

    private func dropPeer() {
        pending = Data()
        peerSource?.cancel()
        peerSource = nil
        continuation.finish()
    }

    private static func peerUID(_ client: Int32) -> uid_t? {
        var uid: uid_t = 0
        var gid: gid_t = 0
        return getpeereid(client, &uid, &gid) == 0 ? uid : nil
    }
}
