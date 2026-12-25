import CryptoKit
import Foundation

enum RGBA8PixelBufferError: Error, Equatable {
    case invalidDimensions
    case invalidPixelData
}

nonisolated struct RGBA8PixelBuffer: Equatable, Sendable {
    let width: Int
    let height: Int
    private(set) var pixels: Data

    init(width: Int, height: Int, pixels: Data) throws {
        guard width > 0, height > 0 else {
            throw RGBA8PixelBufferError.invalidDimensions
        }

        let (pixelCount, pixelCountOverflow) = width.multipliedReportingOverflow(by: height)
        let (expectedByteCount, byteCountOverflow) = pixelCount.multipliedReportingOverflow(by: 4)
        guard !pixelCountOverflow,
              !byteCountOverflow,
              pixels.count == expectedByteCount else {
            throw RGBA8PixelBufferError.invalidPixelData
        }

        self.width = width
        self.height = height
        self.pixels = pixels
    }

    var eligibleChannelCount: Int {
        (pixels.count / 4) * 3
    }

    subscript(eligibleChannel channel: Int) -> UInt8 {
        get {
            pixels[byteOffset(forEligibleChannel: channel)]
        }
        set {
            pixels[byteOffset(forEligibleChannel: channel)] = newValue
        }
    }

    private func byteOffset(forEligibleChannel channel: Int) -> Int {
        let pixelIndex = channel / 3
        let componentIndex = channel % 3
        return pixelIndex * 4 + componentIndex
    }
}

nonisolated struct SilkEmbeddingCapacity: Equatable, Sendable {
    let eligibleBitCount: Int

    var payloadByteCount: Int {
        eligibleBitCount / 8
    }
}

enum SilkEmbeddingError: Error, Equatable {
    case invalidBootstrapLength
    case invalidSeed
    case insufficientCapacity(requiredBits: Int, availableBits: Int)
}

nonisolated protocol SilkEmbedding: Sendable {
    func capacity(of buffer: RGBA8PixelBuffer) -> SilkEmbeddingCapacity

    func embed(
        _ container: Data,
        bootstrapByteCount: Int,
        seed: Data,
        in source: RGBA8PixelBuffer
    ) throws -> RGBA8PixelBuffer

    func extractBootstrap(
        byteCount: Int,
        from buffer: RGBA8PixelBuffer
    ) throws -> Data

    func extractBody(
        byteCount: Int,
        bootstrapByteCount: Int,
        seed: Data,
        from buffer: RGBA8PixelBuffer
    ) throws -> Data
}

nonisolated struct SilkLSBEmbeddingService: SilkEmbedding {
    func capacity(of buffer: RGBA8PixelBuffer) -> SilkEmbeddingCapacity {
        SilkEmbeddingCapacity(eligibleBitCount: buffer.eligibleChannelCount)
    }

    func embed(
        _ container: Data,
        bootstrapByteCount: Int,
        seed: Data,
        in source: RGBA8PixelBuffer
    ) throws -> RGBA8PixelBuffer {
        guard bootstrapByteCount > 0, bootstrapByteCount <= container.count else {
            throw SilkEmbeddingError.invalidBootstrapLength
        }
        guard !seed.isEmpty else {
            throw SilkEmbeddingError.invalidSeed
        }

        let bootstrapBitCount = try bitCount(forByteCount: bootstrapByteCount)
        let containerBitCount = try bitCount(forByteCount: container.count)
        guard containerBitCount <= source.eligibleChannelCount else {
            throw SilkEmbeddingError.insufficientCapacity(
                requiredBits: containerBitCount,
                availableBits: source.eligibleChannelCount
            )
        }

        var result = source
        write(
            container.prefix(bootstrapByteCount),
            into: &result,
            channels: 0 ..< bootstrapBitCount
        )

        let body = container.dropFirst(bootstrapByteCount)
        let availableBodyChannels = source.eligibleChannelCount - bootstrapBitCount
        let bodyChannels = try traversal(
            count: body.count * 8,
            availableChannelCount: availableBodyChannels,
            seed: seed
        ).map { $0 + bootstrapBitCount }
        write(body, into: &result, channels: bodyChannels)

        return result
    }

    func extractBootstrap(
        byteCount: Int,
        from buffer: RGBA8PixelBuffer
    ) throws -> Data {
        guard byteCount > 0 else {
            throw SilkEmbeddingError.invalidBootstrapLength
        }

        let requiredBits = try bitCount(forByteCount: byteCount)
        guard requiredBits <= buffer.eligibleChannelCount else {
            throw SilkEmbeddingError.insufficientCapacity(
                requiredBits: requiredBits,
                availableBits: buffer.eligibleChannelCount
            )
        }

        return read(byteCount: byteCount, from: buffer, channels: 0 ..< requiredBits)
    }

    func extractBody(
        byteCount: Int,
        bootstrapByteCount: Int,
        seed: Data,
        from buffer: RGBA8PixelBuffer
    ) throws -> Data {
        guard byteCount >= 0, bootstrapByteCount > 0 else {
            throw SilkEmbeddingError.invalidBootstrapLength
        }
        guard !seed.isEmpty else {
            throw SilkEmbeddingError.invalidSeed
        }

        let bootstrapBitCount = try bitCount(forByteCount: bootstrapByteCount)
        let bodyBitCount = try bitCount(forByteCount: byteCount)
        let availableBodyChannels = buffer.eligibleChannelCount - bootstrapBitCount
        guard bootstrapBitCount <= buffer.eligibleChannelCount,
              bodyBitCount <= availableBodyChannels else {
            throw SilkEmbeddingError.insufficientCapacity(
                requiredBits: bootstrapBitCount + bodyBitCount,
                availableBits: buffer.eligibleChannelCount
            )
        }

        let channels = try traversal(
            count: bodyBitCount,
            availableChannelCount: availableBodyChannels,
            seed: seed
        ).map { $0 + bootstrapBitCount }
        return read(byteCount: byteCount, from: buffer, channels: channels)
    }

    private func bitCount(forByteCount byteCount: Int) throws -> Int {
        let (bitCount, overflow) = byteCount.multipliedReportingOverflow(by: 8)
        guard byteCount >= 0, !overflow else {
            throw SilkEmbeddingError.insufficientCapacity(
                requiredBits: Int.max,
                availableBits: 0
            )
        }
        return bitCount
    }

    private func traversal(
        count: Int,
        availableChannelCount: Int,
        seed: Data
    ) throws -> [Int] {
        guard count <= availableChannelCount else {
            throw SilkEmbeddingError.insufficientCapacity(
                requiredBits: count,
                availableBits: availableChannelCount
            )
        }
        guard count > 0 else {
            return []
        }

        var generator = HMACCounterGenerator(seed: seed)
        var swaps: [Int: Int] = [:]
        swaps.reserveCapacity(count)
        var result: [Int] = []
        result.reserveCapacity(count)

        for index in 0 ..< count {
            let remaining = availableChannelCount - index
            let offset = generator.next(upperBound: remaining)
            let selectedIndex = index + offset
            let selectedValue = swaps[selectedIndex] ?? selectedIndex
            let currentValue = swaps[index] ?? index

            swaps[selectedIndex] = currentValue
            swaps.removeValue(forKey: index)
            result.append(selectedValue)
        }

        return result
    }

    private func write<C: Collection, S: Sequence>(
        _ data: C,
        into buffer: inout RGBA8PixelBuffer,
        channels: S
    ) where C.Element == UInt8, S.Element == Int {
        for (bitIndex, channel) in channels.enumerated() {
            let byteIndex = data.index(data.startIndex, offsetBy: bitIndex / 8)
            let shift = 7 - (bitIndex % 8)
            let bit = (data[byteIndex] >> shift) & 1
            buffer[eligibleChannel: channel] =
                (buffer[eligibleChannel: channel] & 0xFE) | bit
        }
    }

    private func read<S: Sequence>(
        byteCount: Int,
        from buffer: RGBA8PixelBuffer,
        channels: S
    ) -> Data where S.Element == Int {
        var result = Data(repeating: 0, count: byteCount)

        for (bitIndex, channel) in channels.enumerated() {
            let byteIndex = bitIndex / 8
            let shift = 7 - (bitIndex % 8)
            let bit = buffer[eligibleChannel: channel] & 1
            result[byteIndex] |= bit << shift
        }

        return result
    }
}

nonisolated private struct HMACCounterGenerator {
    private let key: SymmetricKey
    private var counter: UInt64 = 0
    private var bufferedBytes: [UInt8] = []
    private var offset = 0

    init(seed: Data) {
        key = SymmetricKey(data: seed)
    }

    mutating func next(upperBound: Int) -> Int {
        precondition(upperBound > 0)
        let bound = UInt64(upperBound)
        let rejectionThreshold = UInt64.max - (UInt64.max % bound)

        while true {
            let candidate = nextUInt64()
            if candidate < rejectionThreshold {
                return Int(candidate % bound)
            }
        }
    }

    private mutating func nextUInt64() -> UInt64 {
        if bufferedBytes.count - offset < MemoryLayout<UInt64>.size {
            refill()
        }

        var value: UInt64 = 0
        for byte in bufferedBytes[offset ..< offset + MemoryLayout<UInt64>.size] {
            value = (value << 8) | UInt64(byte)
        }
        offset += MemoryLayout<UInt64>.size
        return value
    }

    private mutating func refill() {
        var message = Data()
        message.append(UInt8((counter >> 56) & 0xFF))
        message.append(UInt8((counter >> 48) & 0xFF))
        message.append(UInt8((counter >> 40) & 0xFF))
        message.append(UInt8((counter >> 32) & 0xFF))
        message.append(UInt8((counter >> 24) & 0xFF))
        message.append(UInt8((counter >> 16) & 0xFF))
        message.append(UInt8((counter >> 8) & 0xFF))
        message.append(UInt8(counter & 0xFF))

        bufferedBytes = Array(HMAC<SHA256>.authenticationCode(for: message, using: key))
        offset = 0
        counter &+= 1
    }
}
