import Foundation

final class UnixSocketListener: @unchecked Sendable {
    enum Failure: Error, Equatable {
        case pathTooLong
        case socket(Int32)
    }

    static let readSize = 64 * 1024

    let path: String
    let lines: AsyncStream<Data>

    private let continuation: AsyncStream<Data>.Continuation
    private let allowedUID: uid_t
    private let queue = DispatchQueue(label: "ojito.agent.mcp-socket")
    private let listenSource: any DispatchSourceRead
    private var peer: Int32 = -1
    private var peerSource: (any DispatchSourceRead)?
    private var acceptedOnce = false
    private var pending = Data()
    private var closed = false

    init(directory: URL, allowedUID: uid_t = getuid()) throws {
        let path = directory.appending(path: "mcp-\(UUID().uuidString.prefix(8).lowercased()).sock").path(percentEncoded: false)
        var address = sockaddr_un()
        guard path.utf8.count < MemoryLayout.size(ofValue: address.sun_path) else { throw Failure.pathTooLong }
        address.sun_family = sa_family_t(AF_UNIX)
        withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: path.utf8) }

        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { throw Failure.socket(errno) }
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0 else {
            let code = errno
            Darwin.close(fd)
            throw Failure.socket(code)
        }
        guard chmod(path, 0o600) == 0, listen(fd, 1) == 0, fcntl(fd, F_SETFL, O_NONBLOCK) == 0 else {
            let code = errno
            Darwin.close(fd)
            unlink(path)
            throw Failure.socket(code)
        }

        self.path = path
        self.allowedUID = allowedUID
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
            var data = line
            data.append(0x0A)
            data.withUnsafeBytes { buffer in
                var offset = 0
                while offset < buffer.count {
                    let written = write(peer, buffer.baseAddress! + offset, buffer.count - offset)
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
            peerSource?.cancel()
            peerSource = nil
            continuation.finish()
            return
        }
        pending.append(contentsOf: buffer[0..<count])
        while let newline = pending.firstIndex(of: 0x0A) {
            let line = pending[pending.startIndex..<newline]
            pending.removeSubrange(pending.startIndex...newline)
            if !line.isEmpty { continuation.yield(Data(line)) }
        }
    }

    private static func peerUID(_ client: Int32) -> uid_t? {
        var uid: uid_t = 0
        var gid: gid_t = 0
        return getpeereid(client, &uid, &gid) == 0 ? uid : nil
    }
}
