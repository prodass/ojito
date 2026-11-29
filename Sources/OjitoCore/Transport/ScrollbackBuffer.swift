public struct ScrollbackBuffer: Sendable {
    public static let defaultCapacity = 512 * 1024

    public let capacity: Int
    private var storage: [UInt8] = []
    private var head = 0
    private var hasDropped = false

    public init(capacity: Int = ScrollbackBuffer.defaultCapacity) {
        precondition(capacity > 0)
        self.capacity = capacity
    }

    public mutating func append(_ bytes: [UInt8]) {
        guard bytes.count < capacity else {
            hasDropped = hasDropped || bytes.count > capacity || !storage.isEmpty
            storage = Array(bytes.suffix(capacity))
            head = 0
            return
        }
        var incoming = bytes[...]
        let room = capacity - storage.count
        if room > 0 {
            storage.append(contentsOf: incoming.prefix(room))
            incoming = incoming.dropFirst(room)
        }
        while !incoming.isEmpty {
            let run = min(incoming.count, capacity - head)
            storage.replaceSubrange(head..<head + run, with: incoming.prefix(run))
            incoming = incoming.dropFirst(run)
            head = (head + run) % capacity
            hasDropped = true
        }
    }

    public var replay: [UInt8] {
        let ordered = Array(storage[head...]) + storage[..<head]
        guard hasDropped else { return ordered }
        let start = ordered.firstIndex { !Self.isContinuation($0) } ?? ordered.endIndex
        return Array(ordered[start...])
    }

    private static func isContinuation(_ byte: UInt8) -> Bool {
        byte & 0xC0 == 0x80
    }
}
