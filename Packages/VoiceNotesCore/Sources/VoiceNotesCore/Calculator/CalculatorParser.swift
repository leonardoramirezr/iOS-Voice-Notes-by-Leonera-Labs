import Foundation

/// Operators of the mathjs expression language, named after the mathjs function each one calls.
enum CalculatorOperator: String, Sendable {
    case add, subtract, multiply, divide, dotMultiply, dotDivide, mod
    case pow, dotPow, unaryMinus, unaryPlus, bitNot, not, factorial, ctranspose
    case and, or, xor, bitAnd, bitOr, bitXor, leftShift, rightArithShift, rightLogShift
    case equal, unequal, smaller, larger, smallerEq, largerEq
    case to, nullish
}

/// A node of a parsed expression, mirroring the mathjs node types.
indirect enum CalculatorNode: Sendable {
    case constant(CalculatorValue)
    case symbol(String)
    case parenthesis(CalculatorNode)
    case array([CalculatorNode])
    case operation(CalculatorOperator, [CalculatorNode], isPercentage: Bool)
    case relational([CalculatorOperator], [CalculatorNode])
    case conditional(CalculatorNode, CalculatorNode, CalculatorNode)
    case call(CalculatorNode, [CalculatorNode])
    case accessor(CalculatorNode, CalculatorIndex)
    case range(start: CalculatorNode, end: CalculatorNode, step: CalculatorNode?)
    case assignment(String, CalculatorNode)
    case indexAssignment(CalculatorNode, CalculatorIndex, CalculatorNode)
    case functionAssignment(String, [String], CalculatorNode)
    case block([CalculatorNode])

    var isConstant: Bool {
        if case .constant = self {
            return true
        }
        return false
    }

    var isSymbol: Bool {
        if case .symbol = self {
            return true
        }
        return false
    }

    var isAccessor: Bool {
        if case .accessor = self {
            return true
        }
        return false
    }

    var isOperation: Bool {
        if case .operation = self {
            return true
        }
        return false
    }

    var isPercentage: Bool {
        if case let .operation(_, _, isPercentage) = self {
            return isPercentage
        }
        return false
    }

    /// The operator of an operation node.
    var operation: CalculatorOperator? {
        if case let .operation(op, _, _) = self {
            return op
        }
        return nil
    }

    /// mathjs "rule 2" operand: a number, optionally with a unary `-`, `+` or `~`.
    var isRule2Operand: Bool {
        if isConstant {
            return true
        }
        if case let .operation(op, args, _) = self, args.count == 1, args[0].isConstant {
            return op == .unaryMinus || op == .unaryPlus || op == .bitNot
        }
        return false
    }
}

/// The index of an accessor: `x[1, 2:3]` or the property of `x.name`.
enum CalculatorIndex: Sendable {
    case dimensions([CalculatorNode])
    case property(String)
}

/// The recursive descent parser of mathjs 15 (`expression/parse.js`), ported to Swift with the same precedence,
/// implicit multiplication and percentage rules. Objects (`{...}`) are not supported.
struct CalculatorParser {
    /// Deeper expressions are rejected so a pathological line cannot overflow the stack.
    static let maximumDepth = 120

    private var state: CalculatorLexer
    private var depth = 0

    init(_ expression: String) {
        state = CalculatorLexer(expression)
    }

    static func parse(_ expression: String) throws -> CalculatorNode {
        var parser = CalculatorParser(expression)
        return try parser.parseStart()
    }

    private mutating func parseStart() throws -> CalculatorNode {
        try state.next()
        let node = try parseBlock()
        if !state.token.isEmpty {
            throw state.tokenType == .delimiter
                ? CalculatorError("Unexpected operator \(state.token)")
                : CalculatorError("Unexpected part \"\(state.token)\"")
        }
        return node
    }

    private mutating func enter() throws {
        depth += 1
        if depth > Self.maximumDepth {
            throw CalculatorError("Expression too deeply nested")
        }
    }

    private mutating func openParams() throws {
        state.nestingLevel += 1
        if state.nestingLevel > Self.maximumDepth / 4 {
            throw CalculatorError("Expression too deeply nested")
        }
    }

    private mutating func closeParams() {
        state.nestingLevel -= 1
    }

    private mutating func parseBlock() throws -> CalculatorNode {
        var node: CalculatorNode?
        var blocks: [CalculatorNode] = []
        if !state.token.isEmpty && state.token != "\n" && state.token != ";" {
            node = try parseAssignment()
        }
        while state.token == "\n" || state.token == ";" {
            if blocks.isEmpty, let node {
                blocks.append(node)
            }
            try state.next()
            if state.token != "\n" && state.token != ";" && !state.token.isEmpty {
                let next = try parseAssignment()
                node = next
                blocks.append(next)
            }
        }
        if !blocks.isEmpty {
            return .block(blocks)
        }
        return node ?? .constant(.undefined)
    }

    private mutating func parseAssignment() throws -> CalculatorNode {
        try enter()
        defer { depth -= 1 }
        let node = try parseConditional()
        guard state.token == "=" else {
            return node
        }
        switch node {
        case let .symbol(name):
            try state.nextSkippingNewlines()
            return .assignment(name, try parseAssignment())
        case let .accessor(object, index):
            try state.nextSkippingNewlines()
            return .indexAssignment(object, index, try parseAssignment())
        case let .call(.symbol(name), args):
            var parameters: [String] = []
            for arg in args {
                guard case let .symbol(parameter) = arg else {
                    throw CalculatorError("Invalid left hand side of assignment operator =")
                }
                parameters.append(parameter)
            }
            try state.nextSkippingNewlines()
            return .functionAssignment(name, parameters, try parseAssignment())
        default:
            throw CalculatorError("Invalid left hand side of assignment operator =")
        }
    }

    private mutating func parseConditional() throws -> CalculatorNode {
        var node = try parseLogicalOr()
        while state.token == "?" {
            let previous = state.conditionalLevel
            state.conditionalLevel = state.nestingLevel
            try state.nextSkippingNewlines()
            let condition = node
            let whenTrue = try parseAssignment()
            guard state.token == ":" else {
                throw CalculatorError("False part of conditional expression expected")
            }
            state.conditionalLevel = nil
            try state.nextSkippingNewlines()
            let whenFalse = try parseAssignment()
            node = .conditional(condition, whenTrue, whenFalse)
            state.conditionalLevel = previous
        }
        return node
    }

    private mutating func parseBinary(
        _ operators: [String: CalculatorOperator],
        operand: (inout CalculatorParser) throws -> CalculatorNode
    ) throws -> CalculatorNode {
        var node = try operand(&self)
        while let op = operators[state.token] {
            try state.nextSkippingNewlines()
            node = .operation(op, [node, try operand(&self)], isPercentage: false)
        }
        return node
    }

    private mutating func parseLogicalOr() throws -> CalculatorNode {
        try parseBinary(["or": .or]) { try $0.parseLogicalXor() }
    }

    private mutating func parseLogicalXor() throws -> CalculatorNode {
        try parseBinary(["xor": .xor]) { try $0.parseLogicalAnd() }
    }

    private mutating func parseLogicalAnd() throws -> CalculatorNode {
        try parseBinary(["and": .and]) { try $0.parseBitwiseOr() }
    }

    private mutating func parseBitwiseOr() throws -> CalculatorNode {
        try parseBinary(["|": .bitOr]) { try $0.parseBitwiseXor() }
    }

    private mutating func parseBitwiseXor() throws -> CalculatorNode {
        try parseBinary(["^|": .bitXor]) { try $0.parseBitwiseAnd() }
    }

    private mutating func parseBitwiseAnd() throws -> CalculatorNode {
        try parseBinary(["&": .bitAnd]) { try $0.parseRelational() }
    }

    private mutating func parseRelational() throws -> CalculatorNode {
        let operators: [String: CalculatorOperator] = [
            "==": .equal, "!=": .unequal, "<": .smaller, ">": .larger, "<=": .smallerEq, ">=": .largerEq,
        ]
        var params = [try parseShift()]
        var conditionals: [CalculatorOperator] = []
        while let op = operators[state.token] {
            conditionals.append(op)
            try state.nextSkippingNewlines()
            params.append(try parseShift())
        }
        switch params.count {
        case 1:
            return params[0]
        case 2:
            return .operation(conditionals[0], params, isPercentage: false)
        default:
            return .relational(conditionals, params)
        }
    }

    private mutating func parseShift() throws -> CalculatorNode {
        try parseBinary(["<<": .leftShift, ">>": .rightArithShift, ">>>": .rightLogShift]) { try $0.parseConversion() }
    }

    private mutating func parseConversion() throws -> CalculatorNode {
        var node = try parseRange()
        while state.token == "to" || state.token == "in" {
            let name = state.token
            try state.nextSkippingNewlines()
            // As in mathjs, an empty token (the end of the line) also counts.
            if name == "in" && ["]", ")", "}", ",", ";", ""].contains(state.token) {
                node = .operation(.multiply, [node, .symbol("in")], isPercentage: false)
            } else {
                node = .operation(.to, [node, try parseRange()], isPercentage: false)
            }
        }
        return node
    }

    private mutating func parseRange() throws -> CalculatorNode {
        var node = state.token == ":" ? CalculatorNode.constant(.number(1)) : try parseAddSubtract()
        if state.token == ":" && state.conditionalLevel != state.nestingLevel {
            var params = [node]
            while state.token == ":" && params.count < 3 {
                try state.nextSkippingNewlines()
                if [")", "]", ",", ""].contains(state.token) {
                    params.append(.symbol("end"))
                } else {
                    params.append(try parseAddSubtract())
                }
            }
            if params.count == 3 {
                node = .range(start: params[0], end: params[2], step: params[1])
            } else {
                node = .range(start: params[0], end: params[1], step: nil)
            }
        }
        return node
    }

    private mutating func parseAddSubtract() throws -> CalculatorNode {
        var node = try parseMultiplyDivideModulus()
        let operators: [String: CalculatorOperator] = ["+": .add, "-": .subtract]
        while let op = operators[state.token] {
            try state.nextSkippingNewlines()
            let right = try parseMultiplyDivideModulus()
            if right.isPercentage {
                // `100 + 10%` means 100 + 100 * 10%.
                node = .operation(op, [node, .operation(.multiply, [node, right], isPercentage: false)], isPercentage: false)
            } else {
                node = .operation(op, [node, right], isPercentage: false)
            }
        }
        return node
    }

    private mutating func parseMultiplyDivideModulus() throws -> CalculatorNode {
        let operators: [String: CalculatorOperator] = [
            "*": .multiply, ".*": .dotMultiply, "/": .divide, "./": .dotDivide, "%": .mod, "mod": .mod,
        ]
        return try parseBinary(operators) { try $0.parseImplicitMultiplication() }
    }

    private mutating func parseImplicitMultiplication() throws -> CalculatorNode {
        var node = try parseRule2()
        var last = node
        while true {
            let isNegativeConstant: Bool = {
                if case let .operation(.unaryMinus, args, _) = node, args.first?.isConstant == true {
                    return true
                }
                return false
            }()
            let implicit = state.tokenType == .symbol
                || (state.token == "in" && node.isConstant)
                || (state.token == "in" && isNegativeConstant)
                || (state.tokenType == .number && !last.isConstant && (!last.isOperation || last.operation == .factorial))
                || state.token == "("
            guard implicit else {
                break
            }
            // `2a`, `(2+3)a`, `a b`, `(2+3)2`, `2(3+4)` and `(3+4)(1+2)`.
            last = try parseRule2()
            node = .operation(.multiply, [node, last], isPercentage: false)
        }
        return node
    }

    /// Explicit division binds tighter than implicit multiplication in `number / number symbol`, so `1/2x` is
    /// `(1/2)*x`.
    private mutating func parseRule2() throws -> CalculatorNode {
        var node = try parseUnaryPercentage()
        var last = node
        while state.token == "/" && last.isRule2Operand {
            let beforeSlash = state
            try state.nextSkippingNewlines()
            guard state.tokenType == .number else {
                state = beforeSlash
                break
            }
            let beforeNumber = state
            try state.nextSkippingNewlines()
            guard state.tokenType == .symbol || state.token == "(" || state.token == "in" else {
                state = beforeSlash
                break
            }
            state = beforeNumber
            last = try parseUnaryPercentage()
            node = .operation(.divide, [node, last], isPercentage: false)
        }
        return node
    }

    /// A trailing `%` that is not followed by an operand is a percentage: `10%` is 10 / 100.
    private mutating func parseUnaryPercentage() throws -> CalculatorNode {
        var node = try parseUnary()
        if state.token == "%" {
            let previous = state
            let previousDepth = depth
            try state.nextSkippingNewlines()
            do {
                _ = try parseUnary()
                state = previous
            } catch {
                // As in mathjs, the state is not restored: parsing goes on from where the attempt stopped.
                depth = previousDepth
                node = .operation(.divide, [node, .constant(.number(100))], isPercentage: true)
            }
        }
        return node
    }

    private mutating func parseUnary() throws -> CalculatorNode {
        try enter()
        defer { depth -= 1 }
        let operators: [String: CalculatorOperator] = ["-": .unaryMinus, "+": .unaryPlus, "~": .bitNot, "not": .not]
        if let op = operators[state.token] {
            try state.nextSkippingNewlines()
            return .operation(op, [try parseUnary()], isPercentage: false)
        }
        return try parsePow()
    }

    private mutating func parsePow() throws -> CalculatorNode {
        var node = try parseNullishCoalescing()
        if state.token == "^" || state.token == ".^" {
            let op: CalculatorOperator = state.token == "^" ? .pow : .dotPow
            try state.nextSkippingNewlines()
            // Back to unary so `2^-3` works.
            node = .operation(op, [node, try parseUnary()], isPercentage: false)
        }
        return node
    }

    private mutating func parseNullishCoalescing() throws -> CalculatorNode {
        try parseBinary(["??": .nullish]) { try $0.parseLeftHandOperators() }
    }

    private mutating func parseLeftHandOperators() throws -> CalculatorNode {
        var node = try parseSymbol()
        let operators: [String: CalculatorOperator] = ["!": .factorial, "'": .ctranspose]
        while let op = operators[state.token] {
            try state.next()
            node = .operation(op, [node], isPercentage: false)
            node = try parseAccessors(node)
        }
        return node
    }

    private mutating func parseSymbol() throws -> CalculatorNode {
        let isName = state.tokenType == .symbol
            || (state.tokenType == .delimiter && CalculatorLexer.namedDelimiters.contains(state.token))
        guard isName else {
            return try parseString()
        }
        let name = state.token
        try state.next()
        let node: CalculatorNode
        switch name {
        case "true":
            node = .constant(.boolean(true))
        case "false":
            node = .constant(.boolean(false))
        case "null":
            node = .constant(.null)
        case "undefined":
            node = .constant(.undefined)
        case "NaN":
            node = .constant(.number(.nan))
        case "Infinity":
            node = .constant(.number(.infinity))
        default:
            node = .symbol(name)
        }
        return try parseAccessors(node)
    }

    private mutating func parseAccessors(_ start: CalculatorNode) throws -> CalculatorNode {
        var node = start
        while state.token == "(" || state.token == "[" || state.token == "." {
            if state.token == "(" {
                guard node.isSymbol || node.isAccessor else {
                    return node
                }
                try openParams()
                try state.next()
                let params = try parseList(closing: ")")
                guard state.token == ")" else {
                    throw CalculatorError("Parenthesis ) expected")
                }
                closeParams()
                try state.next()
                node = .call(node, params)
            } else if state.token == "[" {
                try openParams()
                try state.next()
                let params = try parseList(closing: "]")
                guard state.token == "]" else {
                    throw CalculatorError("Parenthesis ] expected")
                }
                closeParams()
                try state.next()
                node = .accessor(node, .dimensions(params))
            } else {
                try state.next()
                let isPropertyName = state.tokenType == .symbol
                    || (state.tokenType == .delimiter && CalculatorLexer.namedDelimiters.contains(state.token))
                guard isPropertyName else {
                    throw CalculatorError("Property name expected after dot")
                }
                let name = state.token
                try state.next()
                node = .accessor(node, .property(name))
            }
        }
        return node
    }

    /// Comma-separated expressions up to the closing token, which is left unread.
    private mutating func parseList(closing: String) throws -> [CalculatorNode] {
        var params: [CalculatorNode] = []
        if state.token != closing {
            params.append(try parseAssignment())
            while state.token == "," {
                try state.next()
                params.append(try parseAssignment())
            }
        }
        return params
    }

    private mutating func parseString() throws -> CalculatorNode {
        guard state.token == "\"" || state.token == "'" else {
            return try parseMatrix()
        }
        let quote = state.token
        let text = try parseStringToken(quote: quote)
        return try parseAccessors(.constant(.string(text)))
    }

    private mutating func parseStringToken(quote: String) throws -> String {
        let escapes: [Unicode.Scalar: String] = [
            "\"": "\"", "'": "'", "\\": "\\", "/": "/", "b": "\u{8}", "f": "\u{C}", "n": "\n", "r": "\r", "t": "\t",
        ]
        let quoteScalar = quote.unicodeScalars.first
        var text = ""
        while let character = state.current, character != quoteScalar {
            if character == "\\" {
                state.index += 1
                guard let escaped = state.current else {
                    throw CalculatorError("Bad escape character")
                }
                if let replacement = escapes[escaped] {
                    text += replacement
                    state.index += 1
                } else if escaped == "u" {
                    var hex = ""
                    for offset in 1...4 {
                        if let digit = state.scalar(at: state.index + offset) {
                            hex.unicodeScalars.append(digit)
                        }
                    }
                    guard hex.unicodeScalars.count == 4, let code = UInt32(hex, radix: 16),
                          let scalar = Unicode.Scalar(code) else {
                        throw CalculatorError("Invalid unicode character")
                    }
                    text.unicodeScalars.append(scalar)
                    state.index += 5
                } else {
                    throw CalculatorError("Bad escape character")
                }
            } else {
                text.unicodeScalars.append(character)
                state.index += 1
            }
        }
        try state.next()
        guard state.token == quote else {
            throw CalculatorError("End of string \(quote) expected")
        }
        try state.next()
        return text
    }

    private mutating func parseMatrix() throws -> CalculatorNode {
        guard state.token == "[" else {
            return try parseObject()
        }
        try openParams()
        try state.next()
        var array: CalculatorNode
        if state.token != "]" {
            let row = try parseRow()
            if state.token == ";" {
                var rows = [row]
                while state.token == ";" {
                    try state.next()
                    if state.token != "]" {
                        rows.append(try parseRow())
                    }
                }
                guard state.token == "]" else {
                    throw CalculatorError("End of matrix ] expected")
                }
                closeParams()
                try state.next()
                let columns = rows[0].count
                guard rows.allSatisfy({ $0.count == columns }) else {
                    throw CalculatorError("Column dimensions mismatch")
                }
                array = .array(rows.map { .array($0) })
            } else {
                guard state.token == "]" else {
                    throw CalculatorError("End of matrix ] expected")
                }
                closeParams()
                try state.next()
                array = .array(row)
            }
        } else {
            closeParams()
            try state.next()
            array = .array([])
        }
        return try parseAccessors(array)
    }

    private mutating func parseRow() throws -> [CalculatorNode] {
        var params = [try parseAssignment()]
        while state.token == "," {
            try state.next()
            if state.token != "]" && state.token != ";" {
                params.append(try parseAssignment())
            }
        }
        return params
    }

    private mutating func parseObject() throws -> CalculatorNode {
        guard state.token == "{" else {
            return try parseNumber()
        }
        throw CalculatorError("Objects are not supported")
    }

    private mutating func parseNumber() throws -> CalculatorNode {
        guard state.tokenType == .number else {
            return try parseParentheses()
        }
        let text = state.token
        try state.next()
        return .constant(.number(try Self.number(from: text)))
    }

    private mutating func parseParentheses() throws -> CalculatorNode {
        guard state.token == "(" else {
            throw CalculatorError(state.token.isEmpty ? "Unexpected end of expression" : "Value expected")
        }
        try openParams()
        try state.next()
        let node = try parseAssignment()
        guard state.token == ")" else {
            throw CalculatorError("Parenthesis ) expected")
        }
        closeParams()
        try state.next()
        return try parseAccessors(.parenthesis(node))
    }

    /// Converts a number token like JavaScript's `Number()`: decimals, exponents and `0b`, `0o`, `0x` literals.
    static func number(from text: String) throws -> Double {
        let radixes: [String: Int] = ["0b": 2, "0o": 8, "0x": 16]
        if let radix = radixes[String(text.prefix(2))] {
            let digits = text.dropFirst(2)
            let parts = digits.split(separator: ".", omittingEmptySubsequences: false)
            guard !digits.contains("i"), let integerPart = parts.first, parts.count <= 2,
                  !(integerPart.isEmpty && parts.count == 1),
                  let integer = integerPart.isEmpty ? 0 : UInt64(integerPart, radix: radix) else {
                throw CalculatorError("Invalid number \(text)")
            }
            var value = Double(integer)
            if parts.count == 2 {
                var scale = 1.0
                for digit in parts[1] {
                    guard let digitValue = Int(String(digit), radix: radix) else {
                        throw CalculatorError("Invalid number \(text)")
                    }
                    scale /= Double(radix)
                    value += Double(digitValue) * scale
                }
            }
            return value
        }
        var normalized = text
        if normalized.hasPrefix(".") {
            normalized = "0" + normalized
        }
        if let dot = normalized.firstIndex(of: "."), normalized.index(after: dot) == normalized.endIndex
            || !normalized[normalized.index(after: dot)].isNumber {
            normalized.insert("0", at: normalized.index(after: dot))
        }
        guard let value = Double(normalized) else {
            throw CalculatorError("Invalid number \(text)")
        }
        return value
    }
}
