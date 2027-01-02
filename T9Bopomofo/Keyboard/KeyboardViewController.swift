import UIKit

enum KeyboardMode: String, CaseIterable {
    case zhuyin
    case english
    case symbols
    case emoji
}

final class KeyboardViewController: UIInputViewController {
    private let engine = InputEngine()
    private var mode: KeyboardMode = .zhuyin

    private let candidateBar = CandidateBarView()
    private let keyboardContainer = UIView()
    private let catOverlay = ShaolinCatOverlayView()
    private let magicalOverlay = MagicalGirlOverlayView()
    private var heightConstraint: NSLayoutConstraint?
    private var candidateBarHeight: NSLayoutConstraint?
    private var candidatePanel: CandidatePanelView?
    private var candidatesExpanded = false

    // Cached keyboard views for reuse
    private var zhuyinKeyboard: ZhuyinKeyboardView?
    private var englishKeyboard: EnglishKeyboardView?
    private var symbolKeyboard: SymbolKeyboardView?
    private var emojiKeyboard: EmojiKeyboardView?
    private var appliedTheme: KeyboardTheme = AppSettings.shared.keyboardTheme
    private var appliedEffect: ActiveKeyEffect = AppSettings.shared.activeKeyEffect

    private let collapsedHeight: CGFloat = 268
    private let expandedHeight: CGFloat = 360

    override func viewDidLoad() {
        super.viewDidLoad()
        view.backgroundColor = KeyboardChrome.background(for: traitCollection)

        candidateBar.translatesAutoresizingMaskIntoConstraints = false
        keyboardContainer.translatesAutoresizingMaskIntoConstraints = false
        catOverlay.translatesAutoresizingMaskIntoConstraints = false
        magicalOverlay.translatesAutoresizingMaskIntoConstraints = false
        view.addSubview(candidateBar)
        view.addSubview(keyboardContainer)
        view.addSubview(catOverlay)
        view.addSubview(magicalOverlay)

        let barH = candidateBar.heightAnchor.constraint(equalToConstant: 40)
        candidateBarHeight = barH

        NSLayoutConstraint.activate([
            candidateBar.topAnchor.constraint(equalTo: view.topAnchor, constant: 2),
            candidateBar.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
            candidateBar.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
            barH,

            keyboardContainer.topAnchor.constraint(equalTo: candidateBar.bottomAnchor, constant: 2),
            keyboardContainer.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 3),
            keyboardContainer.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -3),
            keyboardContainer.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -2),

            catOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            catOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            catOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            catOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),

            magicalOverlay.topAnchor.constraint(equalTo: view.topAnchor),
            magicalOverlay.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            magicalOverlay.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            magicalOverlay.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        let hc = view.heightAnchor.constraint(equalToConstant: collapsedHeight)
        hc.priority = .required
        hc.isActive = true
        heightConstraint = hc

        candidateBar.onSelect = { [weak self] candidate in
            guard let self else { return }
            if self.mode == .english {
                self.acceptEnglishSuggestion(candidate)
                return
            }
            let text = self.engine.selectCandidate(candidate)
            self.textDocumentProxy.insertText(text)
            // Partial commits stay composing, so the space key keeps its tone-1 label.
            self.zhuyinKeyboard?.updateSpaceKey(isComposing: self.engine.isComposing)
            self.collapseCandidates()
            self.refreshPredictionsAfterCommit(inserted: text)
        }
        candidateBar.onToggleExpand = { [weak self] in
            self?.toggleCandidatesExpanded()
        }
        candidateBar.onDismissKeyboard = { [weak self] in
            self?.dismissKeyboard()
        }
        // Tap = next keyboard, long-press = keyboard list (system-provided behavior).
        candidateBar.globeButton.addTarget(self, action: #selector(handleInputModeList(from:with:)), for: .allTouchEvents)

        engine.onCandidatesChanged = { [weak self] in
            self?.reloadCandidates()
        }

        NotificationCenter.default.addObserver(
            forName: .t9SwitchEmoji,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.mode = .emoji
            self?.collapseCandidates()
            self?.renderKeyboard()
        }

        renderKeyboard()
        reloadCandidates()

        engine.prepare(bundle: Bundle(for: KeyboardViewController.self))
    }

    override func viewWillLayoutSubviews() {
        super.viewWillLayoutSubviews()
        candidateBar.globeButton.isHidden = !needsInputModeSwitchKey
    }

    override func traitCollectionDidChange(_ previousTraitCollection: UITraitCollection?) {
        super.traitCollectionDidChange(previousTraitCollection)
        view.backgroundColor = KeyboardChrome.background(for: traitCollection)
    }

    override func viewWillAppear(_ animated: Bool) {
        super.viewWillAppear(animated)
        AppSettings.shared.reloadFromDisk()
        applyThemeIfNeeded()
        syncEffectIfNeeded()
        KeyboardHaptics.prepare()
        if AppSettings.shared.hotwordsEnabled, hasFullAccess {
            Task.detached(priority: .utility) {
                _ = await HotwordsStore.shared.refreshIfNeeded(allowNetwork: true, force: false)
            }
        }
        if mode == .english {
            refreshEnglishSuggestions()
        } else if !engine.isComposing {
            refreshPredictionsFromDocument()
            let aiMode = AppSettings.shared.aiPredictionMode
            if aiMode == .auto || aiMode == .appleIntelligence {
                Task { await AppleFoundationPredictor.shared.prewarmIfAvailable() }
            }
        }
    }

    private func applyThemeIfNeeded(force: Bool = false) {
        let theme = AppSettings.shared.keyboardTheme
        guard force || theme != appliedTheme else { return }
        appliedTheme = theme
        view.backgroundColor = KeyboardChrome.background(for: traitCollection, theme: theme)
        candidateBar.applyChrome()
        candidatePanel?.applyChrome()
        zhuyinKeyboard?.applyTheme()
        englishKeyboard?.applyTheme()
        symbolKeyboard?.applyTheme()
        emojiKeyboard?.applyTheme()
        syncEffectIfNeeded(force: true)
        if mode == .english {
            refreshEnglishSuggestions()
        } else {
            reloadCandidates()
        }
    }

    private func syncEffectIfNeeded(force: Bool = false) {
        let effect = AppSettings.shared.activeKeyEffect
        guard force || effect != appliedEffect else { return }
        appliedEffect = effect
        catOverlay.syncEffectIfNeeded()
        magicalOverlay.syncEffectIfNeeded()
    }

    private func dismissEffects(animated: Bool) {
        catOverlay.dismissAll(animated: animated)
        magicalOverlay.dismissAll(animated: animated)
    }

    private func triggerKeyStrike(keyID: String, frame: CGRect, isRepeat: Bool) {
        switch AppSettings.shared.activeKeyEffect {
        case .shaolinClassic, .shaolinY2KFairy:
            view.bringSubviewToFront(catOverlay)
            catOverlay.triggerStrike(keyID: keyID, keyFrame: frame, isRepeat: isRepeat)
        case .magicalGirl:
            view.bringSubviewToFront(magicalOverlay)
            magicalOverlay.triggerStrike(keyID: keyID, keyFrame: frame, isRepeat: isRepeat)
        case .off:
            dismissEffects(animated: false)
        }
    }

    private func beginCalloutEffect(optionFrame: CGRect, calloutFrame: CGRect) {
        switch AppSettings.shared.activeKeyEffect {
        case .shaolinClassic, .shaolinY2KFairy:
            view.bringSubviewToFront(catOverlay)
            catOverlay.beginCallout(optionFrame: optionFrame, calloutFrame: calloutFrame)
        case .magicalGirl:
            view.bringSubviewToFront(magicalOverlay)
            magicalOverlay.beginCallout(optionFrame: optionFrame, calloutFrame: calloutFrame)
        case .off:
            dismissEffects(animated: false)
        }
    }

    private func moveCalloutEffect(optionFrame: CGRect, calloutFrame: CGRect) {
        switch AppSettings.shared.activeKeyEffect {
        case .shaolinClassic, .shaolinY2KFairy:
            catOverlay.moveCallout(optionFrame: optionFrame, calloutFrame: calloutFrame)
        case .magicalGirl:
            magicalOverlay.moveCallout(optionFrame: optionFrame, calloutFrame: calloutFrame)
        case .off:
            break
        }
    }

    private func commitCalloutEffect(optionFrame: CGRect) {
        switch AppSettings.shared.activeKeyEffect {
        case .shaolinClassic, .shaolinY2KFairy:
            catOverlay.commitCallout(optionFrame: optionFrame)
        case .magicalGirl:
            magicalOverlay.commitCallout(optionFrame: optionFrame)
        case .off:
            break
        }
    }

    private func cancelCalloutEffect() {
        catOverlay.cancelCallout()
        magicalOverlay.cancelCallout()
    }

    override func viewWillDisappear(_ animated: Bool) {
        super.viewWillDisappear(animated)
        dismissEffects(animated: false)
        engine.flushUserLexicon()
    }

    // MARK: - English spelling suggestions (UITextChecker, opt-in via candidate bar tap)

    private static let textChecker = UITextChecker()

    private static func trailingWord(in text: String) -> String {
        String(text.reversed().prefix { $0.isLetter && $0.isASCII }.reversed())
    }

    private func refreshEnglishSuggestions() {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let word = Self.trailingWord(in: before)
        guard word.count >= 2 else {
            candidateBar.setCandidates([], preedit: "")
            return
        }
        let range = NSRange(location: 0, length: word.utf16.count)
        guard Self.textChecker.rangeOfMisspelledWord(in: word, range: range, startingAt: 0, wrap: false, language: "en_US").location != NSNotFound else {
            candidateBar.setCandidates([], preedit: "")
            return
        }
        let guesses = Self.textChecker.guesses(forWordRange: range, in: word, language: "en_US") ?? []
        let candidates = guesses.prefix(5).enumerated().map { idx, g in
            Candidate(id: "spell-\(idx)-\(g)", text: g, reading: "", score: Double(100 - idx), source: .prediction)
        }
        candidateBar.setCandidates(candidates, preedit: "")
    }

    private func acceptEnglishSuggestion(_ candidate: Candidate) {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let word = Self.trailingWord(in: before)
        guard !word.isEmpty else { return }
        for _ in 0..<word.count {
            textDocumentProxy.deleteBackward()
        }
        var replacement = candidate.text
        if let first = word.first, first.isUppercase {
            replacement = replacement.prefix(1).uppercased() + replacement.dropFirst()
        }
        textDocumentProxy.insertText(replacement + " ")
        candidateBar.setCandidates([], preedit: "")
    }

    private func reloadCandidates() {
        // Keep the top horizontal bar capped at 12 pills even when the engine holds up to 240
        // candidates for the expanded panel, preventing huge horizontal stack allocations.
        let barItems = candidatesExpanded ? Array(engine.candidates.prefix(12)) : engine.candidates
        candidateBar.setCandidates(
            barItems,
            preedit: engine.preeditDisplay,
            preeditCommitted: engine.preeditCommitted,
            status: engine.isComposing ? "" : engine.predictionStatus
        )
        if candidatesExpanded {
            candidatePanel?.setCandidates(engine.candidates)
        }
    }

    /// After committing text, ask AI/LLM using document tail while preserving `lastCommitted`
    /// as the exact committed word for bigram learning and local predictions.
    private func refreshPredictionsAfterCommit(inserted: String) {
        guard !inserted.isEmpty, !engine.isComposing else { return reloadCandidates() }
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let context = before.isEmpty ? inserted : before
        engine.requestNextWordPredictions(context: context, lastWord: inserted, hasNetworkAccess: hasFullAccess)
        reloadCandidates()
    }

    private func refreshPredictionsFromDocument() {
        let before = textDocumentProxy.documentContextBeforeInput ?? ""
        let tail = before.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !tail.isEmpty else {
            reloadCandidates()
            return
        }
        // Only auto-trigger when the tail looks like CJK (avoid English spam).
        let hasCJK = tail.unicodeScalars.contains { s in
            (0x4E00...0x9FFF).contains(s.value) || (0x3400...0x4DBF).contains(s.value)
        }
        guard hasCJK else {
            reloadCandidates()
            return
        }
        engine.requestNextWordPredictions(context: tail, hasNetworkAccess: hasFullAccess)
        reloadCandidates()
    }

    private func toggleCandidatesExpanded() {
        if candidatesExpanded {
            collapseCandidates()
        } else {
            expandCandidates()
        }
    }

    private func expandCandidates() {
        candidatesExpanded = true
        candidateBar.setExpanded(true)

        let panel: CandidatePanelView
        if let existing = candidatePanel {
            panel = existing
        } else {
            let p = CandidatePanelView()
            p.translatesAutoresizingMaskIntoConstraints = false
            view.addSubview(p)
            NSLayoutConstraint.activate([
                p.topAnchor.constraint(equalTo: candidateBar.bottomAnchor, constant: 2),
                p.leadingAnchor.constraint(equalTo: view.leadingAnchor, constant: 4),
                p.trailingAnchor.constraint(equalTo: view.trailingAnchor, constant: -4),
                p.bottomAnchor.constraint(equalTo: view.bottomAnchor, constant: -4),
            ])
            p.onSelect = { [weak self] candidate in
                guard let self else { return }
                let text = self.engine.selectCandidate(candidate)
                self.textDocumentProxy.insertText(text)
                self.zhuyinKeyboard?.updateSpaceKey(isComposing: self.engine.isComposing)
                self.collapseCandidates()
                self.refreshPredictionsAfterCommit(inserted: text)
            }
            candidatePanel = p
            panel = p
        }

        dismissEffects(animated: false)
        panel.isHidden = false
        keyboardContainer.isHidden = true
        heightConstraint?.constant = expandedHeight
        // setCandidateLimit triggers engine.onCandidatesChanged -> reloadCandidates(),
        // which updates both candidateBar (top 12) and candidatePanel (up to 240).
        engine.setCandidateLimit(240)
    }

    private func collapseCandidates() {
        let wasExpanded = candidatesExpanded
        candidatesExpanded = false
        candidateBar.setExpanded(false)
        candidatePanel?.isHidden = true
        keyboardContainer.isHidden = false
        heightConstraint?.constant = collapsedHeight
        // Called on every commit; only a real collapse needs the candidates recomputed at 12.
        if wasExpanded {
            engine.setCandidateLimit(12)
        } else {
            reloadCandidates()
        }
    }

    private func renderKeyboard() {
        dismissEffects(animated: false)
        // Hide all cached keyboards first
        zhuyinKeyboard?.isHidden = true
        englishKeyboard?.isHidden = true
        symbolKeyboard?.isHidden = true
        emojiKeyboard?.isHidden = true

        switch mode {
        case .zhuyin:
            if zhuyinKeyboard == nil {
                let grid = ZhuyinKeyboardView()
                grid.translatesAutoresizingMaskIntoConstraints = false
                grid.calloutContainer = view
                keyboardContainer.addSubview(grid)
                NSLayoutConstraint.activate([
                    grid.topAnchor.constraint(equalTo: keyboardContainer.topAnchor),
                    grid.leadingAnchor.constraint(equalTo: keyboardContainer.leadingAnchor),
                    grid.trailingAnchor.constraint(equalTo: keyboardContainer.trailingAnchor),
                    grid.bottomAnchor.constraint(equalTo: keyboardContainer.bottomAnchor),
                ])
                grid.onAction = { [weak self] action in
                    self?.handleZhuyin(action)
                }
                grid.onMode = { [weak self] in
                    self?.mode = .english
                    self?.collapseCandidates()
                    self?.renderKeyboard()
                }
                grid.onKeyStrike = { [weak self] keyID, frame, isRepeat in
                    self?.triggerKeyStrike(keyID: keyID, frame: frame, isRepeat: isRepeat)
                }
                grid.onCalloutVisualBegin = { [weak self] optFrame, calloutFrame in
                    self?.beginCalloutEffect(optionFrame: optFrame, calloutFrame: calloutFrame)
                }
                grid.onCalloutVisualMove = { [weak self] optFrame, calloutFrame in
                    self?.moveCalloutEffect(optionFrame: optFrame, calloutFrame: calloutFrame)
                }
                grid.onCalloutVisualCommit = { [weak self] optFrame in
                    self?.commitCalloutEffect(optionFrame: optFrame)
                }
                grid.onCalloutVisualCancel = { [weak self] in
                    self?.cancelCalloutEffect()
                }
                zhuyinKeyboard = grid
            }
            zhuyinKeyboard?.isHidden = false
        case .english:
            if englishKeyboard == nil {
                let en = EnglishKeyboardView()
                en.translatesAutoresizingMaskIntoConstraints = false
                en.calloutContainer = view
                keyboardContainer.addSubview(en)
                pin(en)
                en.onInsert = { [weak self] s in
                    guard let self else { return }
                    self.textDocumentProxy.insertText(s)
                    // ponytail: skip engine/reload in EN mode - direct insert faster
                    self.refreshEnglishSuggestions()
                }
                en.onBackspace = { [weak self] in
                    guard let self else { return }
                    self.textDocumentProxy.deleteBackward()
                    self.refreshEnglishSuggestions()
                }
                en.onMode = { [weak self] m in
                    self?.candidateBar.setCandidates([], preedit: "")
                    self?.mode = m
                    self?.renderKeyboard()
                }
                en.onKeyStrike = { [weak self] keyID, frame, isRepeat in
                    self?.triggerKeyStrike(keyID: keyID, frame: frame, isRepeat: isRepeat)
                }
                en.onCalloutVisualBegin = { [weak self] optFrame, calloutFrame in
                    self?.beginCalloutEffect(optionFrame: optFrame, calloutFrame: calloutFrame)
                }
                en.onCalloutVisualMove = { [weak self] optFrame, calloutFrame in
                    self?.moveCalloutEffect(optionFrame: optFrame, calloutFrame: calloutFrame)
                }
                en.onCalloutVisualCommit = { [weak self] optFrame in
                    self?.commitCalloutEffect(optionFrame: optFrame)
                }
                en.onCalloutVisualCancel = { [weak self] in
                    self?.cancelCalloutEffect()
                }
                englishKeyboard = en
            }
            englishKeyboard?.isHidden = false
            refreshEnglishSuggestions()
        case .symbols:
            if symbolKeyboard == nil {
                let sym = SymbolKeyboardView()
                sym.translatesAutoresizingMaskIntoConstraints = false
                sym.calloutContainer = view
                keyboardContainer.addSubview(sym)
                pin(sym)
                sym.onInsert = { [weak self] s in
                    guard let self else { return }
                    let out = self.engine.handleSymbol(s)
                    self.textDocumentProxy.insertText(out)
                    self.reloadCandidates()
                }
                sym.onBackspace = { [weak self] in self?.textDocumentProxy.deleteBackward() }
                sym.onMode = { [weak self] m in
                    self?.mode = m
                    self?.renderKeyboard()
                }
                sym.onKeyStrike = { [weak self] keyID, frame, isRepeat in
                    self?.triggerKeyStrike(keyID: keyID, frame: frame, isRepeat: isRepeat)
                }
                symbolKeyboard = sym
            }
            symbolKeyboard?.isHidden = false
        case .emoji:
            if emojiKeyboard == nil {
                let em = EmojiKeyboardView()
                em.translatesAutoresizingMaskIntoConstraints = false
                keyboardContainer.addSubview(em)
                pin(em)
                em.onInsert = { [weak self] s in
                    guard let self else { return }
                    _ = self.engine.insertPassthroughAndClear("")
                    self.textDocumentProxy.insertText(s)
                    self.reloadCandidates()
                }
                em.onMode = { [weak self] m in
                    self?.mode = m
                    self?.renderKeyboard()
                }
                emojiKeyboard = em
            }
            emojiKeyboard?.isHidden = false
        }
    }

    private func pin(_ child: UIView) {
        NSLayoutConstraint.activate([
            child.topAnchor.constraint(equalTo: keyboardContainer.topAnchor),
            child.leadingAnchor.constraint(equalTo: keyboardContainer.leadingAnchor),
            child.trailingAnchor.constraint(equalTo: keyboardContainer.trailingAnchor),
            child.bottomAnchor.constraint(equalTo: keyboardContainer.bottomAnchor),
        ])
    }

    private func handleZhuyin(_ action: ZhuyinPhoneLayout.KeyAction) {
        switch action {
        case .t9(let ch):
            engine.tapT9Key(ch)
        case .tone(let ch):
            engine.tapTone(ch)
        case .toneNeutral:
            engine.tapTone("˙")
        case .exact(let token, let label):
            engine.tapExactToken(token, zhuyin: label.first ?? token)
        case .backspace:
            if !engine.isComposing {
                textDocumentProxy.deleteBackward()
            } else if let uncommitted = engine.backspace() {
                // Backspace un-committed a partial selection: its text is already in the
                // document, so delete those characters; the buffer slice was restored.
                uncommitted.forEach { _ in textDocumentProxy.deleteBackward() }
            }
        case .numberPad:
            mode = .symbols
            collapseCandidates()
            renderKeyboard()
            return
        case .symbol(let s):
            let out = engine.handleSymbol(s)
            textDocumentProxy.insertText(out)
            reloadCandidates()
        case .space:
            // ponytail: space = tone1 when composing, else space
            if engine.isComposing {
                engine.tapTone("q")
            } else {
                let out = engine.handleSpace()
                textDocumentProxy.insertText(out)
                reloadCandidates()
            }
        case .enter:
            let out = engine.handleReturn()
            textDocumentProxy.insertText(out)
            reloadCandidates()
        case .switchEnglish:
            mode = .english
            collapseCandidates()
            renderKeyboard()
            return
        case .switchEmoji:
            mode = .emoji
            collapseCandidates()
            renderKeyboard()
            return
        }
        // ponytail: update space key label dynamically
        zhuyinKeyboard?.updateSpaceKey(isComposing: engine.isComposing)
        // The engine's onCandidatesChanged already reloaded for every path that changes candidates
        // (t9/tone/exact/backspace/space-while-composing); symbol/space/enter reload above.
    }
}
