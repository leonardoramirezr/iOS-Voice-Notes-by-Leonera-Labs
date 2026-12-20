import Foundation

/// The results of a note in calculator mode, computed line by line with the rules of Notepad Calculator
/// (notepadcalculator.com):
///
/// - Every line is evaluated as a mathjs expression; lines that fail (plain text) show nothing.
/// - Variables assigned on a line (`price = 20`) can be used on the lines below.
/// - A line that starts with `+`, `-`, `*` or `/` continues from the last result: `* 5`.
/// - `ans` is the last result and `above` the list of consecutive numeric results right above the line, up to
///   the nearest empty or text line. Notepad Calculator differs here: on a line right below such a list it
///   gives the list before that one.
/// - `#` starts a comment; a comment that ends in `!orange`, `!blue`, `!red` or `!green` highlights the line.
public struct CalculatorSheet: Sendable, Equatable {
    public enum Highlight: String, Sendable, CaseIterable {
        case orange, blue, red, green
    }

    public struct Line: Sendable, Equatable {
        /// UTF-16 range of the line in the note, without its line break.
        public let range: Range<Int>
        /// The value shown next to the line: a number or a list. Nil for text and every other line.
        public let result: CalculatorValue?
        /// UTF-16 ranges in the note of the names the note defines, such as variables, `ans` and `above`.
        public let variableRanges: [Range<Int>]
        /// UTF-16 range in the note of the `#` comment.
        public let commentRange: Range<Int>?
        public let highlight: Highlight?
    }

    /// Evaluation steps allowed per line and per note, so a pathological note cannot freeze the editor.
    static let stepsPerLine = 200_000
    static let stepsPerNote = 3_000_000

    public let lines: [Line]

    public init(text: String) {
        let interpreter = CalculatorInterpreter(stepBudget: Self.stepsPerLine)
        var remainingSteps = Self.stepsPerNote
        var lines: [Line] = []
        var answers: [CalculatorValue?] = []
        var lists: [[CalculatorValue]] = []
        var isInList = false
        var lastNumberIndex: Int?

        for (index, source) in Self.split(text).enumerated() {
            // The list being built when the line is right below it, or else the last one.
            if let last = lists.last {
                interpreter.variables["above"] = .list(last)
            }
            var answer: CalculatorValue?
            if source.text.isEmpty {
                isInList = false
            } else {
                var expression = source.text
                let first = source.text.drop { $0 == " " }.first
                if let first, "+-*/".contains(first), let lastNumberIndex,
                   case let .number(previous)? = answers[lastNumberIndex] {
                    expression = Self.javaScriptString(previous) + source.text
                }
                interpreter.remainingSteps = min(Self.stepsPerLine, remainingSteps)
                let budget = interpreter.remainingSteps
                do {
                    let value = try interpreter.evaluate(expression)
                    if case .number = value {
                        answer = value
                        interpreter.variables["ans"] = value
                        lastNumberIndex = index
                        if isInList {
                            lists[lists.count - 1].append(value)
                        } else {
                            lists.append([value])
                            isInList = true
                        }
                    } else {
                        isInList = false
                    }
                    if value.isList {
                        answer = value
                        interpreter.variables["ans"] = value
                    }
                } catch {
                    isInList = false
                    answer = nil
                }
                remainingSteps -= budget - max(0, interpreter.remainingSteps)
            }
            answers.append(answer)
            lines.append(Self.line(source, result: answer, names: interpreter.variables))
        }
        self.lines = lines
    }

    // MARK: - Lines

    private struct Source {
        let text: String
        let offset: Int
    }

    /// Splits the note at `\n`, dropping the `\r` of Windows line endings, with each line's UTF-16 offset.
    /// It works on Unicode scalars because Swift treats `\r\n` as a single character.
    private static func split(_ text: String) -> [Source] {
        var sources: [Source] = []
        var offset = 0
        var line = String.UnicodeScalarView()
        var length = 0
        func finish() {
            var scalars = line
            if scalars.last == "\r" {
                scalars.removeLast()
            }
            sources.append(Source(text: String(scalars), offset: offset))
            offset += length + 1
            line = String.UnicodeScalarView()
            length = 0
        }
        for scalar in text.unicodeScalars {
            if scalar == "\n" {
                finish()
            } else {
                line.append(scalar)
                length += UTF16.width(scalar)
            }
        }
        finish()
        return sources
    }

    /// The colors of a line: names that the note defines, the comment, and the highlight color.
    private static func line(_ source: Source, result: CalculatorValue?, names: [String: CalculatorValue]) -> Line {
        let scalars = Array(source.text.unicodeScalars)
        var utf16Offsets: [Int] = []
        var position = source.offset
        for scalar in scalars {
            utf16Offsets.append(position)
            position += UTF16.width(scalar)
        }
        utf16Offsets.append(position)

        let commentIndex = scalars.firstIndex(of: "#")
        let codeEnd = commentIndex ?? scalars.count
        var variables: [Range<Int>] = []
        var index = 0
        while index < codeEnd {
            guard CalculatorLexer.isAlpha(scalars[index]) else {
                index += 1
                continue
            }
            let start = index
            while index < codeEnd && (CalculatorLexer.isAlpha(scalars[index]) || CalculatorLexer.isDigit(scalars[index])) {
                index += 1
            }
            let isNumberExponent = start > 0 && CalculatorLexer.isDigit(scalars[start - 1])
            var name = ""
            name.unicodeScalars.append(contentsOf: scalars[start..<index])
            if !isNumberExponent && names[name] != nil {
                variables.append(utf16Offsets[start]..<utf16Offsets[index])
            }
        }
        var highlight: Highlight?
        if commentIndex != nil, let bang = source.text.lastIndex(of: "!") {
            highlight = Highlight(rawValue: String(source.text[source.text.index(after: bang)...]))
        }
        return Line(
            range: source.offset..<utf16Offsets[scalars.count],
            result: result,
            variableRanges: variables,
            commentRange: commentIndex.map { utf16Offsets[$0]..<utf16Offsets[scalars.count] },
            highlight: highlight
        )
    }

    /// JavaScript's `String(number)` for the continuation of a line from the last result.
    static func javaScriptString(_ x: Double) -> String {
        if x.isNaN {
            return "NaN"
        }
        if x.isInfinite {
            return x < 0 ? "-Infinity" : "Infinity"
        }
        if x == 0 {
            return "0"
        }
        return "\(x)"
    }
}
