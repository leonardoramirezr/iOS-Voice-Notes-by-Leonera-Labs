import Foundation

/// Formats results like Notepad Calculator: up to 6 decimals with the locale's separators, and scientific
/// notation with up to 7 decimals below 0.0001 and above 10^12. Lists are shown as `[1, 2]`.
public final class CalculatorFormatter {
    private let decimal = NumberFormatter()
    private let scientific = NumberFormatter()

    public init(locale: Locale = .autoupdatingCurrent) {
        decimal.locale = locale
        decimal.numberStyle = .decimal
        decimal.usesGroupingSeparator = true
        decimal.minimumFractionDigits = 0
        decimal.maximumFractionDigits = 6
        decimal.roundingMode = .halfUp
        scientific.locale = locale
        scientific.numberStyle = .scientific
        scientific.exponentSymbol = "E"
        scientific.minimumFractionDigits = 0
        scientific.maximumFractionDigits = 7
        scientific.roundingMode = .halfUp
    }

    public func string(for value: CalculatorValue) -> String {
        switch value {
        case let .number(number):
            return string(for: number)
        case let .list(items):
            return "[" + items.map { string(for: $0) }.joined(separator: ", ") + "]"
        case let .boolean(flag):
            return flag ? "true" : "false"
        case let .string(text):
            return "\"\(text)\""
        case let .function(function):
            return function.name
        case .null:
            return "null"
        case .undefined:
            return "undefined"
        }
    }

    public func string(for number: Double) -> String {
        if number.isNaN {
            return "NaN"
        }
        if number.isInfinite {
            return number < 0 ? decimal.minusSign + "∞" : "∞"
        }
        let magnitude = abs(number)
        let formatter = (magnitude < 1e-4 || magnitude > 1e12) && number != 0 ? scientific : decimal
        return formatter.string(from: NSNumber(value: number)) ?? "\(number)"
    }
}
