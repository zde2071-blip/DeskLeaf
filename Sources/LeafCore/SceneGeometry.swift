import CoreGraphics

package enum ScenePlacement: String, Decodable {
    case left, right, rightCompact, topLeft, bottomLeft, full, keep

    var ratio: [Double]? {
        switch self {
        case .left: [0, 0, 0.5, 1]
        case .right: [0.5, 0, 0.5, 1]
        case .rightCompact: [0.55, 0.14, 0.42, 0.72]
        case .topLeft: [0, 0, 0.5, 0.5]
        case .bottomLeft: [0, 0.5, 0.5, 0.5]
        case .full: [0, 0, 1, 1]
        case .keep: nil
        }
    }
}

package enum SceneGeometry {
    package static func valid(_ ratio: [Double]) -> Bool {
        ratio.count == 4 && ratio.allSatisfy { $0.isFinite && abs($0) <= 100 }
            && ratio[2] > 0 && ratio[3] > 0
    }

    package static func relative(_ frame: CGRect, to display: CGRect) -> [Double] {
        [
            (frame.minX - display.minX) / display.width, (frame.minY - display.minY) / display.height,
            frame.width / display.width, frame.height / display.height,
        ]
    }

    package static func destination(frame: [Double]?, placement: ScenePlacement?, current: CGRect, display: CGRect)
        -> CGRect
    {
        let ratio = frame.flatMap { valid($0) ? $0 : nil } ?? placement?.ratio
        var rect = current
        if let ratio {
            rect = CGRect(
                x: display.minX + ratio[0] * display.width, y: display.minY + ratio[1] * display.height,
                width: ratio[2] * display.width, height: ratio[3] * display.height)
        }
        let width = min(display.width, max(1, rect.width.rounded()))
        let height = min(display.height, max(1, rect.height.rounded()))
        return CGRect(
            x: max(display.minX, min(rect.minX.rounded(), display.maxX - width)),
            y: max(display.minY, min(rect.minY.rounded(), display.maxY - height)), width: width, height: height)
    }
}
