import Foundation

/// The tokenizer of the mathjs 15 expression parser, ported to Swift. It is a value type so the parser can
/// save and restore its state to look ahead, as mathjs does.
struct CalculatorLexer {
    enum TokenType: Equatable {
        case null, delimiter, number, symbol, unknown
    }

    static let delimiters: Set<String> = [
        ",", "(", ")", "[", "]", "{", "}", "\"", "'", ";", "+", "-", "*", ".*", "/", "./", "%", "^", ".^",
        "~", "!", "&", "|", "^|", "=", ":", "?", "??", "==", "!=", "<", ">", "<=", ">=", "<<", ">>", ">>>",
    ]
    static let namedDelimiters: Set<String> = ["mod", "to", "in", "and", "xor", "or", "not"]

    let characters: [Unicode.Scalar]
    var index = 0
    var token = ""
    var tokenType = TokenType.null
    var nestingLevel = 0
    /// The nesting level of the conditional expression being parsed, if any.
    var conditionalLevel: Int?

    init(_ expression: String) {
        characters = Array(expression.unicodeScalars)
    }

    var current: Unicode.Scalar? {
        scalar(at: index)
    }

    func scalar(at position: Int) -> Unicode.Scalar? {
        position >= 0 && position < characters.count ? characters[position] : nil
    }

    func string(length: Int) -> String {
        var result = ""
        for offset in 0..<length {
            guard let character = scalar(at: index + offset) else {
                break
            }
            result.unicodeScalars.append(character)
        }
        return result
    }

    private mutating func appendCurrent() {
        if let current {
            token.unicodeScalars.append(current)
        }
        index += 1
    }

    /// Reads the next token, skipping whitespace and `#` comments.
    mutating func next() throws {
        tokenType = .null
        token = ""
        while true {
            if current == "#" {
                while let character = current, character != "\n" {
                    index += 1
                }
            }
            if Self.isWhitespace(current, nestingLevel: nestingLevel) {
                index += 1
            } else {
                break
            }
        }
        guard let first = current else {
            tokenType = .delimiter
            return
        }
        if first == "\n" && nestingLevel == 0 {
            tokenType = .delimiter
            token = "\n"
            index += 1
            return
        }
        for length in [3, 2, 1] {
            let candidate = string(length: length)
            if candidate.unicodeScalars.count == length && Self.delimiters.contains(candidate) {
                tokenType = .delimiter
                token = candidate
                index += length
                return
            }
        }
        if Self.isDigitDot(first) {
            try readNumber()
            return
        }
        if Self.isAlpha(first) {
            while let character = current, Self.isAlpha(character) || Self.isDigit(character) {
                appendCurrent()
            }
            tokenType = Self.namedDelimiters.contains(token) ? .delimiter : .symbol
            return
        }
        tokenType = .unknown
        while current != nil {
            appendCurrent()
        }
        throw CalculatorError("Syntax error in part \"\(token)\"")
    }

    /// Skips newline tokens, which only appear inside a multi-line expression.
    mutating func nextSkippingNewlines() throws {
        repeat {
            try next()
        } while token == "\n"
    }

    private mutating func readNumber() throws {
        tokenType = .number
        let prefix = string(length: 2)
        if prefix == "0b" || prefix == "0o" || prefix == "0x" {
            appendCurrent()
            appendCurrent()
            while let character = current, Self.isAlpha(character) || Self.isDigit(character) {
                appendCurrent()
            }
            if current == "." {
                appendCurrent()
                while let character = current, Self.isAlpha(character) || Self.isDigit(character) {
                    appendCurrent()
                }
            } else if current == "i" {
                appendCurrent()
                while let character = current, Self.isDigit(character) {
                    appendCurrent()
                }
            }
            return
        }
        if current == "." {
            appendCurrent()
            guard let character = current, Self.isDigit(character) else {
                // A lone dot, as in a property accessor.
                tokenType = .delimiter
                return
            }
        } else {
            while let character = current, Self.isDigit(character) {
                appendCurrent()
            }
            skipThousandsSeparators()
            if Self.isDecimalMark(current, next: scalar(at: index + 1)) {
                appendCurrent()
            }
        }
        while let character = current, Self.isDigit(character) {
            appendCurrent()
        }
        if current == "E" || current == "e" {
            let following = scalar(at: index + 1)
            if let following, Self.isDigit(following) || following == "-" || following == "+" {
                appendCurrent()
                if current == "+" || current == "-" {
                    appendCurrent()
                }
                guard let character = current, Self.isDigit(character) else {
                    throw CalculatorError("Digit expected")
                }
                while let character = current, Self.isDigit(character) {
                    appendCurrent()
                }
                if Self.isDecimalMark(current, next: scalar(at: index + 1)) {
                    throw CalculatorError("Digit expected")
                }
            } else if Self.isDecimalMark(following, next: scalar(at: index + 2)) {
                index += 1
                throw CalculatorError("Digit expected")
            }
        }
    }

    // MARK: - Character classes

    static func isWhitespace(_ character: Unicode.Scalar?, nestingLevel: Int) -> Bool {
        character == " " || character == "\t" || character == "\u{00A0}" || (character == "\n" && nestingLevel > 0)
    }

    static func isDigit(_ character: Unicode.Scalar) -> Bool {
        ("0"..."9").contains(character)
    }

    static func isDigitDot(_ character: Unicode.Scalar) -> Bool {
        isDigit(character) || character == "."
    }

    /// Reads the thousands groups of an integer part written as `2,020,000`, leaving the commas out of the
    /// token. Commas count as separators only when the first group has one to three digits and does not
    /// start with `0`, and every comma is followed by exactly three digits; otherwise they stay list
    /// separators, so `[0,500]` and `max(1, 234)` keep their meaning. This is an extension of the mathjs
    /// syntax.
    private mutating func skipThousandsSeparators() {
        guard (1...3).contains(token.unicodeScalars.count), token.unicodeScalars.first != "0" else { return }
        while current == ",", (1...3).allSatisfy({ scalar(at: index + $0).map(Self.isDigit) == true }),
              scalar(at: index + 4).map(Self.isDigit) != true {
            index += 1
            for _ in 0..<3 { appendCurrent() }
        }
    }

    static func isDecimalMark(_ character: Unicode.Scalar?, next: Unicode.Scalar?) -> Bool {
        character == "." && next != "/" && next != "*" && next != "^"
    }

    /// Latin and Greek letters, `_`, `$`, letter-like symbols and mathematical alphanumeric symbols.
    static func isAlpha(_ character: Unicode.Scalar) -> Bool {
        switch character.value {
        case 0x41...0x5A, 0x61...0x7A, 0x5F, 0x24, 0xC0...0x2AF, 0x370...0x3FF, 0x2100...0x214F, 0x1D400...0x1D7FF:
            return true
        default:
            return false
        }
    }
}
