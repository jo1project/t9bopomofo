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

// MARK: - Lightweight CoreGraphics Sprite Cache (< 1 MB total RAM)

private final class ShaolinCatSpriteCache {
    static let shared = ShaolinCatSpriteCache()

    private var catSprites: [Int: UIImage] = [:]
    private lazy var cachedSparkle: UIImage = renderSparkle()

    private let outlineColor = UIColor(rgb: 0x4A3528)
    private let spriteSize = CGSize(width: 78, height: 70)
    // Local origin in canvas (matches SVG feet at y=0, body extends up to y=-46, right weapon to x=+38).
    private let origin = CGPoint(x: 34, y: 60)

    func image(for kind: ShaolinCatKind, view: ShaolinCatViewMode, pose: ShaolinCatPose) -> UIImage {
        let key = (kind.rawValue << 4) | (view.rawValue << 2) | pose.rawValue
        if let existing = catSprites[key] { return existing }
        let img = renderCat(kind: kind, view: view, pose: pose)
        catSprites[key] = img
        return img
    }

    var sparkleImage: UIImage { cachedSparkle }

    private func renderCat(kind: ShaolinCatKind, view: ShaolinCatViewMode, pose: ShaolinCatPose) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        return UIGraphicsImageRenderer(size: spriteSize, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.translateBy(x: origin.x, y: origin.y)
            cg.setLineCap(.round)
            cg.setLineJoin(.round)

            // Cozy ground shadow oval
            cg.setFillColor(outlineColor.withAlphaComponent(0.14).cgColor)
            cg.fillEllipse(in: CGRect(x: -18, y: -4, width: 36, height: 9))

            if view == .back {
                drawBackCat(cg, kind: kind, strike: pose == .strike)
            } else {
                drawFrontCat(cg, kind: kind, strike: pose == .strike)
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

    private func drawBackCat(_ cg: CGContext, kind: ShaolinCatKind, strike: Bool) {
        let body = bodyFill(for: kind)
        cg.saveGState()
        cg.translateBy(x: 0, y: -10)
        cg.scaleBy(x: strike ? 1.07 : 0.96, y: strike ? 0.92 : 1.04)
        cg.rotate(by: (strike ? 4.0 : -3.0) * .pi / 180.0)
        cg.translateBy(x: 0, y: 10)

        let armDY: CGFloat = strike ? -9 : -2
        if strike {
            strokeLine(cg, from: CGPoint(x: -12, y: -48), to: CGPoint(x: -14, y: -56), color: UIColor(rgb: 0xFFD66B), width: 2.4)
            strokeLine(cg, from: CGPoint(x: 12, y: -48), to: CGPoint(x: 14, y: -56), color: UIColor(rgb: 0xFFD66B), width: 2.4)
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
        cg.restoreGState()
    }

    private func drawFrontCat(_ cg: CGContext, kind: ShaolinCatKind, strike: Bool) {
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

        // Tail behind body
        strokeQuad(cg, from: CGPoint(x: -16, y: -11), cp: CGPoint(x: -27, y: -12), to: CGPoint(x: -25, y: -22), color: outlineColor, width: 8.2)
        strokeQuad(cg, from: CGPoint(x: -16, y: -11), cp: CGPoint(x: -27, y: -12), to: CGPoint(x: -25, y: -22), color: tailFill(for: kind), width: 3.6)

        // Unified mochi body
        let bp = mochiBodyPath()
        body.setFill(); bp.fill()
        outlineColor.setStroke(); bp.lineWidth = 2.6; bp.stroke()

        // Head coat markings
        drawHeadMarkingsFront(cg, kind: kind)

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

        // Cute derpy mochi face
        drawFace(cg, kind: kind, strike: strike)

        // Signature martial arts move / folding stool!
        switch kind {
        case .calico:
            if strike {
                strokeLine(cg, from: CGPoint(x: 14, y: -21), to: CGPoint(x: 34, y: -21), color: UIColor(rgb: 0xFFF2B8, alpha: 0.85), width: 3.4)
                strokeLine(cg, from: CGPoint(x: 16, y: -13), to: CGPoint(x: 31, y: -13), color: UIColor(rgb: 0xFFD24C, alpha: 0.78), width: 2.4)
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
                strokeQuad(cg, from: CGPoint(x: 18, y: -31), cp: CGPoint(x: 36, y: -22), to: CGPoint(x: 36, y: -6), color: UIColor(rgb: 0xFFD66B, alpha: 0.80), width: 3.0)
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
                strokeQuad(cg, from: CGPoint(x: 29, y: -28), cp: CGPoint(x: 37, y: -17), to: CGPoint(x: 29, y: -6), color: UIColor(rgb: 0xFFD24C, alpha: 0.85), width: 3.2)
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
                strokeQuad(cg, from: CGPoint(x: 10, y: -36), cp: CGPoint(x: 28, y: -28), to: CGPoint(x: 34, y: -5), color: UIColor(rgb: 0xFFD66B, alpha: 0.78), width: 3.2)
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

    private func drawFace(_ cg: CGContext, kind: ShaolinCatKind, strike: Bool) {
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

        UIColor(rgb: 0xFFA6B4, alpha: strike ? 0.65 : 0.56).setFill()
        UIBezierPath(ovalIn: CGRect(x: -10.0, y: -24.5, width: 6.6, height: 3.9)).fill()
        UIBezierPath(ovalIn: CGRect(x: 9.8, y: -24.5, width: 6.6, height: 3.9)).fill()
    }

    private func renderSparkle() -> UIImage {
        let size = CGSize(width: 52, height: 52)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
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
        let facingSign: CGFloat // +1 faces right, -1 faces left
        let imageView: UIImageView
        var lastSwingTime: CFTimeInterval = 0

        init(kind: ShaolinCatKind, slot: CardinalSlot, viewMode: ShaolinCatViewMode, facingSign: CGFloat, imageView: UIImageView) {
            self.kind = kind
            self.slot = slot
            self.viewMode = viewMode
            self.facingSign = facingSign
            self.imageView = imageView
        }
    }

    private let cache = ShaolinCatSpriteCache.shared
    private let spriteScale: CGFloat = 0.80
    private let catDisplaySize = CGSize(width: 78 * 0.80, height: 70 * 0.80)

    private var activeKeyID: String?
    private var lastKeyCenterX: CGFloat?
    private var lastStrikeTimestamp: CFTimeInterval = 0
    private var lastRecruitTimestamp: CFTimeInterval = 0
    private var mobSlots: [MobCatSlot] = []
    private var catBag: [ShaolinCatKind] = []
    private var dismissTimer: Timer?

    // Fixed sparkle pool for zero-allocation 60fps bursts
    private var sparklePool: [UIImageView] = []
    private var sparkleCursor = 0

    // Callout companion state
    private var calloutCatView: UIImageView?
    private var calloutCatKind: ShaolinCatKind = .calico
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
    }

    required init?(coder: NSCoder) { fatalError() }

    // MARK: - Key Strike & 4-Way Mob Surround

    func triggerStrike(keyID: String, keyFrame: CGRect, isRepeat: Bool) {
        guard AppSettings.shared.shaolinCatsEnabled else {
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

        let isSameKey = (activeKeyID == keyID) && (now - lastStrikeTimestamp < 0.62) && !mobSlots.isEmpty
        lastStrikeTimestamp = now

        if !isSameKey {
            clearMobSlots(animated: true)
            activeKeyID = keyID
            let firstSlot = chooseInitialSlot(for: keyFrame)
            let kind = nextCatFromBag()
            let slotObj = spawnCat(kind: kind, slot: firstSlot, keyFrame: keyFrame)
            mobSlots.append(slotObj)
            lastRecruitTimestamp = now
            playStrike(on: slotObj, delay: 0.03)
            popSparkle(at: CGPoint(x: keyFrame.midX, y: keyFrame.midY))
        } else {
            // Same key rapidly tapped or backspace held: recruit up to 4 cats around all 4 sides!
            let canRecruit = mobSlots.count < 4 && (!isRepeat || now - lastRecruitTimestamp >= 0.20)
            if canRecruit {
                let usedKinds = Set(mobSlots.map(\.kind))
                let usedSlots = Set(mobSlots.map(\.slot))
                let nextKind = ShaolinCatKind.allCases.first { !usedKinds.contains($0) } ?? nextCatFromBag()
                if let nextSlot = nextAvailableSlot(used: usedSlots) {
                    let slotObj = spawnCat(kind: nextKind, slot: nextSlot, keyFrame: keyFrame)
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
            popSparkle(at: CGPoint(x: keyFrame.midX + jitterX, y: keyFrame.midY + jitterY))
        }

        lastKeyCenterX = keyFrame.midX
        scheduleDismiss()
    }

    // MARK: - Callout Slide-to-Select Companion

    func beginCallout(optionFrame: CGRect, calloutFrame: CGRect) {
        guard AppSettings.shared.shaolinCatsEnabled else {
            dismissAll(animated: false)
            return
        }
        guard bounds.width > 1, bounds.height > 1 else { return }

        dismissTimer?.invalidate()
        dismissTimer = nil
        clearMobSlots(animated: true)
        calloutCatView?.removeFromSuperview()

        let kind = nextCatFromBag()
        calloutCatKind = kind
        // Space above callout? Stand ABOVE facing the user. Near top row? Stand BELOW back-facing!
        let placeAbove = calloutFrame.minY >= 40
        calloutViewMode = placeAbove ? .front : .back
        calloutFacingSign = (optionFrame.midX > bounds.midX) ? -1 : 1

        let targetX = clampedX(optionFrame.midX)
        let feetY: CGFloat = placeAbove ? (calloutFrame.minY + 4) : (calloutFrame.maxY + 40)
        let clampedFeetY = min(max(feetY, 38), bounds.height - 2)
        calloutLastX = targetX

        let iv = UIImageView(image: cache.image(for: kind, view: calloutViewMode, pose: .windup))
        iv.bounds = CGRect(origin: .zero, size: catDisplaySize)
        iv.layer.anchorPoint = CGPoint(x: 34.0 / 78.0, y: 60.0 / 70.0)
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
        guard AppSettings.shared.shaolinCatsEnabled, let iv = calloutCatView else { return }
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
        iv.image = cache.image(for: calloutCatKind, view: calloutViewMode, pose: .strike)
        popSparkle(at: CGPoint(x: optionFrame.midX, y: optionFrame.midY))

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

    private func spawnCat(kind: ShaolinCatKind, slot: CardinalSlot, keyFrame: CGRect) -> MobCatSlot {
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

        let iv = UIImageView(image: cache.image(for: kind, view: viewMode, pose: .windup))
        iv.bounds = CGRect(origin: .zero, size: catDisplaySize)
        iv.layer.anchorPoint = CGPoint(x: 34.0 / 78.0, y: 60.0 / 70.0)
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

        return MobCatSlot(kind: kind, slot: slot, viewMode: viewMode, facingSign: facingSign, imageView: iv)
    }

    private func playStrike(on mob: MobCatSlot, delay: TimeInterval) {
        let now = CACurrentMediaTime()
        mob.lastSwingTime = now + delay
        let iv = mob.imageView
        let sign = mob.facingSign

        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self, weak iv] in
            guard let self, let iv, iv.superview != nil else { return }
            iv.image = self.cache.image(for: mob.kind, view: mob.viewMode, pose: .strike)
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
                    iv.image = self.cache.image(for: mob.kind, view: mob.viewMode, pose: .windup)
                    iv.transform = CGAffineTransform(scaleX: sign, y: 1.0)
                }
            }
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
