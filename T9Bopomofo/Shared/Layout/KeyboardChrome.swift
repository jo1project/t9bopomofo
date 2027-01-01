import UIKit
import AudioToolbox
import CoreText

enum KeyboardHaptics {
    private static let rigid = UIImpactFeedbackGenerator(style: .rigid)
    private static let medium = UIImpactFeedbackGenerator(style: .medium)
    private static let select = UISelectionFeedbackGenerator()

    static func prepare() {
        guard AppSettings.shared.hapticsEnabled else { return }
        rigid.prepare()
    }

    static func keyTap() {
        guard AppSettings.shared.hapticsEnabled else { return }
        rigid.impactOccurred(intensity: 1.0)
        rigid.prepare()
    }

    static func delete() {
        guard AppSettings.shared.hapticsEnabled else { return }
        rigid.impactOccurred(intensity: 0.85)
        rigid.prepare()
    }

    static func calloutTick() {
        guard AppSettings.shared.hapticsEnabled else { return }
        select.selectionChanged()
        select.prepare()
    }

    static func commit() {
        guard AppSettings.shared.hapticsEnabled else { return }
        medium.impactOccurred(intensity: 1.0)
        medium.prepare()
    }
}

enum KeyboardSounds {
    static func keyTap() {
        guard AppSettings.shared.soundsEnabled else { return }
        AudioServicesPlaySystemSound(1104)
    }

    static func delete() {
        guard AppSettings.shared.soundsEnabled else { return }
        AudioServicesPlaySystemSound(1155)
    }

    static func modifier() {
        guard AppSettings.shared.soundsEnabled else { return }
        AudioServicesPlaySystemSound(1156)
    }

    static func commit() {
        guard AppSettings.shared.soundsEnabled else { return }
        AudioServicesPlaySystemSound(1104)
    }
}

enum KeyboardChrome {
    /// Brand accent (satin terracotta-orange) — calibrated for classic light/dark harmony.
    static let accent = UIColor(rgb: 0xE06D22)
    /// Hot-pink accent used in the Y2K purple & pink pixel theme.
    static let y2kAccent = UIColor(rgb: 0xF24DA6)
    /// Exact PostScript name of the bundled subsetted Cubic 11 keycap font.
    static let pixelFontPostScriptName = "Cubic_11"
    /// Exact PostScript name of the bundled subsetted Pop Gothic Y2K candidate font.
    static let y2kCandidateFontPostScriptName = "PopGothicCjkTc-Regular"

    static var currentTheme: KeyboardTheme {
        AppSettings.shared.keyboardTheme
    }

    // MARK: - Shared row layout (kept identical across zhuyin/English/symbol
    // keyboards so switching between them doesn't visibly jump).
    static let rowSpacing: CGFloat = 4
    static let keySpacing: CGFloat = 4
    static let edgeInset: CGFloat = 2

    private final class FontBundleToken {}
    private static var didAttemptFontRegistration = false
    private static var didAttemptCandidateFontRegistration = false
    private static let fontLock = NSLock()

    static func ensurePixelFontRegistered() {
        registerBundledFont(
            resourceName: "T9PixelKeys",
            postScriptName: pixelFontPostScriptName,
            flag: &didAttemptFontRegistration
        )
    }

    static func ensureCandidateFontRegistered() {
        registerBundledFont(
            resourceName: "T9PopGothic",
            postScriptName: y2kCandidateFontPostScriptName,
            flag: &didAttemptCandidateFontRegistration
        )
    }

    private static func registerBundledFont(resourceName: String, postScriptName: String, flag: inout Bool) {
        fontLock.lock()
        defer { fontLock.unlock() }
        guard !flag else { return }
        flag = true
        if UIFont(name: postScriptName, size: 12) != nil { return }
        let bundles = [Bundle(for: FontBundleToken.self), Bundle.main]
        for bundle in bundles {
            if let url = bundle.url(forResource: resourceName, withExtension: "ttf") {
                var err: Unmanaged<CFError>?
                if CTFontManagerRegisterFontsForURL(url as CFURL, .process, &err) {
                    return
                }
                if let data = try? Data(contentsOf: url),
                   let provider = CGDataProvider(data: data as CFData),
                   let cgFont = CGFont(provider) {
                    CTFontManagerRegisterGraphicsFont(cgFont, &err)
                    return
                }
            }
        }
    }

    static func pixelFont(ofSize size: CGFloat) -> UIFont {
        ensurePixelFontRegistered()
        return UIFont(name: pixelFontPostScriptName, size: size)
            ?? .monospacedSystemFont(ofSize: size, weight: .semibold)
    }

    static func y2kCandidateFont(ofSize size: CGFloat) -> UIFont {
        ensureCandidateFontRegistered()
        return UIFont(name: y2kCandidateFontPostScriptName, size: size)
            ?? .systemFont(ofSize: size, weight: .regular)
    }

    static func candidateFont(
        ofSize size: CGFloat,
        weight: UIFont.Weight = .regular,
        theme: KeyboardTheme = currentTheme
    ) -> UIFont {
        switch theme {
        case .classic:
            return .systemFont(ofSize: size, weight: weight)
        case .y2kPixel:
            return y2kCandidateFont(ofSize: size)
        }
    }

    static func keyFont(
        ofSize size: CGFloat,
        weight: UIFont.Weight = .semibold,
        theme: KeyboardTheme = currentTheme
    ) -> UIFont {
        switch theme {
        case .classic:
            return .systemFont(ofSize: size, weight: weight)
        case .y2kPixel:
            return pixelFont(ofSize: size)
        }
    }

    static func accentColor(for theme: KeyboardTheme = currentTheme) -> UIColor {
        theme == .y2kPixel ? y2kAccent : accent
    }

    static func background(for traits: UITraitCollection, theme: KeyboardTheme = currentTheme) -> UIColor {
        if theme == .y2kPixel {
            return UIColor(patternImage: PixelIcons.ditherPattern)
        }
        return traits.userInterfaceStyle == .dark
            ? UIColor(rgb: 0x1E1F22)
            : UIColor(rgb: 0xD1D5DB)
    }

    static func separatorColor(for traits: UITraitCollection, theme: KeyboardTheme = currentTheme) -> UIColor {
        if theme == .y2kPixel {
            return UIColor(rgb: 0x9D78C9)
        }
        return traits.userInterfaceStyle == .dark
            ? UIColor.white.withAlphaComponent(0.10)
            : UIColor.black.withAlphaComponent(0.09)
    }

    struct Y2KBevelPalette {
        let fill: UIColor
        let pressed: UIColor
        let highlight: UIColor
        let shadow: UIColor
        let border: UIColor
        let title: UIColor
    }

    static func y2kPalette(for style: KeyFillStyle) -> Y2KBevelPalette {
        switch style {
        case .zhuyin:
            return Y2KBevelPalette(
                fill: UIColor(rgb: 0xFFEBF5),
                pressed: UIColor(rgb: 0xF8CBE2),
                highlight: UIColor(rgb: 0xFFFFFF),
                shadow: UIColor(rgb: 0xDFB4D4),
                border: UIColor(rgb: 0x8A549C),
                title: UIColor(rgb: 0x4A195B)
            )
        case .tone, .mode:
            return Y2KBevelPalette(
                fill: UIColor(rgb: 0xD8B8F6),
                pressed: UIColor(rgb: 0xC69FEE),
                highlight: UIColor(rgb: 0xF3E6FF),
                shadow: UIColor(rgb: 0xA780D6),
                border: UIColor(rgb: 0x7A4D9E),
                title: UIColor(rgb: 0x4A195B)
            )
        case .function:
            return Y2KBevelPalette(
                fill: UIColor(rgb: 0xFFB3DF),
                pressed: UIColor(rgb: 0xF694CE),
                highlight: UIColor(rgb: 0xFFE0F2),
                shadow: UIColor(rgb: 0xD978B4),
                border: UIColor(rgb: 0x9B4A84),
                title: UIColor(rgb: 0x4A195B)
            )
        case .action:
            return Y2KBevelPalette(
                fill: UIColor(rgb: 0xF24DA6),
                pressed: UIColor(rgb: 0xD93B90),
                highlight: UIColor(rgb: 0xFF9CD3),
                shadow: UIColor(rgb: 0xB82274),
                border: UIColor(rgb: 0x8A1A59),
                title: .white
            )
        }
    }

    static func keyFill(for traits: UITraitCollection, style: KeyFillStyle, theme: KeyboardTheme = currentTheme) -> UIColor {
        if theme == .y2kPixel {
            return y2kPalette(for: style).fill
        }
        let dark = traits.userInterfaceStyle == .dark
        switch style {
        case .zhuyin:
            return dark ? UIColor(rgb: 0x4A4C52) : UIColor(rgb: 0xFFFFFF)
        case .tone:
            return dark ? UIColor(rgb: 0x373432) : UIColor(rgb: 0xE6E8EE)
        case .function, .mode:
            return dark ? UIColor(rgb: 0x303238) : UIColor(rgb: 0xB4BBC6)
        case .action:
            return accent
        }
    }

    static func keyPressedFill(for traits: UITraitCollection, style: KeyFillStyle, theme: KeyboardTheme = currentTheme) -> UIColor {
        if theme == .y2kPixel {
            return y2kPalette(for: style).pressed
        }
        let dark = traits.userInterfaceStyle == .dark
        switch style {
        case .zhuyin:
            return dark ? UIColor(rgb: 0x60636B) : UIColor(rgb: 0xDCE0E7)
        case .tone:
            return dark ? UIColor(rgb: 0x494542) : UIColor(rgb: 0xD4D8E2)
        case .function, .mode:
            return dark ? UIColor(rgb: 0x454850) : UIColor(rgb: 0x9EA6B3)
        case .action:
            return dark ? UIColor(rgb: 0xBD5614) : UIColor(rgb: 0xC45A16)
        }
    }

    static func keyLedgeColor(for traits: UITraitCollection, style: KeyFillStyle, theme: KeyboardTheme = currentTheme) -> UIColor {
        if theme == .y2kPixel {
            return y2kPalette(for: style).border.withAlphaComponent(0.45)
        }
        let dark = traits.userInterfaceStyle == .dark
        switch style {
        case .zhuyin:
            return dark ? UIColor(rgb: 0x101114) : UIColor(rgb: 0x8B929E)
        case .tone:
            return dark ? UIColor(rgb: 0x121316) : UIColor(rgb: 0x9AA2AE)
        case .function, .mode:
            return dark ? UIColor(rgb: 0x121316) : UIColor(rgb: 0x7E8694)
        case .action:
            return dark ? UIColor(rgb: 0x8A3808) : UIColor(rgb: 0xA84B10)
        }
    }

    static func keyTitle(for traits: UITraitCollection, style: KeyFillStyle = .zhuyin, theme: KeyboardTheme = currentTheme) -> UIColor {
        if theme == .y2kPixel {
            return y2kPalette(for: style).title
        }
        let dark = traits.userInterfaceStyle == .dark
        switch style {
        case .tone:
            return dark ? UIColor(rgb: 0xF5A352) : UIColor(rgb: 0xB45309)
        case .action:
            return .white
        case .function, .mode:
            return dark ? UIColor(rgb: 0xE2E8F0) : UIColor(rgb: 0x1E293B)
        case .zhuyin:
            return dark ? UIColor(rgb: 0xF8FAFC) : UIColor(rgb: 0x111827)
        }
    }

    /// Subtle tactile 1pt ledge shadow — used on candidate pills in classic theme.
    static func applyKeyShadow(_ layer: CALayer) {
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.14
        layer.shadowOffset = CGSize(width: 0, height: 1)
        layer.shadowRadius = 0.5
        layer.masksToBounds = false
    }

    static func clearKeyShadow(_ layer: CALayer) {
        layer.shadowOpacity = 0
        layer.shadowRadius = 0
        layer.shadowOffset = .zero
    }

    enum KeyFillStyle {
        /// Primary input keys (Zhuyin groups, English letters, digits, `@`, `.`, `space`).
        case zhuyin
        /// Zhuyin tone keys (`˙`, `ˊ`, `ˇ`, `ˋ`). Orange-tinted in classic; lavender in Y2K.
        case tone
        /// Mode / modifier keys (`注`, `123`, `EN`, `#+=`, `⇧`). Gray in classic; lavender in Y2K.
        case mode
        /// Utility keys (`⌫`, `。`, `🙂`). Gray in classic; bubblegum pink in Y2K.
        case function
        /// Primary action key (`換行` / `return` / `⏎`). Orange in classic; hot pink in Y2K.
        case action
    }
}

/// Button that renders flat rounded keys in `.classic` and chunky 3D beveled physical
/// flip-phone pixel keycaps in `.y2kPixel`, with a recessed pressed state and optional
/// top-right pixel sparkle on `.action` keys.
class ThemedKeyButton: UIButton {
    var fillStyle: KeyboardChrome.KeyFillStyle = .zhuyin
    /// When set, overrides the fill palette in both themes (used for active Shift / Caps).
    var customFillOverride: UIColor? {
        didSet { updateAppearance() }
    }
    var customTitleOverride: UIColor? {
        didSet { updateAppearance() }
    }
    /// Keeps key visually pressed while a long-press callout is open.
    var forcePressedAppearance = false {
        didSet {
            guard forcePressedAppearance != oldValue else { return }
            updateBevelState()
            setNeedsLayout()
        }
    }

    /// Subtle bottom-right corner hint (e.g. `"EN"` on Space, `"，"` on `。`, `"☺"` on `123`).
    var cornerHint: String? {
        didSet {
            secondaryLabel.text = cornerHint
            secondaryLabel.isHidden = (cornerHint?.isEmpty ?? true)
            setNeedsLayout()
        }
    }

    private let classicLedgeView = UIView()
    private let classicCapView = UIView()
    private let classicTopRim = UIView()
    private let secondaryLabel = UILabel()

    private let bevelContainer = UIView()
    private let topHighlight = UIView()
    private let leftHighlight = UIView()
    private let bottomShadow = UIView()
    private let rightShadow = UIView()
    private let bottomDrop = UIView()
    private let sparkleView = UIView()
    private let sparkleDot1 = UIView()
    private let sparkleDot2 = UIView()
    private let sparkleDot3 = UIView()

    private var appliedTheme: KeyboardTheme = KeyboardChrome.currentTheme

    override init(frame: CGRect) {
        super.init(frame: frame)
        setupBevel()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func setupBevel() {
        classicLedgeView.isUserInteractionEnabled = false
        classicLedgeView.layer.cornerRadius = 6.5
        classicLedgeView.layer.cornerCurve = .continuous
        insertSubview(classicLedgeView, at: 0)

        classicCapView.isUserInteractionEnabled = false
        classicCapView.layer.cornerRadius = 6.5
        classicCapView.layer.cornerCurve = .continuous
        classicCapView.clipsToBounds = true
        insertSubview(classicCapView, aboveSubview: classicLedgeView)

        classicTopRim.isUserInteractionEnabled = false
        classicTopRim.backgroundColor = UIColor.white.withAlphaComponent(0.08)
        classicCapView.addSubview(classicTopRim)

        bevelContainer.isUserInteractionEnabled = false
        bevelContainer.clipsToBounds = true
        bevelContainer.layer.cornerRadius = 4
        insertSubview(bevelContainer, at: 0)

        for v in [topHighlight, leftHighlight, bottomShadow, rightShadow, sparkleDot1, sparkleDot2, sparkleDot3] {
            v.isUserInteractionEnabled = false
        }
        bevelContainer.addSubview(topHighlight)
        bevelContainer.addSubview(leftHighlight)
        bevelContainer.addSubview(bottomShadow)
        bevelContainer.addSubview(rightShadow)

        sparkleView.isUserInteractionEnabled = false
        sparkleView.backgroundColor = .clear
        for dot in [sparkleDot1, sparkleDot2, sparkleDot3] {
            dot.backgroundColor = UIColor.white.withAlphaComponent(0.95)
            sparkleView.addSubview(dot)
        }
        bevelContainer.addSubview(sparkleView)

        bottomDrop.isUserInteractionEnabled = false
        bottomDrop.layer.cornerRadius = 4
        insertSubview(bottomDrop, at: 0)

        secondaryLabel.isUserInteractionEnabled = false
        secondaryLabel.textAlignment = .right
        secondaryLabel.font = .systemFont(ofSize: 9.5, weight: .semibold)
        secondaryLabel.isHidden = true
        addSubview(secondaryLabel)
    }

    override var isHighlighted: Bool {
        didSet {
            guard isHighlighted != oldValue else { return }
            updateBevelState()
            setNeedsLayout()
        }
    }

    func applyTheme(_ theme: KeyboardTheme = KeyboardChrome.currentTheme, traits: UITraitCollection? = nil) {
        appliedTheme = theme
        let effectiveTraits = traits ?? traitCollection
        updateAppearance(traits: effectiveTraits)
        setNeedsLayout()
    }

    func updateAppearance(traits: UITraitCollection? = nil) {
        let t = traits ?? traitCollection
        let theme = appliedTheme
        let pressed = isHighlighted || forcePressedAppearance

        if theme == .y2kPixel {
            let p = KeyboardChrome.y2kPalette(for: fillStyle)
            let baseFill = customFillOverride ?? (pressed ? p.pressed : p.fill)
            let titleColor = customTitleOverride ?? p.title
            let border = customFillOverride != nil ? UIColor(rgb: 0x8A1A59) : p.border

            backgroundColor = .clear
            layer.borderWidth = 0
            KeyboardChrome.clearKeyShadow(layer)

            bevelContainer.isHidden = false
            bottomDrop.isHidden = false
            classicLedgeView.isHidden = true
            classicCapView.isHidden = true
            classicTopRim.isHidden = true
            bevelContainer.backgroundColor = baseFill
            bevelContainer.layer.borderWidth = 1.5
            bevelContainer.layer.borderColor = border.cgColor
            bottomDrop.backgroundColor = border.withAlphaComponent(0.45)

            let hi = customFillOverride != nil ? UIColor(rgb: 0xFF9CD3) : p.highlight
            let sh = customFillOverride != nil ? UIColor(rgb: 0xB82274) : p.shadow
            topHighlight.backgroundColor = pressed ? sh : hi
            leftHighlight.backgroundColor = pressed ? sh : hi
            bottomShadow.backgroundColor = pressed ? hi : sh
            rightShadow.backgroundColor = pressed ? hi : sh

            sparkleView.isHidden = (fillStyle != .action || pressed)

            setTitleColor(titleColor, for: .normal)
            setTitleColor(titleColor, for: .highlighted)
            tintColor = titleColor
            imageView?.tintColor = titleColor
            secondaryLabel.textColor = titleColor.withAlphaComponent(0.58)
            secondaryLabel.font = KeyboardChrome.pixelFont(ofSize: 8.5)
        } else {
            bevelContainer.isHidden = true
            bottomDrop.isHidden = true
            sparkleView.isHidden = true
            classicLedgeView.isHidden = false
            classicCapView.isHidden = false
            let isDark = t.userInterfaceStyle == .dark
            classicTopRim.isHidden = !isDark || pressed || customFillOverride != nil

            let baseFill = customFillOverride ?? (pressed
                ? KeyboardChrome.keyPressedFill(for: t, style: fillStyle, theme: .classic)
                : KeyboardChrome.keyFill(for: t, style: fillStyle, theme: .classic))
            let ledgeColor = customFillOverride != nil
                ? KeyboardChrome.keyLedgeColor(for: t, style: .action, theme: .classic)
                : KeyboardChrome.keyLedgeColor(for: t, style: fillStyle, theme: .classic)
            let titleColor = customTitleOverride ?? KeyboardChrome.keyTitle(for: t, style: fillStyle, theme: .classic)

            backgroundColor = .clear
            layer.borderWidth = 0
            KeyboardChrome.clearKeyShadow(layer)

            classicLedgeView.backgroundColor = ledgeColor
            classicCapView.backgroundColor = baseFill

            setTitleColor(titleColor, for: .normal)
            setTitleColor(titleColor, for: .highlighted)
            tintColor = titleColor
            imageView?.tintColor = titleColor
            secondaryLabel.textColor = titleColor.withAlphaComponent(0.52)
            secondaryLabel.font = .systemFont(ofSize: 9.5, weight: .semibold)
        }
    }

    private func updateBevelState() {
        updateAppearance()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let isY2K = appliedTheme == .y2kPixel
        let pressed = isHighlighted || forcePressedAppearance

        if isY2K {
            let dropH: CGFloat = 1.5
            let capH = max(0, bounds.height - dropH)
            let yOffset: CGFloat = pressed ? 1.0 : 0
            bottomDrop.frame = CGRect(x: 0, y: dropH, width: bounds.width, height: capH)
            bevelContainer.frame = CGRect(x: 0, y: yOffset, width: bounds.width, height: max(0, capH - yOffset * 0.5))
            sendSubviewToBack(bevelContainer)
            sendSubviewToBack(bottomDrop)

            let bw = bevelContainer.bounds.width
            let bh = bevelContainer.bounds.height
            let b: CGFloat = 1.5 // border width
            let hiT: CGFloat = 2.5
            let shT: CGFloat = 3.0
            topHighlight.frame = CGRect(x: b, y: b, width: max(0, bw - b * 2), height: hiT)
            leftHighlight.frame = CGRect(x: b, y: b, width: hiT, height: max(0, bh - b * 2))
            bottomShadow.frame = CGRect(x: b, y: max(b, bh - b - shT), width: max(0, bw - b * 2), height: shT)
            rightShadow.frame = CGRect(x: max(b, bw - b - shT), y: b, width: shT, height: max(b, bh - b * 2))

            // Tiny 5x5 white pixel sparkle in the top-right corner of the action key.
            sparkleView.frame = CGRect(x: bw - 11, y: 4, width: 6, height: 6)
            sparkleDot1.frame = CGRect(x: 2, y: 0, width: 2, height: 6)
            sparkleDot2.frame = CGRect(x: 0, y: 2, width: 6, height: 2)
            sparkleDot3.frame = CGRect(x: 2, y: 2, width: 2, height: 2)

            if let label = titleLabel {
                label.center = CGPoint(x: label.center.x, y: capH * 0.5 + (pressed ? 1.0 : -0.5))
            }
            if let img = imageView {
                img.center = CGPoint(x: img.center.x, y: capH * 0.5 + (pressed ? 1.0 : -0.5))
            }
        } else {
            let ledgeH: CGFloat = 1.2
            let capH = max(0, bounds.height - ledgeH)
            let yOffset: CGFloat = pressed ? 0.7 : 0
            classicLedgeView.frame = CGRect(x: 0, y: ledgeH, width: bounds.width, height: capH)
            classicCapView.frame = CGRect(x: 0, y: yOffset, width: bounds.width, height: max(0, capH - (pressed ? 0.2 : 0)))
            classicTopRim.frame = CGRect(x: 6, y: 0.4, width: max(0, bounds.width - 12), height: 0.7)
            sendSubviewToBack(classicCapView)
            sendSubviewToBack(classicLedgeView)

            if let label = titleLabel {
                label.center = CGPoint(x: label.center.x, y: capH * 0.5 + yOffset - (secondaryLabel.isHidden ? 0 : 1.0))
            }
            if let img = imageView {
                img.center = CGPoint(x: img.center.x, y: capH * 0.5 + yOffset)
            }
        }

        if !secondaryLabel.isHidden {
            let h: CGFloat = 12
            secondaryLabel.frame = CGRect(
                x: 4,
                y: max(0, bounds.height - h - (pressed ? 2.5 : 3.5)),
                width: max(0, bounds.width - 9),
                height: h
            )
            bringSubviewToFront(secondaryLabel)
        }
    }
}

extension UIColor {
    convenience init(rgb: UInt32, alpha: CGFloat = 1.0) {
        self.init(
            red: CGFloat((rgb >> 16) & 0xFF) / 255.0,
            green: CGFloat((rgb >> 8) & 0xFF) / 255.0,
            blue: CGFloat(rgb & 0xFF) / 255.0,
            alpha: alpha
        )
    }
}
