import Foundation

/// Formats results with the locale's separators: up to `fractionDigits` decimals (2 in the app), and
/// scientific notation for numbers above 10^12 and for small ones that would round to 0. Lists are shown as
/// `[1, 2]`. Only the display is rounded: calculations keep full `Double` precision.
///
/// `CalculatorFormatter(fractionDigits: 6, scientificFractionDigits: 7)` formats like Notepad Calculator.
public final class CalculatorFormatter {
    private let decimal = NumberFormatter()
    private let scientific = NumberFormatter()
    /// Below this magnitude numbers use scientific notation: 10^-4, or where the decimals would show 0.
    private let smallLimit: Double

    public init(locale: Locale = .autoupdatingCurrent, fractionDigits: Int = 2, scientificFractionDigits: Int? = nil) {
        decimal.locale = locale
        decimal.numberStyle = .decimal
        decimal.usesGroupingSeparator = true
        decimal.minimumFractionDigits = 0
        decimal.maximumFractionDigits = fractionDigits
        decimal.roundingMode = .halfUp
        scientific.locale = locale
        scientific.numberStyle = .scientific
        scientific.exponentSymbol = "E"
        scientific.minimumFractionDigits = 0
        scientific.maximumFractionDigits = scientificFractionDigits ?? fractionDigits
        scientific.roundingMode = .halfUp
        smallLimit = max(1e-4, 0.5 * Foundation.pow(10, -Double(fractionDigits)))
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
        let formatter = (magnitude < smallLimit || magnitude > 1e12) && number != 0 ? scientific : decimal
        return formatter.string(from: NSNumber(value: number)) ?? "\(number)"
    }
}
