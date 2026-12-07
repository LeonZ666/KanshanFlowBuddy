import CoreGraphics
import Foundation
import ImageIO

/// Separates the eye and foreleg once from a single grounded pose. The body
/// stays the same across idle, gaze tracking and contact.
enum KanshanArtworkRig {
    struct Layers {
        let body: CGImage
        let eyes: CGImage
        let paw: CGImage
        let eye: CGPoint
        let joint: CGPoint
    }

    static let resting: Layers? = {
        guard let url = Bundle.main.url(forResource: "look-around", withExtension: "gif"),
              let source = CGImageSourceCreateWithURL(url as CFURL, nil),
              let image = CGImageSourceCreateImageAtIndex(source, 36, nil) else { return nil }
        return makeLayers(image)
    }()

    private static func makeLayers(_ image: CGImage) -> Layers? {
        let width = image.width
        let height = image.height
        guard width == 320, height == 320 else { return nil }
        let rowBytes = width * 4
        let info = CGImageAlphaInfo.premultipliedLast.rawValue | CGBitmapInfo.byteOrder32Big.rawValue
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8,
                                      bytesPerRow: rowBytes, space: colorSpace, bitmapInfo: info),
              let pixels = context.data else { return nil }
        context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        let original = Array(UnsafeBufferPointer(start: pixels.assumingMemoryBound(to: UInt8.self),
                                                  count: rowBytes * height))
        var body = original
        var eyes = [UInt8](repeating: 0, count: original.count)
        var paw = eyes

        func pixel(_ x: Int, _ y: Int) -> Int { y * rowBytes + x * 4 }
        func luma(_ index: Int) -> Double {
            Double(max(original[index], original[index + 1], original[index + 2]))
        }

        // Keep the cheeks in the body layer. Reconstruct only the small area
        // occluded by each pupil from the same row on either side of it.
        let eye = CGPoint(x: 138, y: 132)
        let x = Int(eye.x)
        let y = Int(eye.y)
        for row in (y - 9)...(y + 9) {
            let left = pixel(x - 7, row)
            let right = pixel(x + 7, row)
            for column in (x - 6)...(x + 6) {
                let index = pixel(column, row)
                guard original[index + 3] > 200, luma(index) < 148 else { continue }
                let fraction = Double(column - x + 7) / 14
                for channel in 0..<3 {
                    let reconstructed = Double(original[left + channel]) * (1 - fraction)
                        + Double(original[right + channel]) * fraction
                    body[index + channel] = UInt8(reconstructed.rounded())
                    eyes[index + channel] = original[index + channel]
                }
                eyes[index + 3] = original[index + 3]
            }
        }

        // The near arm is the dark connected shape within this region.
        // The pixels under it stay attached to the body, including the tail.
        let shoulder = 106
        for row in 169...255 {
            for column in (shoulder - 29)...(shoulder + 17) {
                let index = pixel(column, row)
                guard original[index + 3] > 12,
                      luma(index) * 255 / Double(original[index + 3]) < 131 else { continue }
                let left = pixel(shoulder - 29, row)
                let right = pixel(shoulder + 17, row)
                let interior = min(1, max(0, Double(column - shoulder + 8) / 12))
                for channel in 0..<4 {
                    paw[index + channel] = original[index + channel]
                    body[index + channel] = UInt8((Double(original[left + channel]) * (1 - interior)
                        + Double(original[right + channel]) * interior).rounded())
                }
            }
        }

        func render(_ bytes: [UInt8]) -> CGImage? {
            guard let provider = CGDataProvider(data: Data(bytes) as CFData) else { return nil }
            return CGImage(width: width, height: height, bitsPerComponent: 8, bitsPerPixel: 32,
                           bytesPerRow: rowBytes, space: colorSpace, bitmapInfo: CGBitmapInfo(rawValue: info),
                           provider: provider, decode: nil, shouldInterpolate: true, intent: .defaultIntent)
        }
        guard eyes.enumerated().contains(where: { $0.offset % 4 == 3 && $0.element > 0 }),
              paw.enumerated().contains(where: { $0.offset % 4 == 3 && $0.element > 0 }),
              let base = render(body), let eyeLayer = render(eyes), let pawLayer = render(paw) else { return nil }
        return Layers(body: base, eyes: eyeLayer, paw: pawLayer,
                      eye: CGPoint(x: eye.x / CGFloat(width), y: eye.y / CGFloat(height)),
                      joint: CGPoint(x: CGFloat(shoulder) / CGFloat(width), y: 180 / CGFloat(height)))
    }
}
