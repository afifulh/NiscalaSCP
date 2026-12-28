import AppKit
import MacSCPCore
import SwiftUI

struct NativeTerminalView: NSViewRepresentable {
    let session: EmbeddedTerminalSession
    let sessionVersion: Int
    var fontSize: CGFloat = 12.5
    var useControlHBackspace: Bool = false
    var autoFocus: Bool = false

    func makeCoordinator() -> Coordinator {
        Coordinator(session: session)
    }

    func makeNSView(context: Context) -> NSScrollView {
        let scrollView = NSScrollView()
        scrollView.appearance = NSAppearance(named: .darkAqua)
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = MaterialTheme.terminalBackgroundNS

        let textView = TerminalNSTextView()
        textView.delegate = context.coordinator
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.textContainer?.containerSize = NSSize(width: scrollView.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
        textView.textContainer?.widthTracksTextView = true

        scrollView.documentView = textView
        context.coordinator.textView = textView
        textView.setTerminalFontSize(fontSize)
        textView.useControlHBackspace = useControlHBackspace
        context.coordinator.bind(to: session, version: sessionVersion)
        if autoFocus {
            DispatchQueue.main.async { [weak textView] in
                textView?.window?.makeFirstResponder(textView)
                textView?.refreshGridSize()
            }
        }
        return scrollView
    }

    func updateNSView(_ nsView: NSScrollView, context: Context) {
        if let tv = context.coordinator.textView {
            tv.setTerminalFontSize(fontSize)
            tv.useControlHBackspace = useControlHBackspace
        }
        let sessionChanged = context.coordinator.currentSessionID != session.id || context.coordinator.lastSessionVersion != sessionVersion
        if sessionChanged {
            context.coordinator.bind(to: session, version: sessionVersion)
        }
        if autoFocus && sessionChanged, let tv = context.coordinator.textView {
            DispatchQueue.main.async { [weak tv] in
                tv?.window?.makeFirstResponder(tv)
                tv?.refreshGridSize()
            }
        }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        weak var currentSession: EmbeddedTerminalSession?
        var currentSessionID: UUID?
        weak var textView: TerminalNSTextView?
        var lastSessionVersion: Int = -1

        init(session: EmbeddedTerminalSession) {
            self.currentSession = session
        }

        func bind(to session: EmbeddedTerminalSession, version: Int) {
            // Detach previous tab's session callback
            if let prev = currentSession, prev.id != session.id {
                prev.onReceiveBytes = nil
            }
            currentSession = session
            currentSessionID = session.id
            lastSessionVersion = version

            textView?.onSendData = { [weak session] data in
                session?.sendData(data)
            }
            textView?.onResizeGrid = { [weak session] rows, cols in
                session?.resize(rows: rows, cols: cols)
            }

            textView?.resetScreen()
            let snapshot = session.snapshotTranscript()
            if !snapshot.isEmpty {
                textView?.processPTYBytes(snapshot)
            }

            session.onReceiveBytes = { [weak self] data in
                self?.textView?.processPTYBytes(data)
            }
        }
    }
}

final class TerminalNSTextView: NSTextView {
    var onSendData: ((Data) -> Void)?
    var onResizeGrid: ((UInt16, UInt16) -> Void)?
    var useControlHBackspace: Bool = false

    private var currentFontSize: CGFloat = 12.5
    private var baseFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .regular)
    private var boldFont = NSFont.monospacedSystemFont(ofSize: 12.5, weight: .bold)

    func setTerminalFontSize(_ size: CGFloat) {
        guard abs(size - currentFontSize) > 0.1 else { return }
        currentFontSize = size
        baseFont = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        boldFont = NSFont.monospacedSystemFont(ofSize: size, weight: .bold)
        self.font = baseFont
        if let storage = textStorage, storage.length > 0 {
            storage.beginEditing()
            storage.addAttribute(.font, value: baseFont, range: NSRange(location: 0, length: storage.length))
            storage.endEditing()
        }
    }

    private var currentForeground: NSColor = MaterialTheme.terminalForegroundNS
    private var currentBackground: NSColor? = nil
    private var isBold = false
    private var lineStartLocation: Int = 0
    private var cursorLocation: Int = 0
    private var escapeBuffer = Data()
    private var pendingUTF8: [UInt8] = []
    private var inEscape = false
    private var inOSC = false
    private var isCursorVisible = true

    // Visible blinking terminal cursor
    private var isTerminalFocused = false
    private var cursorBlinkOn = true
    private var blinkTimer: Timer?

    // 2D VT100 Alternate Screen Buffer (vim, nano, htop, less)
    private var isAlternateScreen = false
    private var altScreen = VT100ScreenBuffer(rows: 24, cols: 120)
    private var savedNormalTranscript: NSAttributedString?
    private var savedNormalCursorLocation: Int = 0
    private var savedNormalLineStart: Int = 0

    override init(frame frameRect: NSRect, textContainer container: NSTextContainer?) {
        super.init(frame: frameRect, textContainer: container)
        configureAppearance()
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        configureAppearance()
    }

    convenience init() {
        let textStorage = NSTextStorage()
        let layoutManager = NSLayoutManager()
        textStorage.addLayoutManager(layoutManager)
        let container = NSTextContainer(size: NSSize(width: 800, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layoutManager.addTextContainer(container)
        self.init(frame: .zero, textContainer: container)
    }

    private func configureAppearance() {
        appearance = NSAppearance(named: .darkAqua)
        isEditable = false
        isSelectable = true
        isRichText = true
        allowsUndo = false
        usesFindBar = true
        backgroundColor = MaterialTheme.terminalBackgroundNS
        insertionPointColor = NSColor(srgbRed: 0.54, green: 0.71, blue: 0.98, alpha: 1.0)
        textContainerInset = NSSize(width: 10, height: 8)
        font = baseFont
    }

    override var acceptsFirstResponder: Bool { true }

    override func becomeFirstResponder() -> Bool {
        let ok = super.becomeFirstResponder()
        if ok {
            isTerminalFocused = true
            cursorBlinkOn = true
            startBlinkTimer()
            needsDisplay = true
        }
        return ok
    }

    override func resignFirstResponder() -> Bool {
        let ok = super.resignFirstResponder()
        if ok {
            isTerminalFocused = false
            stopBlinkTimer()
            needsDisplay = true
        }
        return ok
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if window == nil {
            stopBlinkTimer()
        }
    }

    private func startBlinkTimer() {
        stopBlinkTimer()
        blinkTimer = Timer.scheduledTimer(withTimeInterval: 0.53, repeats: true) { [weak self] _ in
            Task { @MainActor in
                guard let self else { return }
                self.cursorBlinkOn.toggle()
                self.needsDisplay = true
            }
        }
    }

    private func stopBlinkTimer() {
        blinkTimer?.invalidate()
        blinkTimer = nil
    }

    private func resetCursorBlink() {
        cursorBlinkOn = true
        if isTerminalFocused {
            startBlinkTimer()
        }
        needsDisplay = true
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        drawTerminalCursor()
    }

    private func drawTerminalCursor() {
        guard let lm = layoutManager, let tc = textContainer, let storage = textStorage else { return }
        let origin = textContainerOrigin
        let charWidth = ("M" as NSString).size(withAttributes: [.font: baseFont]).width
        let lineHeight = ceil(baseFont.ascender - baseFont.descender + baseFont.leading)

        var cursorRect: NSRect
        let clampedLoc = max(0, min(cursorLocation, storage.length))

        if storage.length == 0 {
            cursorRect = NSRect(x: origin.x, y: origin.y, width: charWidth, height: lineHeight)
        } else if clampedLoc < storage.length {
            let glyphIndex = lm.glyphIndexForCharacter(at: clampedLoc)
            var rect = lm.boundingRect(forGlyphRange: NSRange(location: glyphIndex, length: 1), in: tc)
            if rect.width < 2 { rect.size.width = charWidth }
            if rect.height < 2 { rect.size.height = lineHeight }
            cursorRect = rect.offsetBy(dx: origin.x, dy: origin.y)
        } else {
            let lastChar = (storage.string as NSString).character(at: storage.length - 1)
            if lastChar == 0x0A { // trailing newline
                let extra = lm.extraLineFragmentRect
                cursorRect = NSRect(
                    x: origin.x + extra.minX,
                    y: origin.y + extra.minY,
                    width: charWidth,
                    height: extra.height > 2 ? extra.height : lineHeight
                )
            } else {
                let lastGlyph = lm.glyphIndexForCharacter(at: storage.length - 1)
                let rect = lm.boundingRect(forGlyphRange: NSRange(location: lastGlyph, length: 1), in: tc)
                cursorRect = NSRect(
                    x: origin.x + rect.maxX,
                    y: origin.y + rect.minY,
                    width: charWidth,
                    height: rect.height > 2 ? rect.height : lineHeight
                )
            }
        }

        let cursorColor = NSColor(srgbRed: 0.54, green: 0.71, blue: 0.98, alpha: 0.85)
        if !isCursorVisible { return }
        if isTerminalFocused {
            if cursorBlinkOn {
                cursorColor.setFill()
                NSBezierPath(roundedRect: cursorRect, xRadius: 1.5, yRadius: 1.5).fill()
            }
        } else {
            cursorColor.withAlphaComponent(0.6).setStroke()
            let path = NSBezierPath(roundedRect: cursorRect.insetBy(dx: 0.5, dy: 0.5), xRadius: 1.5, yRadius: 1.5)
            path.lineWidth = 1.0
            path.stroke()
        }
    }

    override func mouseDown(with event: NSEvent) {
        window?.makeFirstResponder(self)
        super.mouseDown(with: event)
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        reportGridSize()
    }

    func refreshGridSize() {
        reportGridSize()
    }

    private func reportGridSize() {
        guard let scroll = enclosingScrollView else { return }
        let visible = scroll.contentSize
        let charWidth = ("M" as NSString).size(withAttributes: [.font: baseFont]).width
        let lineHeight = baseFont.ascender - baseFont.descender + baseFont.leading + 2
        guard charWidth > 0, lineHeight > 0 else { return }
        let cols = UInt16(max(20, Int((visible.width - 16) / charWidth)))
        let rows = UInt16(max(4, Int((visible.height - 12) / lineHeight)))
        altScreen.resize(rows: Int(rows), cols: Int(cols))
        onResizeGrid?(rows, cols)
    }

    // Intercept Cmd+C, Cmd+V, Cmd+K, and Ctrl+<key> before AppKit menu shortcuts swallow them
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard window?.firstResponder === self else {
            return super.performKeyEquivalent(with: event)
        }

        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if mods == .command {
            if let chars = event.charactersIgnoringModifiers?.lowercased() {
                switch chars {
                case "c":
                    if selectedRange().length > 0 {
                        copy(self)
                        return true
                    }
                    return false
                case "v":
                    if let pasted = NSPasteboard.general.string(forType: .string) {
                        onSendData?(Data(pasted.utf8))
                        return true
                    }
                case "k":
                    resetScreen()
                    return true
                case "a":
                    selectAll(self)
                    return true
                default:
                    break
                }
            }
        }

        if mods.contains(.control), let raw = event.charactersIgnoringModifiers?.lowercased(), let scalar = raw.unicodeScalars.first {
            if scalar.value >= 97 && scalar.value <= 122 { // Ctrl+A .. Ctrl+Z (Ctrl+C = 0x03)
                let ctrlByte = UInt8(scalar.value - 96)
                onSendData?(Data([ctrlByte]))
                return true
            }
        }

        return super.performKeyEquivalent(with: event)
    }

    override func keyDown(with event: NSEvent) {
        resetCursorBlink()
        let mods = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        // Control keys (Ctrl+C = 0x03, Ctrl+D = 0x04, Ctrl+Z = 0x1A, Ctrl+L = 0x0C, etc.)
        if mods.contains(.control) {
            if let chars = event.charactersIgnoringModifiers?.lowercased(), let scalar = chars.unicodeScalars.first {
                if scalar.value >= 97 && scalar.value <= 122 {
                    let ctrlByte = UInt8(scalar.value - 96)
                    onSendData?(Data([ctrlByte]))
                    return
                }
                if chars == "[" {
                    onSendData?(Data([0x1B]))
                    return
                }
                if chars == "\\" {
                    onSendData?(Data([0x1C]))
                    return
                }
            }
        }

        switch event.keyCode {
        case 36, 76: // Return / Enter
            onSendData?(Data([0x0D]))
        case 51: // Backspace (^H for network switches, ^? for POSIX shells)
            onSendData?(Data([useControlHBackspace ? 0x08 : 0x7F]))
        case 117: // Forward Delete
            onSendData?(Data("\u{1B}[3~".utf8))
        case 48: // Tab
            onSendData?(Data([0x09]))
        case 53: // Escape
            onSendData?(Data([0x1B]))
        case 126: // Up Arrow
            onSendData?(Data("\u{1B}[A".utf8))
        case 125: // Down Arrow
            onSendData?(Data("\u{1B}[B".utf8))
        case 123: // Left Arrow
            onSendData?(Data("\u{1B}[D".utf8))
        case 124: // Right Arrow
            onSendData?(Data("\u{1B}[C".utf8))
        case 115: // Home
            onSendData?(Data("\u{1B}[H".utf8))
        case 119: // End
            onSendData?(Data("\u{1B}[F".utf8))
        default:
            if let chars = event.characters, !chars.isEmpty {
                onSendData?(Data(chars.utf8))
            }
        }
    }

    // MARK: - PTY Output Rendering (ANSI SGR + Basic Cursor/Line Editing)

    func resetScreen() {
        textStorage?.setAttributedString(NSAttributedString(string: ""))
        lineStartLocation = 0
        cursorLocation = 0
        currentForeground = MaterialTheme.terminalForegroundNS
        currentBackground = nil
        isBold = false
        inEscape = false
        inOSC = false
        isCursorVisible = true
        pendingUTF8.removeAll()
        isAlternateScreen = false
        savedNormalTranscript = nil
        altScreen.clearAll()
        escapeBuffer.removeAll()
    }

    func processPTYBytes(_ data: Data) {
        guard let storage = textStorage else { return }
        storage.beginEditing()

        var plainBuffer: [UInt8] = []

        func flushPlain() {
            guard !plainBuffer.isEmpty else { return }
            var combined = pendingUTF8
            combined.append(contentsOf: plainBuffer)
            plainBuffer.removeAll(keepingCapacity: true)
            pendingUTF8.removeAll(keepingCapacity: true)

            // Hold back any trailing incomplete UTF-8 sequence so multi-byte box-drawing/Unicode
            // glyphs never turn into U+FFFD replacement characters across PTY read chunks.
            var validEnd = combined.count
            if !combined.isEmpty {
                var back = 1
                while back <= min(3, combined.count) {
                    let b = combined[combined.count - back]
                    if (b & 0xC0) == 0x80 {
                        back += 1
                    } else {
                        let expectedLen: Int
                        if (b & 0xE0) == 0xC0 { expectedLen = 2 }
                        else if (b & 0xF0) == 0xE0 { expectedLen = 3 }
                        else if (b & 0xF8) == 0xF0 { expectedLen = 4 }
                        else { expectedLen = 1 }
                        if back < expectedLen {
                            validEnd = combined.count - back
                        }
                        break
                    }
                }
            }

            if validEnd < combined.count {
                pendingUTF8 = Array(combined[validEnd..<combined.count])
            }
            if validEnd > 0 {
                let text = String(decoding: combined[0..<validEnd], as: UTF8.self)
                if isAlternateScreen {
                    for ch in text { altScreen.putCharacter(ch) }
                } else {
                    insertOrOverwrite(text, in: storage)
                }
            }
        }

        for byte in data {
            if inOSC {
                if byte == 0x07 { // BEL ends OSC
                    inOSC = false
                    escapeBuffer.removeAll(keepingCapacity: true)
                } else if byte == 0x5C, escapeBuffer.last == 0x1B { // ST (ESC \)
                    inOSC = false
                    escapeBuffer.removeAll(keepingCapacity: true)
                } else {
                    escapeBuffer.append(byte)
                    if escapeBuffer.count > 256 {
                        inOSC = false
                        escapeBuffer.removeAll(keepingCapacity: true)
                    }
                }
                continue
            }

            if inEscape {
                escapeBuffer.append(byte)
                if escapeBuffer.count == 1 {
                    if byte == 0x5D { // ']' -> OSC sequence
                        inEscape = false
                        inOSC = true
                        escapeBuffer.removeAll(keepingCapacity: true)
                    } else if byte == 0x5B { // '[' -> CSI sequence, keep collecting
                        continue
                    } else if byte == 0x45 || byte == 0x44 { // 'E' (NEL) or 'D' (IND) -> newline (used by HPE/Aruba switches)
                        inEscape = false
                        escapeBuffer.removeAll(keepingCapacity: true)
                        if isAlternateScreen {
                            altScreen.newLine()
                        } else {
                            cursorLocation = storage.length
                            appendAttributed("\n", in: storage)
                            lineStartLocation = storage.length
                            cursorLocation = storage.length
                        }
                    } else {
                        // Other 2-byte ESC sequence, ignore
                        inEscape = false
                        escapeBuffer.removeAll(keepingCapacity: true)
                    }
                } else {
                    // CSI final byte is in 0x40...0x7E
                    if byte >= 0x40 && byte <= 0x7E {
                        let seq = String(decoding: escapeBuffer, as: UTF8.self)
                        inEscape = false
                        escapeBuffer.removeAll(keepingCapacity: true)
                        handleCSI(seq, in: storage)
                    } else if escapeBuffer.count > 64 {
                        inEscape = false
                        escapeBuffer.removeAll(keepingCapacity: true)
                    }
                }
                continue
            }

            switch byte {
            case 0x1B: // ESC
                flushPlain()
                inEscape = true
                escapeBuffer.removeAll(keepingCapacity: true)
            case 0x07: // BEL
                flushPlain()
            case 0x08: // BS (Backspace)
                flushPlain()
                if isAlternateScreen {
                    altScreen.backspace()
                } else if cursorLocation > lineStartLocation {
                    cursorLocation -= 1
                }
            case 0x0D: // CR (Carriage Return)
                flushPlain()
                if isAlternateScreen {
                    altScreen.carriageReturn()
                } else {
                    cursorLocation = lineStartLocation
                }
            case 0x0A: // LF (Newline)
                flushPlain()
                if isAlternateScreen {
                    altScreen.newLine()
                } else {
                    cursorLocation = storage.length
                    appendAttributed("\n", in: storage)
                    lineStartLocation = storage.length
                    cursorLocation = storage.length
                }
            default:
                plainBuffer.append(byte)
            }
        }

        flushPlain()

        if isAlternateScreen {
            let rendered = altScreen.renderPlainText()
            storage.setAttributedString(makeAttributed(rendered))
            cursorLocation = min(altScreen.linearCursorOffset, storage.length)
            lineStartLocation = 0
        } else {
            // Cap scrollback to keep memory & rendering fast
            let maxLen = 80_000
            if storage.length > maxLen {
                let trim = storage.length - maxLen
                storage.deleteCharacters(in: NSRange(location: 0, length: trim))
                lineStartLocation = max(0, lineStartLocation - trim)
                cursorLocation = max(0, cursorLocation - trim)
            }
        }

        storage.endEditing()
        if !isAlternateScreen {
            scrollToEndOfDocument(nil)
        }
        resetCursorBlink()
    }

    private func insertOrOverwrite(_ text: String, in storage: NSTextStorage) {
        let attr = makeAttributed(text)
        let len = attr.length
        let lineEnd = endOfCurrentLine(in: storage)
        if cursorLocation < lineEnd {
            let available = lineEnd - cursorLocation
            let replaceLen = min(available, len)
            storage.replaceCharacters(in: NSRange(location: cursorLocation, length: replaceLen), with: attr)
            cursorLocation += len
        } else {
            // Insert before trailing '\n' so we never overwrite or merge lines
            storage.replaceCharacters(in: NSRange(location: min(cursorLocation, storage.length), length: 0), with: attr)
            cursorLocation += len
        }
    }

    private func appendAttributed(_ text: String, in storage: NSTextStorage) {
        storage.append(makeAttributed(text))
    }

    private func makeAttributed(_ text: String) -> NSAttributedString {
        var attrs: [NSAttributedString.Key: Any] = [
            .font: isBold ? boldFont : baseFont,
            .foregroundColor: currentForeground
        ]
        if let bg = currentBackground {
            attrs[.backgroundColor] = bg
        }
        return NSAttributedString(string: text, attributes: attrs)
    }

    private func handleCSI(_ seq: String, in storage: NSTextStorage) {
        // seq starts with "[" and ends with final command char
        guard seq.count >= 2 else { return }
        let cmd = seq.last!
        let paramsStr = String(seq.dropFirst().dropLast())

        // Handle DEC Private Mode (?1049h/l, ?25h/l cursor visibility, ?2026h/l sync, ?2004h/l bracketed paste)
        if paramsStr.hasPrefix("?") {
            let decCodes = paramsStr.dropFirst().split(separator: ";").compactMap { Int($0) }
            if cmd == "h" {
                if decCodes.contains(25) { isCursorVisible = true }
                if decCodes.contains(1049) || decCodes.contains(47) || decCodes.contains(1047) {
                    if !isAlternateScreen {
                        savedNormalTranscript = NSAttributedString(attributedString: storage)
                        savedNormalCursorLocation = cursorLocation
                        savedNormalLineStart = lineStartLocation
                        isAlternateScreen = true
                        altScreen.clearAll()
                    }
                }
            } else if cmd == "l" {
                if decCodes.contains(25) { isCursorVisible = false }
                if decCodes.contains(1049) || decCodes.contains(47) || decCodes.contains(1047) {
                    if isAlternateScreen {
                        isAlternateScreen = false
                        if let saved = savedNormalTranscript {
                            storage.setAttributedString(saved)
                            cursorLocation = min(savedNormalCursorLocation, storage.length)
                            lineStartLocation = min(savedNormalLineStart, storage.length)
                            savedNormalTranscript = nil
                        }
                    }
                }
            }
            return
        }

        let params = paramsStr.split(separator: ";").compactMap { Int($0) }
        if isAlternateScreen {
            if cmd == "m" {
                applySGR(params.isEmpty ? [0] : params)
            } else {
                altScreen.applyCSI(command: cmd, params: params)
            }
            return
        }

        switch cmd {
        case "m": // SGR (colors & bold)
            applySGR(params.isEmpty ? [0] : params)
        case "K": // Erase in line
            let mode = params.first ?? 0
            let lineEnd = endOfCurrentLine(in: storage)
            if mode == 0, cursorLocation < lineEnd {
                storage.deleteCharacters(in: NSRange(location: cursorLocation, length: lineEnd - cursorLocation))
            } else if mode == 1, cursorLocation > lineStartLocation {
                let count = min(cursorLocation, storage.length) - lineStartLocation
                if count > 0 {
                    storage.replaceCharacters(in: NSRange(location: lineStartLocation, length: count), with: makeAttributed(String(repeating: " ", count: count)))
                }
            } else if mode == 2, lineStartLocation <= lineEnd {
                storage.deleteCharacters(in: NSRange(location: lineStartLocation, length: lineEnd - lineStartLocation))
                cursorLocation = lineStartLocation
            }
        case "J": // Erase in display (clear screen)
            let mode = params.first ?? 0
            if mode == 2 || mode == 3 {
                storage.setAttributedString(NSAttributedString(string: ""))
                lineStartLocation = 0
                cursorLocation = 0
            } else if mode == 0, cursorLocation < storage.length {
                storage.deleteCharacters(in: NSRange(location: cursorLocation, length: storage.length - cursorLocation))
            }
        case "A": // Cursor Up (essential for modern CLI TUIs like Antigravity CLI, Ink, Bubbletea)
            let n = max(1, params.first ?? 1)
            let col = max(0, cursorLocation - lineStartLocation)
            moveLineUp(by: n, targetCol: col, in: storage)
        case "B": // Cursor Down
            let n = max(1, params.first ?? 1)
            let col = max(0, cursorLocation - lineStartLocation)
            moveLineDown(by: n, targetCol: col, in: storage)
        case "E": // Cursor Next Line (col 0)
            let n = max(1, params.first ?? 1)
            moveLineDown(by: n, targetCol: 0, in: storage)
        case "F": // Cursor Previous Line (col 0)
            let n = max(1, params.first ?? 1)
            moveLineUp(by: n, targetCol: 0, in: storage)
        case "H", "f": // Cursor Position (reposition within current line without inserting spurious newlines)
            let col = params.count >= 2 ? max(1, params[1]) : 1
            let targetOffset = lineStartLocation + (col - 1)
            if targetOffset > storage.length {
                appendAttributed(String(repeating: " ", count: targetOffset - storage.length), in: storage)
            }
            cursorLocation = min(storage.length, max(lineStartLocation, targetOffset))
        case "P": // Delete Character (DCH — used by switches on Backspace)
            let n = max(1, params.first ?? 1)
            let lineEnd = endOfCurrentLine(in: storage)
            if cursorLocation < lineEnd {
                let delLen = min(n, lineEnd - cursorLocation)
                storage.deleteCharacters(in: NSRange(location: cursorLocation, length: delLen))
            }
        case "X": // Erase Character (ECH)
            let n = max(1, params.first ?? 1)
            let lineEnd = endOfCurrentLine(in: storage)
            if cursorLocation < lineEnd {
                let eraseLen = min(n, lineEnd - cursorLocation)
                storage.replaceCharacters(in: NSRange(location: cursorLocation, length: eraseLen), with: makeAttributed(String(repeating: " ", count: eraseLen)))
            }
        case "D": // Cursor left
            let n = max(1, params.first ?? 1)
            cursorLocation = max(lineStartLocation, cursorLocation - n)
        case "C": // Cursor right
            let n = max(1, params.first ?? 1)
            let target = cursorLocation + n
            let lineEnd = endOfCurrentLine(in: storage)
            if target > lineEnd {
                let pad = target - lineEnd
                storage.replaceCharacters(in: NSRange(location: lineEnd, length: 0), with: makeAttributed(String(repeating: " ", count: pad)))
            }
            cursorLocation = min(storage.length, target)
        case "G": // Cursor horizontal absolute
            let col = max(1, params.first ?? 1) - 1
            let target = lineStartLocation + col
            let lineEnd = endOfCurrentLine(in: storage)
            if target > lineEnd {
                let pad = target - lineEnd
                storage.replaceCharacters(in: NSRange(location: lineEnd, length: 0), with: makeAttributed(String(repeating: " ", count: pad)))
            }
            cursorLocation = min(storage.length, target)
        default:
            break
        }
    }

    private func endOfCurrentLine(in storage: NSTextStorage) -> Int {
        let ns = storage.string as NSString
        let len = ns.length
        guard lineStartLocation < len else { return len }
        let searchRange = NSRange(location: lineStartLocation, length: len - lineStartLocation)
        let nl = ns.range(of: "\n", options: [], range: searchRange)
        return nl.location == NSNotFound ? len : nl.location
    }

    private func moveLineUp(by count: Int, targetCol: Int, in storage: NSTextStorage) {
        let ns = storage.string as NSString
        var start = min(lineStartLocation, ns.length)
        for _ in 0..<count {
            if start <= 0 { break }
            let searchEnd = start - 1 // step before preceding '\n'
            if searchEnd <= 0 {
                start = 0
                break
            }
            let prev = ns.range(of: "\n", options: .backwards, range: NSRange(location: 0, length: searchEnd))
            start = prev.location == NSNotFound ? 0 : prev.location + 1
        }
        lineStartLocation = start
        let lineEnd = endOfCurrentLine(in: storage)
        let target = lineStartLocation + targetCol
        if target > lineEnd {
            let pad = target - lineEnd
            storage.replaceCharacters(in: NSRange(location: lineEnd, length: 0), with: makeAttributed(String(repeating: " ", count: pad)))
        }
        cursorLocation = min(storage.length, target)
    }

    private func moveLineDown(by count: Int, targetCol: Int, in storage: NSTextStorage) {
        for _ in 0..<count {
            let lineEnd = endOfCurrentLine(in: storage)
            if lineEnd < storage.length {
                lineStartLocation = lineEnd + 1
            } else {
                appendAttributed("\n", in: storage)
                lineStartLocation = storage.length
            }
        }
        let lineEnd = endOfCurrentLine(in: storage)
        let target = lineStartLocation + targetCol
        if target > lineEnd {
            let pad = target - lineEnd
            storage.replaceCharacters(in: NSRange(location: lineEnd, length: 0), with: makeAttributed(String(repeating: " ", count: pad)))
        }
        cursorLocation = min(storage.length, target)
    }

    private func applySGR(_ codes: [Int]) {
        var i = 0
        while i < codes.count {
            let code = codes[i]
            switch code {
            case 0:
                currentForeground = MaterialTheme.terminalForegroundNS
                currentBackground = nil
                isBold = false
            case 1:
                isBold = true
            case 22:
                isBold = false
            case 38: // Extended foreground color (256-color or 24-bit TrueColor)
                if i + 2 < codes.count && codes[i + 1] == 5 {
                    currentForeground = xterm256Color(codes[i + 2])
                    i += 2
                } else if i + 4 < codes.count && codes[i + 1] == 2 {
                    currentForeground = NSColor(
                        srgbRed: CGFloat(codes[i + 2]) / 255.0,
                        green: CGFloat(codes[i + 3]) / 255.0,
                        blue: CGFloat(codes[i + 4]) / 255.0,
                        alpha: 1.0
                    )
                    i += 4
                }
            case 48: // Extended background color
                if i + 2 < codes.count && codes[i + 1] == 5 {
                    currentBackground = xterm256Color(codes[i + 2])
                    i += 2
                } else if i + 4 < codes.count && codes[i + 1] == 2 {
                    currentBackground = NSColor(
                        srgbRed: CGFloat(codes[i + 2]) / 255.0,
                        green: CGFloat(codes[i + 3]) / 255.0,
                        blue: CGFloat(codes[i + 4]) / 255.0,
                        alpha: 1.0
                    )
                    i += 4
                }
            case 49:
                currentBackground = nil
            case 30: currentForeground = NSColor(srgbRed: 0.45, green: 0.48, blue: 0.55, alpha: 1.0)
            case 31, 91: currentForeground = NSColor(srgbRed: 0.98, green: 0.45, blue: 0.45, alpha: 1.0)
            case 32, 92: currentForeground = NSColor(srgbRed: 0.46, green: 0.87, blue: 0.55, alpha: 1.0)
            case 33, 93: currentForeground = NSColor(srgbRed: 0.98, green: 0.83, blue: 0.42, alpha: 1.0)
            case 34, 94: currentForeground = NSColor(srgbRed: 0.52, green: 0.72, blue: 0.99, alpha: 1.0)
            case 35, 95: currentForeground = NSColor(srgbRed: 0.83, green: 0.62, blue: 0.99, alpha: 1.0)
            case 36, 96: currentForeground = NSColor(srgbRed: 0.44, green: 0.87, blue: 0.92, alpha: 1.0)
            case 37, 97, 39: currentForeground = MaterialTheme.terminalForegroundNS
            case 90: currentForeground = NSColor(srgbRed: 0.58, green: 0.62, blue: 0.69, alpha: 1.0)
            default:
                break
            }
            i += 1
        }
    }

    private func xterm256Color(_ index: Int) -> NSColor {
        let clamped = max(0, min(255, index))
        if clamped < 16 {
            let ansi: [NSColor] = [
                NSColor(srgbRed: 0.15, green: 0.16, blue: 0.19, alpha: 1),
                NSColor(srgbRed: 0.90, green: 0.35, blue: 0.35, alpha: 1),
                NSColor(srgbRed: 0.35, green: 0.80, blue: 0.45, alpha: 1),
                NSColor(srgbRed: 0.92, green: 0.76, blue: 0.30, alpha: 1),
                NSColor(srgbRed: 0.40, green: 0.64, blue: 0.96, alpha: 1),
                NSColor(srgbRed: 0.76, green: 0.52, blue: 0.95, alpha: 1),
                NSColor(srgbRed: 0.35, green: 0.80, blue: 0.86, alpha: 1),
                NSColor(srgbRed: 0.82, green: 0.84, blue: 0.88, alpha: 1),
                NSColor(srgbRed: 0.50, green: 0.54, blue: 0.60, alpha: 1),
                NSColor(srgbRed: 0.98, green: 0.45, blue: 0.45, alpha: 1),
                NSColor(srgbRed: 0.46, green: 0.87, blue: 0.55, alpha: 1),
                NSColor(srgbRed: 0.98, green: 0.83, blue: 0.42, alpha: 1),
                NSColor(srgbRed: 0.52, green: 0.72, blue: 0.99, alpha: 1),
                NSColor(srgbRed: 0.83, green: 0.62, blue: 0.99, alpha: 1),
                NSColor(srgbRed: 0.44, green: 0.87, blue: 0.92, alpha: 1),
                NSColor(srgbRed: 0.96, green: 0.97, blue: 0.98, alpha: 1)
            ]
            return ansi[clamped]
        }
        if clamped < 232 {
            let v = clamped - 16
            let r = CGFloat(v / 36) / 5.0
            let g = CGFloat((v % 36) / 6) / 5.0
            let b = CGFloat(v % 6) / 5.0
            return NSColor(srgbRed: r, green: g, blue: b, alpha: 1)
        }
        let gray = CGFloat(8 + (clamped - 232) * 10) / 255.0
        return NSColor(srgbRed: gray, green: gray, blue: gray, alpha: 1)
    }
}
