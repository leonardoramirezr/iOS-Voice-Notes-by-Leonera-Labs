import Foundation

/// A value of the note calculator: the subset of mathjs types that notes use. Lists are mathjs arrays and
/// matrices; the rows of a matrix are nested lists.
public indirect enum CalculatorValue: Sendable {
    case number(Double)
    case boolean(Bool)
    case string(String)
    case list([CalculatorValue])
    case function(CalculatorFunction)
    case null
    case undefined
}

/// A built-in function or one defined in the note, such as `f(x) = x^2`.
public struct CalculatorFunction: Sendable {
    let name: String
    let kind: Kind

    indirect enum Kind: Sendable {
        case builtin
        case user(parameters: [String], body: CalculatorNode)
    }

    static func builtin(_ name: String) -> CalculatorFunction {
        CalculatorFunction(name: name, kind: .builtin)
    }
}

extension CalculatorValue: Equatable {
    public static func == (lhs: CalculatorValue, rhs: CalculatorValue) -> Bool {
        switch (lhs, rhs) {
        case let (.number(a), .number(b)):
            return a == b || (a.isNaN && b.isNaN)
        case let (.boolean(a), .boolean(b)):
            return a == b
        case let (.string(a), .string(b)):
            return a == b
        case let (.list(a), .list(b)):
            return a == b
        case let (.function(a), .function(b)):
            return a.name == b.name
        case (.null, .null), (.undefined, .undefined):
            return true
        default:
            return false
        }
    }
}

/// A line that cannot be calculated, such as plain text. Notes show no result for it.
struct CalculatorError: Error, Equatable {
    let message: String

    init(_ message: String) {
        self.message = message
    }
}

extension CalculatorValue {
    var isList: Bool {
        if case .list = self {
            return true
        }
        return false
    }

    /// The dimensions of a list, outermost first; empty for scalars.
    var size: [Int] {
        guard case let .list(items) = self else {
            return []
        }
        guard let first = items.first else {
            return [0]
        }
        return [items.count] + first.size
    }

    /// Every scalar of a list, row by row.
    var flattened: [CalculatorValue] {
        guard case let .list(items) = self else {
            return [self]
        }
        return items.flatMap(\.flattened)
    }

    /// The numeric value of a scalar. Booleans count as 1 and 0 and null as 0, as in mathjs.
    func number(in function: String) throws -> Double {
        switch self {
        case let .number(value):
            return value
        case let .boolean(value):
            return value ? 1 : 0
        case .null:
            return 0
        case let .string(text):
            // mathjs converts numeric strings: "5" + 1 is 6.
            return try CalculatorValue.number(fromString: text)
        default:
            throw CalculatorError("Unexpected type of argument in function \(function)")
        }
    }

    /// JavaScript `Number(text)`, which mathjs uses to convert strings, without its `NaN` results.
    static func number(fromString text: String) throws -> Double {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.isEmpty {
            return 0
        }
        switch trimmed {
        case "NaN":
            return .nan
        case "Infinity", "+Infinity":
            return .infinity
        case "-Infinity":
            return -.infinity
        default:
            break
        }
        let isDecimal = trimmed.allSatisfy { "0123456789.eE+-".contains($0) }
        let hasRadix = ["0b", "0o", "0x"].contains(String(trimmed.prefix(2)))
        if isDecimal || hasRadix, let value = try? CalculatorParser.number(from: trimmed) {
            return value
        }
        throw CalculatorError("String \"\(text)\" is not a valid number")
    }

    /// Checks that nested lists form a rectangular matrix, as mathjs requires.
    func validatedMatrix() throws -> CalculatorValue {
        guard case let .list(items) = self, let first = items.first else {
            return self
        }
        let expected = first.size
        for item in items where item.isList != first.isList || item.size != expected {
            throw CalculatorError("Dimension mismatch")
        }
        return self
    }
}
