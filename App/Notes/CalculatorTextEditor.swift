import SwiftUI
import UIKit
import VoiceNotesCore

/// The note editor in calculator mode: a monospaced text view that shows the result of each line in a column
/// on the right, as in Notepad Calculator, while the note stays editable. Variables are blue, comments green.
struct CalculatorTextEditor: UIViewRepresentable {
    @Binding var text: String
    @Binding var isFocused: Bool

    func makeCoordinator() -> Coordinator {
        Coordinator(self)
    }

    func makeUIView(context: Context) -> CalculatorTextView {
        let view = CalculatorTextView()
        view.setUp()
        view.delegate = context.coordinator
        view.text = text
        view.refresh()
        view.wantsFocus = isFocused
        return view
    }

    func updateUIView(_ view: CalculatorTextView, context: Context) {
        context.coordinator.parent = self
        if view.text != text {
            // A remote change or a voice command replaced the text.
            let selection = view.selectedRange
            view.text = text
            view.selectedRange = NSRange(location: min(selection.location, (text as NSString).length), length: 0)
            view.refresh()
        }
        if view.wantsFocus != isFocused {
            view.wantsFocus = isFocused
            // Outside the SwiftUI update: becoming first responder reports back through the binding.
            DispatchQueue.main.async {
                view.applyFocus()
            }
        }
    }

    final class Coordinator: NSObject, UITextViewDelegate {
        var parent: CalculatorTextEditor

        init(_ parent: CalculatorTextEditor) {
            self.parent = parent
        }

        func textViewDidChange(_ textView: UITextView) {
            (textView as? CalculatorTextView)?.refresh()
            parent.text = textView.text
        }

        func textViewDidBeginEditing(_ textView: UITextView) {
            (textView as? CalculatorTextView)?.wantsFocus = true
            if !parent.isFocused {
                parent.isFocused = true
            }
        }

        func textViewDidEndEditing(_ textView: UITextView) {
            (textView as? CalculatorTextView)?.wantsFocus = false
            if parent.isFocused {
                parent.isFocused = false
            }
        }
    }
}

/// A TextKit 2 text view that evaluates its text with `CalculatorSheet` and lays out the results next to the
/// lines they belong to. The right part of the view is kept free of text for them.
final class CalculatorTextView: UITextView {
    /// Whether the view should be the first responder once it is in a window.
    var wantsFocus = false

    private let formatter = CalculatorFormatter()
    private var sheet = CalculatorSheet(text: "")
    private var evaluatedText: String?
    /// Sheet line index by the UTF-16 offset where the line starts.
    private var lineIndexByStart: [Int: Int] = [:]
    private var bodyFont = UIFont.monospacedSystemFont(ofSize: 17, weight: .regular)
    private var variableFont = UIFont.monospacedSystemFont(ofSize: 17, weight: .semibold)
    private var resultLabels: [UILabel] = []
    private var separators: [UIView] = []
    private var highlightBands: [UIView] = []
    private let divider = UIView()
    private var isLayingOutResults = false

    func setUp() {
        backgroundColor = .systemBackground
        alwaysBounceVertical = true
        keyboardDismissMode = .interactive
        // Calculator syntax: quotes, dashes and names must stay as typed.
        autocorrectionType = .no
        autocapitalizationType = .none
        smartQuotesType = .no
        smartDashesType = .no
        smartInsertDeleteType = .no
        textContainerInset = UIEdgeInsets(top: 8, left: 12, bottom: 8, right: Self.resultsWidth(for: bounds.width))
        divider.backgroundColor = UIColor.systemOrange.withAlphaComponent(0.35)
        divider.isUserInteractionEnabled = false
        addSubview(divider)
        updateFonts()
        _ = registerForTraitChanges([UITraitPreferredContentSizeCategory.self]) { (view: CalculatorTextView, _: UITraitCollection) in
            view.updateFonts()
        }
    }

    /// Width of the results column: about a third of the view.
    static func resultsWidth(for width: CGFloat) -> CGFloat {
        min(max(width * 0.34, 96), 260)
    }

    // MARK: - Focus

    func applyFocus() {
        guard window != nil else {
            return
        }
        if wantsFocus, !isFirstResponder {
            becomeFirstResponder()
        } else if !wantsFocus, isFirstResponder {
            resignFirstResponder()
        }
    }

    override func didMoveToWindow() {
        super.didMoveToWindow()
        applyFocus()
    }

    // MARK: - Evaluation and colors

    /// Evaluates the text again when it changed, then colors it and moves the results.
    func refresh() {
        let current = text ?? ""
        if current != evaluatedText {
            sheet = CalculatorSheet(text: current)
            evaluatedText = current
            var starts: [Int: Int] = [:]
            for (index, line) in sheet.lines.enumerated() {
                starts[line.range.lowerBound] = index
            }
            lineIndexByStart = starts
        }
        applyColors()
        setNeedsLayout()
    }

    private func updateFonts() {
        let metrics = UIFontMetrics(forTextStyle: .body)
        bodyFont = metrics.scaledFont(for: .monospacedSystemFont(ofSize: 17, weight: .regular), compatibleWith: traitCollection)
        variableFont = metrics.scaledFont(for: .monospacedSystemFont(ofSize: 17, weight: .semibold), compatibleWith: traitCollection)
        font = bodyFont
        for label in resultLabels {
            label.font = bodyFont
        }
        applyColors()
        setNeedsLayout()
    }

    private var baseAttributes: [NSAttributedString.Key: Any] {
        [.font: bodyFont, .foregroundColor: UIColor.label]
    }

    /// Variables in blue and comments in green, as Notepad Calculator shows them.
    private func applyColors() {
        // Changing attributes while text is being composed (Japanese, Chinese…) would cancel the composition.
        guard markedTextRange == nil, evaluatedText == text else {
            return
        }
        let storage = textStorage
        let length = storage.length
        let base = baseAttributes
        storage.beginEditing()
        storage.setAttributes(base, range: NSRange(location: 0, length: length))
        for line in sheet.lines {
            for range in line.variableRanges where range.upperBound <= length {
                storage.addAttributes([.font: variableFont, .foregroundColor: UIColor.systemBlue], range: NSRange(range))
            }
            if let range = line.commentRange, range.upperBound <= length {
                storage.addAttributes([.font: bodyFont, .foregroundColor: UIColor.systemGreen], range: NSRange(range))
            }
        }
        storage.endEditing()
        typingAttributes = base
    }

    // MARK: - Results

    override func layoutSubviews() {
        super.layoutSubviews()
        let resultsWidth = Self.resultsWidth(for: bounds.width)
        if textContainerInset.right != resultsWidth {
            textContainerInset.right = resultsWidth
        }
        guard !isLayingOutResults else {
            return
        }
        isLayingOutResults = true
        layoutResults(resultsWidth: resultsWidth)
        isLayingOutResults = false
    }

    /// Places a result label, a separator and the line highlight for every line on screen.
    private func layoutResults(resultsWidth: CGFloat) {
        let hairline = 1 / max(traitCollection.displayScale, 1)
        let columnX = bounds.width - resultsWidth
        divider.frame = CGRect(x: columnX, y: bounds.minY, width: hairline, height: bounds.height)
        bringSubviewToFront(divider)

        var labelCount = 0
        var separatorCount = 0
        var bandCount = 0
        defer {
            for (index, label) in resultLabels.enumerated() {
                label.isHidden = index >= labelCount
            }
            for (index, separator) in separators.enumerated() {
                separator.isHidden = index >= separatorCount
            }
            for (index, band) in highlightBands.enumerated() {
                band.isHidden = index >= bandCount
            }
        }
        guard let layoutManager = textLayoutManager,
              let contentStorage = layoutManager.textContentManager as? NSTextContentStorage else {
            return
        }
        let inset = textContainerInset
        let margin = bounds.height / 2
        let top = max(0, bounds.minY - inset.top - margin)
        let bottom = bounds.maxY - inset.top + margin
        let documentStart = contentStorage.documentRange.location
        let start = layoutManager.textLayoutFragment(for: CGPoint(x: 0, y: top))?.rangeInElement.location ?? documentStart
        let lastLineIndex = sheet.lines.count - 1

        _ = layoutManager.enumerateTextLayoutFragments(from: start, options: [.ensuresLayout]) { fragment in
            let frame = fragment.layoutFragmentFrame
            guard frame.minY <= bottom else {
                return false
            }
            let offset = contentStorage.offset(from: documentStart, to: fragment.rangeInElement.location)
            guard let index = lineIndexByStart[offset] else {
                return true
            }
            let line = sheet.lines[index]
            // The empty line after a final line break is an extra line fragment of the last paragraph.
            var lineFragments = fragment.textLineFragments
            while lineFragments.count > 1, lineFragments.last?.characterRange.length == 0 {
                lineFragments.removeLast()
            }
            let firstLine = lineFragments.first?.typographicBounds ?? CGRect(origin: .zero, size: frame.size)
            let lastLine = lineFragments.last?.typographicBounds ?? firstLine
            let rowTop = frame.minY + inset.top
            let row = CGRect(x: 0, y: rowTop, width: bounds.width, height: max(lastLine.maxY, firstLine.maxY))

            if let highlight = line.highlight {
                let band = reusableView(in: &highlightBands, at: bandCount, behindText: true)
                band.backgroundColor = Self.color(of: highlight).withAlphaComponent(0.25)
                band.frame = row
                bandCount += 1
            }
            if index < lastLineIndex {
                let separator = reusableView(in: &separators, at: separatorCount, behindText: true)
                separator.backgroundColor = UIColor.systemOrange.withAlphaComponent(0.18)
                separator.frame = CGRect(x: 0, y: row.maxY - hairline, width: bounds.width, height: hairline)
                separatorCount += 1
            }
            if let result = line.result {
                let label = reusableLabel(at: labelCount)
                label.text = "= " + formatter.string(for: result)
                label.frame = CGRect(
                    x: columnX + 8, y: rowTop + firstLine.minY, width: resultsWidth - 20, height: firstLine.height
                )
                labelCount += 1
            }
            return true
        }
    }

    private func reusableLabel(at index: Int) -> UILabel {
        if index < resultLabels.count {
            return resultLabels[index]
        }
        let label = UILabel()
        label.font = bodyFont
        label.textColor = .systemOrange
        label.textAlignment = .right
        label.lineBreakMode = .byTruncatingTail
        label.adjustsFontSizeToFitWidth = true
        label.minimumScaleFactor = 0.6
        addSubview(label)
        resultLabels.append(label)
        return label
    }

    private func reusableView(in pool: inout [UIView], at index: Int, behindText: Bool) -> UIView {
        if index < pool.count {
            return pool[index]
        }
        let view = UIView()
        view.isUserInteractionEnabled = false
        if behindText {
            insertSubview(view, at: 0)
        } else {
            addSubview(view)
        }
        pool.append(view)
        return view
    }

    private static func color(of highlight: CalculatorSheet.Highlight) -> UIColor {
        switch highlight {
        case .orange:
            return .systemOrange
        case .blue:
            return .systemBlue
        case .red:
            return .systemRed
        case .green:
            return .systemGreen
        }
    }
}
