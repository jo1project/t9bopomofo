import UIKit

final class EnglishKeyboardView: UIView {
    var onInsert: ((String) -> Void)?
    var onBackspace: (() -> Void)?
    var onMode: ((KeyboardMode) -> Void)?
    weak var calloutContainer: UIView?
    var onKeyStrike: ((String, CGRect, Bool) -> Void)?
    var onCalloutVisualBegin: ((CGRect, CGRect) -> Void)?
    var onCalloutVisualMove: ((CGRect, CGRect) -> Void)?
    var onCalloutVisualCommit: ((CGRect) -> Void)?
    var onCalloutVisualCancel: (() -> Void)?

    private enum ShiftState {
        case off
        case once   // next letter uppercase, then off
        case caps   // locked uppercase
    }

    /// Half-width punctuation options shown when long-pressing `.`.
    /// Ordered right-to-left with `,` at the rightmost index (mirrors Zhuyin `。`).
    static let punctuationCallouts: [(label: String, action: ZhuyinPhoneLayout.KeyAction)] = [
        "(", ")", "/", "-", "\"", "'", ";", ":", "!", "?", ",",
    ].map { (label: $0, action: .symbol($0)) }

    private var shiftState: ShiftState = .off
    private let row1Chars = Array("qwertyuiop")
    private let row2Chars = Array("asdfghjkl")
    private let row3Chars = Array("zxcvbnm")

    private var row1Buttons: [ThemedKeyButton] = []
    private var row2Buttons: [ThemedKeyButton] = []
    private var row3LetterButtons: [ThemedKeyButton] = []
    private var shiftButton: ThemedKeyButton!
    private var backspaceButton: ThemedKeyButton!

    private var zhuyinButton: ThemedKeyButton!
    private var symbolsButton: ThemedKeyButton!
    private var atButton: ThemedKeyButton!
    private var spaceButton: ThemedKeyButton!
    private var periodButton: ThemedKeyButton!
    private var emojiButton: ThemedKeyButton!
    private var returnButton: ThemedKeyButton!

    private var allButtons: [ThemedKeyButton] = []
    private var repeatTimer: Timer?

    // Period long-press callout state
    private weak var activeCallout: KeyCalloutView?
    private var calloutActive = false
    private var suppressNextPeriodTap = false

    override init(frame: CGRect) {
        super.init(frame: frame)
        buildKeys()
        applyTheme()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyTheme()
    }

    required init?(coder: NSCoder) { fatalError() }

    private func buildKeys() {
        for ch in row1Chars {
            let btn = makeKey(display(ch), style: .zhuyin) { [weak self] in self?.insertLetter(ch) }
            row1Buttons.append(btn)
        }
        for ch in row2Chars {
            let btn = makeKey(display(ch), style: .zhuyin) { [weak self] in self?.insertLetter(ch) }
            row2Buttons.append(btn)
        }

        shiftButton = makeKey(shiftTitle(), style: .mode) { [weak self] in self?.cycleShift() }
        for ch in row3Chars {
            let btn = makeKey(display(ch), style: .zhuyin) { [weak self] in self?.insertLetter(ch) }
            row3LetterButtons.append(btn)
        }
        backspaceButton = makeKey("⌫", style: .function, addTap: false)
        enableRepeatDelete(on: backspaceButton) { [weak self] in self?.onBackspace?() }

        zhuyinButton = makeKey("注", style: .mode) { [weak self] in self?.onMode?(.zhuyin) }
        symbolsButton = makeKey("123", style: .mode) { [weak self] in self?.onMode?(.symbols) }
        atButton = makeKey("@", style: .zhuyin) { [weak self] in self?.onInsert?("@") }
        spaceButton = makeKey("space", style: .zhuyin) { [weak self] in self?.onInsert?(" ") }
        periodButton = makeKey(".", style: .zhuyin, addTap: false)
        periodButton.cornerHint = ","
        periodButton.addTarget(self, action: #selector(periodTapped), for: .touchUpInside)
        let lp = UILongPressGestureRecognizer(target: self, action: #selector(periodLongPressed(_:)))
        lp.minimumPressDuration = 0.35
        lp.allowableMovement = 120
        lp.cancelsTouchesInView = false
        periodButton.addGestureRecognizer(lp)

        emojiButton = makeKey("🙂", style: .function) { [weak self] in self?.onMode?(.emoji) }
        returnButton = makeKey("return", style: .action) { [weak self] in self?.onInsert?("\n") }

        allButtons = []
        allButtons.append(contentsOf: row1Buttons)
        allButtons.append(contentsOf: row2Buttons)
        allButtons.append(shiftButton)
        allButtons.append(contentsOf: row3LetterButtons)
        allButtons.append(backspaceButton)
        allButtons.append(contentsOf: [zhuyinButton, symbolsButton, atButton, spaceButton, periodButton, emojiButton, returnButton])

        for b in allButtons {
            addSubview(b)
        }
    }

    override func layoutSubviews() {
        super.layoutSubviews()
        let inset = KeyboardChrome.edgeInset
        let spacing = KeyboardChrome.keySpacing
        let rowSpacing = KeyboardChrome.rowSpacing
        let usable = CGRect(
            x: inset,
            y: inset,
            width: bounds.width - inset * 2,
            height: bounds.height - inset * 2
        )
        guard usable.width > 1, usable.height > 1 else { return }

        let rowH = (usable.height - rowSpacing * 3) / 4
        let keyW = (usable.width - spacing * 9) / 10

        // Row 1: 10 equal keys
        var x = usable.minX
        let y0 = usable.minY
        for b in row1Buttons {
            b.frame = CGRect(x: x, y: y0, width: keyW, height: rowH)
            x += keyW + spacing
        }

        // Row 2: 9 keys, centered with half-key side margin
        let row2W = keyW * 9 + spacing * 8
        x = usable.minX + (usable.width - row2W) * 0.5
        let y1 = y0 + rowH + rowSpacing
        for b in row2Buttons {
            b.frame = CGRect(x: x, y: y1, width: keyW, height: rowH)
            x += keyW + spacing
        }

        // Row 3: [⇧] + 7 letter keys + [⌫]
        let y2 = y1 + rowH + rowSpacing
        let lettersW = keyW * 7 + spacing * 6
        let sideW = max(keyW, (usable.width - lettersW - spacing * 2) * 0.5)
        shiftButton.frame = CGRect(x: usable.minX, y: y2, width: sideW, height: rowH)
        x = shiftButton.frame.maxX + spacing
        for b in row3LetterButtons {
            b.frame = CGRect(x: x, y: y2, width: keyW, height: rowH)
            x += keyW + spacing
        }
        backspaceButton.frame = CGRect(x: usable.maxX - sideW, y: y2, width: sideW, height: rowH)

        // Row 4: proportional 7-key layout: [注] [123] [@] [   space   ] [.] [🙂] [return]
        let y3 = y2 + rowH + rowSpacing
        let bottomButtons: [ThemedKeyButton] = [
            zhuyinButton, symbolsButton, atButton, spaceButton, periodButton, emojiButton, returnButton,
        ]
        let weights: [CGFloat] = [0.11, 0.13, 0.10, 0.28, 0.10, 0.11, 0.17]
        let bottomAvail = usable.width - spacing * CGFloat(bottomButtons.count - 1)
        x = usable.minX
        for (i, b) in bottomButtons.enumerated() {
            let w = (i == bottomButtons.count - 1) ? max(0, usable.maxX - x) : bottomAvail * weights[i]
            b.frame = CGRect(x: x, y: y3, width: w, height: rowH)
            x += w + spacing
        }
    }

    func applyTheme() {
        let theme = KeyboardChrome.currentTheme
        let isY2K = theme == .y2kPixel
        backgroundColor = KeyboardChrome.background(for: traitCollection, theme: theme)

        let letterFont = KeyboardChrome.keyFont(ofSize: isY2K ? 20 : 22, weight: .medium, theme: theme)
        for b in row1Buttons + row2Buttons + row3LetterButtons {
            b.titleLabel?.font = letterFont
            b.setImage(nil, for: .normal)
            b.applyTheme(theme, traits: traitCollection)
        }

        // Bottom & modifier labels / pixel icons
        zhuyinButton.setImage(nil, for: .normal)
        zhuyinButton.setTitle("注", for: .normal)
        zhuyinButton.titleLabel?.font = KeyboardChrome.keyFont(ofSize: isY2K ? 16 : 17, weight: .medium, theme: theme)
        zhuyinButton.applyTheme(theme, traits: traitCollection)

        symbolsButton.setImage(nil, for: .normal)
        symbolsButton.setTitle("123", for: .normal)
        symbolsButton.titleLabel?.font = KeyboardChrome.keyFont(ofSize: isY2K ? 13 : 15, weight: .medium, theme: theme)
        symbolsButton.applyTheme(theme, traits: traitCollection)

        atButton.setImage(nil, for: .normal)
        atButton.setTitle("@", for: .normal)
        atButton.titleLabel?.font = KeyboardChrome.keyFont(ofSize: isY2K ? 18 : 20, weight: .medium, theme: theme)
        atButton.applyTheme(theme, traits: traitCollection)

        spaceButton.setImage(nil, for: .normal)
        spaceButton.setTitle("space", for: .normal)
        spaceButton.titleLabel?.font = KeyboardChrome.keyFont(ofSize: isY2K ? 14 : 16, weight: .medium, theme: theme)
        spaceButton.applyTheme(theme, traits: traitCollection)

        periodButton.setImage(nil, for: .normal)
        periodButton.setTitle(".", for: .normal)
        periodButton.titleLabel?.font = KeyboardChrome.keyFont(ofSize: isY2K ? 22 : 24, weight: .semibold, theme: theme)
        periodButton.applyTheme(theme, traits: traitCollection)

        if isY2K {
            backspaceButton.setTitle(nil, for: .normal)
            backspaceButton.setImage(PixelIcons.backspace, for: .normal)

            emojiButton.setTitle(nil, for: .normal)
            emojiButton.setImage(PixelIcons.smiley, for: .normal)

            returnButton.setTitle(nil, for: .normal)
            returnButton.setImage(PixelIcons.returnArrow, for: .normal)
        } else {
            let symCfg = UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
            backspaceButton.setTitle(nil, for: .normal)
            backspaceButton.setImage(UIImage(systemName: "delete.left", withConfiguration: symCfg), for: .normal)

            emojiButton.setTitle(nil, for: .normal)
            emojiButton.setImage(UIImage(systemName: "face.smiling", withConfiguration: symCfg), for: .normal)

            returnButton.setImage(nil, for: .normal)
            returnButton.setTitle("return", for: .normal)
            returnButton.titleLabel?.font = .systemFont(ofSize: 15, weight: .semibold)
        }
        backspaceButton.applyTheme(theme, traits: traitCollection)
        emojiButton.applyTheme(theme, traits: traitCollection)
        returnButton.applyTheme(theme, traits: traitCollection)

        refreshLetterTitles()
        refreshShiftAppearance()
    }

    private func display(_ ch: Character) -> String {
        let s = String(ch)
        switch shiftState {
        case .off: return s
        case .once, .caps: return s.uppercased()
        }
    }

    private func shiftTitle() -> String {
        shiftState == .caps ? "⇪" : "⇧"
    }

    private func cycleShift() {
        switch shiftState {
        case .off: shiftState = .once
        case .once: shiftState = .caps
        case .caps: shiftState = .off
        }
        refreshLetterTitles()
        refreshShiftAppearance()
    }

    private func insertLetter(_ ch: Character) {
        onInsert?(display(ch))
        if shiftState == .once {
            shiftState = .off
            refreshLetterTitles()
            refreshShiftAppearance()
        }
    }

    private func refreshLetterTitles() {
        for (i, ch) in row1Chars.enumerated() where i < row1Buttons.count {
            row1Buttons[i].setTitle(display(ch), for: .normal)
        }
        for (i, ch) in row2Chars.enumerated() where i < row2Buttons.count {
            row2Buttons[i].setTitle(display(ch), for: .normal)
        }
        for (i, ch) in row3Chars.enumerated() where i < row3LetterButtons.count {
            row3LetterButtons[i].setTitle(display(ch), for: .normal)
        }
    }

    private func refreshShiftAppearance() {
        let theme = KeyboardChrome.currentTheme
        let isY2K = theme == .y2kPixel
        let accent = KeyboardChrome.accentColor(for: theme)

        if isY2K {
            shiftButton.setTitle(nil, for: .normal)
            shiftButton.setImage(shiftState == .caps ? PixelIcons.capsLock : PixelIcons.shift, for: .normal)
        } else {
            shiftButton.setImage(nil, for: .normal)
            shiftButton.setTitle(shiftTitle(), for: .normal)
            shiftButton.titleLabel?.font = .systemFont(ofSize: 18, weight: .medium)
        }

        switch shiftState {
        case .off:
            shiftButton.customFillOverride = nil
            shiftButton.customTitleOverride = nil
        case .once:
            shiftButton.customFillOverride = accent.withAlphaComponent(0.78)
            shiftButton.customTitleOverride = .white
        case .caps:
            shiftButton.customFillOverride = accent
            shiftButton.customTitleOverride = .white
        }
        shiftButton.applyTheme(theme, traits: traitCollection)
    }

    // MARK: - Period Tap & Long-Press Callout

    @objc private func periodTapped() {
        if suppressNextPeriodTap {
            suppressNextPeriodTap = false
            return
        }
        guard !calloutActive else { return }
        KeyboardHaptics.keyTap()
        KeyboardSounds.keyTap()
        emitStrike(keyID: "en-.", from: periodButton, isRepeat: false)
        onInsert?(".")
    }

    @objc private func periodLongPressed(_ g: UILongPressGestureRecognizer) {
        let windowPoint = g.location(in: nil)
        switch g.state {
        case .began:
            calloutActive = true
            periodButton.forcePressedAppearance = true
            KeyboardHaptics.calloutTick()
            showPunctuationCallout()
            activeCallout?.select(trackingWindowX: windowPoint.x)
        case .changed:
            guard calloutActive else { return }
            activeCallout?.select(trackingWindowX: windowPoint.x)
        case .ended:
            if calloutActive {
                if let callout = activeCallout, case .symbol(let s) = callout.selectedAction {
                    let host = calloutContainer ?? window ?? self
                    let optFrame = callout.selectedOptionFrame(in: host)
                    KeyboardHaptics.commit()
                    KeyboardSounds.commit()
                    onCalloutVisualCommit?(optFrame)
                    onInsert?(s)
                } else {
                    onCalloutVisualCancel?()
                }
                dismissCallout()
                suppressNextPeriodTap = true
            }
            calloutActive = false
            periodButton.forcePressedAppearance = false
        case .cancelled, .failed:
            if calloutActive {
                onCalloutVisualCancel?()
                dismissCallout()
                suppressNextPeriodTap = true
            }
            calloutActive = false
            periodButton.forcePressedAppearance = false
        default:
            break
        }
    }

    private func emitStrike(keyID: String, from button: UIView, isRepeat: Bool) {
        let host = calloutContainer ?? window ?? self
        onKeyStrike?(keyID, button.convert(button.bounds, to: host), isRepeat)
    }

    private func showPunctuationCallout() {
        dismissCallout()
        let items = Self.punctuationCallouts
        guard !items.isEmpty else { return }
        let host = calloutContainer ?? window ?? self
        let callout = KeyCalloutView()
        let initial = items.count - 1 // `,` rightmost
        callout.configure(items: items, selected: initial)
        callout.setInitialIndex(initial)
        callout.onSelectionChanged = { [weak self, weak callout, weak host] _ in
            guard let self, let callout, let host else { return }
            let optFrame = callout.selectedOptionFrame(in: host)
            let calloutFrame = callout.convert(callout.bounds, to: host)
            self.onCalloutVisualMove?(optFrame, calloutFrame)
        }
        let itemW: CGFloat = 31
        let w = min(max(CGFloat(items.count) * itemW + 8, 56), host.bounds.width - 12)
        let h: CGFloat = 54
        let btnFrame = periodButton.convert(periodButton.bounds, to: host)
        var x = btnFrame.maxX - w + 18
        x = max(6, min(x, host.bounds.width - w - 6))
        let y = max(6, btnFrame.minY - h - 8)
        callout.frame = CGRect(x: x, y: y, width: w, height: h)
        host.addSubview(callout)
        callout.layoutIfNeeded()
        activeCallout = callout
        let optFrame = callout.selectedOptionFrame(in: host)
        let calloutFrame = callout.convert(callout.bounds, to: host)
        onCalloutVisualBegin?(optFrame, calloutFrame)
    }

    private func dismissCallout() {
        activeCallout?.removeFromSuperview()
        activeCallout = nil
    }

    private func makeKey(
        _ title: String,
        style: KeyboardChrome.KeyFillStyle,
        addTap: Bool = true,
        _ action: (() -> Void)? = nil
    ) -> ThemedKeyButton {
        let b = ThemedKeyButton()
        b.fillStyle = style
        b.setTitle(title, for: .normal)
        b.titleLabel?.adjustsFontSizeToFitWidth = true
        b.titleLabel?.minimumScaleFactor = 0.65
        if addTap, let action {
            let isMod = (style == .mode || style == .function)
            b.addAction(UIAction { [weak self, weak b] _ in
                if let self, let b {
                    self.emitStrike(keyID: "en-\(title)", from: b, isRepeat: false)
                }
            }, for: .touchDown)
            b.addAction(UIAction { _ in
                KeyboardHaptics.keyTap()
                if isMod {
                    KeyboardSounds.modifier()
                } else {
                    KeyboardSounds.keyTap()
                }
                action()
            }, for: .touchUpInside)
        }
        return b
    }

    private func enableRepeatDelete(on button: ThemedKeyButton, _ handler: @escaping () -> Void) {
        button.addAction(UIAction { [weak self, weak button] _ in
            guard let self else { return }
            KeyboardHaptics.delete()
            KeyboardSounds.delete()
            if let button {
                self.emitStrike(keyID: "en-bs", from: button, isRepeat: false)
            }
            handler()
            self.repeatTimer?.invalidate()
            let delay = Timer(timeInterval: 0.4, repeats: false) { [weak self, weak button] _ in
                guard let self else { return }
                self.repeatTimer?.invalidate()
                let fast = Timer(timeInterval: 0.07, repeats: true) { [weak self, weak button] _ in
                    KeyboardHaptics.delete()
                    KeyboardSounds.delete()
                    if let self, let button {
                        self.emitStrike(keyID: "en-bs", from: button, isRepeat: true)
                    }
                    handler()
                }
                RunLoop.main.add(fast, forMode: .common)
                self.repeatTimer = fast
            }
            RunLoop.main.add(delay, forMode: .common)
            self.repeatTimer = delay
        }, for: .touchDown)
        let stop = UIAction { [weak self] _ in
            self?.repeatTimer?.invalidate()
            self?.repeatTimer = nil
        }
        button.addAction(stop, for: .touchUpInside)
        button.addAction(stop, for: .touchUpOutside)
        button.addAction(stop, for: .touchCancel)
    }
}

final class SymbolKeyboardView: UIView {
    var onInsert: ((String) -> Void)?
    var onBackspace: (() -> Void)?
    var onMode: ((KeyboardMode) -> Void)?
    weak var calloutContainer: UIView?
    var onKeyStrike: ((String, CGRect, Bool) -> Void)?

    private enum Page {
        case digits
        case symbols
    }

    private let symbolRows = [
        Array("-/:;()$&@\""),
        Array(".,?!'"),
        Array("#%^*+=_<>~"),
    ]

    private var page: Page = .digits
    private let digitsStack = UIStackView()
    private let symbolsStack = UIStackView()
    private var toggleButtons: [ThemedKeyButton] = []
    private var deleteButtons: [ThemedKeyButton] = []
    private var allButtons: [ThemedKeyButton] = []

    override init(frame: CGRect) {
        super.init(frame: frame)
        for stack in [digitsStack, symbolsStack] {
            stack.axis = .vertical
            stack.spacing = KeyboardChrome.rowSpacing
            stack.distribution = .fillEqually
            stack.translatesAutoresizingMaskIntoConstraints = false
            addSubview(stack)
            let inset = KeyboardChrome.edgeInset
            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: topAnchor, constant: inset),
                stack.leadingAnchor.constraint(equalTo: leadingAnchor, constant: inset),
                stack.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -inset),
                stack.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -inset),
            ])
        }

        buildDigitsPage()
        buildSymbolsPage()
        updatePageVisibility()
        applyTheme()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyTheme()
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyTheme() {
        let theme = KeyboardChrome.currentTheme
        let isY2K = theme == .y2kPixel
        backgroundColor = KeyboardChrome.background(for: traitCollection, theme: theme)

        for b in allButtons {
            if deleteButtons.contains(where: { $0 === b }) {
                b.setTitle(nil, for: .normal)
                if isY2K {
                    b.setImage(PixelIcons.backspace, for: .normal)
                } else {
                    let cfg = UIImage.SymbolConfiguration(pointSize: 17, weight: .medium)
                    b.setImage(UIImage(systemName: "delete.left", withConfiguration: cfg), for: .normal)
                }
            } else {
                let isMode = (b.fillStyle == .mode)
                let size: CGFloat = isMode
                    ? (isY2K ? 14 : 17)
                    : (isY2K ? 22 : 24)
                b.titleLabel?.font = KeyboardChrome.keyFont(ofSize: size, weight: isMode ? .medium : .semibold, theme: theme)
            }
            b.applyTheme(theme, traits: traitCollection)
        }
    }

    private func buildDigitsPage() {
        for digits in ["123", "456", "789"] {
            let row = UIStackView()
            row.axis = .horizontal
            row.spacing = KeyboardChrome.keySpacing
            row.distribution = .fillEqually
            for ch in digits {
                let s = String(ch)
                row.addArrangedSubview(makeKey(s) { [weak self] in self?.onInsert?(s) })
            }
            digitsStack.addArrangedSubview(row)
        }
        // Bottom row mirrors a phone dial pad's last row (*, 0, #), with mode-switch keys either side of 0.
        let bottomRow = UIStackView()
        bottomRow.axis = .horizontal
        bottomRow.spacing = KeyboardChrome.keySpacing
        bottomRow.distribution = .fillEqually
        bottomRow.addArrangedSubview(makeKey("注", style: .mode) { [weak self] in self?.onMode?(.zhuyin) })
        bottomRow.addArrangedSubview(makeKey("EN", style: .mode) { [weak self] in self?.onMode?(.english) })
        bottomRow.addArrangedSubview(makeKey("0") { [weak self] in self?.onInsert?("0") })
        let toggle = makeKey(toggleTitle, style: .mode) { [weak self] in self?.togglePage() }
        toggleButtons.append(toggle)
        bottomRow.addArrangedSubview(toggle)
        bottomRow.addArrangedSubview(makeDeleteKey())
        digitsStack.addArrangedSubview(bottomRow)
    }

    private func buildSymbolsPage() {
        for rowChars in symbolRows {
            let row = UIStackView()
            row.axis = .horizontal
            row.spacing = KeyboardChrome.keySpacing
            row.distribution = .fillEqually
            for ch in rowChars {
                let s = String(ch)
                row.addArrangedSubview(makeKey(s) { [weak self] in self?.onInsert?(s) })
            }
            symbolsStack.addArrangedSubview(row)
        }
        symbolsStack.addArrangedSubview(makeControlRow())
    }

    private func makeControlRow() -> UIStackView {
        let row = UIStackView()
        row.axis = .horizontal
        row.spacing = KeyboardChrome.keySpacing
        row.distribution = .fillEqually
        row.addArrangedSubview(makeKey("注", style: .mode) { [weak self] in self?.onMode?(.zhuyin) })
        row.addArrangedSubview(makeKey("EN", style: .mode) { [weak self] in self?.onMode?(.english) })
        let toggle = makeKey(toggleTitle, style: .mode) { [weak self] in self?.togglePage() }
        toggleButtons.append(toggle)
        row.addArrangedSubview(toggle)
        row.addArrangedSubview(makeKey("。") { [weak self] in self?.onInsert?("。") })
        row.addArrangedSubview(makeKey("，") { [weak self] in self?.onInsert?("，") })
        row.addArrangedSubview(makeDeleteKey())
        return row
    }

    private func makeDeleteKey() -> ThemedKeyButton {
        let b = ThemedKeyButton()
        b.fillStyle = .function
        deleteButtons.append(b)
        allButtons.append(b)

        final class TimerBox {
            var timer: Timer?
        }
        let box = TimerBox()
        b.addAction(UIAction { [weak self, weak b] _ in
            KeyboardHaptics.delete()
            KeyboardSounds.delete()
            if let self, let b {
                let host = self.calloutContainer ?? self.window ?? self
                self.onKeyStrike?("sym-bs", b.convert(b.bounds, to: host), false)
            }
            self?.onBackspace?()
            box.timer?.invalidate()
            let delay = Timer(timeInterval: 0.4, repeats: false) { [weak self, weak b] _ in
                box.timer?.invalidate()
                let fast = Timer(timeInterval: 0.07, repeats: true) { [weak self, weak b] _ in
                    KeyboardHaptics.delete()
                    KeyboardSounds.delete()
                    if let self, let b {
                        let host = self.calloutContainer ?? self.window ?? self
                        self.onKeyStrike?("sym-bs", b.convert(b.bounds, to: host), true)
                    }
                    self?.onBackspace?()
                }
                RunLoop.main.add(fast, forMode: .common)
                box.timer = fast
            }
            RunLoop.main.add(delay, forMode: .common)
            box.timer = delay
        }, for: .touchDown)
        let stop = UIAction { _ in
            box.timer?.invalidate()
            box.timer = nil
        }
        b.addAction(stop, for: .touchUpInside)
        b.addAction(stop, for: .touchUpOutside)
        b.addAction(stop, for: .touchCancel)
        return b
    }

    private var toggleTitle: String {
        page == .digits ? "#+=" : "123"
    }

    private func togglePage() {
        page = (page == .digits) ? .symbols : .digits
        updatePageVisibility()
        for btn in toggleButtons {
            btn.setTitle(toggleTitle, for: .normal)
        }
    }

    private func updatePageVisibility() {
        digitsStack.isHidden = page != .digits
        symbolsStack.isHidden = page != .symbols
    }

    private func makeKey(
        _ title: String,
        style: KeyboardChrome.KeyFillStyle = .zhuyin,
        _ action: @escaping () -> Void
    ) -> ThemedKeyButton {
        let b = ThemedKeyButton()
        b.fillStyle = style
        b.setTitle(title, for: .normal)
        b.titleLabel?.adjustsFontSizeToFitWidth = true
        b.titleLabel?.minimumScaleFactor = 0.65
        let isMod = (style == .mode || style == .function)
        b.addAction(UIAction { [weak self, weak b] _ in
            KeyboardHaptics.keyTap()
            if isMod {
                KeyboardSounds.modifier()
            } else {
                KeyboardSounds.keyTap()
            }
            if let self, let b {
                let host = self.calloutContainer ?? self.window ?? self
                self.onKeyStrike?("sym-\(title)", b.convert(b.bounds, to: host), false)
            }
            action()
        }, for: .touchUpInside)
        allButtons.append(b)
        return b
    }
}

final class EmojiKeyboardView: UIView {
    var onInsert: ((String) -> Void)?
    var onMode: ((KeyboardMode) -> Void)?

    private let backButton = ThemedKeyButton()
    private let enButton = ThemedKeyButton()

    private let emojis: [String] = [
        // smileys
        "😀", "😃", "😄", "😁", "😆", "😅", "🤣", "😂",
        "🙂", "😉", "😊", "😇", "🥰", "😍", "🤩", "😘",
        "😗", "😚", "😙", "🥲", "😋", "😛", "😜", "🤪",
        "😝", "🤑", "🤗", "🤭", "🤫", "🤔", "🤐", "🤨",
        "😐", "😑", "😶", "😏", "😒", "🙄", "😬", "😮‍💨",
        "🤥", "😌", "😔", "😪", "🤤", "😴", "😷", "🤒",
        "🤕", "🤢", "🤮", "🥵", "🥶", "🥴", "😵", "🤯",
        "🤠", "🥳", "🥸", "😎", "🤓", "🧐", "😕", "😟",
        "🙁", "😮", "😯", "😲", "😳", "🥺", "😦", "😧",
        "😨", "😰", "😥", "😢", "😭", "😱", "😖", "😣",
        "😞", "😓", "😩", "😫", "🥱", "😤", "😡", "😠",
        // gestures / people
        "👍", "👎", "👌", "✌️", "🤞", "🤟", "🤘", "🤙",
        "👏", "🙌", "👐", "🤲", "🤝", "🙏", "💪", "🦾",
        "👋", "🤚", "🖐️", "✋", "🖖", "👈", "👉", "👆",
        "👇", "☝️", "🫵", "👀", "👁️", "💋", "💘", "💝",
        // hearts / symbols
        "❤️", "🧡", "💛", "💚", "💙", "💜", "🖤", "🤍",
        "💔", "❣️", "💕", "💞", "💓", "💗", "💖", "✨",
        "⭐", "🌟", "💫", "🔥", "💥", "💢", "💯", "✅",
        "❌", "❓", "❗", "💤", "🎉", "🎊", "🎈", "🎁",
        // food / daily
        "🍎", "🍊", "🍋", "🍌", "🍉", "🍇", "🍓", "🍑",
        "🍔", "🍟", "🍕", "🌭", "🍜", "🍣", "🍙", "🍰",
        "☕", "🍵", "🧋", "🍺", "🍻", "🥂", "🍷", "🥤",
        // nature / travel
        "☀️", "🌙", "⭐️", "☁️", "🌧️", "❄️", "🌈", "🌊",
        "🌸", "🌹", "🌻", "🍀", "🐶", "🐱", "🐼", "🦊",
        "🏠", "🚗", "✈️", "🚀", "⏰", "📱", "💻", "🎧",
    ]

    override init(frame: CGRect) {
        super.init(frame: frame)

        let bottom = UIStackView()
        bottom.axis = .horizontal
        bottom.spacing = KeyboardChrome.keySpacing
        bottom.distribution = .fillEqually
        bottom.translatesAutoresizingMaskIntoConstraints = false

        backButton.fillStyle = .mode
        backButton.setTitle("注音", for: .normal)
        backButton.addAction(UIAction { [weak self] _ in
            KeyboardHaptics.keyTap()
            KeyboardSounds.modifier()
            self?.onMode?(.zhuyin)
        }, for: .touchUpInside)

        enButton.fillStyle = .mode
        enButton.setTitle("EN", for: .normal)
        enButton.addAction(UIAction { [weak self] _ in
            KeyboardHaptics.keyTap()
            KeyboardSounds.modifier()
            self?.onMode?(.english)
        }, for: .touchUpInside)

        bottom.addArrangedSubview(backButton)
        bottom.addArrangedSubview(enButton)
        addSubview(bottom)

        let scroll = UIScrollView()
        scroll.translatesAutoresizingMaskIntoConstraints = false
        scroll.showsVerticalScrollIndicator = true
        addSubview(scroll)

        let grid = UIStackView()
        grid.axis = .vertical
        grid.spacing = 4
        grid.translatesAutoresizingMaskIntoConstraints = false
        scroll.addSubview(grid)

        let cols = 8
        for chunk in stride(from: 0, to: emojis.count, by: cols).map({ Array(emojis[$0..<min($0 + cols, emojis.count)]) }) {
            let row = UIStackView()
            row.axis = .horizontal
            row.distribution = .fillEqually
            row.spacing = 2
            for e in chunk {
                let b = UIButton(type: .system)
                b.setTitle(e, for: .normal)
                b.titleLabel?.font = .systemFont(ofSize: 26)
                b.addAction(UIAction { [weak self] _ in
                    KeyboardHaptics.keyTap()
                    KeyboardSounds.keyTap()
                    self?.onInsert?(e)
                }, for: .touchUpInside)
                row.addArrangedSubview(b)
            }
            while row.arrangedSubviews.count < cols {
                row.addArrangedSubview(UIView())
            }
            grid.addArrangedSubview(row)
            row.heightAnchor.constraint(equalToConstant: 40).isActive = true
        }

        NSLayoutConstraint.activate([
            bottom.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            bottom.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            bottom.bottomAnchor.constraint(equalTo: bottomAnchor, constant: -2),
            bottom.heightAnchor.constraint(equalToConstant: 36),

            scroll.topAnchor.constraint(equalTo: topAnchor, constant: 2),
            scroll.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 2),
            scroll.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -2),
            scroll.bottomAnchor.constraint(equalTo: bottom.topAnchor, constant: -4),

            grid.topAnchor.constraint(equalTo: scroll.contentLayoutGuide.topAnchor),
            grid.leadingAnchor.constraint(equalTo: scroll.contentLayoutGuide.leadingAnchor),
            grid.trailingAnchor.constraint(equalTo: scroll.contentLayoutGuide.trailingAnchor),
            grid.bottomAnchor.constraint(equalTo: scroll.contentLayoutGuide.bottomAnchor),
            grid.widthAnchor.constraint(equalTo: scroll.frameLayoutGuide.widthAnchor),
        ])

        applyTheme()
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        applyTheme()
    }

    required init?(coder: NSCoder) { fatalError() }

    func applyTheme() {
        let theme = KeyboardChrome.currentTheme
        let isY2K = theme == .y2kPixel
        backgroundColor = KeyboardChrome.background(for: traitCollection, theme: theme)
        let font = KeyboardChrome.keyFont(ofSize: isY2K ? 15 : 16, weight: .semibold, theme: theme)
        backButton.titleLabel?.font = font
        enButton.titleLabel?.font = font
        backButton.applyTheme(theme, traits: traitCollection)
        enButton.applyTheme(theme, traits: traitCollection)
    }
}
