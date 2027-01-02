import UIKit

private enum MagicalObjectKind: Int, CaseIterable {
    case starKey             // 星星魔法鑰匙
    case pinkLaceHeart       // 粉蕾絲愛心盒
    case lavenderLaceHeart   // 紫蕾絲愛心盒
    case angelWings          // 天使小羽翼
    case crescentMoon        // 夢幻像素彎月
    case moonMoth            // 月紋魔法蝶
}

private enum MagicalParticleKind: Int, CaseIterable {
    case heartPink           // 熱粉愛心
    case heartBlue           // 冰藍愛心
    case starGold5           // 香檳金星
    case sparkleGold4        // 金色閃芒
    case sparkleBlue4        // 冰晶閃芒
    case sparklePurple       // 紫晶菱星
    case sparklePink         // 桃粉星簇
    case glintMini           // 星塵微光
}

// MARK: - Crisp Y2K Pixel Sprite Cache (< 1 MB total RAM, purged when inactive)

private final class MagicalGirlSpriteCache {
    static let shared = MagicalGirlSpriteCache()

    private var objectSprites: [MagicalObjectKind: UIImage] = [:]
    private var particleSprites: [MagicalParticleKind: UIImage] = [:]

    func image(for kind: MagicalObjectKind) -> UIImage {
        if let existing = objectSprites[kind] { return existing }
        let spec = Self.objectSpec(for: kind)
        let img = renderPixelArt(rows: spec.rows, palette: spec.palette, pixelSize: 2.0)
        objectSprites[kind] = img
        return img
    }

    func image(for kind: MagicalParticleKind) -> UIImage {
        if let existing = particleSprites[kind] { return existing }
        let spec = Self.particleSpec(for: kind)
        let img = renderPixelArt(rows: spec.rows, palette: spec.palette, pixelSize: 1.8)
        particleSprites[kind] = img
        return img
    }

    func purgeAll() {
        objectSprites.removeAll()
        particleSprites.removeAll()
    }

    private func renderPixelArt(rows: [String], palette: [Character: UInt32], pixelSize: CGFloat) -> UIImage {
        let h = rows.count
        let w = rows.first?.count ?? 0
        let size = CGSize(width: CGFloat(w) * pixelSize, height: CGFloat(h) * pixelSize)
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.scale = min(UIScreen.main.scale, 2.0)
        return UIGraphicsImageRenderer(size: size, format: format).image { ctx in
            let cg = ctx.cgContext
            cg.interpolationQuality = .none
            cg.setShouldAntialias(false)
            for (ry, row) in rows.enumerated() {
                for (rx, ch) in row.enumerated() {
                    guard let hex = palette[ch] else { continue }
                    cg.setFillColor(UIColor(rgb: hex).cgColor)
                    cg.fill(CGRect(
                        x: CGFloat(rx) * pixelSize,
                        y: CGFloat(ry) * pixelSize,
                        width: pixelSize,
                        height: pixelSize
                    ))
                }
            }
        }
    }

    private static func objectSpec(for kind: MagicalObjectKind) -> (rows: [String], palette: [Character: UInt32]) {
        switch kind {
        case .starKey:
            return (
                rows: [
                    ".................oo.....",
                    "................ollo....",
                    "...............olwwlo...",
                    "...............olpplo...",
                    "...........ooooolpplo...",
                    ".ooooooooooowwllwwlloooo",
                    "olwwwwwwwwlpoplwggwllwwo",
                    "olpppppplkpplplwgyglpplo",
                    "olkkkkkkkppplplwppwlpplo",
                    ".ookoookoooolppolplopoo.",
                    "..oko.oko...oowlo.olwo..",
                    "..oko.oko..olpko...okpo.",
                    "...o...o...olpo.....oplo",
                    "............oo.......oo.",
                ],
                palette: [
                    "o": 0x6A2C70, "p": 0xB57BEF, "l": 0xE4C7FF, "w": 0xFFFFFF,
                    "k": 0xFF96CD, "g": 0xFFE066, "y": 0xFFF9D6,
                ]
            )
        case .pinkLaceHeart:
            return (
                rows: pinkLaceRows,
                palette: [
                    "o": 0x8A1A59, "w": 0xFFFFFF, "c": 0xFFE8F5, "a": 0xFFD4EC,
                    "p": 0xFF8DC7, "h": 0xF24DA6, "b": 0xFFF8FD, "r": 0xE0489A,
                ]
            )
        case .lavenderLaceHeart:
            return (
                rows: pinkLaceRows,
                palette: [
                    "o": 0x6A2C70, "w": 0xFFFFFF, "c": 0xF3EAFF, "a": 0xE5CEFF,
                    "p": 0xC492F7, "h": 0x9E63E0, "b": 0xFCF9FF, "r": 0x8A4EC9,
                ]
            )
        case .angelWings:
            return (
                rows: [
                    ".oooo.................oooo.",
                    "owwwwwo.............owwwwwo",
                    "owwbbwwo...........owwbbwwo",
                    "owwwwwwwo.........owwwwwwwo",
                    "owwlwwwwwooo...ooowwwwwlwwo",
                    "owpwwlwwwwwwo.owwwwwwlwwpwo",
                    ".owpwwlwowwwo.owwwowlwwpwo.",
                    ".owppwloolwwo.owwloolwppwo.",
                    "..owpwwwlwwo...owwlwwwpwo..",
                    "...owplwwwo.....owwwlpwo...",
                    "....ooolwwo.....owwlooo....",
                    "......oooo.......oooo......",
                    "...........................",
                ],
                palette: [
                    "o": 0x7A4D9E, "w": 0xFFFFFF, "l": 0xF1E6FF, "p": 0xFFD9EE, "b": 0xE6FBFF,
                ]
            )
        case .crescentMoon:
            return (
                rows: [
                    ".....oooo......",
                    "...oowwyyo.....",
                    "..owwwggwo..d..",
                    ".owwggwo...dyd.",
                    ".owggwo...dwwwd",
                    "owggwo.....dyd.",
                    "owgglo......d..",
                    "owgglo.........",
                    "owgplo......b..",
                    ".owgploo...bwb.",
                    ".owwpplwo...b..",
                    "..owwwggwoooo..",
                    "...oowwgggwo...",
                    ".....oooooo....",
                ],
                palette: [
                    "o": 0x6A2C70, "w": 0xFFFFFF, "g": 0xFFE678, "y": 0xFFF9D6,
                    "l": 0xE4C7FF, "p": 0xFF96CD, "d": 0xD98218, "b": 0x8CEBFF,
                ]
            )
        case .moonMoth:
            return (
                rows: [
                    "........g.....g........",
                    ".........o...o.........",
                    ".oooo.....ooo.....oooo.",
                    "owlwppoo..ogo..ooppwlwo",
                    "opwllpwpo.obo.opwpllwpo",
                    "opwmlpwpo.obo.opwplmwpo",
                    "opmwwpwpo.obo.opwpwwmpo",
                    ".opmpwppo.obo.opppwmpo.",
                    "..oohhhpo.obo.ophhhoo..",
                    "..ohwlhpo.obo.ophlwho..",
                    "..ohhhhpo..o..ophhhho..",
                    "...omppo.......oppmo...",
                    "....ooo.........ooo....",
                    ".......................",
                ],
                palette: [
                    "o": 0x6A2C70, "p": 0xC48BFF, "h": 0xFF8DC7, "m": 0x9B58DB,
                    "w": 0xFFFFFF, "l": 0xF5E8FF, "g": 0xFFE066, "b": 0x703A87,
                ]
            )
        }
    }

    private static let pinkLaceRows: [String] = [
        "...ooo.....ooo...",
        "..owwwo...owwwo..",
        ".owwacwo.owcawwo.",
        "owwaaawoowaaapwwo",
        "owaaawaaawppppwwo",
        "owpawwwwwwwwwphwo",
        "owpwbrwbbbwrbwpwo",
        "owwwbbwbbbwbbwwwo",
        ".owwprwbbbwrbwwo.",
        ".owppwwwwwwwphwo.",
        "..owppphwhphhwo..",
        "...owppphphhwo...",
        "....owpphhhwo....",
        ".....owphhwo.....",
        "......owhwo......",
        ".......owo.......",
    ]

    private static let heartRows: [String] = [
        ".##...##.",
        "#w##.##p#",
        "#wfpffpp#",
        "#fpppppp#",
        ".#ppppp#.",
        "..#ppp#..",
        "...#p#...",
        "....#....",
    ]

    private static let sparkle4Rows: [String] = [
        ".....o.....",
        "....ogo....",
        "....ogo....",
        "...ogwgo...",
        ".oogwwwgoo.",
        "ogwwwwwgago",
        ".oogwwwgoo.",
        "...ogwgo...",
        "....ogo....",
        "....oao....",
        ".....o.....",
    ]

    private static func particleSpec(for kind: MagicalParticleKind) -> (rows: [String], palette: [Character: UInt32]) {
        switch kind {
        case .heartPink:
            return (heartRows, ["#": 0x8A1A59, "p": 0xF24DA6, "w": 0xFFE3F2, "f": 0xFF96CD])
        case .heartBlue:
            return (heartRows, ["#": 0x3D87D6, "p": 0x8CEBFF, "w": 0xFFFFFF, "f": 0xC7F6FF])
        case .starGold5:
            return (
                rows: [
                    ".....o.....",
                    "....ogo....",
                    "....ogo....",
                    "oooggwggooo",
                    ".ogwwwwwgo.",
                    "..oggwggo..",
                    "..oggoggo..",
                    ".oggo.oggo.",
                    ".ooo...ooo.",
                    "..o.....o..",
                ],
                palette: ["o": 0xD98218, "g": 0xFFE066, "w": 0xFFF9D6]
            )
        case .sparkleGold4:
            return (sparkle4Rows, ["o": 0xD98218, "g": 0xFFE875, "w": 0xFFFFFF, "a": 0xFFC933])
        case .sparkleBlue4:
            return (sparkle4Rows, ["o": 0x3D87D6, "g": 0x8CEBFF, "w": 0xFFFFFF, "a": 0x5CC4F5])
        case .sparklePurple:
            return (
                rows: [
                    "....o....",
                    "...opo...",
                    "..opwpo..",
                    ".oplwlpo.",
                    "opwwwwwpo",
                    ".oplwlpo.",
                    "..opwpo..",
                    "...opo...",
                    "....o....",
                ],
                palette: ["o": 0x6A2C70, "p": 0xC99AF7, "w": 0xFFFFFF, "l": 0xEFE0FF]
            )
        case .sparklePink:
            return (
                rows: [
                    "...o..o..",
                    "..opo.po.",
                    "..opwpo..",
                    ".opkwkpo.",
                    "opwwwwwpo",
                    ".opkwkpo.",
                    "..opwpo..",
                    ".op.opo..",
                    ".o...o...",
                ],
                palette: ["o": 0x8A1A59, "p": 0xF24DA6, "w": 0xFFFFFF, "k": 0xFF96CD]
            )
        case .glintMini:
            return (
                rows: [
                    "...o....",
                    "..ogo..p",
                    ".ogwgo..",
                    "..ogo...",
                    "...o..b.",
                    "p....bwb",
                    "......b.",
                ],
                palette: ["o": 0xD98218, "g": 0xFFE066, "w": 0xFFFFFF, "b": 0x8CEBFF, "p": 0xFF8DC7]
            )
        }
    }
}

// MARK: - Interactive Y2K Magical Girl Overlay View

final class MagicalGirlOverlayView: UIView {
    private let cache = MagicalGirlSpriteCache.shared

    private var objectPool: [UIImageView] = []
    private var particlePool: [UIImageView] = []
    private var trailPool: [UIView] = []
    private var objectCursor = 0
    private var particleCursor = 0
    private var trailCursor = 0
    private var animToken = 0

    private var objectBag: [MagicalObjectKind] = []
    private var activeKeyID: String?
    private var lastStrikeTimestamp: CFTimeInterval = 0
    private var comboStreak = 0
    private var fanSlotIndex = 0

    // Callout crescent cursor state
    private var calloutHaloView: UIView?
    private var calloutMoonView: UIImageView?
    private var calloutLastX: CGFloat = 0
    private var calloutPlacedAbove = true

    private let trailColors: [UIColor] = [
        UIColor(rgb: 0xFFE066),
        UIColor(rgb: 0x8CEBFF),
        UIColor(rgb: 0xFF96CD),
        UIColor(rgb: 0xC99AF7),
    ]

    override init(frame: CGRect) {
        super.init(frame: frame)
        isUserInteractionEnabled = false
        backgroundColor = .clear
        clipsToBounds = true
    }

    required init?(coder: NSCoder) { fatalError() }

    func syncEffectIfNeeded() {
        if AppSettings.shared.activeKeyEffect != .magicalGirl {
            dismissAll(animated: false)
            cache.purgeAll()
        }
    }

    // MARK: - Key Strike & Combo Burst

    func triggerStrike(keyID: String, keyFrame: CGRect, isRepeat: Bool) {
        guard AppSettings.shared.activeKeyEffect == .magicalGirl else {
            dismissAll(animated: false)
            return
        }
        guard bounds.width > 1, bounds.height > 1 else { return }

        let now = CACurrentMediaTime()
        if isRepeat, now - lastStrikeTimestamp < 0.11 {
            return
        }

        if calloutMoonView != nil {
            cancelCallout()
        }

        ensurePoolsCreated()
        let isCombo = isRepeat || ((activeKeyID == keyID) && (now - lastStrikeTimestamp < 0.65))
        activeKeyID = keyID
        lastStrikeTimestamp = now

        if !isCombo {
            comboStreak = 0
            fanSlotIndex = 0
            spawnSingleTapSparkles(around: keyFrame)
        } else {
            comboStreak = min(comboStreak + 1, 12)
            let objectCount = comboStreak >= 2 ? 2 : 1
            for _ in 0..<objectCount {
                spawnMagicalObject(from: keyFrame)
            }
            spawnComboSparkles(around: keyFrame, count: Int.random(in: 3...4))
        }
    }

    // MARK: - Callout Slide-to-Select Crescent Cursor & Stardust Trail

    func beginCallout(optionFrame: CGRect, calloutFrame: CGRect) {
        guard AppSettings.shared.activeKeyEffect == .magicalGirl else {
            dismissAll(animated: false)
            return
        }
        guard bounds.width > 1, bounds.height > 1 else { return }

        ensurePoolsCreated()
        removeCalloutViews(animated: false)

        let placeAbove = calloutFrame.minY >= 26
        calloutPlacedAbove = placeAbove
        let targetX = clampedX(optionFrame.midX, margin: 18)
        let targetY = clampedY(placeAbove ? (calloutFrame.minY - 12) : (calloutFrame.maxY + 14), margin: 16)
        calloutLastX = targetX

        let halo = UIView(frame: CGRect(x: 0, y: 0, width: 32, height: 32))
        halo.center = CGPoint(x: targetX, y: targetY)
        halo.backgroundColor = UIColor.white.withAlphaComponent(0.62)
        halo.layer.cornerRadius = 16
        halo.isUserInteractionEnabled = false
        halo.alpha = 0
        halo.transform = CGAffineTransform(scaleX: 0.4, y: 0.4)
        addSubview(halo)

        let moonImage = cache.image(for: .crescentMoon)
        let moon = UIImageView(image: moonImage)
        moon.bounds = CGRect(origin: .zero, size: CGSize(width: moonImage.size.width * 0.92, height: moonImage.size.height * 0.92))
        moon.center = CGPoint(x: targetX, y: targetY)
        moon.layer.magnificationFilter = .nearest
        moon.layer.minificationFilter = .nearest
        moon.isUserInteractionEnabled = false
        moon.alpha = 0
        moon.transform = CGAffineTransform(scaleX: 0.35, y: 0.35).rotated(by: -0.21)
        addSubview(moon)

        calloutHaloView = halo
        calloutMoonView = moon

        UIView.animate(
            withDuration: 0.16,
            delay: 0,
            usingSpringWithDamping: 0.68,
            initialSpringVelocity: 0.85,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            halo.alpha = 1
            halo.transform = .identity
            moon.alpha = 1
            moon.transform = CGAffineTransform(rotationAngle: -0.21)
        }
    }

    func moveCallout(optionFrame: CGRect, calloutFrame: CGRect) {
        guard AppSettings.shared.activeKeyEffect == .magicalGirl,
              let moon = calloutMoonView, let halo = calloutHaloView else { return }

        let targetX = clampedX(optionFrame.midX, margin: 18)
        let targetY = clampedY(calloutPlacedAbove ? (calloutFrame.minY - 12) : (calloutFrame.maxY + 14), margin: 16)
        let delta = targetX - calloutLastX
        guard abs(delta) > 0.5 else { return }

        let prevX = calloutLastX
        calloutLastX = targetX
        let dotCount = abs(delta) > 20 ? 2 : 1
        for i in 0..<dotCount {
            let t = CGFloat(i) / CGFloat(max(dotCount, 1))
            let tx = prevX + (targetX - prevX) * t
            let ty = targetY + CGFloat.random(in: -4...6)
            spawnTrailDot(at: CGPoint(x: tx, y: ty))
        }

        let tilt: CGFloat = delta >= 0 ? -0.10 : -0.32
        UIView.animate(
            withDuration: 0.10,
            delay: 0,
            usingSpringWithDamping: 0.72,
            initialSpringVelocity: 0.5,
            options: [.allowUserInteraction, .beginFromCurrentState]
        ) {
            halo.center = CGPoint(x: targetX, y: targetY)
            moon.center = CGPoint(x: targetX, y: targetY - 1.5)
            moon.transform = CGAffineTransform(rotationAngle: tilt)
        }
    }

    func commitCallout(optionFrame: CGRect) {
        ensurePoolsCreated()
        let center = CGPoint(x: clampedX(optionFrame.midX, margin: 18), y: clampedY(optionFrame.midY, margin: 18))
        let burstKinds: [MagicalParticleKind] = [.sparkleGold4, .sparkleBlue4, .heartPink, .starGold5]
        let offsets: [(CGFloat, CGFloat)] = [(-22, -20), (22, -18), (0, -28), (-28, 2)]
        for (idx, kind) in burstKinds.enumerated() {
            let (dx, dy) = offsets[idx]
            spawnParticle(
                kind: kind,
                start: center,
                end: CGPoint(x: clampedX(center.x + dx, margin: 12), y: clampedY(center.y + dy, margin: 12)),
                baseScale: 0.95,
                delay: TimeInterval(idx) * 0.015,
                duration: 0.36
            )
        }
        removeCalloutViews(animated: true)
    }

    func cancelCallout() {
        removeCalloutViews(animated: true)
    }

    func dismissAll(animated: Bool) {
        activeKeyID = nil
        comboStreak = 0
        fanSlotIndex = 0
        removeCalloutViews(animated: animated)
        if !animated {
            for iv in objectPool {
                iv.layer.removeAllAnimations()
                iv.tag = 0
                iv.alpha = 0
            }
            for iv in particlePool {
                iv.layer.removeAllAnimations()
                iv.tag = 0
                iv.alpha = 0
            }
            for dot in trailPool {
                dot.layer.removeAllAnimations()
                dot.tag = 0
                dot.alpha = 0
            }
        }
    }

    // MARK: - Pool Management

    private func ensurePoolsCreated() {
        guard objectPool.isEmpty else { return }

        for _ in 0..<10 {
            let iv = UIImageView()
            iv.contentMode = .scaleAspectFit
            iv.layer.magnificationFilter = .nearest
            iv.layer.minificationFilter = .nearest
            iv.isUserInteractionEnabled = false
            iv.alpha = 0
            addSubview(iv)
            objectPool.append(iv)
        }

        for _ in 0..<20 {
            let iv = UIImageView()
            iv.contentMode = .scaleAspectFit
            iv.layer.magnificationFilter = .nearest
            iv.layer.minificationFilter = .nearest
            iv.isUserInteractionEnabled = false
            iv.alpha = 0
            addSubview(iv)
            particlePool.append(iv)
        }

        for _ in 0..<10 {
            let dot = UIView(frame: CGRect(x: 0, y: 0, width: 3.5, height: 3.5))
            dot.isUserInteractionEnabled = false
            dot.alpha = 0
            addSubview(dot)
            trailPool.append(dot)
        }
    }

    private func nextToken() -> Int {
        animToken &+= 1
        if animToken == 0 { animToken = 1 }
        return animToken
    }

    private func nextObjectFromBag() -> MagicalObjectKind {
        if objectBag.isEmpty {
            objectBag = MagicalObjectKind.allCases.shuffled()
        }
        return objectBag.removeFirst()
    }

    // MARK: - Spawners

    private func spawnSingleTapSparkles(around keyFrame: CGRect) {
        let count = Int.random(in: 4...5)
        let pool = MagicalParticleKind.allCases.shuffled()
        // Perimeter positions hugging top bevel & left/right flanks so Zhuyin text stays 100% readable
        let anchors: [(CGFloat, CGFloat, CGFloat, CGFloat)] = [
            (keyFrame.minX + 4,  keyFrame.minY + 4,  -12, -16),
            (keyFrame.midX - 18, keyFrame.minY + 2,  -6,  -22),
            (keyFrame.midX + 18, keyFrame.minY + 2,   6,  -22),
            (keyFrame.maxX - 4,  keyFrame.minY + 4,   12, -16),
            (keyFrame.minX - 2,  keyFrame.midY,      -14, -8),
        ]
        for i in 0..<count {
            let a = anchors[i % anchors.count]
            let start = CGPoint(x: clampedX(a.0, margin: 12), y: clampedY(a.1, margin: 12))
            let end = CGPoint(
                x: clampedX(a.0 + a.2 + CGFloat.random(in: -3...3), margin: 12),
                y: clampedY(a.1 + a.3 + CGFloat.random(in: -4...2), margin: 10)
            )
            spawnParticle(
                kind: pool[i % pool.count],
                start: start,
                end: end,
                baseScale: CGFloat.random(in: 0.85...1.05),
                delay: TimeInterval(i) * 0.018,
                duration: TimeInterval.random(in: 0.42...0.52)
            )
        }
    }

    private func spawnComboSparkles(around keyFrame: CGRect, count: Int) {
        let nearRight = keyFrame.maxX > bounds.width * 0.78
        let nearLeft = keyFrame.minX < bounds.width * 0.22
        let pool = MagicalParticleKind.allCases.shuffled()

        for i in 0..<count {
            let dx: CGFloat
            if nearRight {
                dx = CGFloat.random(in: -96 ... -8)
            } else if nearLeft {
                dx = CGFloat.random(in: 8...96)
            } else {
                dx = CGFloat.random(in: -76...76)
            }
            let dy = CGFloat.random(in: -56...54)
            let start = CGPoint(
                x: clampedX(keyFrame.midX + CGFloat.random(in: -16...16), margin: 12),
                y: clampedY(keyFrame.midY + CGFloat.random(in: -10...10), margin: 12)
            )
            let end = CGPoint(
                x: clampedX(keyFrame.midX + dx, margin: 12),
                y: clampedY(keyFrame.midY + dy, margin: 12)
            )
            spawnParticle(
                kind: pool[i % pool.count],
                start: start,
                end: end,
                baseScale: CGFloat.random(in: 0.88...1.15),
                delay: TimeInterval(i) * 0.02,
                duration: TimeInterval.random(in: 0.44...0.58)
            )
        }
    }

    private func spawnMagicalObject(from keyFrame: CGRect) {
        guard !objectPool.isEmpty else { return }
        let kind = nextObjectFromBag()
        let img = cache.image(for: kind)
        let iv = objectPool[objectCursor % objectPool.count]
        objectCursor += 1
        let token = nextToken()

        bringSubviewToFront(iv)
        iv.layer.removeAllAnimations()
        iv.tag = token
        iv.image = img

        let scaleFactor: CGFloat = kind == .angelWings ? 0.94 : 0.98
        iv.bounds = CGRect(origin: .zero, size: CGSize(width: img.size.width * scaleFactor, height: img.size.height * scaleFactor))

        let nearRight = keyFrame.maxX > bounds.width * 0.78
        let nearLeft = keyFrame.minX < bounds.width * 0.22
        let dx: CGFloat
        let dy: CGFloat

        if nearRight {
            // Bias strongly leftward & vertical inside keyboard frame (e.g. Backspace)
            let slots: [(CGFloat, CGFloat)] = [
                (-74, -4), (-92, 26), (-40, 40), (-62, 62), (-24, 68), (-82, 48),
            ]
            let s = slots[fanSlotIndex % slots.count]
            dx = s.0 + CGFloat.random(in: -8...8)
            dy = s.1 + CGFloat.random(in: -6...6)
        } else if nearLeft {
            let slots: [(CGFloat, CGFloat)] = [
                (74, -4), (92, 26), (40, 40), (62, 62), (24, 68), (82, 48),
            ]
            let s = slots[fanSlotIndex % slots.count]
            dx = s.0 + CGFloat.random(in: -8...8)
            dy = s.1 + CGFloat.random(in: -6...6)
        } else {
            // Symmetrical 6-slot fan around center key
            let slots: [(CGFloat, CGFloat)] = [
                (0, -40), (-68, -28), (68, -28), (-56, 40), (56, 40), (0, 52),
            ]
            let s = slots[fanSlotIndex % slots.count]
            dx = s.0 + CGFloat.random(in: -10...10)
            dy = s.1 + CGFloat.random(in: -6...6)
        }
        fanSlotIndex += 1

        let start = CGPoint(x: clampedX(keyFrame.midX, margin: 24), y: clampedY(keyFrame.midY, margin: 20))
        let end = CGPoint(
            x: clampedX(keyFrame.midX + dx, margin: 24),
            y: clampedY(keyFrame.midY + dy, margin: 20)
        )
        let startAngle = CGFloat.random(in: -0.40...0.40)
        let endAngle = startAngle + (dx >= 0 ? 0.22 : -0.22)
        let driftDuration = TimeInterval.random(in: 0.55...0.70)

        iv.center = start
        iv.alpha = 0
        iv.transform = CGAffineTransform(scaleX: 0.35, y: 0.35).rotated(by: startAngle)

        UIView.animate(
            withDuration: 0.12,
            delay: 0,
            usingSpringWithDamping: 0.62,
            initialSpringVelocity: 0.9,
            options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
        ) {
            iv.alpha = 1
            iv.transform = CGAffineTransform(scaleX: 1.12, y: 1.12).rotated(by: startAngle * 0.7)
            iv.center = CGPoint(x: (start.x + end.x) * 0.5, y: (start.y + end.y) * 0.5 - 6)
        } completion: { [weak iv] finished in
            guard finished, let iv, iv.tag == token else { return }
            UIView.animate(
                withDuration: driftDuration,
                delay: 0,
                options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
            ) {
                iv.center = end
                iv.transform = CGAffineTransform(scaleX: 0.84, y: 0.84).rotated(by: endAngle)
                iv.alpha = 0
            }
        }
    }

    private func spawnParticle(
        kind: MagicalParticleKind,
        start: CGPoint,
        end: CGPoint,
        baseScale: CGFloat,
        delay: TimeInterval,
        duration: TimeInterval
    ) {
        guard !particlePool.isEmpty else { return }
        let img = cache.image(for: kind)
        let iv = particlePool[particleCursor % particlePool.count]
        particleCursor += 1
        let token = nextToken()

        bringSubviewToFront(iv)
        iv.layer.removeAllAnimations()
        iv.tag = token
        iv.image = img
        iv.bounds = CGRect(origin: .zero, size: img.size)

        let startAngle = CGFloat.random(in: -0.32...0.32)
        let endAngle = startAngle + CGFloat.random(in: -0.25...0.25)

        iv.center = start
        iv.alpha = 0
        iv.transform = CGAffineTransform(scaleX: baseScale * 0.35, y: baseScale * 0.35).rotated(by: startAngle)

        UIView.animate(
            withDuration: 0.10,
            delay: delay,
            usingSpringWithDamping: 0.64,
            initialSpringVelocity: 0.85,
            options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
        ) {
            iv.alpha = 1
            iv.transform = CGAffineTransform(scaleX: baseScale * 1.12, y: baseScale * 1.12).rotated(by: startAngle)
        } completion: { [weak iv] finished in
            guard finished, let iv, iv.tag == token else { return }
            UIView.animate(
                withDuration: duration,
                delay: 0,
                options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
            ) {
                iv.center = end
                iv.transform = CGAffineTransform(scaleX: baseScale * 0.72, y: baseScale * 0.72).rotated(by: endAngle)
                iv.alpha = 0
            }
        }
    }

    private func spawnTrailDot(at point: CGPoint) {
        guard !trailPool.isEmpty else { return }
        let dot = trailPool[trailCursor % trailPool.count]
        trailCursor += 1
        let token = nextToken()

        bringSubviewToFront(dot)
        dot.layer.removeAllAnimations()
        dot.tag = token
        dot.backgroundColor = trailColors[trailCursor % trailColors.count]
        dot.center = CGPoint(x: clampedX(point.x, margin: 6), y: clampedY(point.y, margin: 6))
        dot.alpha = 0.92
        dot.transform = .identity

        UIView.animate(
            withDuration: 0.34,
            delay: 0,
            options: [.curveEaseOut, .beginFromCurrentState, .allowUserInteraction]
        ) {
            dot.center = CGPoint(x: dot.center.x, y: max(6, dot.center.y - 8))
            dot.transform = CGAffineTransform(scaleX: 0.55, y: 0.55)
            dot.alpha = 0
        } completion: { [weak dot] finished in
            guard finished, let dot, dot.tag == token else { return }
            dot.alpha = 0
        }
    }

    private func removeCalloutViews(animated: Bool) {
        let halo = calloutHaloView
        let moon = calloutMoonView
        calloutHaloView = nil
        calloutMoonView = nil
        guard halo != nil || moon != nil else { return }

        if animated {
            UIView.animate(
                withDuration: 0.14,
                delay: 0,
                options: [.curveEaseIn, .beginFromCurrentState]
            ) {
                halo?.alpha = 0
                halo?.transform = CGAffineTransform(scaleX: 0.5, y: 0.5)
                moon?.alpha = 0
                moon?.transform = CGAffineTransform(scaleX: 0.5, y: 0.5)
            } completion: { _ in
                halo?.removeFromSuperview()
                moon?.removeFromSuperview()
            }
        } else {
            halo?.removeFromSuperview()
            moon?.removeFromSuperview()
        }
    }

    private func clampedX(_ x: CGFloat, margin: CGFloat) -> CGFloat {
        min(max(x, margin), max(margin, bounds.width - margin))
    }

    private func clampedY(_ y: CGFloat, margin: CGFloat) -> CGFloat {
        min(max(y, margin), max(margin, bounds.height - margin))
    }
}
