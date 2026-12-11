import Foundation

/// A ring buffer of 16-bit mono audio in a memory-mapped file inside the App Group.
/// The broadcast extension writes to it and the app reads from it.
final class AudioRing {
    static let headerSize = 64
    static let capacity = 640_000 // 20 seconds of 16 kHz Int16 audio

    private let base: UnsafeMutableRawPointer
    private let fd: Int32
    private let totalSize: Int

    // Header layout (byte offsets)
    private enum Offset {
        static let magic = 0          // UInt32
        static let state = 4          // UInt32: 0 idle, 1 broadcasting
        static let writeTotal = 8     // UInt64: total bytes ever written
        static let heartbeat = 16     // Double: last time the extension was alive
        static let stopRequested = 24 // UInt32: app asks the extension to stop
        static let level = 28         // Float: recent loudness, 0...1
    }

    private static let magicValue: UInt32 = 0x4C43_4150 // "LCAP"

    init?(url: URL) {
        totalSize = AudioRing.headerSize + AudioRing.capacity
        let descriptor = open(url.path, O_RDWR | O_CREAT, 0o644)
        guard descriptor >= 0 else { return nil }
        var info = stat()
        if fstat(descriptor, &info) != 0 || Int(info.st_size) != totalSize {
            if ftruncate(descriptor, off_t(totalSize)) != 0 {
                close(descriptor)
                return nil
            }
        }
        guard let pointer = mmap(nil, totalSize, PROT_READ | PROT_WRITE, MAP_SHARED, descriptor, 0),
              pointer != UnsafeMutableRawPointer(bitPattern: -1) else {
            close(descriptor)
            return nil
        }
        fd = descriptor
        base = pointer
        if base.load(fromByteOffset: Offset.magic, as: UInt32.self) != AudioRing.magicValue {
            memset(base, 0, AudioRing.headerSize)
            base.storeBytes(of: AudioRing.magicValue, toByteOffset: Offset.magic, as: UInt32.self)
        }
    }

    deinit {
        munmap(base, totalSize)
        close(fd)
    }

    var state: UInt32 {
        get { base.load(fromByteOffset: Offset.state, as: UInt32.self) }
        set { base.storeBytes(of: newValue, toByteOffset: Offset.state, as: UInt32.self) }
    }

    var writeTotal: UInt64 {
        get { base.load(fromByteOffset: Offset.writeTotal, as: UInt64.self) }
        set { base.storeBytes(of: newValue, toByteOffset: Offset.writeTotal, as: UInt64.self) }
    }

    var heartbeat: Double {
        get { base.load(fromByteOffset: Offset.heartbeat, as: Double.self) }
        set { base.storeBytes(of: newValue, toByteOffset: Offset.heartbeat, as: Double.self) }
    }

    var stopRequested: UInt32 {
        get { base.load(fromByteOffset: Offset.stopRequested, as: UInt32.self) }
        set { base.storeBytes(of: newValue, toByteOffset: Offset.stopRequested, as: UInt32.self) }
    }

    var level: Float {
        get { base.load(fromByteOffset: Offset.level, as: Float.self) }
        set { base.storeBytes(of: newValue, toByteOffset: Offset.level, as: Float.self) }
    }

    /// Writer side (broadcast extension).
    func write(_ samples: UnsafeBufferPointer<Int16>) {
        guard let source = samples.baseAddress, !samples.isEmpty else { return }
        let raw = UnsafeRawPointer(source)
        let byteCount = samples.count * 2
        var total = writeTotal
        var copied = 0
        while copied < byteCount {
            let position = Int(total % UInt64(AudioRing.capacity))
            let chunk = min(byteCount - copied, AudioRing.capacity - position)
            (base + AudioRing.headerSize + position).copyMemory(from: raw + copied, byteCount: chunk)
            copied += chunk
            total += UInt64(chunk)
        }
        writeTotal = total
    }

    /// Reader side (app). Returns new samples since `cursor` and moves the cursor on.
    func read(from cursor: inout UInt64, maxBytes: Int) -> [Int16] {
        let total = writeTotal
        if cursor > total { cursor = total }
        var available = total - cursor
        // If the app fell far behind, skip ahead rather than read overwritten audio.
        let safeLimit = UInt64(AudioRing.capacity - 64_000)
        if available > safeLimit {
            cursor = total - UInt64(32_000)
            available = total - cursor
        }
        let byteCount = Int(min(available, UInt64(maxBytes))) & ~1
        guard byteCount > 0 else { return [] }
        var output = [Int16](repeating: 0, count: byteCount / 2)
        var position = cursor
        output.withUnsafeMutableBytes { destination in
            guard let target = destination.baseAddress else { return }
            var copied = 0
            while copied < byteCount {
                let offset = Int(position % UInt64(AudioRing.capacity))
                let chunk = min(byteCount - copied, AudioRing.capacity - offset)
                (target + copied).copyMemory(from: base + AudioRing.headerSize + offset, byteCount: chunk)
                copied += chunk
                position += UInt64(chunk)
            }
        }
        cursor = position
        return output
    }
}
