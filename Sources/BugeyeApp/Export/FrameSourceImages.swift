import BugeyeCore
import CoreGraphics
import CoreVideo
import Foundation
import VideoToolbox

/// Pixel buffer ↔ `CGImage` for the compositor (export X1, X3). Source and output buffers are 32BGRA, and both the
/// source image and the output context are tagged `CGColorSpace.itur_709`, so Core Graphics converts nothing between
/// them.
enum FrameSourceImages {
    /// BT.709, the colour space Wave 1 tags recordings with.
    static var colorSpace: CGColorSpace { CGColorSpace(name: CGColorSpace.itur_709)! }

    /// 32BGRA, IOSurface-backed: the compositor's source and render-context attributes.
    static var bgraAttributes: [String: any Sendable] {
        [
            kCVPixelBufferPixelFormatTypeKey as String: kCVPixelFormatType_32BGRA,
            kCVPixelBufferIOSurfacePropertiesKey as String: [String: any Sendable](),
        ]
    }

    static let bitmapInfo = CGImageAlphaInfo.premultipliedFirst.rawValue | CGBitmapInfo.byteOrder32Little.rawValue

    /// The buffer as an image tagged BT.709 (`VTCreateCGImageFromCVPixelBuffer`); nil when VideoToolbox refuses it
    /// or the image can't be re-tagged (an untagged image would bring back the conversion X3 forbids).
    static func cgImage(_ buffer: CVPixelBuffer) -> CGImage? {
        var image: CGImage?
        let status = VTCreateCGImageFromCVPixelBuffer(buffer, options: nil, imageOut: &image)
        guard status == noErr, let image else { return nil }
        return image.copy(colorSpace: colorSpace)
    }

    /// Runs `body` with a `CGContext` over the buffer's locked bytes (premultiplied first, 32-bit little endian,
    /// BT.709, high interpolation); nil when the buffer isn't 32BGRA or the context can't be made.
    static func withContext<T>(_ buffer: CVPixelBuffer, _ body: (CGContext) -> T) -> T? {
        guard CVPixelBufferGetPixelFormatType(buffer) == kCVPixelFormatType_32BGRA else { return nil }
        guard CVPixelBufferLockBaseAddress(buffer, []) == kCVReturnSuccess else { return nil }
        defer { CVPixelBufferUnlockBaseAddress(buffer, []) }
        guard let base = CVPixelBufferGetBaseAddress(buffer),
            let context = CGContext(
                data: base, width: CVPixelBufferGetWidth(buffer), height: CVPixelBufferGetHeight(buffer),
                bitsPerComponent: 8, bytesPerRow: CVPixelBufferGetBytesPerRow(buffer), space: colorSpace,
                bitmapInfo: bitmapInfo)
        else { return nil }
        context.interpolationQuality = .high
        return body(context)
    }
}
