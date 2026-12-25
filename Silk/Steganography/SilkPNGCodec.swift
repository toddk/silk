import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

enum SilkPNGCodecError: Error, Equatable {
    case invalidImageData
    case unsupportedImageFormat
    case imageTooLarge
    case requiresOpaquePixels
    case encodingFailed
}

nonisolated struct SilkPNGCodec: Sendable {
    static let maximumPixelCount = 40_000_000

    func decode(_ data: Data) throws -> RGBA8PixelBuffer {
        try decode(data, requiresPNG: true)
    }

    func normalizeImage(_ data: Data) throws -> RGBA8PixelBuffer {
        try decode(data, requiresPNG: false)
    }

    private func decode(
        _ data: Data,
        requiresPNG: Bool
    ) throws -> RGBA8PixelBuffer {
        guard !data.isEmpty else {
            throw SilkPNGCodecError.invalidImageData
        }
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else {
            throw SilkPNGCodecError.unsupportedImageFormat
        }
        guard !requiresPNG
                || CGImageSourceGetType(source) == UTType.png.identifier as CFString else {
            throw SilkPNGCodecError.unsupportedImageFormat
        }
        guard let image = CGImageSourceCreateImageAtIndex(source, 0, nil) else {
            throw SilkPNGCodecError.invalidImageData
        }

        let width = image.width
        let height = image.height
        let (pixelCount, pixelCountOverflow) = width.multipliedReportingOverflow(by: height)
        let (byteCount, byteCountOverflow) = pixelCount.multipliedReportingOverflow(by: 4)
        guard !pixelCountOverflow,
              !byteCountOverflow,
              pixelCount <= Self.maximumPixelCount else {
            throw SilkPNGCodecError.imageTooLarge
        }

        var pixels = Data(repeating: 0xFF, count: byteCount)
        let rendered = pixels.withUnsafeMutableBytes { bytes -> Bool in
            guard let baseAddress = bytes.baseAddress,
                  let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
                  let context = CGContext(
                      data: baseAddress,
                      width: width,
                      height: height,
                      bitsPerComponent: 8,
                      bytesPerRow: width * 4,
                      space: colorSpace,
                      bitmapInfo: CGBitmapInfo.byteOrder32Big.rawValue
                          | CGImageAlphaInfo.premultipliedLast.rawValue
                  ) else {
                return false
            }

            // Silk's canonical working copy is opaque. Compositing transparent
            // pixels over white keeps every RGB channel safe for LSB storage.
            context.setFillColor(CGColor(gray: 1, alpha: 1))
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            context.interpolationQuality = .none
            context.draw(
                image,
                in: CGRect(x: 0, y: 0, width: width, height: height)
            )
            return true
        }

        guard rendered else {
            throw SilkPNGCodecError.invalidImageData
        }
        return try RGBA8PixelBuffer(width: width, height: height, pixels: pixels)
    }

    func encode(_ buffer: RGBA8PixelBuffer) throws -> Data {
        guard stride(from: 3, to: buffer.pixels.count, by: 4).allSatisfy({
            buffer.pixels[$0] == 0xFF
        }) else {
            throw SilkPNGCodecError.requiresOpaquePixels
        }
        guard let colorSpace = CGColorSpace(name: CGColorSpace.sRGB),
              let provider = CGDataProvider(data: buffer.pixels as CFData),
              let image = CGImage(
                  width: buffer.width,
                  height: buffer.height,
                  bitsPerComponent: 8,
                  bitsPerPixel: 32,
                  bytesPerRow: buffer.width * 4,
                  space: colorSpace,
                  bitmapInfo: CGBitmapInfo(
                      rawValue: CGBitmapInfo.byteOrder32Big.rawValue
                          | CGImageAlphaInfo.premultipliedLast.rawValue
                  ),
                  provider: provider,
                  decode: nil,
                  shouldInterpolate: false,
                  intent: .defaultIntent
              ) else {
            throw SilkPNGCodecError.encodingFailed
        }

        let output = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(
            output,
            UTType.png.identifier as CFString,
            1,
            nil
        ) else {
            throw SilkPNGCodecError.encodingFailed
        }

        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else {
            throw SilkPNGCodecError.encodingFailed
        }
        return output as Data
    }
}
