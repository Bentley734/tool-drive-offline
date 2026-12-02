// From the repository root: xcrun swift Shared/make-logo-icons.swift [output-directory]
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

private let files = FileManager.default
private let root = URL(fileURLWithPath: files.currentDirectoryPath, isDirectory: true)
private let artwork = root.appendingPathComponent("iOS App/Resources/ThemeArt", isDirectory: true)
private let output = CommandLine.arguments.dropFirst().first.map { URL(fileURLWithPath: $0, isDirectory: true) }
    ?? root.appendingPathComponent("Shared/AppIcons", isDirectory: true)
private let logos = try JSONDecoder().decode([Logo].self, from: Data(contentsOf: artwork.appendingPathComponent("catalog-logos.json")))
private let existingIcons: Set = ["multicolor", "classic", "2006"]

try files.createDirectory(at: output, withIntermediateDirectories: true)
for logo in logos where !existingIcons.contains(logo.id) {
    let original = artwork.appendingPathComponent("Logos/logo-\(logo.id).png")
    let target = output.appendingPathComponent(logo.id + ".png")
    guard let source = CGImageSourceCreateWithURL(original as CFURL, nil),
          let mark = CGImageSourceCreateImageAtIndex(source, 0, nil),
          let destination = CGImageDestinationCreateWithURL(target as CFURL, UTType.png.identifier as CFString, 1, nil) else {
        throw CocoaError(.fileReadCorruptFile)
    }
    CGImageDestinationAddImage(destination, try render(mark), nil)
    guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
}
