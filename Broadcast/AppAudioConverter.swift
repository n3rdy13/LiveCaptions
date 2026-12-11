import Foundation
import CoreMedia
import AudioToolbox

/// Turns ReplayKit's app-audio buffers (often 44.1/48 kHz, stereo, 16-bit,
/// sometimes big-endian) into 16 kHz mono Int16.
final class AppAudioConverter {
    private let targetRate: Double
    private var output: [Int16] = []
    private var accumulator: Float = 0
    private var accumulatedCount = 0
    private var position: Double = 0
    private var loggedFormat = false

    init(targetRate: Double) {
        self.targetRate = targetRate
        output.reserveCapacity(8_192)
    }

    func process(_ sampleBuffer: CMSampleBuffer, sink: (UnsafeBufferPointer<Int16>, Float) -> Void) {
        guard let description = CMSampleBufferGetFormatDescription(sampleBuffer),
              let asbdPointer = CMAudioFormatDescriptionGetStreamBasicDescription(description) else { return }
        let asbd = asbdPointer.pointee
        guard asbd.mFormatID == AudioFormatID(kAudioFormatLinearPCM), asbd.mSampleRate > 0 else { return }

        let flags = asbd.mFormatFlags
        let isFloat = flags & AudioFormatFlags(kAudioFormatFlagIsFloat) != 0
        let bigEndian = flags & AudioFormatFlags(kAudioFormatFlagIsBigEndian) != 0
        let nonInterleaved = flags & AudioFormatFlags(kAudioFormatFlagIsNonInterleaved) != 0
        let bytesPerSample = Int(asbd.mBitsPerChannel) / 8
        let channels = max(1, Int(asbd.mChannelsPerFrame))

        if !loggedFormat {
            loggedFormat = true
            SharedLog.write("broadcast", "App audio: \(Int(asbd.mSampleRate)) Hz, \(channels) ch, \(asbd.mBitsPerChannel) bit, float \(isFloat), big-endian \(bigEndian), non-interleaved \(nonInterleaved)")
        }
        guard bytesPerSample == 2 || bytesPerSample == 4 else { return }

        var sizeNeeded = 0
        var status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer, bufferListSizeNeededOut: &sizeNeeded, bufferListOut: nil, bufferListSize: 0,
            blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: nil)
        guard status == noErr, sizeNeeded > 0 else { return }

        let rawList = UnsafeMutableRawPointer.allocate(byteCount: sizeNeeded, alignment: MemoryLayout<AudioBufferList>.alignment)
        defer { rawList.deallocate() }
        let listPointer = rawList.bindMemory(to: AudioBufferList.self, capacity: 1)
        var blockBuffer: CMBlockBuffer?
        status = CMSampleBufferGetAudioBufferListWithRetainedBlockBuffer(
            sampleBuffer, bufferListSizeNeededOut: nil, bufferListOut: listPointer, bufferListSize: sizeNeeded,
            blockBufferAllocator: nil, blockBufferMemoryAllocator: nil, flags: 0, blockBufferOut: &blockBuffer)
        guard status == noErr else { return }
        let buffers = UnsafeMutableAudioBufferListPointer(listPointer)

        func readSample(_ data: UnsafeRawPointer, _ index: Int) -> Float {
            if isFloat {
                guard bytesPerSample == 4 else { return 0 }
                var bits = data.load(fromByteOffset: index * 4, as: UInt32.self)
                if bigEndian { bits = bits.byteSwapped }
                return Float(bitPattern: bits)
            }
            if bytesPerSample == 2 {
                var bits = data.load(fromByteOffset: index * 2, as: UInt16.self)
                if bigEndian { bits = bits.byteSwapped }
                return Float(Int16(bitPattern: bits)) / 32_768
            }
            var bits = data.load(fromByteOffset: index * 4, as: UInt32.self)
            if bigEndian { bits = bits.byteSwapped }
            return Float(Int32(bitPattern: bits)) / 2_147_483_648
        }

        let ratio = asbd.mSampleRate / targetRate
        var sumOfSquares: Float = 0
        output.removeAll(keepingCapacity: true)

        func push(_ sample: Float) {
            accumulator += sample
            accumulatedCount += 1
            position += 1
            if position >= ratio {
                position -= ratio
                let value = max(-1, min(1, accumulator / Float(accumulatedCount)))
                output.append(Int16(value * 32_767))
                sumOfSquares += value * value
                accumulator = 0
                accumulatedCount = 0
            }
        }

        if nonInterleaved {
            let count = min(channels, buffers.count)
            guard count > 0 else { return }
            var frames = Int.max
            for index in 0..<count { frames = min(frames, Int(buffers[index].mDataByteSize) / bytesPerSample) }
            for frame in 0..<frames {
                var mixed: Float = 0
                for index in 0..<count {
                    if let data = buffers[index].mData { mixed += readSample(UnsafeRawPointer(data), frame) }
                }
                push(mixed / Float(count))
            }
        } else {
            guard let first = buffers.first, let data = first.mData else { return }
            let pointer = UnsafeRawPointer(data)
            let frames = Int(first.mDataByteSize) / (bytesPerSample * channels)
            for frame in 0..<frames {
                var mixed: Float = 0
                for channel in 0..<channels { mixed += readSample(pointer, frame * channels + channel) }
                push(mixed / Float(channels))
            }
        }

        guard !output.isEmpty else { return }
        let level = min(1, sqrt(sumOfSquares / Float(output.count)) * 4)
        output.withUnsafeBufferPointer { sink($0, level) }
    }
}
