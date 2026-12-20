import Foundation

/// The mathjs constants and functions that work on plain numbers and matrices, with the mathjs 15 rules for
/// which functions apply element-wise to lists. Results that mathjs would give as complex numbers or units are
/// errors here, so those lines show no result, as in Notepad Calculator.
enum CalculatorBuiltins {
    static let constants: [String: Double] = [
        "pi": Double.pi, "PI": Double.pi, "e": 2.718_281_828_459_045, "E": 2.718_281_828_459_045,
        "tau": 2 * Double.pi, "phi": 1.618_033_988_749_895, "LN2": 0.693_147_180_559_945_3,
        "LN10": 2.302_585_092_994_046, "LOG2E": 1.442_695_040_888_963_4, "LOG10E": 0.434_294_481_903_251_8,
        "SQRT1_2": 0.707_106_781_186_547_6, "SQRT2": 1.414_213_562_373_095_1,
    ]

    /// Functions applied to each element of a list.
    private static let elementwiseUnary: Set<String> = [
        "abs", "sign", "log10", "log2", "log1p", "factorial", "unaryPlus", "number",
        "isInteger", "isNegative", "isPositive", "isZero", "isNaN", "isPrime", "not",
    ]

    /// Functions of one number that reject lists.
    private static let scalarUnary: Set<String> = [
        "sqrt", "cbrt", "exp", "expm1", "square", "cube", "gamma", "sin", "cos", "tan", "sec", "csc", "cot",
        "asin", "acos", "atan", "asec", "acsc", "acot", "sinh", "cosh", "tanh", "sech", "csch", "coth", "asinh",
        "acosh", "atanh", "asech", "acsch", "acoth",
    ]

    private static let operators: [String: CalculatorOperator] = [
        "subtract": .subtract, "divide": .divide, "mod": .mod, "pow": .pow, "dotMultiply": .dotMultiply,
        "dotDivide": .dotDivide, "dotPow": .dotPow, "equal": .equal, "unequal": .unequal, "smaller": .smaller,
        "larger": .larger, "smallerEq": .smallerEq, "largerEq": .largerEq, "and": .and, "or": .or, "xor": .xor,
        "bitAnd": .bitAnd, "bitOr": .bitOr, "bitXor": .bitXor, "leftShift": .leftShift,
        "rightArithShift": .rightArithShift, "rightLogShift": .rightLogShift, "nullish": .nullish,
    ]

    private static let others: Set<String> = [
        "add", "multiply", "unaryMinus", "bitNot", "ctranspose", "log", "round", "floor", "ceil", "fix", "atan2", "nthRoot",
        "gcd", "lcm", "hypot", "combinations", "permutations", "compare", "sum", "prod", "mean", "median", "min",
        "max", "std", "variance", "mode", "mad", "quantileSeq", "cumsum", "count", "size", "transpose", "det",
        "inv", "trace", "diag", "identity", "zeros", "ones", "range", "concat", "flatten", "sort", "dot", "cross",
        "norm",
    ]

    static let functionNames: Set<String> = elementwiseUnary.union(scalarUnary).union(operators.keys).union(others)

    static func call(_ name: String, _ args: [CalculatorValue]) throws -> CalculatorValue {
        if elementwiseUnary.contains(name) {
            let x = try single(name, args)
            return try CalculatorMath.map(x) { try elementwiseValue(name, $0) }
        }
        if scalarUnary.contains(name) {
            let x = try single(name, args)
            guard !x.isList else {
                throw CalculatorError("Unexpected type of argument in function \(name)")
            }
            return .number(try scalar(name, try x.number(in: name)))
        }
        if let op = operators[name] {
            guard args.count == 2 else {
                throw CalculatorError("Wrong number of arguments in function \(name)")
            }
            return try CalculatorInterpreter.apply(op, args[0], args[1])
        }
        return try other(name, args)
    }

    private static func single(_ name: String, _ args: [CalculatorValue]) throws -> CalculatorValue {
        guard args.count == 1 else {
            throw CalculatorError("Wrong number of arguments in function \(name)")
        }
        return args[0]
    }

    private static func complex() -> CalculatorError {
        CalculatorError("The result is a complex number")
    }

    private static func elementwiseValue(_ name: String, _ value: CalculatorValue) throws -> CalculatorValue {
        switch name {
        case "number":
            return .number(try value.number(in: name))
        case "not":
            return .boolean(!(try CalculatorInterpreter.isTrue(value, in: name)))
        default:
            break
        }
        let x = try value.number(in: name)
        switch name {
        case "abs":
            return .number(abs(x))
        case "sign":
            return .number(CalculatorMath.sign(x))
        case "log10":
            guard x >= 0 else {
                throw complex()
            }
            return .number(log10(x))
        case "log2":
            guard x >= 0 else {
                throw complex()
            }
            return .number(log2(x))
        case "log1p":
            guard x >= -1 else {
                throw complex()
            }
            return .number(log1p(x))
        case "factorial":
            return .number(try CalculatorMath.factorial(x))
        case "unaryPlus":
            return .number(x)
        case "isInteger":
            return .boolean(CalculatorMath.isInteger(x))
        case "isNegative":
            return .boolean(x < 0 && !CalculatorMath.nearlyEqual(x, 0))
        case "isPositive":
            return .boolean(x > 0 && !CalculatorMath.nearlyEqual(x, 0))
        case "isZero":
            return .boolean(CalculatorMath.nearlyEqual(x, 0))
        case "isNaN":
            return .boolean(x.isNaN)
        case "isPrime":
            return .boolean(CalculatorMath.isPrime(x))
        default:
            throw CalculatorError("Undefined function \(name)")
        }
    }

    private static func scalar(_ name: String, _ x: Double) throws -> Double {
        switch name {
        case "sqrt":
            if x.isNaN {
                return .nan
            }
            guard x >= 0 else {
                throw complex()
            }
            return x.squareRoot()
        case "cbrt":
            return CalculatorMath.cbrt(x)
        case "exp":
            return exp(x)
        case "expm1":
            return expm1(x)
        case "square":
            return x * x
        case "cube":
            return x * x * x
        case "gamma":
            return CalculatorMath.gamma(x)
        case "sin":
            return sin(x)
        case "cos":
            return cos(x)
        case "tan":
            return tan(x)
        case "sec":
            return 1 / cos(x)
        case "csc":
            return 1 / sin(x)
        case "cot":
            return 1 / tan(x)
        case "asin":
            guard x >= -1 && x <= 1 else {
                throw complex()
            }
            return asin(x)
        case "acos":
            guard x >= -1 && x <= 1 else {
                throw complex()
            }
            return acos(x)
        case "atan":
            return atan(x)
        case "asec":
            guard x <= -1 || x >= 1 else {
                throw complex()
            }
            return acos(1 / x)
        case "acsc":
            guard x <= -1 || x >= 1 else {
                throw complex()
            }
            return asin(1 / x)
        case "acot":
            return atan(1 / x)
        case "sinh":
            return sinh(x)
        case "cosh":
            return cosh(x)
        case "tanh":
            return tanh(x)
        case "sech":
            return 2 / (exp(x) + exp(-x))
        case "csch":
            if x == 0 {
                return .infinity
            }
            return abs(2 / (exp(x) - exp(-x))) * CalculatorMath.sign(x)
        case "coth":
            let e = exp(2 * x)
            return (e + 1) / (e - 1)
        case "asinh":
            return asinh(x)
        case "acosh":
            guard x >= 1 else {
                throw complex()
            }
            return acosh(x)
        case "atanh":
            guard x >= -1 && x <= 1 else {
                throw complex()
            }
            return atanh(x)
        case "asech":
            guard x <= 1 && x >= -1, 1 / x > 0 else {
                throw complex()
            }
            let inverse = 1 / x
            return log((inverse * inverse - 1).squareRoot() + inverse)
        case "acsch":
            let inverse = 1 / x
            return log(inverse + (inverse * inverse + 1).squareRoot())
        case "acoth":
            guard x >= 1 || x <= -1 else {
                throw complex()
            }
            return x.isFinite ? (log((x + 1) / x) + log(x / (x - 1))) / 2 : 0
        default:
            throw CalculatorError("Undefined function \(name)")
        }
    }

    // MARK: - Other functions

    private static func integer(_ value: CalculatorValue, _ name: String) throws -> Int {
        let x = try value.number(in: name)
        guard CalculatorMath.isInteger(x), abs(x) <= 1_000_000_000 else {
            throw CalculatorError("Integer expected in function \(name)")
        }
        return Int(x)
    }

    private static func other(_ name: String, _ args: [CalculatorValue]) throws -> CalculatorValue {
        switch name {
        case "add", "multiply":
            guard args.count >= 2 else {
                throw CalculatorError("Too few arguments in function \(name)")
            }
            let op: CalculatorOperator = name == "add" ? .add : .multiply
            return try args.dropFirst().reduce(args[0]) { try CalculatorInterpreter.apply(op, $0, $1) }
        case "unaryMinus":
            return try CalculatorInterpreter.apply(.unaryMinus, try single(name, args))
        case "bitNot":
            return try CalculatorInterpreter.apply(.bitNot, try single(name, args))
        case "ctranspose":
            return try CalculatorInterpreter.apply(.ctranspose, try single(name, args))
        case "transpose":
            return try CalculatorMath.transpose(try single(name, args))
        case "log":
            guard (1...2).contains(args.count), !args.contains(where: \.isList) else {
                throw CalculatorError("Unexpected type of argument in function log")
            }
            let x = try args[0].number(in: name)
            guard x >= 0 else {
                throw complex()
            }
            guard args.count == 2 else {
                return .number(log(x))
            }
            let base = try args[1].number(in: name)
            guard base >= 0 else {
                throw complex()
            }
            return .number(log(x) / log(base))
        case "round", "floor", "ceil", "fix":
            return try rounding(name, args)
        case "atan2":
            guard args.count == 2 else {
                throw CalculatorError("Wrong number of arguments in function atan2")
            }
            return try CalculatorMath.elementwise(args[0], args[1]) {
                .number(atan2(try $0.number(in: name), try $1.number(in: name)))
            }
        case "nthRoot":
            guard (1...2).contains(args.count) else {
                throw CalculatorError("Wrong number of arguments in function nthRoot")
            }
            return try CalculatorMath.elementwise(args[0], args.count == 2 ? args[1] : .number(2)) {
                .number(try CalculatorMath.nthRoot(try $0.number(in: name), try $1.number(in: name)))
            }
        case "gcd", "lcm":
            let operation = name == "gcd" ? CalculatorMath.gcd : CalculatorMath.lcm
            // mathjs reduces a single vector of two or more numbers in gcd, not in lcm.
            if name == "gcd", args.count == 1, let values = try CalculatorMath.numberVector(args[0], in: name),
               values.count >= 2 {
                return .number(try values.dropFirst().reduce(values[0]) { try operation($0, $1) })
            }
            guard args.count >= 2 else {
                throw CalculatorError("Too few arguments in function \(name)")
            }
            return try args.dropFirst().reduce(args[0]) { result, next in
                try CalculatorMath.elementwise(result, next) {
                    .number(try operation(try $0.number(in: name), try $1.number(in: name)))
                }
            }
        case "hypot":
            let values: [Double]
            if args.count == 1, case .list = args[0] {
                values = try args[0].flattened.map { try $0.number(in: name) }
            } else {
                guard !args.contains(where: \.isList) else {
                    throw CalculatorError("Unexpected type of argument in function hypot")
                }
                values = try args.map { try $0.number(in: name) }
            }
            return .number(hypot(values))
        case "combinations":
            guard args.count == 2, !args.contains(where: \.isList) else {
                throw CalculatorError("Unexpected type of argument in function combinations")
            }
            return .number(try CalculatorMath.combinations(try args[0].number(in: name), try args[1].number(in: name)))
        case "permutations":
            guard (1...2).contains(args.count), !args.contains(where: \.isList) else {
                throw CalculatorError("Unexpected type of argument in function permutations")
            }
            let k = args.count == 2 ? try args[1].number(in: name) : nil
            return .number(try CalculatorMath.permutations(try args[0].number(in: name), k))
        case "compare":
            guard args.count == 2 else {
                throw CalculatorError("Wrong number of arguments in function compare")
            }
            return try CalculatorMath.elementwise(args[0], args[1]) {
                .number(compare(try $0.number(in: name), try $1.number(in: name)))
            }
        default:
            return try CalculatorStatistics.call(name, args)
        }
    }

    static func compare(_ x: Double, _ y: Double) -> Double {
        CalculatorMath.nearlyEqual(x, y) ? 0 : x > y ? 1 : -1
    }

    private static func rounding(_ name: String, _ args: [CalculatorValue]) throws -> CalculatorValue {
        guard (1...2).contains(args.count) else {
            throw CalculatorError("Wrong number of arguments in function \(name)")
        }
        if args.count == 2, args[1].isList {
            // A scalar rounded to a list of decimals gives a list: round(pi, [1, 2]) is [3.1, 3.14].
            guard !args[0].isList else {
                throw CalculatorError("Unexpected type of argument in function \(name)")
            }
            return try CalculatorMath.map(args[1]) { try rounding(name, [args[0], $0]) }
        }
        var decimals: Int?
        if args.count == 2 {
            let n = try args[1].number(in: name)
            guard CalculatorMath.isInteger(n) else {
                throw CalculatorError("Number of decimals in function \(name) must be an integer")
            }
            guard n >= 0 && n <= 15 else {
                throw CalculatorError("Number of decimals in function \(name) must be in range 0 - 15")
            }
            decimals = Int(n)
        }
        return try CalculatorMath.map(args[0]) { value in
            let x = try value.number(in: name)
            switch (name, decimals) {
            case ("round", nil):
                return .number(try CalculatorMath.round(x))
            case let ("round", n?):
                return .number(try CalculatorMath.round(x, n))
            case ("floor", nil):
                return .number(CalculatorMath.floor(x))
            case let ("floor", n?):
                return .number(try CalculatorMath.floor(x, n))
            case ("ceil", nil):
                return .number(CalculatorMath.ceil(x))
            case let ("ceil", n?):
                return .number(try CalculatorMath.ceil(x, n))
            case (_, nil):
                return .number(x > 0 ? CalculatorMath.floor(x) : CalculatorMath.ceil(x))
            case let (_, n?):
                return .number(x > 0 ? try CalculatorMath.floor(x, n) : try CalculatorMath.ceil(x, n))
            }
        }
    }

    /// mathjs `hypot`, which scales by the largest value to avoid overflow.
    private static func hypot(_ values: [Double]) -> Double {
        var result = 0.0
        var largest = 0.0
        for value in values.map(abs) {
            if largest < value && !CalculatorMath.nearlyEqual(largest, value) {
                result = result * (largest / value) * (largest / value)
                result += 1
                largest = value
            } else {
                result += value > 0 && !CalculatorMath.nearlyEqual(value, 0) ? (value / largest) * (value / largest) : value
            }
        }
        return largest * result.squareRoot()
    }

    /// mathjs `range` with numbers: `includeEnd` is true in expressions.
    static func range(_ start: Double, _ end: Double, _ step: Double, includeEnd: Bool) throws -> CalculatorValue {
        guard step != 0 else {
            throw CalculatorError("Step must be non-zero")
        }
        var items: [CalculatorValue] = []
        var x = start
        func ongoing(_ x: Double) -> Bool {
            if step > 0 {
                return includeEnd ? x <= end || CalculatorMath.nearlyEqual(x, end) : x < end && !CalculatorMath.nearlyEqual(x, end)
            }
            return includeEnd ? x >= end || CalculatorMath.nearlyEqual(x, end) : x > end && !CalculatorMath.nearlyEqual(x, end)
        }
        while ongoing(x) {
            items.append(.number(x))
            try CalculatorMath.checkSize(items.count)
            x += step
        }
        return .list(items)
    }
}
