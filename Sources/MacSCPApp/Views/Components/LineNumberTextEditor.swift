import AppKit
import SwiftUI

struct LineNumberTextEditor: NSViewRepresentable {
    @Binding var text: String
    var isEditable: Bool
    var wordWrap: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeNSView(context: Context) -> NSView {
        let wrapper = NSView()
        wrapper.wantsLayer = true
        wrapper.layer?.masksToBounds = true

        let scrollView = NSScrollView()
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.wantsLayer = true
        scrollView.layer?.masksToBounds = true
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = !wordWrap
        scrollView.autohidesScrollers = true
        scrollView.borderType = .noBorder
        scrollView.drawsBackground = true
        scrollView.backgroundColor = .textBackgroundColor

        let textView = NSTextView()
        textView.delegate = context.coordinator
        textView.isRichText = false
        textView.allowsUndo = true
        textView.usesFindBar = true
        textView.isIncrementalSearchingEnabled = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isContinuousSpellCheckingEnabled = false
        textView.isGrammarCheckingEnabled = false
        textView.smartInsertDeleteEnabled = false
        textView.font = NSFont.monospacedSystemFont(ofSize: 12, weight: .regular)
        textView.textColor = .textColor
        textView.backgroundColor = .textBackgroundColor
        textView.insertionPointColor = .controlAccentColor
        textView.textContainerInset = NSSize(width: 8, height: 10)
        textView.isEditable = isEditable
        textView.isSelectable = true
        textView.minSize = NSSize(width: 0, height: 0)
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.isVerticallyResizable = true
        textView.autoresizingMask = wordWrap ? [.width] : []

        if let container = textView.textContainer {
            container.widthTracksTextView = wordWrap
            container.containerSize = wordWrap
                ? NSSize(width: scrollView.contentSize.width, height: CGFloat.greatestFiniteMagnitude)
                : NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        }
        textView.isHorizontallyResizable = !wordWrap
        textView.string = text

        scrollView.documentView = textView

        let ruler = LineNumberRulerView(textView: textView)
        ruler.wantsLayer = true
        ruler.layer?.masksToBounds = true
        scrollView.verticalRulerView = ruler
        scrollView.hasVerticalRuler = true
        scrollView.rulersVisible = true

        wrapper.addSubview(scrollView)
        NSLayoutConstraint.activate([
            scrollView.leadingAnchor.constraint(equalTo: wrapper.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: wrapper.trailingAnchor),
            scrollView.topAnchor.constraint(equalTo: wrapper.topAnchor),
            scrollView.bottomAnchor.constraint(equalTo: wrapper.bottomAnchor)
        ])

        context.coordinator.scrollView = scrollView
        context.coordinator.textView = textView
        context.coordinator.ruler = ruler

        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.boundsDidChange(_:)),
            name: NSView.boundsDidChangeNotification,
            object: scrollView.contentView
        )
        scrollView.contentView.postsBoundsChangedNotifications = true

        NotificationCenter.default.addObserver(
            context.coordinator,
            selector: #selector(Coordinator.selectionDidChange(_:)),
            name: NSTextView.didChangeSelectionNotification,
            object: textView
        )

        return wrapper
    }

    func updateNSView(_ wrapper: NSView, context: Context) {
        context.coordinator.parent = self
        guard let scrollView = context.coordinator.scrollView,
              let textView = context.coordinator.textView else { return }

        if textView.isEditable != isEditable {
            textView.isEditable = isEditable
        }

        if scrollView.hasHorizontalScroller == wordWrap {
            scrollView.hasHorizontalScroller = !wordWrap
        }

        if let container = textView.textContainer {
            if container.widthTracksTextView != wordWrap {
                container.widthTracksTextView = wordWrap
                textView.isHorizontallyResizable = !wordWrap
                textView.autoresizingMask = wordWrap ? [.width] : []
                if wordWrap {
                    let width = max(scrollView.contentSize.width, 100)
                    container.containerSize = NSSize(width: width, height: CGFloat.greatestFiniteMagnitude)
                    textView.setFrameSize(NSSize(width: width, height: textView.frame.height))
                } else {
                    container.containerSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
                }
                container.layoutManager?.ensureLayout(for: container)
                context.coordinator.ruler?.needsDisplay = true
            }
        }

        if !context.coordinator.isUpdatingFromTextView && textView.string != text {
            let selected = textView.selectedRanges
            textView.string = text
            let maxLen = (text as NSString).length
            let clamped = selected.map { value -> NSValue in
                let r = value.rangeValue
                let loc = min(r.location, maxLen)
                let len = min(r.length, maxLen - loc)
                return NSValue(range: NSRange(location: loc, length: len))
            }
            textView.selectedRanges = clamped
            context.coordinator.ruler?.needsDisplay = true
        }
    }

    final class Coordinator: NSObject, NSTextViewDelegate {
        var parent: LineNumberTextEditor
        weak var scrollView: NSScrollView?
        weak var textView: NSTextView?
        weak var ruler: LineNumberRulerView?
        var isUpdatingFromTextView = false

        init(_ parent: LineNumberTextEditor) {
            self.parent = parent
        }

        deinit {
            NotificationCenter.default.removeObserver(self)
        }

        func textDidChange(_ notification: Notification) {
            guard let tv = textView else { return }
            isUpdatingFromTextView = true
            parent.text = tv.string
            isUpdatingFromTextView = false
            ruler?.needsDisplay = true
        }

        @MainActor
        @objc func boundsDidChange(_ notification: Notification) {
            ruler?.needsDisplay = true
        }

        @MainActor
        @objc func selectionDidChange(_ notification: Notification) {
            ruler?.needsDisplay = true
        }
    }
}

final class LineNumberRulerView: NSRulerView {
    private weak var textView: NSTextView?
    private let gutterFont = NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .regular)

    init(textView: NSTextView) {
        self.textView = textView
        super.init(scrollView: textView.enclosingScrollView, orientation: .verticalRuler)
        self.clientView = textView
        self.ruleThickness = 46
    }

    @available(*, unavailable)
    required init(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override func draw(_ dirtyRect: NSRect) {
        drawHashMarksAndLabels(in: dirtyRect)
    }

    override func drawHashMarksAndLabels(in rect: NSRect) {
        guard let textView,
              let layoutManager = textView.layoutManager,
              let container = textView.textContainer else { return }

        NSGraphicsContext.saveGraphicsState()
        NSBezierPath(rect: bounds).addClip()
        defer { NSGraphicsContext.restoreGraphicsState() }

        let drawRect = rect.intersection(bounds)
        guard !drawRect.isNull else { return }

        // Background + right hairline divider strictly clipped inside bounds
        NSColor.windowBackgroundColor.withAlphaComponent(0.35).setFill()
        drawRect.fill()

        NSColor.separatorColor.withAlphaComponent(0.35).setFill()
        NSRect(x: bounds.maxX - 1, y: drawRect.minY, width: 1, height: drawRect.height).fill()

        let relativePoint = convert(NSPoint.zero, from: textView)
        let nsString = textView.string as NSString
        let textLength = nsString.length
        let visibleGlyphRange = layoutManager.glyphRange(forBoundingRect: textView.visibleRect, in: container)
        let visibleCharRange = layoutManager.characterRange(forGlyphRange: visibleGlyphRange, actualGlyphRange: nil)

        // Compute current caret line index
        let caretLoc = min(textView.selectedRange().location, textLength)
        let caretLineRange = nsString.lineRange(for: NSRange(location: caretLoc, length: 0))

        // Count line number at the start of visibleCharRange
        var lineNumber = 1
        var index = 0
        while index < visibleCharRange.location && index < textLength {
            let lineRange = nsString.lineRange(for: NSRange(location: index, length: 0))
            if lineRange.location == visibleCharRange.location { break }
            index = NSMaxRange(lineRange)
            lineNumber += 1
        }

        // Adjust gutter width for large line counts
        let totalLinesEstimate = max(lineNumber + 50, nsString.components(separatedBy: "\n").count)
        let digits = max(3, String(totalLinesEstimate).count)
        let neededThickness = CGFloat(digits) * 8 + 18
        if abs(ruleThickness - neededThickness) > 4 {
            DispatchQueue.main.async { [weak self] in
                self?.ruleThickness = neededThickness
            }
        }

        let normalAttrs: [NSAttributedString.Key: Any] = [
            .font: gutterFont,
            .foregroundColor: NSColor.tertiaryLabelColor
        ]
        let activeAttrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.monospacedDigitSystemFont(ofSize: 10.5, weight: .semibold),
            .foregroundColor: NSColor.labelColor
        ]

        var charIndex = nsString.lineRange(for: NSRange(location: min(visibleCharRange.location, textLength), length: 0)).location
        if charIndex > visibleCharRange.location { charIndex = visibleCharRange.location }

        // Handle empty document
        if textLength == 0 {
            drawLabel("1", y: relativePoint.y + textView.textContainerInset.height, height: 15, attrs: activeAttrs)
            return
        }

        while charIndex <= NSMaxRange(visibleCharRange) && charIndex < textLength {
            let lineRange = nsString.lineRange(for: NSRange(location: charIndex, length: 0))
            let glyphIndex = layoutManager.glyphIndexForCharacter(at: lineRange.location)
            var lineRect = layoutManager.lineFragmentRect(forGlyphAt: glyphIndex, effectiveRange: nil, withoutAdditionalLayout: true)
            lineRect.origin.y += relativePoint.y + textView.textContainerInset.height

            let isActive = (lineRange.location == caretLineRange.location)
            if isActive {
                NSColor.controlAccentColor.withAlphaComponent(0.08).setFill()
                NSRect(x: 0, y: lineRect.minY, width: bounds.width - 1, height: max(lineRect.height, 14)).fill()
            }

            drawLabel("\(lineNumber)", y: lineRect.minY, height: lineRect.height, attrs: isActive ? activeAttrs : normalAttrs)

            let nextIndex = NSMaxRange(lineRange)
            if nextIndex == charIndex { break }
            charIndex = nextIndex
            lineNumber += 1
        }

        // Trailing empty line after final newline
        if textLength > 0, nsString.character(at: textLength - 1) == 0x0A {
            let extraRect = layoutManager.extraLineFragmentRect
            if extraRect.height > 0 {
                let y = extraRect.minY + relativePoint.y + textView.textContainerInset.height
                let isActive = (caretLoc == textLength)
                drawLabel("\(lineNumber)", y: y, height: extraRect.height, attrs: isActive ? activeAttrs : normalAttrs)
            }
        }
    }

    private func drawLabel(_ string: String, y: CGFloat, height: CGFloat, attrs: [NSAttributedString.Key: Any]) {
        let size = (string as NSString).size(withAttributes: attrs)
        let x = bounds.width - size.width - 8
        let centeredY = y + (height - size.height) / 2
        (string as NSString).draw(at: NSPoint(x: x, y: centeredY), withAttributes: attrs)
    }
}
