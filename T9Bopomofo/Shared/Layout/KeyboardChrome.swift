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
    /// Brand accent (orange) — used sparingly for action keys / highlights in the classic theme.
    static let accent = UIColor.systemOrange
    /// Hot-pink accent used in the Y2K purple & pink pixel theme.
    static let y2kAccent = UIColor(rgb: 0xF24DA6)
    /// Exact PostScript name of the bundled subsetted Cubic 11 keycap font.
    static let pixelFontPostScriptName = "Cubic_11"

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
    private static let fontLock = NSLock()

    static func ensurePixelFontRegistered() {
        fontLock.lock()
        defer { fontLock.unlock() }
        guard !didAttemptFontRegistration else { return }
        didAttemptFontRegistration = true
        if UIFont(name: pixelFontPostScriptName, size: 12) != nil { return }
        let bundles = [Bundle(for: FontBundleToken.self), Bundle.main]
        for bundle in bundles {
            if let url = bundle.url(forResource: "T9PixelKeys", withExtension: "ttf") {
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
            ? UIColor(white: 0.18, alpha: 1)
            : UIColor(white: 0.78, alpha: 1)
    }

    static func separatorColor(for traits: UITraitCollection, theme: KeyboardTheme = currentTheme) -> UIColor {
        if theme == .y2kPixel {
            return UIColor(rgb: 0x9D78C9)
        }
        return traits.userInterfaceStyle == .dark
            ? UIColor(white: 0.4, alpha: 1)
            : UIColor(white: 0.45, alpha: 1)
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
            return dark ? UIColor(white: 0.32, alpha: 1) : .white
        case .tone:
            return dark ? accent.withAlphaComponent(0.28) : accent.withAlphaComponent(0.16)
        case .function, .mode:
            return dark ? UIColor(white: 0.10, alpha: 1) : UIColor(white: 0.60, alpha: 1)
        case .action:
            return accent
        }
    }

    static func keyTitle(for traits: UITraitCollection, style: KeyFillStyle = .zhuyin, theme: KeyboardTheme = currentTheme) -> UIColor {
        if theme == .y2kPixel {
            return y2kPalette(for: style).title
        }
        let dark = traits.userInterfaceStyle == .dark
        switch style {
        case .tone:
            return dark ? accent : UIColor(red: 0.62, green: 0.28, blue: 0.0, alpha: 1)
        case .action:
            return .white
        case .zhuyin, .function, .mode:
            return dark ? .white : .black
        }
    }

    /// Subtle "pressable" shadow — apply to every key layer (zhuyin/English/symbol) so
    /// they read as raised keys instead of flat color rectangles.
    static func applyKeyShadow(_ layer: CALayer) {
        layer.shadowColor = UIColor.black.cgColor
        layer.shadowOpacity = 0.16
        layer.shadowOffset = CGSize(width: 0, height: 1.5)
        layer.shadowRadius = 1.5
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
        } else {
            bevelContainer.isHidden = true
            bottomDrop.isHidden = true
            sparkleView.isHidden = true

            let fill = customFillOverride ?? KeyboardChrome.keyFill(for: t, style: fillStyle, theme: .classic)
            let titleColor = customTitleOverride ?? KeyboardChrome.keyTitle(for: t, style: fillStyle, theme: .classic)
            backgroundColor = pressed ? fill.withAlphaComponent(0.85) : fill
            layer.cornerRadius = 7
            layer.borderWidth = 0
            KeyboardChrome.applyKeyShadow(layer)

            setTitleColor(titleColor, for: .normal)
            setTitleColor(titleColor, for: .highlighted)
            tintColor = titleColor
            imageView?.tintColor = titleColor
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
