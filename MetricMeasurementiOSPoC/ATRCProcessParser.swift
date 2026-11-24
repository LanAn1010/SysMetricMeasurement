import Foundation

struct TraceProcess: Identifiable, Equatable, Sendable {
    let uniquePID: UInt64
    let pid: Int32
    let parentPID: Int32?
    let uid: UInt32?
    let gid: UInt32?
    let name: String
    let executableUUID: UUID?
    let executablePath: String?

    var id: UInt64 { uniquePID }
}

enum ATRCProcessParserError: LocalizedError {
    case missingStackshot
    case malformedStackshot
    case noProcesses

    var errorDescription: String? {
        switch self {
        case .missingStackshot:
            "The trace does not contain a kcdata stackshot."
        case .malformedStackshot:
            "The kcdata stackshot is malformed or truncated."
        case .noProcesses:
            "The stackshot did not contain any task snapshots."
        }
    }
}

enum ATRCProcessParser {
    private static let bufferEnd: UInt32 = 0xf191_58ed
    private static let containerBegin: UInt32 = 0x13
    private static let containerEnd: UInt32 = 0x14
    private static let arrayTypeRange: ClosedRange<UInt32> = 0x20...0x2f
    private static let taskContainer: UInt32 = 0x903
    private static let taskSnapshot: UInt32 = 0x905
    private static let loadInfo64: UInt32 = 0x31
    private static let binaryPlistMagic = Array("bplist00".utf8)

    static func parse(url: URL) throws -> [TraceProcess] {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        let executablePaths = executablePathMap(in: data)
        let snapshots = try taskSnapshots(in: data)

        let processes = snapshots
            .map { snapshot in
                TraceProcess(
                    uniquePID: snapshot.uniquePID,
                    pid: snapshot.pid,
                    parentPID: snapshot.parentPID,
                    uid: snapshot.uid,
                    gid: snapshot.gid,
                    name: snapshot.name,
                    executableUUID: snapshot.executableUUID,
                    executablePath: snapshot.executableUUID.flatMap { executablePaths[$0] }
                )
            }
            .sorted { lhs, rhs in
                if lhs.pid == rhs.pid { return lhs.uniquePID < rhs.uniquePID }
                return lhs.pid < rhs.pid
            }

        guard !processes.isEmpty else {
            throw ATRCProcessParserError.noProcesses
        }
        return processes
    }

    private struct TaskSnapshot {
        let uniquePID: UInt64
        let pid: Int32
        let parentPID: Int32?
        let uid: UInt32?
        let gid: UInt32?
        let name: String
        let executableUUID: UUID?
    }

    private struct TaskContext {
        let containerID: UInt64
        var executableUUID: UUID?
    }

    private static func taskSnapshots(in data: Data) throws -> [TaskSnapshot] {
        try data.withUnsafeBytes { rawBuffer in
            guard let base = rawBuffer.baseAddress else {
                throw ATRCProcessParserError.missingStackshot
            }
            let bytes = rawBuffer.bindMemory(to: UInt8.self)
            let magicBytes: [UInt8] = [0x07, 0x58, 0xa2, 0x59]
            guard let start = firstOffset(of: magicBytes, in: bytes) else {
                throw ATRCProcessParserError.missingStackshot
            }

            var cursor = start
            var currentTask: TaskContext?
            var snapshots: [TaskSnapshot] = []

            while cursor <= bytes.count - 16 {
                guard
                    let type: UInt32 = readLittleEndian(from: base, at: cursor, limit: bytes.count),
                    let payloadSizeValue: UInt32 = readLittleEndian(from: base, at: cursor + 4, limit: bytes.count),
                    let flags: UInt64 = readLittleEndian(from: base, at: cursor + 8, limit: bytes.count)
                else {
                    throw ATRCProcessParserError.malformedStackshot
                }

                let payloadSize = Int(payloadSizeValue)
                let payloadOffset = cursor + 16
                guard payloadSize >= 0, payloadOffset <= bytes.count - payloadSize else {
                    throw ATRCProcessParserError.malformedStackshot
                }

                if type == containerBegin, payloadSize >= 4 {
                    let containerType: UInt32? = readLittleEndian(
                        from: base,
                        at: payloadOffset,
                        limit: bytes.count
                    )
                    if containerType == taskContainer {
                        currentTask = TaskContext(containerID: flags, executableUUID: nil)
                    }
                } else if type == containerEnd, currentTask?.containerID == flags {
                    currentTask = nil
                } else if arrayTypeRange.contains(type), currentTask != nil {
                    let elementType = UInt32(truncatingIfNeeded: flags >> 32)
                    let elementCount = Int(UInt32(truncatingIfNeeded: flags))
                    if elementType == loadInfo64,
                       elementCount > 0,
                       currentTask?.executableUUID == nil {
                        let padding = Int(type - arrayTypeRange.lowerBound)
                        let dataSize = payloadSize - padding
                        let elementSize = dataSize / elementCount
                        if dataSize >= 0, elementSize >= 24 {
                            currentTask?.executableUUID = uuid(
                                at: payloadOffset + 8,
                                base: base,
                                limit: bytes.count
                            )
                        }
                    }
                } else if type == taskSnapshot, payloadSize >= 120 {
                    guard
                        let uniquePID: UInt64 = readLittleEndian(
                            from: base,
                            at: payloadOffset,
                            limit: bytes.count
                        ),
                        let pid: Int32 = readLittleEndian(
                            from: base,
                            at: payloadOffset + 84,
                            limit: bytes.count
                        )
                    else {
                        throw ATRCProcessParserError.malformedStackshot
                    }

                    let name = nullTerminatedString(
                        at: payloadOffset + 88,
                        maximumLength: 32,
                        bytes: bytes
                    )
                    let uid: UInt32? = payloadSize >= 124
                        ? readLittleEndian(from: base, at: payloadOffset + 120, limit: bytes.count)
                        : nil
                    let gid: UInt32? = payloadSize >= 128
                        ? readLittleEndian(from: base, at: payloadOffset + 124, limit: bytes.count)
                        : nil
                    let parentPID: Int32? = payloadSize >= 132
                        ? readLittleEndian(from: base, at: payloadOffset + 128, limit: bytes.count)
                        : nil

                    snapshots.append(
                        TaskSnapshot(
                            uniquePID: uniquePID,
                            pid: pid,
                            parentPID: parentPID,
                            uid: uid,
                            gid: gid,
                            name: name,
                            executableUUID: currentTask?.executableUUID
                        )
                    )
                }

                let next = payloadOffset + payloadSize
                guard next > cursor else {
                    throw ATRCProcessParserError.malformedStackshot
                }
                cursor = next
                if type == bufferEnd { break }
            }

            return snapshots
        }
    }

    private static func executablePathMap(in data: Data) -> [UUID: String] {
        let plistOffsets = data.withUnsafeBytes { rawBuffer -> [Int] in
            let bytes = rawBuffer.bindMemory(to: UInt8.self)
            return allOffsets(of: binaryPlistMagic, in: bytes)
        }

        var result: [UUID: String] = [:]
        for offset in plistOffsets where offset >= 8 {
            guard let lengthValue: UInt64 = data.withUnsafeBytes({ rawBuffer in
                guard let base = rawBuffer.baseAddress else { return nil }
                return readLittleEndian(from: base, at: offset - 8, limit: rawBuffer.count)
            }) else {
                continue
            }

            guard lengthValue <= UInt64(Int.max) else { continue }
            let length = Int(lengthValue)
            guard length >= binaryPlistMagic.count, offset <= data.count - length else {
                continue
            }

            let plistData = data.subdata(in: offset..<(offset + length))
            guard let object = try? PropertyListSerialization.propertyList(
                from: plistData,
                options: [],
                format: nil
            ) else {
                continue
            }
            collectExecutablePaths(from: object, into: &result)
        }
        return result
    }

    private static func collectExecutablePaths(
        from object: Any,
        into result: inout [UUID: String]
    ) {
        if let dictionary = object as? [String: Any] {
            if let path = dictionary["Path"] as? String,
               let images = dictionary["Images"] as? [String: Any] {
                for imageValue in images.values {
                    guard
                        let image = imageValue as? [String: Any],
                        let uuidString = image["UUID_String"] as? String,
                        let executableUUID = UUID(uuidString: uuidString)
                    else {
                        continue
                    }
                    result[executableUUID] = path
                }
            }
            for value in dictionary.values {
                collectExecutablePaths(from: value, into: &result)
            }
        } else if let array = object as? [Any] {
            for value in array {
                collectExecutablePaths(from: value, into: &result)
            }
        }
    }

    private static func readLittleEndian<T: FixedWidthInteger>(
        from base: UnsafeRawPointer,
        at offset: Int,
        limit: Int
    ) -> T? {
        let size = MemoryLayout<T>.size
        guard offset >= 0, offset <= limit - size else { return nil }
        return base.loadUnaligned(fromByteOffset: offset, as: T.self).littleEndian
    }

    private static func uuid(
        at offset: Int,
        base: UnsafeRawPointer,
        limit: Int
    ) -> UUID? {
        guard offset >= 0, offset <= limit - 16 else { return nil }
        let pointer = base.advanced(by: offset).assumingMemoryBound(to: UInt8.self)
        return UUID(uuid: (
            pointer[0], pointer[1], pointer[2], pointer[3],
            pointer[4], pointer[5], pointer[6], pointer[7],
            pointer[8], pointer[9], pointer[10], pointer[11],
            pointer[12], pointer[13], pointer[14], pointer[15]
        ))
    }

    private static func nullTerminatedString(
        at offset: Int,
        maximumLength: Int,
        bytes: UnsafeBufferPointer<UInt8>
    ) -> String {
        guard offset >= 0, offset < bytes.count else { return "" }
        let availableLength = min(maximumLength, bytes.count - offset)
        let value = UnsafeBufferPointer(start: bytes.baseAddress! + offset, count: availableLength)
        let length = value.firstIndex(of: 0) ?? value.endIndex
        return String(decoding: value[..<length], as: UTF8.self)
    }

    private static func firstOffset(
        of needle: [UInt8],
        in bytes: UnsafeBufferPointer<UInt8>
    ) -> Int? {
        guard !needle.isEmpty, needle.count <= bytes.count else { return nil }
        let finalStart = bytes.count - needle.count
        for offset in 0...finalStart where bytes[offset] == needle[0] {
            var matched = true
            for index in 1..<needle.count where bytes[offset + index] != needle[index] {
                matched = false
                break
            }
            if matched { return offset }
        }
        return nil
    }

    private static func allOffsets(
        of needle: [UInt8],
        in bytes: UnsafeBufferPointer<UInt8>
    ) -> [Int] {
        guard !needle.isEmpty, needle.count <= bytes.count else { return [] }
        let finalStart = bytes.count - needle.count
        var offsets: [Int] = []
        for offset in 0...finalStart where bytes[offset] == needle[0] {
            var matched = true
            for index in 1..<needle.count where bytes[offset + index] != needle[index] {
                matched = false
                break
            }
            if matched { offsets.append(offset) }
        }
        return offsets
    }
}
