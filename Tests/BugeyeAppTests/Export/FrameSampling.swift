@preconcurrency import AVFoundation
import BugeyeCore
import CoreGraphics
import CoreVideo
import Foundation
import ImageIO
import MacAdapters
import Testing

/// Reading frames back in the export's tests.
enum FrameSampling {
    struct Failure: Error, CustomStringConvertible {
        let description: String
        init(_ description: String) { self.description = description }
    }

    /// The movie's frame at `seconds` (zero tolerance), drawn into sRGB RGBA8.
    static func frame(_ url: URL, at seconds: Double) async throws -> PixelBuffer {
        let generator = AVAssetImageGenerator(asset: AVURLAsset(url: url))
        generator.requestedTimeToleranceBefore = .zero
        generator.requestedTimeToleranceAfter = .zero
        let (image, _) = try await generator.image(at: CMTime(seconds: seconds, preferredTimescale: 600))
        guard let pixels = PixelBufferImages.pixelBuffer(image) else { throw Failure("couldn't read the frame") }
        return pixels
    }

    /// A 32BGRA buffer (IOSurface-backed) filled with one BT.709 colour.
    static func bgraBuffer(width: Int, height: Int, fill: RGBA8) throws -> CVPixelBuffer {
        var buffer: CVPixelBuffer?
        let attributes: [String: Any] = [kCVPixelBufferIOSurfacePropertiesKey as String: [String: Any]()]
        let status = CVPixelBufferCreate(
            kCFAllocatorDefault, width, height, kCVPixelFormatType_32BGRA, attributes as CFDictionary, &buffer)
        guard status == kCVReturnSuccess, let buffer else { throw Failure("no pixel buffer (\(status))") }
        CVPixelBufferLockBaseAddress(buffer, [])
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        let base = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
        let rowBytes = CVPixelBufferGetBytesPerRow(buffer)
        for y in 0..<height {
            for x in 0..<width {
                let offset = y * rowBytes + x * 4
                base[offset] = fill.blue
                base[offset + 1] = fill.green
                base[offset + 2] = fill.red
                base[offset + 3] = 255
            }
        }
        return buffer
    }

    /// One pixel of a 32BGRA buffer, top-left origin.
    static func pixel(_ buffer: CVPixelBuffer, x: Int, y: Int) -> RGBA8 {
        CVPixelBufferLockBaseAddress(buffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(buffer, .readOnly) }
        let base = CVPixelBufferGetBaseAddress(buffer)!.assumingMemoryBound(to: UInt8.self)
        let offset = y * CVPixelBufferGetBytesPerRow(buffer) + x * 4
        return RGBA8(red: base[offset + 2], green: base[offset + 1], blue: base[offset], alpha: base[offset + 3])
    }

    static func isClose(_ a: RGBA8, _ b: RGBA8, within levels: Int) -> Bool {
        abs(Int(a.red) - Int(b.red)) <= levels && abs(Int(a.green) - Int(b.green)) <= levels
            && abs(Int(a.blue) - Int(b.blue)) <= levels
    }

    /// Red clearly dominates: what a pure red composer looks like after an encode.
    static func isRed(_ p: RGBA8) -> Bool { p.red > 180 && p.green < 70 && p.blue < 70 }
    static func isGreen(_ p: RGBA8) -> Bool { p.green > 180 && p.red < 70 && p.blue < 70 }
}

extension FrameSampling {
    /// The first frame of a GIF as sRGB RGBA8.
    static func firstGifFrame(_ url: URL) throws -> PixelBuffer {
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil),
            let image = CGImageSourceCreateImageAtIndex(source, 0, nil),
            let pixels = PixelBufferImages.pixelBuffer(image)
        else { throw Failure("couldn't read the GIF") }
        return pixels
    }

    /// Red after a palette: red clearly above green and blue.
    static func isRedish(_ p: RGBA8) -> Bool { Int(p.red) > Int(p.green) + 80 && Int(p.red) > Int(p.blue) + 80 }
}
