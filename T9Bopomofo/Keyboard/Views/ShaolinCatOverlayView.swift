import UIKit

enum ShaolinCatKind: Int, CaseIterable {
    case calico  // 三花貓：少林直拳
    case orange  // 橘貓：無影飛踢
    case white   // 白貓：如來神掌
    case grey    // 灰黑貓：七大武器之首「折凳」
}

enum ShaolinCatViewMode: Int {
    case front
    case back
}

private enum CatCostume: Int {
    case shaolin = 0
    case y2kFairy = 1
}

private enum ShaolinCatPose: Int {
    case windup
    case strike
}

private enum CardinalSlot: Int, CaseIterable {
    case left
    case right
    case top
    case bottom
}

// MARK: - Lightweight CoreGraphics Sprite Cache (< 2 MB total RAM)

private final class ShaolinCatSpriteCache {
    static let shared = ShaolinCatSpriteCache()

    private var catSprites: [Int: UIImage] = [:]
    private lazy var cachedSparkle: UIImage = renderSparkle()
    private lazy var cachedHearts: [UIImage] = (0..<4).map { renderPinkHeart(style: $0) }

    private let outlineColor = UIColor(rgb: 0x4A3528)
    private let wingOutlineColor = UIColor(rgb: 0x6D3058)
    // Extra horizontal & vertical room so large Y2K butterfly wings never clip during squash/rotation.
    fileprivate static let spriteSize = CGSize(width: 102, height: 78)
    fileprivate static let origin = CGPoint(x: 50, y: 66)

    func image(for kind: ShaolinCatKind, view: ShaolinCatViewMode, pose: ShaolinCatPose, costume: CatCostume) -> UIImage {
        let key = (costume.rawValue << 6) | (kind.rawValue << 4) | (view.rawValue << 2) | pose.rawValue
        if let existing = catSprites[key] { return existing }
        let img = renderCat(kind: kind, view: view, pose: pose, costume: costume)
        catSprites[key] = img
        return img
    }

    func purgeCostumes(except keep: CatCostume) {
        catSprites = catSprites.filter { ($0.key >> 6) == keep.rawValue }
    }

    func purgeAll() {
        catSprites.removeAll()
    }

    var sparkleImage: UIImage { cachedSparkle }
    var heartImages: [UIImage] { cachedHearts }

    private func makeFormat() -> UIGraphicsImageRendererFormat {
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.scale = min(UIScreen.main.scale, 2.0)
        return format
    }

    private func renderCat(kind: ShaolinCatKind, view: ShaolinCatViewMode, pose: ShaolinCatPose, costume: CatCostume) -> UIImage {
        UIGraphicsImageRenderer(size: Self.spriteSize, format: makeFormat()).image { ctx in
            let cg = ctx.cgContext
            cg.translateBy(x: Self.origin.x, y: Self.origin.y)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)

            // Cozy ground shadow oval
            cg.setFillColor(outlineColor.withAlphaComponent(0.14).cgColor)
            cg.fillEllipse(in: CGRect(x: -18, y: -4, width: 36, height: 9))

            if view == .back {
                drawBackCat(cg, kind: kind, strike: pose == .strike, costume: costume)
            } else {
                drawFrontCat(cg, kind: kind, strike: pose == .strike, costume: costume)
            }
        }
    }

    private func bodyFill(for kind: ShaolinCatKind) -> UIColor {
        switch kind {
        case .calico: return UIColor(rgb: 0xFFFDF7)
        case .orange: return UIColor(rgb: 0xF5A94C)
        case .white:  return UIColor(rgb: 0xFFFFFF)
        case .grey:   return UIColor(rgb: 0x6E737E)
        }
    }

    private func tailFill(for kind: ShaolinCatKind) -> UIColor {
        kind == .calico ? UIColor(rgb: 0x6B4938) : bodyFill(for: kind)
    }

    private func earInnerFill(for kind: ShaolinCatKind) -> UIColor {
        switch kind {
        case .calico: return UIColor(rgb: 0xF5A59A)
        case .orange: return UIColor(rgb: 0xFFD09C)
        case .white:  return UIColor(rgb: 0xFBB3BF)
        case .grey:   return UIColor(rgb: 0x8E939E)
        }
    }

    private func mochiBodyPath() -> UIBezierPath {
        let p = UIBezierPath()
        p.move(to: CGPoint(x: -15, y: -3))
        p.addCurve(to: CGPoint(x: -5, y: -2.5), controlPoint1: CGPoint(x: -15, y: 1.5), controlPoint2: CGPoint(x: -6, y: 1.5))
        p.addLine(to: CGPoint(x: 4, y: -2.5))
        p.addCurve(to: CGPoint(x: 14, y: -3), controlPoint1: CGPoint(x: 5, y: 1.5), controlPoint2: CGPoint(x: 14, y: 1.5))
        p.addCurve(to: CGPoint(x: 18.5, y: -24), controlPoint1: CGPoint(x: 18.5, y: -6), controlPoint2: CGPoint(x: 20, y: -14))
        p.addCurve(to: CGPoint(x: 14.5, y: -42), controlPoint1: CGPoint(x: 18, y: -29), controlPoint2: CGPoint(x: 17.5, y: -38))
        p.addCurve(to: CGPoint(x: 6, y: -37), controlPoint1: CGPoint(x: 11.5, y: -43), controlPoint2: CGPoint(x: 8.5, y: -39))
        p.addCurve(to: CGPoint(x: -6, y: -37), controlPoint1: CGPoint(x: 2, y: -38), controlPoint2: CGPoint(x: -2, y: -38))
        p.addCurve(to: CGPoint(x: -15, y: -42), controlPoint1: CGPoint(x: -9, y: -40), controlPoint2: CGPoint(x: -12, y: -43))
        p.addCurve(to: CGPoint(x: -19, y: -24), controlPoint1: CGPoint(x: -18, y: -38), controlPoint2: CGPoint(x: -18.5, y: -29))
        p.addCurve(to: CGPoint(x: -15, y: -3), controlPoint1: CGPoint(x: -20.5, y: -14), controlPoint2: CGPoint(x: -19, y: -6))
        p.close()
        return p
    }

    private func strokeLine(_ cg: CGContext, from a: CGPoint, to b: CGPoint, color: UIColor, width: CGFloat) {
        cg.setStrokeColor(color.cgColor)
        cg.setLineWidth(width)
        cg.move(to: a)
        cg.addLine(to: b)
        cg.strokePath()
    }

    private func strokeQuad(_ cg: CGContext, from a: CGPoint, cp: CGPoint, to b: CGPoint, color: UIColor, width: CGFloat) {
        cg.setStrokeColor(color.cgColor)
        cg.setLineWidth(width)
        cg.move(to: a)
        cg.addQuadCurve(to: b, control: cp)
        cg.strokePath()
    }

    private func fillStrokeCircle(_ cg: CGContext, center: CGPoint, r: CGFloat, fill: UIColor, stroke: UIColor? = nil, lineWidth: CGFloat = 2.0) {
        let rect = CGRect(x: center.x - r, y: center.y - r, width: r * 2, height: r * 2)
        cg.setFillColor(fill.cgColor)
        cg.fillEllipse(in: rect)
        if let stroke {
            cg.setStrokeColor(stroke.cgColor)
            cg.setLineWidth(lineWidth)
            cg.strokeEllipse(in: rect)
        }
    }

    private func fillLinearGradient(
        _ cg: CGContext,
        path: UIBezierPath,
        colors: [UIColor],
        locations: [CGFloat],
        start: CGPoint,
        end: CGPoint
    ) {
        guard let gradient = CGGradient(
            colorsSpace: CGColorSpaceCreateDeviceRGB(),
            colors: colors.map(\.cgColor) as CFArray,
            locations: locations
        ) else {
            colors.first?.setFill()
            path.fill()
            return
        }
        cg.saveGState()
        path.addClip()
        cg.drawLinearGradient(gradient, start: start, end: end, options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        cg.restoreGState()
    }

    // MARK: - Y2K Butterfly Wings & Pink Lace Dress

    private func drawOneButterflyWing(_ cg: CGContext, side: CGFloat, isBack: Bool) {
        cg.saveGState()
        if side < 0 {
            cg.scaleBy(x: -1, y: 1)
        }

        let strokeW: CGFloat = isBack ? 2.15 : 2.0

        // Upper large butterfly lobe
        let upper = UIBezierPath()
        upper.move(to: CGPoint(x: 5, y: -20))
        upper.addCurve(to: CGPoint(x: 39, y: -41), controlPoint1: CGPoint(x: 14, y: -35), controlPoint2: CGPoint(x: 28, y: -46))
        upper.addCurve(to: CGPoint(x: 35, y: -16), controlPoint1: CGPoint(x: 46, y: -37), controlPoint2: CGPoint(x: 44, y: -24))
        upper.addCurve(to: CGPoint(x: 8, y: -15), controlPoint1: CGPoint(x: 29, y: -12), controlPoint2: CGPoint(x: 18, y: -13))
        upper.close()

        fillLinearGradient(
            cg,
            path: upper,
            colors: [
                UIColor(rgb: 0xD9A8FF, alpha: 0.90),
                UIColor(rgb: 0xFFB4E2, alpha: 0.92),
                UIColor(rgb: 0xFFE6F6, alpha: 0.95),
            ],
            locations: [0.0, 0.48, 1.0],
            start: CGPoint(x: 44, y: -16),
            end: CGPoint(x: 5, y: -42)
        )
        wingOutlineColor.setStroke()
        upper.lineWidth = strokeW
        upper.stroke()

        // Lower teardrop butterfly lobe
        let lower = UIBezierPath()
        lower.move(to: CGPoint(x: 7, y: -14))
        lower.addCurve(to: CGPoint(x: 33, y: -6), controlPoint1: CGPoint(x: 18, y: -15), controlPoint2: CGPoint(x: 31, y: -14))
        lower.addCurve(to: CGPoint(x: 16, y: 1), controlPoint1: CGPoint(x: 34, y: 2), controlPoint2: CGPoint(x: 25, y: 6))
        lower.addCurve(to: CGPoint(x: 5, y: -12), controlPoint1: CGPoint(x: 11, y: -2), controlPoint2: CGPoint(x: 8, y: -7))
        lower.close()

        fillLinearGradient(
            cg,
            path: lower,
            colors: [
                UIColor(rgb: 0xFF9AD5, alpha: 0.90),
                UIColor(rgb: 0xE4B8FF, alpha: 0.88),
                UIColor(rgb: 0xF7DCFF, alpha: 0.94),
            ],
            locations: [0.0, 0.60, 1.0],
            start: CGPoint(x: 19, y: -15),
            end: CGPoint(x: 19, y: 4)
        )
        wingOutlineColor.setStroke()
        lower.lineWidth = strokeW
        lower.stroke()

        // Inner pastel magenta wing accent
        let inner = UIBezierPath()
        inner.move(to: CGPoint(x: 13, y: -22))
        inner.addCurve(to: CGPoint(x: 36, y: -33), controlPoint1: CGPoint(x: 21, y: -32), controlPoint2: CGPoint(x: 32, y: -37))
        inner.addCurve(to: CGPoint(x: 28, y: -18), controlPoint1: CGPoint(x: 39, y: -29), controlPoint2: CGPoint(x: 35, y: -21))
        inner.addCurve(to: CGPoint(x: 13, y: -22), controlPoint1: CGPoint(x: 22, y: -16), controlPoint2: CGPoint(x: 16, y: -17))
        inner.close()
        UIColor(rgb: 0xF24DA6, alpha: 0.28).setFill()
        inner.fill()

        // Lower lavender teardrop accent
        cg.saveGState()
        cg.translateBy(x: 23, y: -7)
        cg.rotate(by: 14.0 * .pi / 180.0)
        UIColor(rgb: 0xC48BFF, alpha: 0.44).setFill()
        UIBezierPath(ovalIn: CGRect(x: -7.2, y: -4.4, width: 14.4, height: 8.8)).fill()
        cg.restoreGState()

        // Upper white sheen oval
        cg.saveGState()
        cg.translateBy(x: 31, y: -29)
        cg.rotate(by: -32.0 * .pi / 180.0)
        UIColor.white.withAlphaComponent(0.72).setFill()
        UIBezierPath(ovalIn: CGRect(x: -4.0, y: -2.6, width: 8.0, height: 5.2)).fill()
        cg.restoreGState()

        // Delicate fairy wing veins
        strokeQuad(cg, from: CGPoint(x: 8, y: -18), cp: CGPoint(x: 22, y: -27), to: CGPoint(x: 36, y: -36), color: UIColor(rgb: 0x9B4A84, alpha: 0.48), width: 1.15)
        strokeQuad(cg, from: CGPoint(x: 10, y: -16), cp: CGPoint(x: 23, y: -20), to: CGPoint(x: 33, y: -22), color: UIColor(rgb: 0x9B4A84, alpha: 0.40), width: 1.05)
        strokeQuad(cg, from: CGPoint(x: 9, y: -13), cp: CGPoint(x: 19, y: -10), to: CGPoint(x: 28, y: -6), color: UIColor(rgb: 0x7A4D9E, alpha: 0.42), width: 1.05)

        // Tiny white sparkle dots near outer edge
        fillStrokeCircle(cg, center: CGPoint(x: 38.5, y: -35.5), r: 1.7, fill: UIColor.white.withAlphaComponent(0.95))
        fillStrokeCircle(cg, center: CGPoint(x: 39.0, y: -26.5), r: 1.2, fill: UIColor.white.withAlphaComponent(0.88))
        fillStrokeCircle(cg, center: CGPoint(x: 29.0, y: -2.2), r: 1.35, fill: UIColor.white.withAlphaComponent(0.90))

        cg.restoreGState()
    }

    private func drawButterflyWings(_ cg: CGContext, isBack: Bool, strike: Bool) {
        let baseScale: CGFloat = isBack ? 0.90 : 1.0
        let spread: CGFloat = (strike ? 1.10 : 0.96) * baseScale
        let liftRad: CGFloat = (strike ? -7.0 : 2.0) * .pi / 180.0
        let scaleY: CGFloat = (strike ? 1.01 : 0.96) * baseScale
        let yShift: CGFloat = (isBack ? 1.5 : -2.0) + (strike ? -1.5 : 0.0)
        let xRoot: CGFloat = isBack ? 10.0 : 6.0

        // Left wing
        cg.saveGState()
        cg.translateBy(x: -xRoot, y: yShift)
        cg.rotate(by: -liftRad)
        cg.scaleBy(x: spread, y: scaleY)
        cg.translateBy(x: 6, y: 0)
        drawOneButterflyWing(cg, side: -1, isBack: isBack)
        cg.restoreGState()

        // Right wing
        cg.saveGState()
        cg.translateBy(x: xRoot, y: yShift)
        cg.rotate(by: liftRad)
        cg.scaleBy(x: spread, y: scaleY)
        cg.translateBy(x: -6, y: 0)
        drawOneButterflyWing(cg, side: 1, isBack: isBack)
        cg.restoreGState()
    }

    private func dressHemLacePath() -> UIBezierPath {
        let lace = UIBezierPath()
        lace.move(to: CGPoint(x: -18.5, y: -4.0))
        lace.addQuadCurve(to: CGPoint(x: -12.0, y: -2.0), controlPoint: CGPoint(x: -15.5, y: 2.2))
        lace.addQuadCurve(to: CGPoint(x: -5.0, y: -2.0), controlPoint: CGPoint(x: -8.5, y: 2.6))
        lace.addQuadCurve(to: CGPoint(x: 2.0, y: -2.0), controlPoint: CGPoint(x: -1.5, y: 2.8))
        lace.addQuadCurve(to: CGPoint(x: 9.0, y: -2.0), controlPoint: CGPoint(x: 5.5, y: 2.8))
        lace.addQuadCurve(to: CGPoint(x: 15.8, y: -1.8), controlPoint: CGPoint(x: 12.5, y: 2.4))
        lace.addQuadCurve(to: CGPoint(x: 19.2, y: -4.0), controlPoint: CGPoint(x: 18.0, y: 1.0))
        lace.addLine(to: CGPoint(x: 18.0, y: -6.5))
        lace.addLine(to: CGPoint(x: -18.0, y: -6.5))
        lace.close()
        return lace
    }

    private func flaredDressPath() -> UIBezierPath {
        let dress = UIBezierPath()
        dress.move(to: CGPoint(x: -17.0, y: -18.0))
        dress.addCurve(to: CGPoint(x: 17.0, y: -18.0), controlPoint1: CGPoint(x: -8.0, y: -16.2), controlPoint2: CGPoint(x: 8.0, y: -16.2))
        dress.addCurve(to: CGPoint(x: 19.4, y: -3.8), controlPoint1: CGPoint(x: 19.6, y: -11.8), controlPoint2: CGPoint(x: 20.6, y: -6.8))
        dress.addQuadCurve(to: CGPoint(x: 10.0, y: -3.6), controlPoint: CGPoint(x: 14.5, y: -1.6))
        dress.addQuadCurve(to: CGPoint(x: 0.0, y: -3.4), controlPoint: CGPoint(x: 5.0, y: -1.4))
        dress.addQuadCurve(to: CGPoint(x: -10.0, y: -3.6), controlPoint: CGPoint(x: -5.0, y: -1.4))
        dress.addQuadCurve(to: CGPoint(x: -19.4, y: -3.8), controlPoint: CGPoint(x: -14.5, y: -1.6))
        dress.addCurve(to: CGPoint(x: -17.0, y: -18.0), controlPoint1: CGPoint(x: -20.6, y: -6.8), controlPoint2: CGPoint(x: -19.6, y: -11.8))
        dress.close()
        return dress
    }

    private func drawPinkDressFront(_ cg: CGContext) {
        let lace = dressHemLacePath()
        UIColor(rgb: 0xFFF8FD).setFill(); lace.fill()
        outlineColor.setStroke(); lace.lineWidth = 1.65; lace.stroke()

        let dress = flaredDressPath()
        fillLinearGradient(
            cg,
            path: dress,
            colors: [UIColor(rgb: 0xFFC7E6), UIColor(rgb: 0xFFA0D3), UIColor(rgb: 0xF47CB9)],
            locations: [0.0, 0.55, 1.0],
            start: CGPoint(x: 0, y: -18),
            end: CGPoint(x: 0, y: -2)
        )
        outlineColor.setStroke(); dress.lineWidth = 2.1; dress.stroke()

        // Skirt pleats & satin highlight
        strokeQuad(cg, from: CGPoint(x: -8.5, y: -12.5), cp: CGPoint(x: -10.5, y: -8.0), to: CGPoint(x: -11.5, y: -3.6), color: UIColor(rgb: 0xE05C9E, alpha: 0.62), width: 1.25)
        strokeQuad(cg, from: CGPoint(x: 0.0, y: -12.5), cp: CGPoint(x: 0.0, y: -8.0), to: CGPoint(x: 0.0, y: -3.4), color: UIColor(rgb: 0xE05C9E, alpha: 0.58), width: 1.25)
        strokeQuad(cg, from: CGPoint(x: 8.5, y: -12.5), cp: CGPoint(x: 10.5, y: -8.0), to: CGPoint(x: 11.5, y: -3.6), color: UIColor(rgb: 0xE05C9E, alpha: 0.62), width: 1.25)
        strokeQuad(cg, from: CGPoint(x: -14.0, y: -13.0), cp: CGPoint(x: -15.5, y: -8.5), to: CGPoint(x: -15.8, y: -5.2), color: UIColor(rgb: 0xFFEBF6, alpha: 0.72), width: 2.0)
        strokeQuad(cg, from: CGPoint(x: -17.8, y: -13.2), cp: CGPoint(x: 0, y: -11.2), to: CGPoint(x: 17.8, y: -13.2), color: UIColor(rgb: 0xFFF4FA, alpha: 0.90), width: 1.6)

        // White ruffled Peter Pan collar
        let collar = UIBezierPath()
        collar.move(to: CGPoint(x: -15.5, y: -18.4))
        collar.addQuadCurve(to: CGPoint(x: -4.8, y: -16.8), controlPoint: CGPoint(x: -10.5, y: -14.0))
        collar.addQuadCurve(to: CGPoint(x: 0.0, y: -16.9), controlPoint: CGPoint(x: -1.5, y: -14.6))
        collar.addQuadCurve(to: CGPoint(x: 4.8, y: -16.8), controlPoint: CGPoint(x: 1.5, y: -14.6))
        collar.addQuadCurve(to: CGPoint(x: 15.5, y: -18.4), controlPoint: CGPoint(x: 10.5, y: -14.0))
        collar.addCurve(to: CGPoint(x: -15.5, y: -18.4), controlPoint1: CGPoint(x: 9.5, y: -19.8), controlPoint2: CGPoint(x: -9.5, y: -19.8))
        collar.close()
        UIColor(rgb: 0xFFF9FD).setFill(); collar.fill()
        outlineColor.setStroke(); collar.lineWidth = 1.55; collar.stroke()

        // Hot-pink satin chest bow & tails
        let bowStroke = UIColor(rgb: 0x8A1A59)
        let bowFill = UIColor(rgb: 0xF24DA6)
        strokeLine(cg, from: CGPoint(x: -1.4, y: -13.0), to: CGPoint(x: -3.5, y: -8.4), color: bowFill, width: 2.0)
        strokeLine(cg, from: CGPoint(x: 1.4, y: -13.0), to: CGPoint(x: 3.5, y: -8.4), color: bowFill, width: 2.0)

        let leftLoop = UIBezierPath()
        leftLoop.move(to: CGPoint(x: 0.0, y: -15.8))
        leftLoop.addCurve(to: CGPoint(x: -7.0, y: -14.2), controlPoint1: CGPoint(x: -3.8, y: -18.8), controlPoint2: CGPoint(x: -7.8, y: -17.8))
        leftLoop.addCurve(to: CGPoint(x: 0.0, y: -14.4), controlPoint1: CGPoint(x: -6.3, y: -11.6), controlPoint2: CGPoint(x: -2.6, y: -12.6))
        leftLoop.close()
        bowFill.setFill(); leftLoop.fill()
        bowStroke.setStroke(); leftLoop.lineWidth = 1.3; leftLoop.stroke()

        let rightLoop = UIBezierPath()
        rightLoop.move(to: CGPoint(x: 0.0, y: -15.8))
        rightLoop.addCurve(to: CGPoint(x: 7.0, y: -14.2), controlPoint1: CGPoint(x: 3.8, y: -18.8), controlPoint2: CGPoint(x: 7.8, y: -17.8))
        rightLoop.addCurve(to: CGPoint(x: 0.0, y: -14.4), controlPoint1: CGPoint(x: 6.3, y: -11.6), controlPoint2: CGPoint(x: 2.6, y: -12.6))
        rightLoop.close()
        bowFill.setFill(); rightLoop.fill()
        bowStroke.setStroke(); rightLoop.lineWidth = 1.3; rightLoop.stroke()

        fillStrokeCircle(cg, center: CGPoint(x: 0.0, y: -14.9), r: 2.1, fill: UIColor(rgb: 0xFFE6F6), stroke: bowStroke, lineWidth: 1.2)
    }

    private func drawPinkDressBack(_ cg: CGContext) {
        let lace = dressHemLacePath()
        UIColor(rgb: 0xFFF8FD).setFill(); lace.fill()
        outlineColor.setStroke(); lace.lineWidth = 1.65; lace.stroke()

        let dress = flaredDressPath()
        fillLinearGradient(
            cg,
            path: dress,
            colors: [UIColor(rgb: 0xFFC7E6), UIColor(rgb: 0xFFA0D3), UIColor(rgb: 0xF47CB9)],
            locations: [0.0, 0.55, 1.0],
            start: CGPoint(x: 0, y: -18),
            end: CGPoint(x: 0, y: -2)
        )
        outlineColor.setStroke(); dress.lineWidth = 2.1; dress.stroke()

        strokeQuad(cg, from: CGPoint(x: -8.5, y: -12.5), cp: CGPoint(x: -10.5, y: -8.0), to: CGPoint(x: -11.5, y: -3.6), color: UIColor(rgb: 0xE05C9E, alpha: 0.58), width: 1.25)
        strokeQuad(cg, from: CGPoint(x: 8.5, y: -12.5), cp: CGPoint(x: 10.5, y: -8.0), to: CGPoint(x: 11.5, y: -3.6), color: UIColor(rgb: 0xE05C9E, alpha: 0.58), width: 1.25)
        strokeQuad(cg, from: CGPoint(x: -17.8, y: -13.0), cp: CGPoint(x: 0, y: -11.0), to: CGPoint(x: 17.8, y: -13.0), color: UIColor(rgb: 0xFFF4FA, alpha: 0.90), width: 1.6)

        // Oversized hot-pink back waist bow + ribbon tails
        let bowFill = UIColor(rgb: 0xF24DA6)
        let bowStroke = UIColor(rgb: 0x8A1A59)

        let leftTail = UIBezierPath()
        leftTail.move(to: CGPoint(x: -1.8, y: -11.6))
        leftTail.addLine(to: CGPoint(x: -6.8, y: -4.2))
        leftTail.addLine(to: CGPoint(x: -3.5, y: -5.0))
        leftTail.addLine(to: CGPoint(x: -1.0, y: -10.5))
        leftTail.close()
        bowFill.setFill(); leftTail.fill()
        bowStroke.setStroke(); leftTail.lineWidth = 1.25; leftTail.stroke()

        let rightTail = UIBezierPath()
        rightTail.move(to: CGPoint(x: 1.8, y: -11.6))
        rightTail.addLine(to: CGPoint(x: 6.8, y: -4.2))
        rightTail.addLine(to: CGPoint(x: 3.5, y: -5.0))
        rightTail.addLine(to: CGPoint(x: 1.0, y: -10.5))
        rightTail.close()
        bowFill.setFill(); rightTail.fill()
        bowStroke.setStroke(); rightTail.lineWidth = 1.25; rightTail.stroke()

        let leftLoop = UIBezierPath()
        leftLoop.move(to: CGPoint(x: 0, y: -13.2))
        leftLoop.addCurve(to: CGPoint(x: -9.4, y: -10.4), controlPoint1: CGPoint(x: -5.5, y: -16.8), controlPoint2: CGPoint(x: -10.5, y: -15.2))
        leftLoop.addCurve(to: CGPoint(x: 0, y: -11.0), controlPoint1: CGPoint(x: -8.6, y: -7.2), controlPoint2: CGPoint(x: -3.8, y: -8.8))
        leftLoop.close()
        bowFill.setFill(); leftLoop.fill()
        bowStroke.setStroke(); leftLoop.lineWidth = 1.4; leftLoop.stroke()

        let rightLoop = UIBezierPath()
        rightLoop.move(to: CGPoint(x: 0, y: -13.2))
        rightLoop.addCurve(to: CGPoint(x: 9.4, y: -10.4), controlPoint1: CGPoint(x: 5.5, y: -16.8), controlPoint2: CGPoint(x: 10.5, y: -15.2))
        rightLoop.addCurve(to: CGPoint(x: 0, y: -11.0), controlPoint1: CGPoint(x: 8.6, y: -7.2), controlPoint2: CGPoint(x: 3.8, y: -8.8))
        rightLoop.close()
        bowFill.setFill(); rightLoop.fill()
        bowStroke.setStroke(); rightLoop.lineWidth = 1.4; rightLoop.stroke()

        fillStrokeCircle(cg, center: CGPoint(x: 0, y: -12.0), r: 2.5, fill: UIColor(rgb: 0xFFE6F6), stroke: bowStroke, lineWidth: 1.25)
    }

    private func drawWingClaspJewel(_ cg: CGContext) {
        let gem = UIBezierPath()
        gem.move(to: CGPoint(x: 0, y: -19.8))
        gem.addLine(to: CGPoint(x: 3.4, y: -16.2))
        gem.addLine(to: CGPoint(x: 0, y: -12.6))
        gem.addLine(to: CGPoint(x: -3.4, y: -16.2))
        gem.close()
        UIColor(rgb: 0xFFE6F6).setFill(); gem.fill()
        UIColor(rgb: 0x8A1A59).setStroke(); gem.lineWidth = 1.25; gem.stroke()
        fillStrokeCircle(cg, center: CGPoint(x: 0, y: -16.2), r: 1.35, fill: UIColor(rgb: 0xF24DA6))
    }

    // MARK: - Cat Drawing

    private func drawBackCat(_ cg: CGContext, kind: ShaolinCatKind, strike: Bool, costume: CatCostume) {
        let body = bodyFill(for: kind)
        cg.saveGState()
        cg.translateBy(x: 0, y: -10)
        cg.scaleBy(x: strike ? 1.07 : 0.96, y: strike ? 0.92 : 1.04)
        cg.rotate(by: (strike ? 4.0 : -3.0) * .pi / 180.0)
        cg.translateBy(x: 0, y: 10)

        let armDY: CGFloat = strike ? -9 : -2
        if strike {
            let lineColor = costume == .y2kFairy ? UIColor(rgb: 0xFF8DC7) : UIColor(rgb: 0xFFD66B)
            strokeLine(cg, from: CGPoint(x: -12, y: -48), to: CGPoint(x: -14, y: -56), color: lineColor, width: 2.4)
            strokeLine(cg, from: CGPoint(x: 12, y: -48), to: CGPoint(x: 14, y: -56), color: lineColor, width: 2.4)
        }

        // Fairy wings behind shoulders so cute cat ears & head markings stay crisp!
        if costume == .y2kFairy {
            drawButterflyWings(cg, isBack: true, strike: strike)
        }

        // Arms thrusting upward into the keycap
        for side in [-1.0, 1.0] as [CGFloat] {
            cg.saveGState()
            cg.translateBy(x: 14 * side, y: -34 + armDY)
            cg.rotate(by: 18 * side * .pi / 180.0)
            let armRect = CGRect(x: -5.2, y: -7.2, width: 10.4, height: 14.4)
            let armPath = UIBezierPath(ovalIn: armRect)
            body.setFill(); armPath.fill()
            outlineColor.setStroke(); armPath.lineWidth = 2.2; armPath.stroke()
            cg.restoreGState()
        }

        // Body silhouette
        let bp = mochiBodyPath()
        body.setFill(); bp.fill()
        outlineColor.setStroke(); bp.lineWidth = 2.6; bp.stroke()

        // Back head markings
        drawHeadMarkingsBack(cg, kind: kind)

        if costume == .y2kFairy {
            drawPinkDressBack(cg)
            strokeQuad(cg, from: CGPoint(x: 1, y: -6), cp: CGPoint(x: 10, y: -1), to: CGPoint(x: 16, y: -10), color: outlineColor, width: 8.0)
            strokeQuad(cg, from: CGPoint(x: 1, y: -6), cp: CGPoint(x: 10, y: -1), to: CGPoint(x: 16, y: -10), color: tailFill(for: kind), width: 3.6)
            drawWingClaspJewel(cg)
        } else {
            // Back monk robe + diagonal saffron kasaya
            let robe = UIBezierPath()
            robe.move(to: CGPoint(x: -17.5, y: -17.5))
            robe.addCurve(to: CGPoint(x: 17.5, y: -17.5), controlPoint1: CGPoint(x: -10, y: -15.5), controlPoint2: CGPoint(x: 10, y: -15.5))
            robe.addCurve(to: CGPoint(x: 14.5, y: -2), controlPoint1: CGPoint(x: 19, y: -9), controlPoint2: CGPoint(x: 18, y: -3))
            robe.addLine(to: CGPoint(x: -14.5, y: -2))
            robe.addCurve(to: CGPoint(x: -17.5, y: -17.5), controlPoint1: CGPoint(x: -18, y: -3), controlPoint2: CGPoint(x: -19, y: -9))
            robe.close()
            UIColor(rgb: 0xC0B8AC).setFill(); robe.fill()
            outlineColor.setStroke(); robe.lineWidth = 2.1; robe.stroke()
            strokeQuad(cg, from: CGPoint(x: -16.5, y: -9.5), cp: CGPoint(x: 0, y: -7.5), to: CGPoint(x: 16.5, y: -9.5), color: UIColor(rgb: 0x948B7E), width: 1.8)

            let kasaya = UIBezierPath()
            kasaya.move(to: CGPoint(x: 16, y: -18.5))
            kasaya.addLine(to: CGPoint(x: 7, y: -18.5))
            kasaya.addLine(to: CGPoint(x: -17.5, y: -6))
            kasaya.addLine(to: CGPoint(x: -14.5, y: -2))
            kasaya.addLine(to: CGPoint(x: 17.5, y: -10))
            kasaya.close()
            UIColor(rgb: 0xEE8D28).setFill(); kasaya.fill()
            outlineColor.setStroke(); kasaya.lineWidth = 2.0; kasaya.stroke()
            strokeLine(cg, from: CGPoint(x: 11, y: -17), to: CGPoint(x: -13, y: -5), color: UIColor(rgb: 0xF9BE64, alpha: 0.85), width: 2.4)
            fillStrokeCircle(cg, center: CGPoint(x: 0, y: -9.2), r: 2.4, fill: UIColor(rgb: 0xA09689), stroke: outlineColor, lineWidth: 1.3)

            // Wagging stubby tail
            strokeQuad(cg, from: CGPoint(x: 1, y: -7), cp: CGPoint(x: 10, y: -2), to: CGPoint(x: 16, y: -11), color: outlineColor, width: 8.2)
            strokeQuad(cg, from: CGPoint(x: 1, y: -7), cp: CGPoint(x: 10, y: -2), to: CGPoint(x: 16, y: -11), color: tailFill(for: kind), width: 3.8)
        }
        cg.restoreGState()
    }

    private func drawFrontCat(_ cg: CGContext, kind: ShaolinCatKind, strike: Bool, costume: CatCostume) {
        let body = bodyFill(for: kind)
        var sx: CGFloat = 1.0
        var sy: CGFloat = 1.0
        var tiltDeg: CGFloat = 0

        switch kind {
        case .calico:
            sx = strike ? 1.10 : 0.95
            sy = strike ? 0.91 : 1.05
            tiltDeg = strike ? 8.0 : -5.0
        case .orange:
            sx = strike ? 1.05 : 0.96
            sy = strike ? 0.94 : 1.04
            tiltDeg = strike ? -20.0 : 4.0
        case .white:
            sx = strike ? 1.09 : 0.95
            sy = strike ? 0.92 : 1.05
            tiltDeg = strike ? 9.0 : -4.0
        case .grey:
            sx = strike ? 1.11 : 0.94
            sy = strike ? 0.89 : 1.06
            tiltDeg = strike ? 6.0 : -5.0
        }

        cg.saveGState()
        cg.translateBy(x: 0, y: -10)
        cg.scaleBy(x: sx, y: sy)
        cg.rotate(by: tiltDeg * .pi / 180.0)
        cg.translateBy(x: 0, y: 10)

        // Large butterfly wings behind torso in Y2K Fairy mode
        if costume == .y2kFairy {
            drawButterflyWings(cg, isBack: false, strike: strike)
        }

        // Tail behind body
        strokeQuad(cg, from: CGPoint(x: -16, y: -11), cp: CGPoint(x: -27, y: -12), to: CGPoint(x: -25, y: -22), color: outlineColor, width: 8.2)
        strokeQuad(cg, from: CGPoint(x: -16, y: -11), cp: CGPoint(x: -27, y: -12), to: CGPoint(x: -25, y: -22), color: tailFill(for: kind), width: 3.6)

        // Unified mochi body
        let bp = mochiBodyPath()
        body.setFill(); bp.fill()
        outlineColor.setStroke(); bp.lineWidth = 2.6; bp.stroke()

        // Head coat markings
        drawHeadMarkingsFront(cg, kind: kind)

        if costume == .y2kFairy {
            drawPinkDressFront(cg)
        } else {
            // Shaolin monk robe + diagonal saffron kasaya + prayer beads
            let robe = UIBezierPath()
            robe.move(to: CGPoint(x: -17.5, y: -17))
            robe.addCurve(to: CGPoint(x: 17.5, y: -17), controlPoint1: CGPoint(x: -10, y: -15), controlPoint2: CGPoint(x: 10, y: -15))
            robe.addCurve(to: CGPoint(x: 14.5, y: -2), controlPoint1: CGPoint(x: 19, y: -9), controlPoint2: CGPoint(x: 18, y: -3))
            robe.addLine(to: CGPoint(x: -14.5, y: -2))
            robe.addCurve(to: CGPoint(x: -17.5, y: -17), controlPoint1: CGPoint(x: -18, y: -3), controlPoint2: CGPoint(x: -19, y: -9))
            robe.close()
            UIColor(rgb: 0xC6BEB2).setFill(); robe.fill()
            outlineColor.setStroke(); robe.lineWidth = 2.1; robe.stroke()
            strokeQuad(cg, from: CGPoint(x: -16.5, y: -9.5), cp: CGPoint(x: 0, y: -7.5), to: CGPoint(x: 16.5, y: -9.5), color: UIColor(rgb: 0x9B9285), width: 1.8)

            let kasaya = UIBezierPath()
            kasaya.move(to: CGPoint(x: -16, y: -18.5))
            kasaya.addLine(to: CGPoint(x: -7, y: -18.5))
            kasaya.addLine(to: CGPoint(x: 17.5, y: -6))
            kasaya.addLine(to: CGPoint(x: 14.5, y: -2))
            kasaya.addLine(to: CGPoint(x: -17.5, y: -10))
            kasaya.close()
            UIColor(rgb: 0xEE8D28).setFill(); kasaya.fill()
            outlineColor.setStroke(); kasaya.lineWidth = 2.0; kasaya.stroke()
            strokeLine(cg, from: CGPoint(x: -11, y: -17), to: CGPoint(x: 13, y: -5), color: UIColor(rgb: 0xF9BE64, alpha: 0.85), width: 2.4)

            let beads: [(CGFloat, CGFloat, UInt32)] = [
                (-6.5, -18.0, 0x8B5A3C), (-2.8, -16.5, 0xA06B49), (1.2, -16.0, 0x8B5A3C),
                (5.2, -16.5, 0xA06B49), (8.8, -18.0, 0x8B5A3C),
            ]
            for (bx, by, hex) in beads {
                fillStrokeCircle(cg, center: CGPoint(x: bx, y: by), r: 2.0, fill: UIColor(rgb: hex), stroke: outlineColor, lineWidth: 1.0)
            }
        }

        // Cute derpy mochi face
        drawFace(cg, kind: kind, strike: strike, costume: costume)

        // Signature martial arts move / folding stool!
        let windLight = costume == .y2kFairy ? UIColor(rgb: 0xFFF2FA, alpha: 0.88) : UIColor(rgb: 0xFFF2B8, alpha: 0.85)
        let windAccent = costume == .y2kFairy ? UIColor(rgb: 0xFF8DC7, alpha: 0.84) : UIColor(rgb: 0xFFD24C, alpha: 0.78)
        let windArc = costume == .y2kFairy ? UIColor(rgb: 0xFF8DC7, alpha: 0.82) : UIColor(rgb: 0xFFD66B, alpha: 0.80)

        switch kind {
        case .calico:
            if strike {
                strokeLine(cg, from: CGPoint(x: 14, y: -21), to: CGPoint(x: 34, y: -21), color: windLight, width: 3.4)
                strokeLine(cg, from: CGPoint(x: 16, y: -13), to: CGPoint(x: 31, y: -13), color: windAccent, width: 2.4)
                let arm = UIBezierPath(roundedRect: CGRect(x: 8, y: -21, width: 22, height: 8.5), cornerRadius: 4.2)
                body.setFill(); arm.fill()
                outlineColor.setStroke(); arm.lineWidth = 2.2; arm.stroke()
                fillStrokeCircle(cg, center: CGPoint(x: 31, y: -16.8), r: 6.2, fill: body, stroke: outlineColor, lineWidth: 2.3)
            } else {
                fillStrokeCircle(cg, center: CGPoint(x: -12, y: -16), r: 5.0, fill: body, stroke: outlineColor, lineWidth: 2.1)
                fillStrokeCircle(cg, center: CGPoint(x: 15, y: -21), r: 4.9, fill: body, stroke: outlineColor, lineWidth: 2.1)
            }

        case .orange:
            if strike {
                strokeQuad(cg, from: CGPoint(x: 18, y: -31), cp: CGPoint(x: 36, y: -22), to: CGPoint(x: 36, y: -6), color: windArc, width: 3.0)
                strokeLine(cg, from: CGPoint(x: 6, y: -11), to: CGPoint(x: 31, y: -18), color: outlineColor, width: 12.2)
                strokeLine(cg, from: CGPoint(x: 6, y: -11), to: CGPoint(x: 31, y: -18), color: body, width: 7.6)
                fillStrokeCircle(cg, center: CGPoint(x: 32, y: -18.5), r: 5.7, fill: body, stroke: outlineColor, lineWidth: 2.2)
                fillStrokeCircle(cg, center: CGPoint(x: 33.2, y: -18.8), r: 2.0, fill: UIColor(rgb: 0xF5A59A))
            } else {
                fillStrokeCircle(cg, center: CGPoint(x: 15, y: -19), r: 4.8, fill: body, stroke: outlineColor, lineWidth: 2.1)
                fillStrokeCircle(cg, center: CGPoint(x: -9, y: -14), r: 4.4, fill: body, stroke: outlineColor, lineWidth: 2.1)
            }

        case .white:
            if strike {
                strokeQuad(cg, from: CGPoint(x: 29, y: -28), cp: CGPoint(x: 37, y: -17), to: CGPoint(x: 29, y: -6), color: windAccent, width: 3.2)
                let arm = UIBezierPath(roundedRect: CGRect(x: 8, y: -21, width: 17, height: 8), cornerRadius: 4)
                body.setFill(); arm.fill()
                outlineColor.setStroke(); arm.lineWidth = 2.1; arm.stroke()
                let palm = UIBezierPath(ovalIn: CGRect(x: 20.8, y: -24.8, width: 10.4, height: 15.6))
                body.setFill(); palm.fill()
                outlineColor.setStroke(); palm.lineWidth = 2.3; palm.stroke()
                UIColor(rgb: 0xFBB3BF, alpha: 0.85).setFill()
                UIBezierPath(ovalIn: CGRect(x: 24.4, y: -20.6, width: 5.2, height: 7.2)).fill()
            } else {
                let p1 = UIBezierPath(ovalIn: CGRect(x: 9.6, y: -28.2, width: 8.8, height: 12.4))
                body.setFill(); p1.fill(); outlineColor.setStroke(); p1.lineWidth = 2.0; p1.stroke()
                let p2 = UIBezierPath(ovalIn: CGRect(x: -16, y: -21.5, width: 8.0, height: 11.0))
                body.setFill(); p2.fill(); outlineColor.setStroke(); p2.lineWidth = 2.0; p2.stroke()
            }

        case .grey:
            cg.saveGState()
            cg.translateBy(x: 13.5, y: -16.0)
            if strike {
                strokeQuad(cg, from: CGPoint(x: 10, y: -36), cp: CGPoint(x: 28, y: -28), to: CGPoint(x: 34, y: -5), color: windArc, width: 3.2)
            }
            cg.rotate(by: (strike ? 24.0 : -68.0) * .pi / 180.0)
            // Silver X-frame folding legs
            strokeLine(cg, from: CGPoint(x: 2, y: -2), to: CGPoint(x: 26, y: -11), color: outlineColor, width: 5.8)
            strokeLine(cg, from: CGPoint(x: 2, y: -2), to: CGPoint(x: 26, y: -11), color: UIColor(rgb: 0xCBD5E1), width: 2.5)
            strokeLine(cg, from: CGPoint(x: 2, y: 6), to: CGPoint(x: 26, y: 11), color: outlineColor, width: 5.8)
            strokeLine(cg, from: CGPoint(x: 2, y: 6), to: CGPoint(x: 26, y: 11), color: UIColor(rgb: 0xCBD5E1), width: 2.5)
            strokeLine(cg, from: CGPoint(x: 8, y: -4), to: CGPoint(x: 20, y: 8), color: outlineColor, width: 4.2)
            strokeLine(cg, from: CGPoint(x: 8, y: -4), to: CGPoint(x: 20, y: 8), color: UIColor(rgb: 0x94A3B8), width: 1.8)
            fillStrokeCircle(cg, center: CGPoint(x: 14, y: 2), r: 1.8, fill: outlineColor)
            // Retro red padded folding stool seat!
            let seat = UIBezierPath(roundedRect: CGRect(x: 22, y: -14, width: 11.5, height: 28), cornerRadius: 3.8)
            UIColor(rgb: 0xE5484D).setFill(); seat.fill()
            outlineColor.setStroke(); seat.lineWidth = 2.2; seat.stroke()
            UIColor(rgb: 0xFF8C8C, alpha: 0.72).setFill()
            UIBezierPath(roundedRect: CGRect(x: 24, y: -11.5, width: 4.2, height: 22), cornerRadius: 1.8).fill()
            cg.restoreGState()
            fillStrokeCircle(cg, center: CGPoint(x: 14.5, y: -15.5), r: 4.4, fill: body, stroke: outlineColor, lineWidth: 2.2)
            fillStrokeCircle(cg, center: CGPoint(x: 10.2, y: -13.0), r: 3.8, fill: body, stroke: outlineColor, lineWidth: 2.0)
        }

        cg.restoreGState()
    }

    private func drawHeadMarkingsFront(_ cg: CGContext, kind: ShaolinCatKind) {
        switch kind {
        case .calico:
            let p1 = UIBezierPath()
            p1.move(to: CGPoint(x: -18, y: -31))
            p1.addCurve(to: CGPoint(x: -7, y: -38), controlPoint1: CGPoint(x: -19, y: -41), controlPoint2: CGPoint(x: -14, y: -44))
            p1.addCurve(to: CGPoint(x: -16, y: -27), controlPoint1: CGPoint(x: -5, y: -32), controlPoint2: CGPoint(x: -8, y: -27))
            p1.close()
            UIColor(rgb: 0xF0923E).setFill(); p1.fill()

            let p2 = UIBezierPath()
            p2.move(to: CGPoint(x: 6, y: -38))
            p2.addCurve(to: CGPoint(x: 16, y: -30), controlPoint1: CGPoint(x: 12, y: -44), controlPoint2: CGPoint(x: 17, y: -40))
            p2.addCurve(to: CGPoint(x: 6, y: -38), controlPoint1: CGPoint(x: 12, y: -29), controlPoint2: CGPoint(x: 8, y: -31))
            p2.close()
            UIColor(rgb: 0x6B4938).setFill(); p2.fill()

        case .orange:
            let s = UIColor(rgb: 0xCC7224)
            strokeLine(cg, from: CGPoint(x: 0, y: -36.5), to: CGPoint(x: 0.6, y: -31), color: s, width: 2.6)
            strokeLine(cg, from: CGPoint(x: -4.5, y: -35.5), to: CGPoint(x: -3.5, y: -30.5), color: s, width: 2.2)
            strokeLine(cg, from: CGPoint(x: 4.5, y: -35.5), to: CGPoint(x: 4.0, y: -30.8), color: s, width: 2.2)

        case .white, .grey:
            let inner = earInnerFill(for: kind)
            let e1 = UIBezierPath()
            e1.move(to: CGPoint(x: -14, y: -36))
            e1.addCurve(to: CGPoint(x: -9.5, y: -36.5), controlPoint1: CGPoint(x: -14, y: -40), controlPoint2: CGPoint(x: -11, y: -40))
            e1.close()
            inner.setFill(); e1.fill()

            let e2 = UIBezierPath()
            e2.move(to: CGPoint(x: 8, y: -36))
            e2.addCurve(to: CGPoint(x: 12.5, y: -35.5), controlPoint1: CGPoint(x: 10, y: -40), controlPoint2: CGPoint(x: 13, y: -40))
            e2.close()
            inner.setFill(); e2.fill()
        }
    }

    private func drawHeadMarkingsBack(_ cg: CGContext, kind: ShaolinCatKind) {
        switch kind {
        case .calico:
            let p1 = UIBezierPath()
            p1.move(to: CGPoint(x: -18, y: -31))
            p1.addCurve(to: CGPoint(x: -6, y: -37), controlPoint1: CGPoint(x: -19, y: -41), controlPoint2: CGPoint(x: -14, y: -44))
            p1.addCurve(to: CGPoint(x: -18, y: -23), controlPoint1: CGPoint(x: -3, y: -29), controlPoint2: CGPoint(x: -9, y: -22))
            p1.close()
            UIColor(rgb: 0xF0923E).setFill(); p1.fill()

            let p2 = UIBezierPath()
            p2.move(to: CGPoint(x: 5, y: -38))
            p2.addCurve(to: CGPoint(x: 16.5, y: -28), controlPoint1: CGPoint(x: 12, y: -44), controlPoint2: CGPoint(x: 17, y: -40))
            p2.addCurve(to: CGPoint(x: 5, y: -38), controlPoint1: CGPoint(x: 10, y: -26), controlPoint2: CGPoint(x: 5, y: -30))
            p2.close()
            UIColor(rgb: 0x6B4938).setFill(); p2.fill()

        case .orange:
            let s = UIColor(rgb: 0xCC7224)
            strokeLine(cg, from: CGPoint(x: 0, y: -37), to: CGPoint(x: 0, y: -29), color: s, width: 2.8)
            strokeLine(cg, from: CGPoint(x: -6, y: -35), to: CGPoint(x: -4, y: -28), color: s, width: 2.4)
            strokeLine(cg, from: CGPoint(x: 6, y: -35), to: CGPoint(x: 4, y: -28), color: s, width: 2.4)
            strokeLine(cg, from: CGPoint(x: -14, y: -25), to: CGPoint(x: -7, y: -25), color: s, width: 2.3)
            strokeLine(cg, from: CGPoint(x: 7, y: -25), to: CGPoint(x: 14, y: -25), color: s, width: 2.3)

        case .white:
            UIColor(rgb: 0xF5EEE6, alpha: 0.65).setFill()
            UIBezierPath(ovalIn: CGRect(x: -9, y: -33, width: 18, height: 10)).fill()

        case .grey:
            break
        }
    }

    private func drawFace(_ cg: CGContext, kind: ShaolinCatKind, strike: Bool, costume: CatCostume) {
        if kind == .grey {
            let r: CGFloat = strike ? 4.0 : 3.8
            fillStrokeCircle(cg, center: CGPoint(x: -1.5, y: -27), r: r, fill: UIColor(rgb: 0xF5D25B), stroke: outlineColor, lineWidth: 1.5)
            fillStrokeCircle(cg, center: CGPoint(x: 9.5, y: -27), r: r, fill: UIColor(rgb: 0xF5D25B), stroke: outlineColor, lineWidth: 1.5)
            fillStrokeCircle(cg, center: CGPoint(x: strike ? -0.4 : -0.8, y: -27), r: 1.7, fill: UIColor(rgb: 0x32231B))
            fillStrokeCircle(cg, center: CGPoint(x: strike ? 10.6 : 10.2, y: -27), r: 1.7, fill: UIColor(rgb: 0x32231B))
            if strike {
                let m = UIBezierPath()
                m.move(to: CGPoint(x: 2, y: -22.2))
                m.addQuadCurve(to: CGPoint(x: 7, y: -22.2), controlPoint: CGPoint(x: 4.5, y: -18.2))
                m.close()
                UIColor(rgb: 0xEA6B7C).setFill(); m.fill()
                outlineColor.setStroke(); m.lineWidth = 1.4; m.stroke()
            } else {
                strokeQuad(cg, from: CGPoint(x: 1.2, y: -22.6), cp: CGPoint(x: 3.1, y: -20.5), to: CGPoint(x: 5.0, y: -22.4), color: outlineColor, width: 1.7)
                strokeQuad(cg, from: CGPoint(x: 5.0, y: -22.4), cp: CGPoint(x: 6.9, y: -20.5), to: CGPoint(x: 8.8, y: -22.6), color: outlineColor, width: 1.7)
            }
            return
        }

        if strike {
            cg.setStrokeColor(outlineColor.cgColor)
            cg.setLineWidth(2.0)
            cg.move(to: CGPoint(x: -3.5, y: -28.0))
            cg.addLine(to: CGPoint(x: -0.5, y: -26.4))
            cg.addLine(to: CGPoint(x: -3.5, y: -24.8))
            cg.strokePath()
            cg.move(to: CGPoint(x: 11.5, y: -28.0))
            cg.addLine(to: CGPoint(x: 8.5, y: -26.4))
            cg.addLine(to: CGPoint(x: 11.5, y: -24.8))
            cg.strokePath()
        } else {
            fillStrokeCircle(cg, center: CGPoint(x: -1.5, y: -27.0), r: 2.2, fill: outlineColor)
            fillStrokeCircle(cg, center: CGPoint(x: 9.2, y: -27.0), r: 2.2, fill: outlineColor)
        }
        strokeQuad(cg, from: CGPoint(x: 1.2, y: -22.6), cp: CGPoint(x: 3.1, y: -20.2), to: CGPoint(x: 5.0, y: -22.4), color: outlineColor, width: 1.8)
        strokeQuad(cg, from: CGPoint(x: 5.0, y: -22.4), cp: CGPoint(x: 6.9, y: -20.2), to: CGPoint(x: 8.8, y: -22.6), color: outlineColor, width: 1.8)

        let blushHex: UInt32 = costume == .y2kFairy ? 0xFF8AC2 : 0xFFA6B4
        UIColor(rgb: blushHex, alpha: strike ? 0.68 : 0.58).setFill()
        UIBezierPath(ovalIn: CGRect(x: -10.0, y: -24.5, width: 6.6, height: 3.9)).fill()
        UIBezierPath(ovalIn: CGRect(x: 9.8, y: -24.5, width: 6.6, height: 3.9)).fill()
    }

    // MARK: - Impact Sprites (Gold Sparkle & 4 Pink Heart Variants)

    private func renderSparkle() -> UIImage {
        let size = CGSize(width: 52, height: 52)
        return UIGraphicsImageRenderer(size: size, format: makeFormat()).image { ctx in
            let cg = ctx.cgContext
            cg.translateBy(x: 26, y: 26)
            cg.setLineCap(.round)
            let gold = UIColor(rgb: 0xFFD24C)
            strokeLine(cg, from: CGPoint(x: -18, y: -14), to: CGPoint(x: -11, y: -9), color: gold, width: 2.6)
            strokeLine(cg, from: CGPoint(x: 18, y: -15), to: CGPoint(x: 11, y: -9), color: gold, width: 2.6)
            strokeLine(cg, from: CGPoint(x: 0, y: -22), to: CGPoint(x: 0, y: -13), color: gold, width: 2.6)
            strokeLine(cg, from: CGPoint(x: -21, y: 3), to: CGPoint(x: -13, y: 2), color: gold, width: 2.6)
            strokeLine(cg, from: CGPoint(x: 21, y: 4), to: CGPoint(x: 13, y: 2), color: gold, width: 2.6)

            drawFourPointStar(cg, center: .zero, outerR: 11, innerR: 2.8, fill: UIColor(rgb: 0xFFE066), stroke: .white, lineWidth: 1.2)
            drawFourPointStar(cg, center: CGPoint(x: 14, y: -12), outerR: 5.5, innerR: 1.4, fill: UIColor(rgb: 0xFF8FA8))
            drawFourPointStar(cg, center: CGPoint(x: -14, y: -9), outerR: 4.2, innerR: 1.1, fill: .white)
        }
    }

    private func renderPinkHeart(style: Int) -> UIImage {
        let size = CGSize(width: 24, height: 24)
        return UIGraphicsImageRenderer(size: size, format: makeFormat()).image { ctx in
            let cg = ctx.cgContext
            cg.translateBy(x: 12, y: 12.8)
            cg.setLineJoin(.round)
            cg.setLineCap(.round)

            if style == 3 {
                // Crisp 9x8 Y2K pixel heart
                let rows = [
                    ".##...##.",
                    "#w##.##p#",
                    "#w#####p#",
                    "#f#####p#",
                    ".##ppp##.",
                    "..#ppp#..",
                    "...#p#...",
                    "....#....",
                ]
                let palette: [Character: UIColor] = [
                    "#": UIColor(rgb: 0x8A1A59),
                    "p": UIColor(rgb: 0xF24DA6),
                    "w": UIColor(rgb: 0xFFE3F2),
                    "f": UIColor(rgb: 0xFF96CD),
                ]
                cg.interpolationQuality = .none
                cg.setShouldAntialias(false)
                let ps: CGFloat = 2.0
                let ox = -CGFloat(rows[0].count) * ps / 2.0
                let oy = -CGFloat(rows.count) * ps / 2.0 - 0.6
                for (ry, row) in rows.enumerated() {
                    for (rx, ch) in row.enumerated() {
                        guard let col = palette[ch] else { continue }
                        cg.setFillColor(col.cgColor)
                        cg.fill(CGRect(x: ox + CGFloat(rx) * ps, y: oy + CGFloat(ry) * ps, width: ps, height: ps))
                    }
                }
                return
            }

            let (fillHex, strokeHex, hiHex): (UInt32, UInt32, UInt32) = {
                switch style {
                case 0:  return (0xF24DA6, 0x8A1A59, 0xFFD4EC) // hot pink
                case 1:  return (0xFF8DC7, 0xA33672, 0xFFF0F8) // bubblegum pastel
                default: return (0xFFC2E2, 0xBA4E89, 0xFFFFFF) // sakura pale pink
                }
            }()

            let heart = UIBezierPath()
            heart.move(to: CGPoint(x: 0, y: 6.5))
            heart.addCurve(to: CGPoint(x: -8.2, y: -3.4), controlPoint1: CGPoint(x: -2.2, y: 4.4), controlPoint2: CGPoint(x: -8.2, y: 0.7))
            heart.addCurve(to: CGPoint(x: -3.2, y: -8.4), controlPoint1: CGPoint(x: -8.2, y: -6.5), controlPoint2: CGPoint(x: -5.8, y: -8.4))
            heart.addCurve(to: CGPoint(x: 0, y: -6.2), controlPoint1: CGPoint(x: -1.5, y: -8.4), controlPoint2: CGPoint(x: -0.4, y: -7.4))
            heart.addCurve(to: CGPoint(x: 3.2, y: -8.4), controlPoint1: CGPoint(x: 0.4, y: -7.4), controlPoint2: CGPoint(x: 1.5, y: -8.4))
            heart.addCurve(to: CGPoint(x: 8.2, y: -3.4), controlPoint1: CGPoint(x: 5.8, y: -8.4), controlPoint2: CGPoint(x: 8.2, y: -6.5))
            heart.addCurve(to: CGPoint(x: 0, y: 6.5), controlPoint1: CGPoint(x: 8.2, y: 0.7), controlPoint2: CGPoint(x: 2.2, y: 4.4))
            heart.close()

            UIColor(rgb: fillHex).setFill(); heart.fill()
            UIColor(rgb: strokeHex).setStroke(); heart.lineWidth = 1.5; heart.stroke()

            cg.saveGState()
            cg.translateBy(x: -3.6, y: -4.3)
            cg.rotate(by: -28.0 * .pi / 180.0)
            UIColor(rgb: hiHex, alpha: 0.92).setFill()
            UIBezierPath(ovalIn: CGRect(x: -1.7, y: -1.05, width: 3.4, height: 2.1)).fill()
            cg.restoreGState()
            fillStrokeCircle(cg, center: CGPoint(x: -1.3, y: -5.3), r: 0.65, fill: UIColor.white.withAlphaComponent(0.88))
        }
    }

    private func drawFourPointStar(_ cg: CGContext, center: CGPoint, outerR: CGFloat, innerR: CGFloat, fill: UIColor, stroke: UIColor? = nil, lineWidth: CGFloat = 0) {
        let p = UIBezierPath()
        p.move(to: CGPoint(x: center.x, y: center.y - outerR))
        p.addLine(to: CGPoint(x: center.x + innerR, y: center.y - innerR))
        p.addLine(to: CGPoint(x: center.x + outerR, y: center.y))
        p.addLine(to: CGPoint(x: center.x + innerR, y: center.y + innerR))
        p.addLine(to: CGPoint(x: center.x, y: center.y + outerR))
        p.addLine(to: CGPoint(x: center.x - innerR, y: center.y + innerR))
        p.addLine(to: CGPoint(x: center.x - outerR, y: center.y))
        p.addLine(to: CGPoint(x: center.x - innerR, y: center.y - innerR))
        p.close()
        fill.setFill(); p.fill()
        if let stroke, lineWidth > 0 {
            stroke.setStroke(); p.lineWidth = lineWidth; p.stroke()
        }
    }
}

// MARK: - Interactive Overlay View

final class ShaolinCatOverlayView: UIView {
    private final class MobCatSlot {
        let kind: ShaolinCatKind
        let slot: CardinalSlot
        let viewMode: ShaolinCatViewMode
        let costume: CatCostume
        let facingSign: CGFloat // +1 faces right, -1 faces left
        let imageView: UIImageView
        var lastSwingTime: CFTimeInterval = 0

        init(
            kind: ShaolinCatKind,
            slot: CardinalSlot,
            viewMode: ShaolinCatViewMode,
            costume: CatCostume,
            facingSign: CGFloat,
            imageView: UIImageView
        ) {
            self.kind = kind
            self.slot = slot
            self.viewMode = viewMode
            self.costume = costume
            self.facingSign = facingSign
            self.imageView = imageView
        }
    }

    private let cache = ShaolinCatSpriteCache.shared
    private let spriteScale: CGFloat = 0.80
    private var catDisplaySize: CGSize {
        CGSize(
            width: ShaolinCatSpriteCache.spriteSize.width * spriteScale,
            height: ShaolinCatSpriteCache.spriteSize.height * spriteScale
        )
    }
    private var catAnchorPoint: CGPoint {
        CGPoint(
            x: ShaolinCatSpriteCache.origin.x / ShaolinCatSpriteCache.spriteSize.width,
            y: ShaolinCatSpriteCache.origin.y / ShaolinCatSpriteCache.spriteSize.height
        )
    }
    private var activeCostume: CatCostume? {
        switch AppSettings.shared.activeKeyEffect {
        case .shaolinClassic: return .shaolin
        case .shaolinY2KFairy: return .y2kFairy
        case .off, .magicalGirl: return nil
        }
    }
    private var lastAppliedCostume: CatCostume?

    private var activeKeyID: String?
    private var lastKeyCenterX: CGFloat?
    private var lastStrikeTimestamp: CFTimeInterval = 0
    private var lastRecruitTimestamp: CFTimeInterval = 0
    private var mobSlots: [MobCatSlot] = []
    private var catBag: [ShaolinCatKind] = []
    private var dismissTimer: Timer?

    // Fixed sparkle pool for Classic theme bursts
    private var sparklePool: [UIImageView] = []
    private var sparkleCursor = 0

    // Fixed pink heart pool for Y2K Fairy theme bursts
    private var heartPool: [UIImageView] = []
    private var heartCursor = 0

    // Callout companion state
    private var calloutCatView: UIImageView?
    private var calloutCatKind: ShaolinCatKind = .calico
    private var calloutCatCostume: CatCostume = .shaolin
    private var calloutViewMode: ShaolinCatViewMode = .front
    private var calloutFacingSign: CGFloat = 1
    private var calloutLastX: CGFloat = 0

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        clipsToBounds = true
        for _ in 0..<6 {
            let iv = UIImageView(image: cache.sparkleImage)
            iv.bounds = CGRect(x: 0, y: 0, width: 48, height: 48)
            iv.alpha = 0
            iv.isUserInteractionEnabled = false
            addSubview(iv)
            sparklePool.append(iv)
        }
        for _ in 0..<12 {
            let iv = UIImageView(image: cache.heartImages[0])
            iv.bounds = CGRect(x: 0, y: 0, width: 24, height: 24)
            iv.alpha = 0
            iv.isUserInteractionEnabled = false
            iv.layer.magnificationFilter = .nearest
            addSubview(iv)
            heartPool.append(iv)
        }
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyTheme() {
        syncEffectIfNeeded()
    }

    func syncEffectIfNeeded() {
        let costume = activeCostume
        if costume != lastAppliedCostume {
            dismissAll(animated: false)
            lastAppliedCostume = costume
        }
        if let costume {
            cache.purgeCostumes(except: costume)
        } else {
            cache.purgeAll()
        }
    }

    // MARK: - Key Strike & 4-Way Mob Surround

    func triggerStrike(keyID: String, keyFrame: CGRect, isRepeat: Bool) {
        guard let costume = activeCostume else {
            dismissAll(animated: false)
            return
        }
        guard bounds.width > 1, bounds.height > 1 else { return }

        let now = CACurrentMediaTime()
        if isRepeat, now - lastStrikeTimestamp < 0.11 {
            return
        }

        // Hide callout walker if any regular key gets tapped
        if calloutCatView != nil {
            cancelCallout()
        }

        lastAppliedCostume = costume
        let isSameKey = (activeKeyID == keyID) && (now - lastStrikeTimestamp < 0.62) && !mobSlots.isEmpty
        lastStrikeTimestamp = now

        if !isSameKey {
            clearMobSlots(animated: true)
            activeKeyID = keyID
            let firstSlot = chooseInitialSlot(for: keyFrame)
            let kind = nextCatFromBag()
            let slotObj = spawnCat(kind: kind, slot: firstSlot, keyFrame: keyFrame, costume: costume)
            mobSlots.append(slotObj)
            lastRecruitTimestamp = now
            playStrike(on: slotObj, delay: 0.03)
            popImpact(at: CGPoint(x: keyFrame.midX, y: keyFrame.midY), intense: false, costume: costume)
        } else {
            // Same key rapidly tapped or backspace held: recruit up to 4 cats around all 4 sides!
            let canRecruit = mobSlots.count < 4 && (!isRepeat || now - lastRecruitTimestamp >= 0.20)
            if canRecruit {
                let usedKinds = Set(mobSlots.map(\.kind))
                let usedSlots = Set(mobSlots.map(\.slot))
                let nextKind = ShaolinCatKind.allCases.first { !usedKinds.contains($0) } ?? nextCatFromBag()
                if let nextSlot = nextAvailableSlot(used: usedSlots) {
                    let slotObj = spawnCat(kind: nextKind, slot: nextSlot, keyFrame: keyFrame, costume: costume)
                    mobSlots.append(slotObj)
                    lastRecruitTimestamp = now
                    playStrike(on: slotObj, delay: 0.04)
                }
            }
            // Staggered strikes on cats not already mid-swing
            for (idx, s) in mobSlots.enumerated() {
                if now - s.lastSwingTime >= 0.22 {
                    playStrike(on: s, delay: Double(idx) * 0.035)
                }
            }
            let jitterX = CGFloat.random(in: -7...7)
            let jitterY = CGFloat.random(in: -5...5)
            popImpact(at: CGPoint(x: keyFrame.midX + jitterX, y: keyFrame.midY + jitterY), intense: true, costume: costume)
        }

        lastKeyCenterX = keyFrame.midX
        scheduleDismiss()
    }

    // MARK: - Callout Slide-to-Select Companion

    func beginCallout(optionFrame: CGRect, calloutFrame: CGRect) {
        guard let costume = activeCostume else {
            dismissAll(animated: false)
            return
        }
        guard bounds.width > 1, bounds.height > 1 else { return }

        dismissTimer?.invalidate()
        dismissTimer = nil
        clearMobSlots(animated: true)
        calloutCatView?.removeFromSuperview()

        let kind = nextCatFromBag()
        lastAppliedCostume = costume
        calloutCatKind = kind
        calloutCatCostume = costume
        // Space above callout? Stand ABOVE facing the user. Near top row? Stand BELOW back-facing!
        let placeAbove = calloutFrame.minY >= 40
        calloutViewMode = placeAbove ? .front : .back
        calloutFacingSign = (optionFrame.midX > bounds.midX) ? -1 : 1

        let targetX = clampedX(optionFrame.midX)
        let feetY: CGFloat = placeAbove ? (calloutFrame.minY + 4) : (calloutFrame.maxY + 40)
        let clampedFeetY = min(max(feetY, 38), bounds.height - 2)
        calloutLastX = targetX

        let iv = UIImageView(image: cache.image(for: kind, view: calloutViewMode, pose: .windup, costume: costume))
        iv.bounds = CGRect(origin: .zero, size: catDisplaySize)
        iv.layer.anchorPoint = catAnchorPoint
        iv.center = CGPoint(x: targetX, y: clampedFeetY)
        iv.alpha = 0
        iv.transform = CGAffineTransform(scaleX: 0.4 * calloutFacingSign, y: 0.4)
        addSubview(iv)
        calloutCatView = iv

        UIView.animate(
            withDuration: 0.18,
            delay: 0,
            usingSpringWithDamping: 0.68,
            initialSpringVelocity: 0.8,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            iv.alpha = 1
            iv.transform = CGAffineTransform(scaleX: self.calloutFacingSign, y: 1.0)
        }
    }

    func moveCallout(optionFrame: CGRect, calloutFrame: CGRect) {
        guard activeCostume != nil, let iv = calloutCatView else { return }
        let targetX = clampedX(optionFrame.midX)
        let delta = targetX - calloutLastX
        guard abs(delta) > 0.5 else { return }
        calloutLastX = targetX

        if calloutViewMode == .front {
            calloutFacingSign = delta >= 0 ? 1 : -1
        }
        let placeAbove = (calloutViewMode == .front)
        let baseY: CGFloat = placeAbove ? (calloutFrame.minY + 4) : (calloutFrame.maxY + 40)
        let clampedBaseY = min(max(baseY, 38), bounds.height - 2)
        let tiltAngle: CGFloat = (delta >= 0 ? 1 : -1) * 0.10

        UIView.animate(
            withDuration: 0.08,
            delay: 0,
            options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
        ) {
            iv.center = CGPoint(x: targetX, y: clampedBaseY - 5)
            iv.transform = CGAffineTransform(scaleX: self.calloutFacingSign * 0.94, y: 1.06).rotated(by: tiltAngle)
        } completion: { _ in
            UIView.animate(
                withDuration: 0.12,
                delay: 0,
                usingSpringWithDamping: 0.72,
                initialSpringVelocity: 0.3,
                options: [.beginFromCurrentState, .allowUserInteraction]
            ) {
                iv.center = CGPoint(x: targetX, y: clampedBaseY)
                iv.transform = CGAffineTransform(scaleX: self.calloutFacingSign, y: 1.0)
            }
        }
    }

    func commitCallout(optionFrame: CGRect) {
        guard let iv = calloutCatView else { return }
        calloutCatView = nil
        iv.image = cache.image(for: calloutCatKind, view: calloutViewMode, pose: .strike, costume: calloutCatCostume)
        popImpact(at: CGPoint(x: optionFrame.midX, y: optionFrame.midY), intense: false, costume: calloutCatCostume)

        let sign = calloutFacingSign
        UIView.animate(
            withDuration: 0.09,
            delay: 0,
            options: [.curveEaseOut, .beginFromCurrentState]
        ) {
            iv.transform = CGAffineTransform(scaleX: sign * 1.12, y: 0.88)
        } completion: { _ in
            UIView.animate(
                withDuration: 0.18,
                delay: 0.08,
                options: [.curveEaseIn, .beginFromCurrentState]
            ) {
                iv.alpha = 0
                iv.transform = CGAffineTransform(scaleX: sign * 0.55, y: 0.55)
            } completion: { _ in
                iv.removeFromSuperview()
            }
        }
    }

    func cancelCallout() {
        guard let iv = calloutCatView else { return }
        calloutCatView = nil
        let sign = calloutFacingSign
        UIView.animate(
            withDuration: 0.14,
            delay: 0,
            options: [.curveEaseIn, .beginFromCurrentState]
        ) {
            iv.alpha = 0
            iv.transform = CGAffineTransform(scaleX: sign * 0.6, y: 0.6)
        } completion: { _ in
            iv.removeFromSuperview()
        }
    }

    func dismissAll(animated: Bool) {
        dismissTimer?.invalidate()
        dismissTimer = nil
        activeKeyID = nil
        clearMobSlots(animated: animated)
        if animated {
            cancelCallout()
        } else {
            calloutCatView?.removeFromSuperview()
            calloutCatView = nil
        }
        for sp in sparklePool {
            sp.layer.removeAllAnimations()
            sp.alpha = 0
        }
        for ht in heartPool {
            ht.layer.removeAllAnimations()
            ht.alpha = 0
        }
    }

    // MARK: - Private Helpers

    private func chooseInitialSlot(for keyFrame: CGRect) -> CardinalSlot {
        if keyFrame.minX < bounds.width * 0.22 {
            return .right
        }
        if keyFrame.maxX > bounds.width * 0.78 {
            return .left
        }
        if let prevX = lastKeyCenterX, abs(keyFrame.midX - prevX) > 18 {
            return prevX < keyFrame.midX ? .left : .right
        }
        return Bool.random() ? .left : .right
    }

    private func nextAvailableSlot(used: Set<CardinalSlot>) -> CardinalSlot? {
        // Prefer classic 4-way order: Left, Right, Top, Bottom (back-facing).
        for candidate in [CardinalSlot.left, .right, .top, .bottom] where !used.contains(candidate) {
            return candidate
        }
        return nil
    }

    private func nextCatFromBag() -> ShaolinCatKind {
        if catBag.isEmpty {
            catBag = ShaolinCatKind.allCases.shuffled()
        }
        return catBag.removeFirst()
    }

    private func spawnCat(kind: ShaolinCatKind, slot: CardinalSlot, keyFrame: CGRect, costume: CatCostume) -> MobCatSlot {
        let viewMode: ShaolinCatViewMode = (slot == .bottom) ? .back : .front
        let facingSign: CGFloat
        var anchor: CGPoint

        switch slot {
        case .left:
            facingSign = 1
            anchor = CGPoint(x: keyFrame.minX - 10, y: keyFrame.midY + 14)
        case .right:
            facingSign = -1
            anchor = CGPoint(x: keyFrame.maxX + 10, y: keyFrame.midY + 14)
        case .top:
            facingSign = (keyFrame.midX > bounds.midX) ? -1 : 1
            anchor = CGPoint(x: keyFrame.midX, y: keyFrame.minY + 4)
        case .bottom:
            facingSign = 1
            anchor = CGPoint(x: keyFrame.midX, y: keyFrame.maxY + 28)
        }

        // Clamp strictly inside keyboard overlay so even Backspace stays 4-way without right-edge clipping!
        anchor.x = clampedX(anchor.x)
        anchor.y = min(max(anchor.y, 34), bounds.height - 2)

        let iv = UIImageView(image: cache.image(for: kind, view: viewMode, pose: .windup, costume: costume))
        iv.bounds = CGRect(origin: .zero, size: catDisplaySize)
        iv.layer.anchorPoint = catAnchorPoint
        iv.center = anchor
        iv.alpha = 0
        iv.transform = CGAffineTransform(scaleX: 0.35 * facingSign, y: 0.35)
        addSubview(iv)

        UIView.animate(
            withDuration: 0.14,
            delay: 0,
            usingSpringWithDamping: 0.65,
            initialSpringVelocity: 0.9,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            iv.alpha = 1
            iv.transform = CGAffineTransform(scaleX: facingSign, y: 1.0)
        }

        return MobCatSlot(kind: kind, slot: slot, viewMode: viewMode, costume: costume, facingSign: facingSign, imageView: iv)
    }

    private func playStrike(on mob: MobCatSlot, delay: TimeInterval) {
        let now = CACurrentMediaTime()
        mob.lastSwingTime = now + delay
        let iv = mob.imageView
        let sign = mob.facingSign
        let costume = mob.costume

        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak iv] in
            guard let self, let iv, iv.superview != nil else { return }
            iv.image = self.cache.image(for: mob.kind, view: mob.viewMode, pose: .strike, costume: costume)
            UIView.animate(
                withDuration: 0.08,
                delay: 0,
                options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
            ) {
                iv.transform = CGAffineTransform(scaleX: sign * 1.12, y: 0.88)
            } completion: { [weak self, weak iv] _ in
                guard let self, let iv, iv.superview != nil else { return }
                UIView.animate(
                    withDuration: 0.16,
                    delay: 0.07,
                    usingSpringWithDamping: 0.68,
                    initialSpringVelocity: 0.3,
                    options: [.beginFromCurrentState, .allowUserInteraction]
                ) {
                    iv.image = self.cache.image(for: mob.kind, view: mob.viewMode, pose: .windup, costume: costume)
                    iv.transform = CGAffineTransform(scaleX: sign, y: 1.0)
                }
            }
        }
    }

    private func popImpact(at point: CGPoint, intense: Bool, costume: CatCostume) {
        if costume == .y2kFairy {
            let count = intense ? Int.random(in: 3...4) : Int.random(in: 2...3)
            popPinkHearts(at: point, count: count)
        } else {
            popSparkle(at: point)
        }
    }

    private func popSparkle(at point: CGPoint) {
        guard !sparklePool.isEmpty else { return }
        let iv = sparklePool[sparkleCursor % sparklePool.count]
        sparkleCursor += 1
        bringSubviewToFront(iv)
        iv.layer.removeAllAnimations()
        iv.center = point
        iv.alpha = 1
        iv.transform = CGAffineTransform(scaleX: 0.35, y: 0.35)
        UIView.animate(
            withDuration: 0.24,
            delay: 0,
            options: [.curveEaseOut, .beginFromCurrentState]
        ) {
            iv.transform = CGAffineTransform(scaleX: 1.15, y: 1.15)
            iv.alpha = 0
        }
    }

    private func popPinkHearts(at point: CGPoint, count: Int) {
        let hearts = cache.heartImages
        guard !heartPool.isEmpty, !hearts.isEmpty else { return }

        for i in 0..<count {
            let iv = heartPool[heartCursor % heartPool.count]
            heartCursor += 1
            bringSubviewToFront(iv)
            iv.layer.removeAllAnimations()
            iv.image = hearts[Int.random(in: 0..<hearts.count)]

            let startX = min(max(point.x + CGFloat.random(in: -14...14), 14), max(14, bounds.width - 14))
            let startY = min(max(point.y + CGFloat.random(in: -16...0), 14), max(14, bounds.height - 14))
            let endX = min(max(startX + CGFloat.random(in: -26...26), 14), max(14, bounds.width - 14))
            let endY = max(12, startY + CGFloat.random(in: -50 ... -26))
            let baseScale = CGFloat.random(in: 0.60...1.12)
            let startAngle = CGFloat.random(in: -0.45...0.45)
            let endAngle = startAngle + CGFloat.random(in: -0.35...0.35)
            let delay = TimeInterval(i) * 0.025
            let floatDuration = TimeInterval.random(in: 0.46...0.58)

            iv.center = CGPoint(x: startX, y: startY)
            iv.alpha = 0
            iv.transform = CGAffineTransform(scaleX: baseScale * 0.35, y: baseScale * 0.35).rotated(by: startAngle)

            UIView.animate(
                withDuration: 0.11,
                delay: delay,
                usingSpringWithDamping: 0.65,
                initialSpringVelocity: 0.9,
                options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
            ) {
                iv.alpha = 1
                iv.transform = CGAffineTransform(scaleX: baseScale * 1.12, y: baseScale * 1.12).rotated(by: startAngle)
            } completion: { [weak iv] finished in
                guard finished, let iv else { return }
                UIView.animate(
                    withDuration: floatDuration,
                    delay: 0,
                    options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
                ) {
                    iv.center = CGPoint(x: endX, y: endY)
                    iv.alpha = 0
                    iv.transform = CGAffineTransform(scaleX: baseScale * 0.82, y: baseScale * 0.82).rotated(by: endAngle)
                }
            }
        }
    }

    private func clampedX(_ x: CGFloat) -> CGFloat {
        min(max(x, 22), max(22, bounds.width - 22))
    }

    private func scheduleDismiss() {
        dismissTimer?.invalidate()
        dismissTimer = Timer.scheduledTimer(withTimeInterval: 0.62, repeats: false) { [weak self] _ in
            self?.activeKeyID = nil
            self?.clearMobSlots(animated: true)
        }
    }

    private func clearMobSlots(animated: Bool) {
        let old = mobSlots
        mobSlots.removeAll()
        for mob in old {
            let iv = mob.imageView
            if animated {
                let sign = mob.facingSign
                UIView.animate(
                    withDuration: 0.15,
                    delay: 0,
                    options: [.curveEaseIn, .beginFromCurrentState]
                ) {
                    iv.alpha = 0
                    iv.transform = CGAffineTransform(scaleX: sign * 0.5, y: 0.5)
                } completion: { _ in
                    iv.removeFromSuperview()
                }
            } else {
                iv.removeFromSuperview()
            }
        }
    }
}
