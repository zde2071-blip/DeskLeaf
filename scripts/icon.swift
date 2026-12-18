import AppKit

let destination = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
try FileManager.default.createDirectory(at: destination, withIntermediateDirectories: true)
let space = CGColorSpace(name: CGColorSpace.sRGB)!

func ink(_ r: Double, _ g: Double, _ b: Double, _ a: Double = 1) -> CGColor {
    CGColor(colorSpace: space, components: [r / 255, g / 255, b / 255, a])!
}

func draw(_ side: Int) throws -> Data {
    let canvas = CGContext(
        data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0,
        space: space, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)!
    let scale = Double(side) / 1024
    canvas.scaleBy(x: scale, y: scale)
    func rounded(_ x: Double, _ y: Double, _ width: Double, _ height: Double, _ radius: Double) -> CGPath {
        CGPath(
            roundedRect: CGRect(x: x, y: y, width: width, height: height),
            cornerWidth: radius, cornerHeight: radius, transform: nil)
    }
    func gradient(_ outline: CGPath, _ top: CGColor, _ bottom: CGColor, _ high: Double, _ low: Double) {
        canvas.saveGState()
        canvas.addPath(outline)
        canvas.clip()
        let ramp = CGGradient(colorsSpace: space, colors: [top, bottom] as CFArray, locations: [0, 1])!
        canvas.drawLinearGradient(
            ramp, start: CGPoint(x: 400, y: high), end: CGPoint(x: 587, y: low),
            options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        canvas.restoreGState()
    }
    func fill(_ outline: CGPath, _ color: CGColor, shadow: Double = 0) {
        canvas.saveGState()
        if shadow > 0 {
            canvas.setShadow(
                offset: CGSize(width: 0, height: -shadow * scale / 2), blur: shadow * scale,
                color: ink(0, 24, 15, 0.28))
        }
        canvas.addPath(outline)
        canvas.setFillColor(color)
        canvas.fillPath()
        canvas.restoreGState()
    }
    let base = rounded(100, 100, 824, 824, 188)
    fill(base, ink(9, 105, 77), shadow: 32)
    gradient(base, ink(47, 168, 119), ink(5, 75, 64), 929, 140)
    canvas.saveGState()
    canvas.translateBy(x: 487, y: 496)
    canvas.rotate(by: .pi / 13)
    fill(rounded(-206, -245, 412, 490, 60), ink(132, 223, 177), shadow: 25)
    canvas.restoreGState()
    let page = CGMutablePath()
    page.move(to: CGPoint(x: 393, y: 778))
    page.addLine(to: CGPoint(x: 755, y: 778))
    page.addLine(to: CGPoint(x: 755, y: 473))
    page.addCurve(to: CGPoint(x: 538, y: 259), control1: CGPoint(x: 755, y: 332), control2: CGPoint(x: 671, y: 259))
    page.addLine(to: CGPoint(x: 393, y: 259))
    page.addQuadCurve(to: CGPoint(x: 331, y: 321), control: CGPoint(x: 331, y: 259))
    page.addLine(to: CGPoint(x: 331, y: 716))
    page.addQuadCurve(to: CGPoint(x: 393, y: 778), control: CGPoint(x: 331, y: 778))
    page.closeSubpath()
    fill(page, ink(237, 249, 242), shadow: 26)
    gradient(page, ink(255, 255, 251), ink(218, 245, 230), 730, 250)
    let leaf = CGMutablePath()
    leaf.move(to: CGPoint(x: 425, y: 393))
    leaf.addCurve(to: CGPoint(x: 675, y: 665), control1: CGPoint(x: 372, y: 584), control2: CGPoint(x: 540, y: 608))
    leaf.addCurve(to: CGPoint(x: 457, y: 375), control1: CGPoint(x: 681, y: 477), control2: CGPoint(x: 627, y: 347))
    leaf.addQuadCurve(to: CGPoint(x: 600, y: 582), control: CGPoint(x: 479, y: 470))
    leaf.addQuadCurve(to: CGPoint(x: 425, y: 393), control: CGPoint(x: 488, y: 511))
    leaf.closeSubpath()
    gradient(leaf, ink(45, 170, 109), ink(4, 96, 75), 640, 392)
    let bitmap = NSBitmapImageRep(cgImage: canvas.makeImage()!)
    return bitmap.representation(using: .png, properties: [:])!
}

for size in [16, 32, 128, 256, 512] {
    for factor in 1...2 {
        let suffix = factor == 1 ? "" : "@2x"
        try draw(size * factor).write(to: destination.appendingPathComponent("icon_\(size)x\(size)\(suffix).png"))
    }
}
