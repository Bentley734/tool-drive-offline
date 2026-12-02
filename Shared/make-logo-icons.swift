// From the repository root: xcrun swift Shared/make-logo-icons.swift [png-directory [ico-directory]]
import CoreGraphics
import Foundation
import ImageIO
import UniformTypeIdentifiers

private struct Logo: Decodable {
    let id: String
}

private let space = CGColorSpace(name: CGColorSpace.sRGB)!
private let side = 256

private func rgb(_ hex: Int, alpha: CGFloat = 1) -> CGColor {
    let channels = [16, 8, 0].map { CGFloat(hex >> $0 & 255) / 255 }
    return CGColor(colorSpace: space, components: channels + [alpha])!
}

private func render(_ mark: CGImage) throws -> CGImage {
    guard let canvas = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8,
                                 bytesPerRow: 0, space: space,
                                 bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
        throw CocoaError(.fileWriteUnknown)
    }
    let plate = CGRect(x: 25, y: 25, width: 206, height: 206)
    let outline = CGPath(roundedRect: plate, cornerWidth: 46, cornerHeight: 46, transform: nil)
    canvas.saveGState()
    canvas.setShadow(offset: CGSize(width: 0, height: -3), blur: 11, color: rgb(0x000000, alpha: 0.4))
    canvas.setFillColor(rgb(0x131518))
    canvas.addPath(outline)
    canvas.fillPath()
    canvas.restoreGState()
    canvas.addPath(outline)
    canvas.clip()

    let colors = [rgb(0x32383e), rgb(0x21252a), rgb(0x111416)]
    let gradient = CGGradient(colorsSpace: space, colors: colors as CFArray, locations: [0, 0.48, 1])!
    canvas.drawLinearGradient(gradient, start: CGPoint(x: 65, y: 230), end: CGPoint(x: 196, y: 26),
                              options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
    canvas.setStrokeColor(rgb(0x9ec1dd, alpha: 0.10))
    canvas.setLineWidth(0.65)
    for radius in [66, 69, 72, 88, 91, 94, 110, 113, 116, 132, 135, 138] {
        let r = CGFloat(radius)
        canvas.strokeEllipse(in: CGRect(x: 82 - r, y: 164 - r, width: 2 * r, height: 2 * r))
    }

    let scale = min(178 / CGFloat(mark.width), 168 / CGFloat(mark.height))
    let width = CGFloat(mark.width) * scale
    let height = CGFloat(mark.height) * scale
    canvas.interpolationQuality = .high
    canvas.draw(mark, in: CGRect(x: plate.midX - width / 2, y: plate.midY - height / 2, width: width, height: height))

    canvas.setLineWidth(2)
    canvas.setStrokeColor(rgb(0xffffff, alpha: 0.21))
    canvas.addPath(outline)
    canvas.strokePath()
    guard let image = canvas.makeImage() else { throw CocoaError(.fileWriteUnknown) }
    return image
}

private extension Data {
    mutating func appendLittleEndian<T: FixedWidthInteger>(_ value: T) {
        var encoded = value.littleEndian
        Swift.withUnsafeBytes(of: &encoded) { append(contentsOf: $0) }
    }
}

private func windowsBitmap(_ image: CGImage, size: Int) throws -> Data {
    let stride = size * 4
    var pixels = [UInt8](repeating: 0, count: stride * size)
    try pixels.withUnsafeMutableBytes { bytes in
        let layout = CGBitmapInfo.byteOrder32Little.rawValue | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let canvas = CGContext(data: bytes.baseAddress, width: size, height: size, bitsPerComponent: 8,
                                     bytesPerRow: stride, space: space, bitmapInfo: layout) else {
            throw CocoaError(.fileWriteUnknown)
        }
        canvas.interpolationQuality = .high
        canvas.draw(image, in: CGRect(x: 0, y: 0, width: size, height: size))
    }
    // ICO DIBs store bottom-up BGRA rows and a DWORD-aligned one-bit transparency mask.
    let maskStride = ((size + 31) / 32) * 4
    var bitmap = Data()
    var mask = [UInt8](repeating: 0, count: maskStride * size)
    bitmap.appendLittleEndian(UInt32(40))
    bitmap.appendLittleEndian(Int32(size))
    bitmap.appendLittleEndian(Int32(size * 2))
    bitmap.appendLittleEndian(UInt16(1))
    bitmap.appendLittleEndian(UInt16(32))
    bitmap.appendLittleEndian(UInt32(0))
    bitmap.appendLittleEndian(UInt32(pixels.count))
    bitmap.append(Data(repeating: 0, count: 16))
    for row in 0..<size {
        for column in 0..<size {
            let pixel = (size - 1 - row) * stride + column * 4
            let alpha = Int(pixels[pixel + 3])
            if alpha == 0 {
                bitmap.append(contentsOf: [0, 0, 0, 0])
                mask[row * maskStride + column / 8] |= UInt8(0x80 >> (column % 8))
            } else {
                for component in 0..<3 {
                    let straight = (Int(pixels[pixel + component]) * 255 + alpha / 2) / alpha
                    bitmap.append(UInt8(clamping: straight))
                }
                bitmap.append(UInt8(alpha))
            }
        }
    }
    bitmap.append(contentsOf: mask)
    return bitmap
}

private func windowsIcon(_ image: CGImage, png: Data) throws -> Data {
    // Native System.Drawing uses an exact 32px DIB. The additional frames
    // preserve artwork at higher DPI and in the Settings previews.
    let frames = [(32, try windowsBitmap(image, size: 32)), (48, try windowsBitmap(image, size: 48)), (side, png)]
    var icon = Data()
    icon.appendLittleEndian(UInt16(0))
    icon.appendLittleEndian(UInt16(1))
    icon.appendLittleEndian(UInt16(frames.count))
    var offset = 6 + frames.count * 16
    for (size, data) in frames {
        let dimension = UInt8(truncatingIfNeeded: size)
        icon.append(contentsOf: [dimension, dimension, 0, 0])
        icon.appendLittleEndian(UInt16(1))
        icon.appendLittleEndian(UInt16(32))
        icon.appendLittleEndian(UInt32(data.count))
        icon.appendLittleEndian(UInt32(offset))
        offset += data.count
    }
    for (_, data) in frames { icon.append(data) }
    return icon
}

private let files = FileManager.default
private let root = URL(fileURLWithPath: files.currentDirectoryPath, isDirectory: true)
private let artwork = root.appendingPathComponent("iOS App/Resources/ThemeArt", isDirectory: true)
private let paths = Array(CommandLine.arguments.dropFirst())
private let output = paths.first.map { URL(fileURLWithPath: $0, isDirectory: true) }
    ?? root.appendingPathComponent("Shared/AppIcons", isDirectory: true)
private let windows = paths.dropFirst().first.map { URL(fileURLWithPath: $0, isDirectory: true) }
    ?? (paths.isEmpty ? root.appendingPathComponent("Windows App/Icons", isDirectory: true) : nil)
private let logos = try JSONDecoder().decode([Logo].self, from: Data(contentsOf: artwork.appendingPathComponent("catalog-logos.json")))
private let existingIcons: Set = ["multicolor", "classic", "2006"]

try files.createDirectory(at: output, withIntermediateDirectories: true)
if let windows { try files.createDirectory(at: windows, withIntermediateDirectories: true) }
for logo in logos where !existingIcons.contains(logo.id) {
    let original = artwork.appendingPathComponent("Logos/logo-\(logo.id).png")
    let target = output.appendingPathComponent(logo.id + ".png")
    guard let source = CGImageSourceCreateWithURL(original as CFURL, nil),
          let mark = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let destination = CGImageDestinationCreateWithURL(target as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw CocoaError(.fileReadCorruptFile)
    }
    let image = try render(mark)
    CGImageDestinationAddImage(destination, image, nil)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
    if let windows {
        try windowsIcon(image, png: Data(contentsOf: target)).write(to: windows.appendingPathComponent(logo.id + ".ico"))
    }
}
