import Foundation

/// Evaluates expressions against the variables of a note, like mathjs `evaluate(expression, scope)`.
final class CalculatorInterpreter {
    static let maximumCallDepth = 48

    /// The note's variables (the mathjs scope).
    var variables: [String: CalculatorValue] = [:]
    /// Arguments of the user functions being called, innermost last, and `end` inside an index.
    private var frames: [[String: CalculatorValue]] = []
    /// Evaluation steps left before a line is abandoned, so a pathological note cannot block the editor.
    var remainingSteps: Int

    init(stepBudget: Int = 2_000_000) {
        remainingSteps = stepBudget
    }

    func evaluate(_ expression: String) throws -> CalculatorValue {
        try evaluate(CalculatorParser.parse(expression))
    }

    func evaluate(_ node: CalculatorNode) throws -> CalculatorValue {
        remainingSteps -= 1
        guard remainingSteps >= 0 else {
            throw CalculatorError("Calculation too long")
        }
        switch node {
        case let .constant(value):
            return value
        case let .symbol(name):
            return try lookup(name)
        case let .parenthesis(inner):
            return try evaluate(inner)
        case let .array(items):
            let values = try items.map { try evaluate($0) }
            try CalculatorMath.checkSize(values.count)
            return try CalculatorValue.list(values).validatedMatrix()
        case let .operation(op, args, _):
            return try evaluateOperation(op, args)
        case let .relational(conditionals, params):
            var right = try evaluate(params[0])
            for (index, op) in conditionals.enumerated() {
                let left = right
                right = try evaluate(params[index + 1])
                guard Self.isTruthy(try Self.apply(op, left, right)) else {
                    return .boolean(false)
                }
            }
            return .boolean(true)
        case let .conditional(condition, whenTrue, whenFalse):
            return try Self.testCondition(try evaluate(condition)) ? evaluate(whenTrue) : evaluate(whenFalse)
        case let .call(callee, argNodes):
            let function = try resolveFunction(callee)
            if case .builtin = function.kind, let op = Self.lazyOperators[function.name], let first = argNodes.first {
                // and(a, b) is as lazy as `a and b`: and(false, anything) is false.
                let left = try evaluate(first)
                if let result = try Self.shortCircuit(op, left) {
                    return result
                }
                guard argNodes.count == 2 else {
                    throw CalculatorError("Wrong number of arguments in function \(function.name)")
                }
                return try Self.apply(op, left, try evaluate(argNodes[1]))
            }
            let args = try argNodes.map { try evaluate($0) }
            return try call(function, args)
        case let .accessor(objectNode, index):
            let object = try evaluate(objectNode)
            guard case let .dimensions(indexNodes) = index else {
                throw CalculatorError("Properties are not supported")
            }
            return try CalculatorIndexing.subset(object, try evaluateIndex(indexNodes, of: object))
        case let .range(startNode, endNode, stepNode):
            let start = try evaluate(startNode).number(in: "range")
            let end = try evaluate(endNode).number(in: "range")
            let step = try stepNode.map { try evaluate($0).number(in: "range") } ?? 1
            return try CalculatorBuiltins.range(start, end, step, includeEnd: true)
        case let .assignment(name, valueNode):
            let value = try evaluate(valueNode)
            assign(name, value)
            return value
        case let .indexAssignment(objectNode, index, valueNode):
            guard case let .symbol(name) = objectNode, case let .dimensions(indexNodes) = index else {
                throw CalculatorError("Only variables can be assigned by index")
            }
            let object = try lookup(name)
            let indices = try evaluateIndex(indexNodes, of: object)
            let value = try evaluate(valueNode)
            assign(name, try CalculatorIndexing.assign(object, indices, value))
            return value
        case let .functionAssignment(name, parameters, body):
            let function = CalculatorValue.function(
                CalculatorFunction(name: name, kind: .user(parameters: parameters, body: body))
            )
            assign(name, function)
            return function
        case let .block(nodes):
            for node in nodes {
                _ = try evaluate(node)
            }
            // mathjs returns a ResultSet, which is never shown as a result.
            return .undefined
        }
    }

    // MARK: - Names

    private func localValue(_ name: String) -> CalculatorValue? {
        for frame in frames.reversed() {
            if let value = frame[name] {
                return value
            }
        }
        return variables[name]
    }

    private func lookup(_ name: String) throws -> CalculatorValue {
        if let value = localValue(name) {
            return value
        }
        if let constant = CalculatorBuiltins.constants[name] {
            return .number(constant)
        }
        if CalculatorBuiltins.functionNames.contains(name) {
            return .function(.builtin(name))
        }
        throw CalculatorError("Undefined symbol \(name)")
    }

    private func assign(_ name: String, _ value: CalculatorValue) {
        for index in frames.indices.reversed() where frames[index][name] != nil {
            frames[index][name] = value
            return
        }
        variables[name] = value
    }

    private func resolveFunction(_ callee: CalculatorNode) throws -> CalculatorFunction {
        if case let .symbol(name) = callee {
            if let value = localValue(name) {
                guard case let .function(function) = value else {
                    throw CalculatorError("\(name) is not a function")
                }
                return function
            }
            guard CalculatorBuiltins.functionNames.contains(name) else {
                throw CalculatorError("Undefined function \(name)")
            }
            return .builtin(name)
        }
        guard case let .function(function) = try evaluate(callee) else {
            throw CalculatorError("Value is not a function")
        }
        return function
    }

    private func call(_ function: CalculatorFunction, _ args: [CalculatorValue]) throws -> CalculatorValue {
        switch function.kind {
        case .builtin:
            return try CalculatorBuiltins.call(function.name, args)
        case let .user(parameters, body):
            guard args.count == parameters.count else {
                throw CalculatorError("Wrong number of arguments in function \(function.name)")
            }
            guard frames.count < Self.maximumCallDepth else {
                throw CalculatorError("Maximum call depth exceeded")
            }
            var frame: [String: CalculatorValue] = [:]
            for (parameter, value) in zip(parameters, args) {
                frame[parameter] = value
            }
            frames.append(frame)
            defer { frames.removeLast() }
            return try evaluate(body)
        }
    }

    /// One-based index values, with `end` bound to the size of each dimension.
    private func evaluateIndex(_ nodes: [CalculatorNode], of object: CalculatorValue) throws -> [CalculatorValue] {
        let size = object.size
        return try nodes.enumerated().map { dimension, node in
            frames.append(["end": .number(Double(dimension < size.count ? size[dimension] : 1))])
            defer { frames.removeLast() }
            return try evaluate(node)
        }
    }

    // MARK: - Operators

    private func evaluateOperation(_ op: CalculatorOperator, _ args: [CalculatorNode]) throws -> CalculatorValue {
        switch op {
        case .and, .or, .bitAnd, .bitOr, .nullish:
            // Lazy like the mathjs transforms: the right side is skipped when the left decides the result.
            let left = try evaluate(args[0])
            if let result = try Self.shortCircuit(op, left) {
                return result
            }
            return try Self.apply(op, left, try evaluate(args[1]))
        default:
            let values = try args.map { try evaluate($0) }
            if values.count == 1 {
                return try Self.apply(op, values[0])
            }
            return try Self.apply(op, values[0], values[1])
        }
    }

    /// The functions that mathjs evaluates lazily through transforms.
    private static let lazyOperators: [String: CalculatorOperator] = [
        "and": .and, "or": .or, "bitAnd": .bitAnd, "bitOr": .bitOr, "nullish": .nullish,
    ]

    static func shortCircuit(_ op: CalculatorOperator, _ left: CalculatorValue) throws -> CalculatorValue? {
        if left.isList {
            return nil
        }
        switch op {
        case .and:
            return try isTrue(left, in: "and") ? nil : .boolean(false)
        case .or:
            return try isTrue(left, in: "or") ? .boolean(true) : nil
        case .bitAnd:
            if case let .number(x) = left, x.isNaN {
                return .number(.nan)
            }
            if left == .number(0) || left == .boolean(false) {
                return .number(0)
            }
            return nil
        case .bitOr:
            if case let .number(x) = left, x.isNaN {
                return .number(.nan)
            }
            if left == .number(-1) {
                return .number(-1)
            }
            if left == .boolean(true) {
                return .number(1)
            }
            return nil
        case .nullish:
            return left == .null || left == .undefined ? nil : left
        default:
            return nil
        }
    }

    /// The truth value of a scalar in the logical functions.
    static func isTrue(_ value: CalculatorValue, in function: String) throws -> Bool {
        switch value {
        case let .number(x):
            return x != 0 && !x.isNaN
        case let .boolean(b):
            return b
        case .null:
            return false
        default:
            throw CalculatorError("Unexpected type of argument in function \(function)")
        }
    }

    /// JavaScript truthiness, used by relational chains.
    static func isTruthy(_ value: CalculatorValue) -> Bool {
        switch value {
        case let .number(x):
            return x != 0 && !x.isNaN
        case let .boolean(b):
            return b
        case let .string(s):
            return !s.isEmpty
        case .null, .undefined:
            return false
        case .list, .function:
            return true
        }
    }

    /// The condition of `a ? b : c`.
    static func testCondition(_ value: CalculatorValue) throws -> Bool {
        switch value {
        case let .number(x):
            return x != 0 && !x.isNaN
        case let .boolean(b):
            return b
        case let .string(s):
            return !s.isEmpty
        case .null, .undefined:
            return false
        default:
            throw CalculatorError("Unsupported type of condition")
        }
    }

    static func apply(_ op: CalculatorOperator, _ x: CalculatorValue) throws -> CalculatorValue {
        switch op {
        case .unaryMinus:
            // mathjs skips the zeros of a list here, so -[0] is [0] while -0 alone is -0.
            let isList = x.isList
            return try CalculatorMath.map(x) { value in
                if isList, case .number(0) = value {
                    return value
                }
                return .number(-(try value.number(in: "unaryMinus")))
            }
        case .unaryPlus:
            return try CalculatorMath.map(x) { .number(try $0.number(in: "unaryPlus")) }
        case .not:
            return try CalculatorMath.map(x) { .boolean(!(try isTrue($0, in: "not"))) }
        case .bitNot:
            return try CalculatorMath.map(x) {
                let value = try $0.number(in: "bitNot")
                guard CalculatorMath.isInteger(value) else {
                    throw CalculatorError("Integer expected in function bitNot")
                }
                return .number(Double(~CalculatorMath.toInt32(value)))
            }
        case .factorial:
            return try CalculatorMath.map(x) { .number(try CalculatorMath.factorial(try $0.number(in: "factorial"))) }
        case .ctranspose:
            // mathjs computes conj(transpose(x)), which turns booleans and numeric strings into numbers.
            return try CalculatorMath.map(try CalculatorMath.transpose(x)) { value in
                if case .null = value {
                    throw CalculatorError("Unexpected type of argument in function conj")
                }
                return .number(try value.number(in: "conj"))
            }
        default:
            throw CalculatorError("Operator \(op.rawValue) needs two operands")
        }
    }

    static func apply(_ op: CalculatorOperator, _ a: CalculatorValue, _ b: CalculatorValue) throws -> CalculatorValue {
        let name = op.rawValue
        if [.leftShift, .rightArithShift, .rightLogShift].contains(op), a.isList != b.isList {
            // mathjs shortcuts: a list shifted by 0 stays as is, and 0 shifted by a list gives zeros.
            if b.isList, CalculatorMath.nearlyEqual(try a.number(in: name), 0) {
                return CalculatorMath.map(b) { _ in .number(0) }
            }
            if a.isList, CalculatorMath.nearlyEqual(try b.number(in: name), 0) {
                return a
            }
        }
        func numeric(_ transform: @escaping (Double, Double) throws -> Double) throws -> CalculatorValue {
            try CalculatorMath.elementwise(a, b) { .number(try transform(try $0.number(in: name), try $1.number(in: name))) }
        }
        func compare(_ test: @escaping (Double, Double) -> Bool) throws -> CalculatorValue {
            try CalculatorMath.elementwise(a, b) { .boolean(test(try $0.number(in: name), try $1.number(in: name))) }
        }
        func logical(_ test: @escaping (Bool, Bool) -> Bool) throws -> CalculatorValue {
            try CalculatorMath.elementwise(a, b) { .boolean(test(try isTrue($0, in: name), try isTrue($1, in: name))) }
        }
        func bitwise(_ transform: @escaping (Int32, Int32) -> Double) throws -> CalculatorValue {
            try numeric { x, y in
                let (i, j) = try CalculatorMath.bitwiseIntegers(x, y, name)
                return transform(i, j)
            }
        }
        switch op {
        case .add:
            return try numeric(+)
        case .subtract:
            return try numeric(-)
        case .multiply:
            return try CalculatorMath.multiply(a, b)
        case .divide:
            return try CalculatorMath.divide(a, b)
        case .dotMultiply:
            return try numeric(*)
        case .dotDivide:
            return try numeric(/)
        case .mod:
            return try numeric(CalculatorMath.mod)
        case .pow:
            if a.isList {
                return try CalculatorMath.matrixPower(a, b)
            }
            guard !b.isList else {
                throw CalculatorError("Unexpected type of argument in function pow")
            }
            return .number(try CalculatorMath.pow(try a.number(in: name), try b.number(in: name)))
        case .dotPow:
            return try numeric(CalculatorMath.pow)
        case .and:
            // mathjs gives zeros when a list meets a false scalar: [1, 2] and 0 is [0, 0].
            if a.isList != b.isList {
                let (list, scalar) = a.isList ? (a, b) : (b, a)
                if !(try isTrue(scalar, in: name)) {
                    return CalculatorMath.map(list) { _ in .number(0) }
                }
            }
            return try logical { $0 && $1 }
        case .or:
            return try logical { $0 || $1 }
        case .xor:
            return try logical { $0 != $1 }
        case .bitAnd:
            return try bitwise { Double($0 & $1) }
        case .bitOr:
            return try bitwise { Double($0 | $1) }
        case .bitXor:
            return try bitwise { Double($0 ^ $1) }
        case .leftShift:
            return try bitwise { Double($0 << ($1 & 31)) }
        case .rightArithShift:
            return try bitwise { Double($0 >> ($1 & 31)) }
        case .rightLogShift:
            return try bitwise { Double(UInt32(bitPattern: $0) >> UInt32($1 & 31)) }
        case .equal:
            return try compare(CalculatorMath.nearlyEqual)
        case .unequal:
            return try compare { !CalculatorMath.nearlyEqual($0, $1) }
        case .smaller:
            return try compare { $0 < $1 && !CalculatorMath.nearlyEqual($0, $1) }
        case .larger:
            return try compare { $0 > $1 && !CalculatorMath.nearlyEqual($0, $1) }
        case .smallerEq:
            return try compare { $0 <= $1 || CalculatorMath.nearlyEqual($0, $1) }
        case .largerEq:
            return try compare { $0 >= $1 || CalculatorMath.nearlyEqual($0, $1) }
        case .nullish:
            return try CalculatorMath.elementwise(a, b) { left, right in
                left == .null || left == .undefined ? right : left
            }
        case .to:
            throw CalculatorError("Units are not supported")
        default:
            throw CalculatorError("Operator \(name) needs one operand")
        }
    }
}
