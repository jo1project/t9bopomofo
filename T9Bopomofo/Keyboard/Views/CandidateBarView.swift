import UIKit
import ObjectiveC

final class CandidateBarView: UIView {
    var onSelect: ((Candidate) -> Void)?
    var onToggleExpand: (() -> Void)?
    var onDismissKeyboard: (() -> Void)?

    private let scroll = UIScrollView()
    private let stack = UIStackView()
    private let lcdFrameView = UIView()
    private let heartIcon = UIImageView(image: PixelIcons.heart)
    private let preeditContainer = UIView()
    private let preeditLabel = UILabel()
    private let divider = UIView()
    private let expandButton = UIButton(type: .system)
    private let dismissButton = UIButton(type: .system)
    /// Next-keyboard key. KeyboardViewController wires it to handleInputModeList and shows it
    /// only when needsInputModeSwitchKey (Home-button iPhones get no system globe; App Review 4.4.1).
    let globeButton = UIButton(type: .system)
    private var preeditMaxWidth: NSLayoutConstraint?
    /// Pills already in `stack`, reused across keystrokes; the ones past the current count are hidden.
    private var pillPool: [UIButton] = []
    private(set) var isExpanded = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        preeditLabel.font = .systemFont(ofSize: 12, weight: .medium)
        preeditLabel.translatesAutoresizingMaskIntoConstraints = false
        preeditLabel.lineBreakMode = .byTruncatingHead  // long input: keep the newest keys visible
        preeditLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        preeditLabel.textAlignment = .center

        // Chip around preeditLabel: visually marks "this is your raw input", distinct
        // from the candidate pills to its right.
        preeditContainer.translatesAutoresizingMaskIntoConstraints = false
        preeditContainer.layer.cornerRadius = 7
        preeditContainer.layer.cornerCurve = .continuous
        preeditContainer.addSubview(preeditLabel)

        divider.translatesAutoresizingMaskIntoConstraints = false

        let symCfg = UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        expandButton.setImage(UIImage(systemName: "chevron.down", withConfiguration: symCfg), for: .normal)
        expandButton.accessibilityLabel = "展開候選字"
        expandButton.translatesAutoresizingMaskIntoConstraints = false
        expandButton.addAction(UIAction { [weak self] _ in
            KeyboardHaptics.keyTap()
            KeyboardSounds.modifier()
            self?.onToggleExpand?()
        }, for: .touchUpInside)

        dismissButton.setImage(UIImage(systemName: "keyboard.chevron.compact.down", withConfiguration: symCfg), for: .normal)
        dismissButton.translatesAutoresizingMaskIntoConstraints = false
        dismissButton.accessibilityLabel = "隱藏鍵盤"
        dismissButton.addAction(UIAction { [weak self] _ in
            KeyboardHaptics.keyTap()
            KeyboardSounds.modifier()
            self?.onDismissKeyboard?()
        }, for: .touchUpInside)

        globeButton.setImage(UIImage(systemName: "globe", withConfiguration: symCfg), for: .normal)
        globeButton.accessibilityLabel = "下一個鍵盤"
        globeButton.isHidden = true

        // Y2K retro LCD frame inset behind candidate strip (hidden in classic theme).
        lcdFrameView.translatesAutoresizingMaskIntoConstraints = false
        lcdFrameView.isUserInteractionEnabled = false
        lcdFrameView.layer.cornerRadius = 6
        lcdFrameView.layer.borderWidth = 1.5
        addSubview(lcdFrameView)

        heartIcon.translatesAutoresizingMaskIntoConstraints = false
        heartIcon.contentMode = .center
        heartIcon.layer.magnificationFilter = .nearest
        heartIcon.isHidden = true

        // Hidden buttons collapse out of the stack, so the candidates get their space back.
        let trailingButtons = UIStackView(arrangedSubviews: [heartIcon, globeButton, expandButton, dismissButton])
        trailingButtons.axis = .horizontal
        trailingButtons.spacing = 2
        trailingButtons.alignment = .center
        trailingButtons.translatesAutoresizingMaskIntoConstraints = false

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.showsHorizontalScrollIndicator = false
        stack.axis = .horizontal
        stack.spacing = 10
        stack.alignment = .center
        stack.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(stack)
        addSubview(preeditContainer)
        addSubview(divider)
        addSubview(scroll)
        addSubview(trailingButtons)

        let maxW = preeditContainer.widthAnchor.constraint(lessThanOrEqualToConstant: 88)
        preeditMaxWidth = maxW

        NSLayoutConstraint.activate([
            lcdFrameView.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            lcdFrameView.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            lcdFrameView.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            lcdFrameView.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),

            preeditContainer.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 6),
            preeditContainer.centerYAnchor.constraint(equalTo: centerYAnchor),
            preeditContainer.heightAnchor.constraint(equalToConstant: 26),
            maxW,

            preeditLabel.leadingAnchor.constraint(equalTo: preeditContainer.leadingAnchor, constant: 8),
            preeditLabel.trailingAnchor.constraint(equalTo: preeditContainer.trailingAnchor, constant: -8),
            preeditLabel.topAnchor.constraint(equalTo: preeditContainer.topAnchor),
            preeditLabel.bottomAnchor.constraint(equalTo: preeditContainer.bottomAnchor),

            divider.leadingAnchor.constraint(equalTo: preeditContainer.trailingAnchor, constant: 6),
            divider.centerYAnchor.constraint(equalTo: centerYAnchor),
            divider.widthAnchor.constraint(equalToConstant: 1),
            divider.heightAnchor.constraint(equalToConstant: 20),

            trailingButtons.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -4),
            trailingButtons.centerYAnchor.constraint(equalTo: centerYAnchor),
            heartIcon.widthAnchor.constraint(equalToConstant: 20),
            heartIcon.heightAnchor.constraint(equalToConstant: 20),
            globeButton.widthAnchor.constraint(equalToConstant: 32),
            expandButton.widthAnchor.constraint(equalToConstant: 32),
            dismissButton.widthAnchor.constraint(equalToConstant: 32),
            trailingButtons.heightAnchor.constraint(equalToConstant: 34),

            scroll.leadingAnchor.constraint(equalTo: divider.trailingAnchor, constant: 6),
            scroll.trailingAnchor.constraint(equalTo: trailingButtons.leadingAnchor, constant: -2),
            scroll.topAnchor.constraint(equalTo: topAnchor),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor),

            stack.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            stack.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            stack.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            stack.heightAnchor.constraint(equalTo: scroll.frameLayoutGuide.heightAnchor),
        ])

        applyChrome()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyChrome()
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyChrome() {
        let dark = traitCollection.userInterfaceStyle == .dark
        let theme = KeyboardChrome.currentTheme
        let isY2K = theme == .y2kPixel

        // Same tone as the keyboard grid below so the bar reads as one continuous
        // surface instead of a separate strip.
        backgroundColor = KeyboardChrome.background(for: traitCollection, theme: theme)
        lcdFrameView.isHidden = !isY2K
        heartIcon.isHidden = !isY2K

        if isY2K {
            lcdFrameView.backgroundColor = UIColor(rgb: 0xF8EEFF)
            lcdFrameView.layer.borderColor = UIColor(rgb: 0x9D78C9).cgColor
            preeditContainer.backgroundColor = UIColor(rgb: 0xE7D0FA)
            preeditLabel.textColor = UIColor(rgb: 0x4A195B)
            divider.backgroundColor = UIColor(rgb: 0x9D78C9).withAlphaComponent(0.45)
            let buttonTint = UIColor(rgb: 0x6B3480)
            expandButton.tintColor = buttonTint
            dismissButton.tintColor = buttonTint
            globeButton.tintColor = buttonTint
        } else {
            preeditContainer.backgroundColor = dark
                ? UIColor.white.withAlphaComponent(0.09)
                : UIColor.black.withAlphaComponent(0.07)
            preeditLabel.textColor = dark ? UIColor(rgb: 0xE2E8F0) : UIColor(rgb: 0x334155)
            divider.backgroundColor = dark ? UIColor.white.withAlphaComponent(0.10) : UIColor.black.withAlphaComponent(0.09)
            let buttonTint = dark ? UIColor(rgb: 0xCBD5E1) : UIColor(rgb: 0x475569)
            expandButton.tintColor = buttonTint
            dismissButton.tintColor = buttonTint
            globeButton.tintColor = buttonTint
        }
    }

    func setExpanded(_ expanded: Bool) {
        isExpanded = expanded
        let symCfg = UIImage.SymbolConfiguration(pointSize: 15, weight: .medium)
        expandButton.setImage(
            UIImage(systemName: expanded ? "chevron.up" : "chevron.down", withConfiguration: symCfg),
            for: .normal
        )
    }

    func setCandidates(_ items: [Candidate], preedit: String, preeditCommitted: String = "", status: String = "") {
        let dark = traitCollection.userInterfaceStyle == .dark
        let isY2K = KeyboardChrome.currentTheme == .y2kPixel
        if !preedit.isEmpty {
            // Composing preedit: text already committed this run (partial selections) is
            // semibold; the raw keys still composing after it are regular and dimmer.
            let committedColor = isY2K
                ? UIColor(rgb: 0x4A195B)
                : (dark ? UIColor(white: 0.92, alpha: 1) : UIColor(white: 0.12, alpha: 1))
            let keysColor = isY2K
                ? UIColor(rgb: 0x7D4B94)
                : (dark ? UIColor(white: 0.72, alpha: 1) : UIColor(white: 0.40, alpha: 1))
            let committedAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 13, weight: .semibold),
                .foregroundColor: committedColor,
            ]
            let keysAttrs: [NSAttributedString.Key: Any] = [
                .font: UIFont.systemFont(ofSize: 12, weight: .medium),
                .foregroundColor: keysColor,
            ]
            if !preeditCommitted.isEmpty, preedit.hasPrefix(preeditCommitted) {
                let attr = NSMutableAttributedString(string: preeditCommitted, attributes: committedAttrs)
                attr.append(NSAttributedString(
                    string: String(preedit.dropFirst(preeditCommitted.count)),
                    attributes: keysAttrs
                ))
                preeditLabel.attributedText = attr
            } else {
                preeditLabel.attributedText = NSAttributedString(string: preedit, attributes: keysAttrs)
            }
            preeditMaxWidth?.constant = 88
        } else if !status.isEmpty {
            preeditLabel.text = status
            preeditLabel.textColor = status.hasPrefix("LLM失敗") || status.contains("需開啟") || status.contains("未設定")
                ? .systemOrange
                : .systemBlue
            preeditMaxWidth?.constant = 150
        } else {
            preeditLabel.text = ""
            preeditMaxWidth?.constant = 88
        }
        preeditContainer.isHidden = preeditLabel.text?.isEmpty ?? true
        divider.isHidden = preeditContainer.isHidden

        expandButton.isEnabled = !items.isEmpty || !preedit.isEmpty
        expandButton.alpha = expandButton.isEnabled ? 1 : 0.35
        for (idx, c) in items.enumerated() {
            let btn: UIButton
            if idx < pillPool.count {
                btn = pillPool[idx]
            } else {
                btn = PillButton(type: .system)
                btn.addTarget(self, action: #selector(tap(_:)), for: .touchUpInside)
                pillPool.append(btn)
                stack.addArrangedSubview(btn)
            }
            CandidateBarView.configurePill(btn, c, isTop: idx == 0, traits: traitCollection)
            if btn.isHidden { btn.isHidden = false }
            objc_setAssociatedObject(btn, &Assoc.candidate, c, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)
        }
        for btn in pillPool.dropFirst(items.count) where !btn.isHidden { btn.isHidden = true }
    }

    /// Shared pill styling for both the scrolling bar and the expanded grid panel.
    static func makePillButton(_ c: Candidate, isTop: Bool, traits: UITraitCollection) -> UIButton {
        let btn = PillButton(type: .system)
        configurePill(btn, c, isTop: isTop, traits: traits)
        return btn
    }

    /// Sets everything that varies per candidate (both branches assign every property), so a
    /// pooled button can be re-pointed at a different candidate without leaving stale styling.
    static func configurePill(_ btn: UIButton, _ c: Candidate, isTop: Bool, traits: UITraitCollection) {
        let dark = traits.userInterfaceStyle == .dark
        let theme = KeyboardChrome.currentTheme
        let isY2K = theme == .y2kPixel
        if c.source == .llm {
            btn.setTitle("✦ \(c.text)", for: .normal)
            btn.titleLabel?.font = KeyboardChrome.candidateFont(ofSize: 18, weight: .semibold, theme: theme)
            if isY2K {
                btn.setTitleColor(UIColor(rgb: 0x3E2F7A), for: .normal)
                btn.backgroundColor = UIColor(rgb: 0xE8E4FF)
                btn.layer.borderWidth = 1
                btn.layer.borderColor = UIColor(rgb: 0x9C8DF0).cgColor
            } else {
                btn.setTitleColor(dark ? UIColor(red: 0.65, green: 0.85, blue: 1.0, alpha: 1) : UIColor(red: 0.12, green: 0.35, blue: 0.55, alpha: 1), for: .normal)
                btn.backgroundColor = dark ? UIColor(red: 0.14, green: 0.24, blue: 0.34, alpha: 1) : UIColor(red: 0.82, green: 0.91, blue: 1.0, alpha: 1)
                btn.layer.borderWidth = 1
                btn.layer.borderColor = UIColor(red: 0.45, green: 0.68, blue: 0.92, alpha: 1).cgColor
            }
        } else {
            // Y2K uses bundled Pop Gothic (大波浪圓體) for candidates; Classic stays crisp system font.
            btn.setTitle(c.text, for: .normal)
            btn.titleLabel?.font = KeyboardChrome.candidateFont(ofSize: 20, weight: isTop ? .semibold : .regular, theme: theme)
            if isY2K {
                btn.setTitleColor(UIColor(rgb: 0x4A195B), for: .normal)
                btn.backgroundColor = UIColor(rgb: 0xFFF6FC)
                btn.layer.borderWidth = isTop ? 1.5 : 1
                btn.layer.borderColor = (isTop ? KeyboardChrome.y2kAccent : UIColor(rgb: 0xC79CE0)).cgColor
            } else {
                btn.setTitleColor(
                    isTop
                        ? (dark ? UIColor(rgb: 0xF8FAFC) : UIColor(rgb: 0x111827))
                        : (dark ? UIColor(rgb: 0xCBD5E1) : UIColor(rgb: 0x334155)),
                    for: .normal
                )
                btn.backgroundColor = isTop
                    ? (dark ? UIColor(rgb: 0x3A3D44) : UIColor.white)
                    : .clear
                btn.layer.borderWidth = isTop ? 0.75 : 0
                btn.layer.borderColor = (dark ? UIColor.white.withAlphaComponent(0.12) : UIColor.black.withAlphaComponent(0.08)).cgColor
            }
        }
        btn.contentEdgeInsets = UIEdgeInsets(top: 5, left: 12, bottom: 5, right: 12)
        btn.layer.cornerRadius = isY2K ? 8 : 8
        btn.layer.cornerCurve = .continuous
        if isY2K || !isTop {
            KeyboardChrome.clearKeyShadow(btn.layer)
        } else {
            KeyboardChrome.applyKeyShadow(btn.layer)
        }
    }

    @objc private func tap(_ sender: UIButton) {
        if let c = objc_getAssociatedObject(sender, &Assoc.candidate) as? Candidate {
            KeyboardHaptics.commit()
            KeyboardSounds.commit()
            onSelect?(c)
        }
    }
}

/// A shadowed layer with no `shadowPath` makes Core Animation render every button offscreen to
/// work out the shadow's outline. The path is just the rounded rect, so set it explicitly.
private final class PillButton: UIButton {
    override func layoutSubviews() {
        super.layoutSubviews()
        layer.shadowPath = UIBezierPath(roundedRect: bounds, cornerRadius: layer.cornerRadius).cgPath
    }
}

/// Full panel of candidates (grid) shown when bar is expanded.
/// Uses manual frame layout + a reusable button pool inside `UIScrollView` instead of
/// tearing down / rebuilding nested `UIStackView`s and Auto Layout constraints inside `layoutSubviews()`,
/// preventing Auto Layout recursion crashes and Jetsam OOM kills when hundreds of candidates are shown.
final class CandidatePanelView: UIView {
    var onSelect: ((Candidate) -> Void)?
    var onClose: (() -> Void)?

    private let scroll = UIScrollView()
    private var items: [Candidate] = []
    private var pillPool: [UIButton] = []
    /// Width the rows were last packed for; -1 forces a repack on the next layout pass.
    private var packedWidth: CGFloat = -1

    private static let fontRegular = UIFont.systemFont(ofSize: 20, weight: .regular)
    private static let fontTop = UIFont.systemFont(ofSize: 20, weight: .semibold)
    private static let fontLLM = UIFont.systemFont(ofSize: 18, weight: .semibold)

    override init(frame: CGRect) {
        super.init(frame: frame)
        applyChrome()
        layer.cornerRadius = 10

        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.alwaysBounceVertical = true
        scroll.showsVerticalScrollIndicator = true
        addSubview(scroll)

        NSLayoutConstraint.activate([
            scroll.topAnchor.constraint(equalTo: topAnchor, constant: 8),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 8),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -8),
            scroll.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -8),
        ])
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyChrome()
    }

    func applyChrome() {
        let dark = traitCollection.userInterfaceStyle == .dark
        let isY2K = KeyboardChrome.currentTheme == .y2kPixel
        if isY2K {
            backgroundColor = UIColor(rgb: 0xEFE4FA, alpha: 0.98)
            layer.borderWidth = 1.5
            layer.borderColor = UIColor(rgb: 0x9D78C9).cgColor
        } else {
            backgroundColor = dark ? UIColor(white: 0.14, alpha: 0.98) : UIColor(white: 0.9, alpha: 0.98)
            layer.borderWidth = 0
        }
        for (idx, c) in items.enumerated() where idx < pillPool.count {
            let btn = pillPool[idx]
            CandidateBarView.configurePill(btn, c, isTop: idx == 0, traits: traitCollection)
            btn.layer.cornerRadius = 8
        }
        packedWidth = -1
        setNeedsLayout()
    }

    required init?(coder: NSCoder) { fatalError() }

    func setCandidates(_ items: [Candidate]) {
        self.items = items
        packedWidth = -1
        scroll.setContentOffset(.zero, animated: false)
        setNeedsLayout()
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let width = scroll.bounds.width
        guard width > 0, width != packedWidth else { return }
        packedWidth = width
        packRows(width: width)
    }

    /// Wrapping rows using direct frame assignment + button pooling.
    private func packRows(width: CGFloat) {
        let hSpacing: CGFloat = 6
        let vSpacing: CGFloat = 8
        let cellH: CGFloat = 44
        let cols: CGFloat = 6
        let avail = max(44, width)
        let minCell = floor((avail - hSpacing * (cols - 1)) / cols)

        var x: CGFloat = 0
        var y: CGFloat = 0

        let theme = KeyboardChrome.currentTheme
        let fontRegular = KeyboardChrome.candidateFont(ofSize: 20, weight: .regular, theme: theme)
        let fontTop = KeyboardChrome.candidateFont(ofSize: 20, weight: .semibold, theme: theme)
        let fontLLM = KeyboardChrome.candidateFont(ofSize: 18, weight: .semibold, theme: theme)

        for (idx, c) in items.enumerated() {
            let btn: UIButton
            if idx < pillPool.count {
                btn = pillPool[idx]
            } else {
                btn = PillButton(type: .system)
                btn.addTarget(self, action: #selector(tap(_:)), for: .touchUpInside)
                pillPool.append(btn)
                scroll.addSubview(btn)
            }
            CandidateBarView.configurePill(btn, c, isTop: idx == 0, traits: traitCollection)
            btn.layer.cornerRadius = 8 // grid cells stay rounded rects, not pills
            if btn.isHidden { btn.isHidden = false }
            objc_setAssociatedObject(btn, &Assoc.candidate, c, .OBJC_ASSOCIATION_RETAIN_NONATOMIC)

            let title: String
            let font: UIFont
            if c.source == .llm {
                title = "✦ \(c.text)"
                font = fontLLM
            } else {
                title = c.text
                font = idx == 0 ? fontTop : fontRegular
            }
            let textW = (title as NSString).size(withAttributes: [.font: font]).width
            let w = min(avail, max(minCell, ceil(textW + 28))) // left 14 + right 14 padding

            if x > 0 && x + w > avail {
                x = 0
                y += cellH + vSpacing
            }
            btn.frame = CGRect(x: x, y: y, width: w, height: cellH)
            x += w + hSpacing
        }

        for btn in pillPool.dropFirst(items.count) where !btn.isHidden {
            btn.isHidden = true
        }

        let totalHeight = items.isEmpty ? 0 : (y + cellH)
        scroll.contentSize = CGSize(width: width, height: totalHeight)
    }

    @objc private func tap(_ sender: UIButton) {
        if let c = objc_getAssociatedObject(sender, &Assoc.candidate) as? Candidate {
            KeyboardHaptics.commit()
            KeyboardSounds.commit()
            onSelect?(c)
        }
    }
}
private enum Assoc {
    static var candidate: UInt8 = 0
}
