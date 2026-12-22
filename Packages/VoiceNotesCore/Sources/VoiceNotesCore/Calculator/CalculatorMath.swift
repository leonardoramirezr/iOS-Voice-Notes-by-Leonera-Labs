import Foundation

/// Number and matrix arithmetic with the semantics of mathjs 15 for plain numbers (IEEE doubles).
enum CalculatorMath {
    /// mathjs `config.relTol` and `config.absTol`.
    static let relTol = 1e-12
    static let absTol = 1e-15
    /// Lists larger than this are rejected so a line cannot exhaust memory.
    static let maximumElements = 100_000

    // MARK: - Numbers

    static func nearlyEqual(_ a: Double, _ b: Double) -> Bool {
        if a.isNaN || b.isNaN {
            return false
        }
        if !a.isFinite || !b.isFinite {
            return a == b
        }
        if a == b {
            return true
        }
        return abs(a - b) <= max(relTol * max(abs(a), abs(b)), absTol)
    }

    static func isInteger(_ x: Double) -> Bool {
        x.isFinite && x == x.rounded()
    }

    /// mathjs `toFixed`/`roundNumber`: rounds the shortest decimal representation half away from zero.
    static func roundDecimal(_ x: Double, _ decimals: Int) -> Double {
        // Outside this range the result is exact already, or zero, and Decimal cannot hold every double.
        guard x.isFinite, abs(x) < 9_007_199_254_740_992 else {
            return x
        }
        if abs(x) < 1e-17 {
            return x.sign == .minus ? -0.0 : 0.0
        }
        var digits = Decimal(string: shortestDescription(x), locale: Locale(identifier: "en_US_POSIX")) ?? Decimal(x)
        var rounded = Decimal()
        NSDecimalRound(&rounded, &digits, decimals, .plain)
        let value = NSDecimalNumber(decimal: rounded).doubleValue
        return value == 0 && x.sign == .minus ? -0.0 : value
    }

    /// The shortest representation that round-trips, as JavaScript's `String(number)` (exponent aside).
    static func shortestDescription(_ x: Double) -> String {
        "\(x)"
    }

    /// mathjs `round(x)` and `round(x, n)`, which first absorb round-off errors smaller than `relTol`.
    static func round(_ x: Double, _ decimals: Int = 0) throws -> Double {
        guard (0...15).contains(decimals) else {
            throw CalculatorError("Number of decimals in function round must be an integer from 0 to 15 inclusive")
        }
        let epsilonExponent = 12
        if decimals >= epsilonExponent {
            return roundDecimal(x, decimals)
        }
        let xEpsilon = roundDecimal(x, epsilonExponent)
        let selected = nearlyEqual(x, xEpsilon) ? xEpsilon : x
        return roundDecimal(selected, decimals)
    }

    static func floor(_ x: Double) -> Double {
        let f = x.rounded(.down)
        let r = (try? round(x)) ?? x
        if f == r {
            return f
        }
        return nearlyEqual(x, r) && !nearlyEqual(x, f) ? r : f
    }

    static func ceil(_ x: Double) -> Double {
        let c = x.rounded(.up)
        let r = (try? round(x)) ?? x
        if c == r {
            return c
        }
        return nearlyEqual(x, r) && !nearlyEqual(x, c) ? r : c
    }

    static func floor(_ x: Double, _ decimals: Int) throws -> Double {
        guard (0...15).contains(decimals) else {
            throw CalculatorError("number of decimals in floor number must be in range 0 - 15")
        }
        let shift = Foundation.pow(10, Double(decimals))
        return floor(x * shift) / shift
    }

    static func ceil(_ x: Double, _ decimals: Int) throws -> Double {
        guard (0...15).contains(decimals) else {
            throw CalculatorError("number of decimals in ceil number must be in range 0 - 15")
        }
        let shift = Foundation.pow(10, Double(decimals))
        return ceil(x * shift) / shift
    }

    static func mod(_ x: Double, _ y: Double) -> Double {
        y == 0 ? x : x - y * floor(x / y)
    }

    /// `x^y` for real results; a negative base with a fractional exponent is complex and has no real result.
    static func pow(_ x: Double, _ y: Double) throws -> Double {
        // Written as in mathjs so that NaN to a fractional power is complex too.
        if !(isInteger(y) || x >= 0) {
            if (x * x < 1 && y == .infinity) || (x * x > 1 && y == -.infinity) {
                return 0
            }
            throw CalculatorError("Complex result")
        }
        if (x * x < 1 && y == .infinity) || (x * x > 1 && y == -.infinity) {
            return 0
        }
        // JavaScript's Math.pow differs from C's pow for these.
        if y.isNaN || (abs(x) == 1 && y.isInfinite) {
            return .nan
        }
        return Foundation.pow(x, y)
    }

    /// JavaScript `Math.sign`: `NaN` stays `NaN`.
    static func sign(_ x: Double) -> Double {
        x > 0 ? 1 : x < 0 ? -1 : x
    }

    static func cbrt(_ value: Double) -> Double {
        if value == 0 {
            return value
        }
        let negate = value < 0
        let x = negate ? -value : value
        var result: Double
        if x.isFinite {
            result = exp(log(x) / 3)
            result = (x / (result * result) + 2 * result) / 3
        } else {
            result = x
        }
        return negate ? -result : result
    }

    static func nthRoot(_ a: Double, _ rootValue: Double) throws -> Double {
        var root = rootValue
        let inverse = root < 0
        if inverse {
            root = -root
        }
        if root == 0 {
            throw CalculatorError("Root must be non-zero")
        }
        if a < 0 && abs(root).truncatingRemainder(dividingBy: 2) != 1 {
            throw CalculatorError("Root must be odd when a is negative.")
        }
        if a == 0 {
            return inverse ? .infinity : 0
        }
        if !a.isFinite {
            return inverse ? 0 : a
        }
        var x = Foundation.pow(abs(a), 1 / root)
        x = a < 0 ? -x : x
        return inverse ? 1 / x : x
    }

    /// The product of the integers from `i` to `n`, split in halves as mathjs does.
    static func product(_ i: Double, _ n: Double) -> Double {
        if n < i {
            return 1
        }
        if n == i {
            return n
        }
        let half = Double((Int(n) + Int(i)) >> 1)
        return product(i, half) * product(half + 1, n)
    }

    static func gamma(_ n: Double) -> Double {
        if n.rounded() == n {
            if n <= 0 {
                return n.isFinite ? .infinity : .nan
            }
            if n > 171 {
                return .infinity
            }
            return product(1, n - 1)
        }
        // The rest is the mathjs approximation, so that results match to the last digit.
        if n < 0.5 {
            return Double.pi / (sin(Double.pi * n) * gamma(1 - n))
        }
        if n >= 171.35 {
            return .infinity
        }
        if n > 85 {
            // Extended Stirling approximation.
            let twoN = n * n
            let threeN = twoN * n
            let fourN = threeN * n
            let fiveN = fourN * n
            let series = 1 + 1 / (12 * n) + 1 / (288 * twoN) - 139 / (51840 * threeN) - 571 / (2_488_320 * fourN)
                + 163_879 / (209_018_880 * fiveN) + 5_246_819 / (75_246_796_800 * fiveN * n)
            return (2 * Double.pi / n).squareRoot() * Foundation.pow(n / 2.718_281_828_459_045, n) * series
        }
        // Lanczos approximation.
        let m = n - 1
        var x = lanczosCoefficients[0]
        for i in 1..<lanczosCoefficients.count {
            x += lanczosCoefficients[i] / (m + Double(i))
        }
        let t = m + 4.742_187_5 + 0.5
        return (2 * Double.pi).squareRoot() * Foundation.pow(t, m + 0.5) * exp(-t) * x
    }

    private static let lanczosCoefficients: [Double] = [
        0.999_999_999_999_997_091_82, 57.156_235_665_862_923_517, -59.597_960_355_475_491_248,
        14.136_097_974_741_747_174, -0.491_913_816_097_620_199_78, 0.339_946_499_848_118_886_99e-4,
        0.465_236_289_270_485_756_65e-4, -0.983_744_753_048_795_646_77e-4, 0.158_088_703_224_912_488_84e-3,
        -0.210_264_441_724_104_883_19e-3, 0.217_439_618_115_212_643_20e-3, -0.164_318_106_536_763_890_22e-3,
        0.844_182_239_838_527_432_93e-4, -0.261_908_384_015_814_086_70e-4, 0.368_991_826_595_316_227_04e-5,
    ]

    static func factorial(_ n: Double) throws -> Double {
        if n < 0 {
            throw CalculatorError("Value must be non-negative")
        }
        return gamma(n + 1)
    }

    static func combinations(_ n: Double, _ k: Double) throws -> Double {
        guard isInteger(n), n >= 0, isInteger(k), k >= 0 else {
            throw CalculatorError("Positive integer value expected in function combinations")
        }
        guard k <= n else {
            throw CalculatorError("k must be less than or equal to n")
        }
        let nMinusK = n - k
        guard min(k, nMinusK) <= 100_000 else {
            throw CalculatorError("Arguments too large in function combinations")
        }
        var answer = 1.0
        let firstNumerator = k < nMinusK ? nMinusK + 1 : k + 1
        var nextDivisor = 2.0
        let lastDivisor = k < nMinusK ? k : nMinusK
        var numerator = firstNumerator
        while numerator <= n {
            answer *= numerator
            while nextDivisor <= lastDivisor && answer.truncatingRemainder(dividingBy: nextDivisor) == 0 {
                answer /= nextDivisor
                nextDivisor += 1
            }
            numerator += 1
        }
        if nextDivisor <= lastDivisor {
            answer /= product(nextDivisor, lastDivisor)
        }
        return answer
    }

    static func permutations(_ n: Double, _ k: Double?) throws -> Double {
        guard isInteger(n), n >= 0 else {
            throw CalculatorError("Positive integer value expected in function permutations")
        }
        guard let k else {
            return try factorial(n)
        }
        guard isInteger(k), k >= 0 else {
            throw CalculatorError("Positive integer value expected in function permutations")
        }
        guard k <= n else {
            throw CalculatorError("second argument k must be less than or equal to first argument n")
        }
        // More than 200 consecutive positive integers always overflow.
        if k > 200 {
            return .infinity
        }
        return product(n - k + 1, n)
    }

    static func gcd(_ first: Double, _ second: Double) throws -> Double {
        guard isInteger(first), isInteger(second) else {
            throw CalculatorError("Parameters in function gcd must be integer numbers")
        }
        var a = first
        var b = second
        while b != 0 {
            let r = mod(a, b)
            a = b
            b = r
        }
        return a < 0 ? -a : a
    }

    static func lcm(_ first: Double, _ second: Double) throws -> Double {
        guard isInteger(first), isInteger(second) else {
            throw CalculatorError("Parameters in function lcm must be integer numbers")
        }
        if first == 0 || second == 0 {
            return 0
        }
        var a = first
        var b = second
        let product = a * b
        while b != 0 {
            let t = b
            b = a.truncatingRemainder(dividingBy: t)
            a = t
        }
        return abs(product / a)
    }

    /// The mathjs trial division as is: like the site, `isPrime(4.5)` and `isPrime(NaN)` are true.
    static func isPrime(_ x: Double) -> Bool {
        if x <= 3 {
            return x > 1
        }
        if x.truncatingRemainder(dividingBy: 2) == 0 || x.truncatingRemainder(dividingBy: 3) == 0 {
            return false
        }
        var i = 5.0
        while i * i <= x {
            if x.truncatingRemainder(dividingBy: i) == 0 || x.truncatingRemainder(dividingBy: i + 2) == 0 {
                return false
            }
            i += 6
            if i > 1e7 {
                // Large candidates: stop trial division early rather than blocking the editor.
                break
            }
        }
        return true
    }

    /// JavaScript `ToInt32`, used by the bitwise operators.
    static func toInt32(_ x: Double) -> Int32 {
        guard x.isFinite else {
            return 0
        }
        let m = x.rounded(.towardZero).truncatingRemainder(dividingBy: 4_294_967_296)
        let unsigned = m < 0 ? m + 4_294_967_296 : m
        return Int32(bitPattern: UInt32(unsigned))
    }

    static func bitwiseIntegers(_ x: Double, _ y: Double, _ function: String) throws -> (Int32, Int32) {
        guard isInteger(x), isInteger(y) else {
            throw CalculatorError("Integers expected in function \(function)")
        }
        return (toInt32(x), toInt32(y))
    }

    // MARK: - Lists

    /// Applies a scalar function to every element of a list.
    static func map(
        _ value: CalculatorValue, _ transform: (CalculatorValue) throws -> CalculatorValue
    ) rethrows -> CalculatorValue {
        guard case let .list(items) = value else {
            return try transform(value)
        }
        return .list(try items.map { try map($0, transform) })
    }

    /// Applies a binary scalar function element-wise, broadcasting scalars and size-1 dimensions.
    static func elementwise(
        _ a: CalculatorValue, _ b: CalculatorValue,
        _ transform: (CalculatorValue, CalculatorValue) throws -> CalculatorValue
    ) throws -> CalculatorValue {
        switch (a, b) {
        case (.list, .list):
            let sizeA = a.size
            let sizeB = b.size
            if sizeA == sizeB {
                guard case let .list(itemsA) = a, case let .list(itemsB) = b else {
                    return try transform(a, b)
                }
                return .list(try zip(itemsA, itemsB).map { try elementwise($0, $1, transform) })
            }
            let rank = max(sizeA.count, sizeB.count)
            let paddedA = Array(repeating: 1, count: rank - sizeA.count) + sizeA
            let paddedB = Array(repeating: 1, count: rank - sizeB.count) + sizeB
            var shape: [Int] = []
            for (x, y) in zip(paddedA, paddedB) {
                // An empty dimension never stretches: [] + [1] is a mismatch, as in mathjs.
                guard x == y || ((x == 1 || y == 1) && x != 0 && y != 0) else {
                    throw CalculatorError("Dimension mismatch")
                }
                shape.append(x == 1 ? y : x)
            }
            let expandedA = try expand(wrap(a, times: rank - sizeA.count), to: shape)
            let expandedB = try expand(wrap(b, times: rank - sizeB.count), to: shape)
            return try elementwise(expandedA, expandedB, transform)
        case (.list, _):
            return try map(a) { try transform($0, b) }
        case (_, .list):
            return try map(b) { try transform(a, $0) }
        default:
            return try transform(a, b)
        }
    }

    private static func wrap(_ value: CalculatorValue, times: Int) -> CalculatorValue {
        var result = value
        for _ in 0..<max(0, times) {
            result = .list([result])
        }
        return result
    }

    private static func expand(_ value: CalculatorValue, to shape: [Int]) throws -> CalculatorValue {
        guard let count = shape.first else {
            return value
        }
        guard case let .list(items) = value else {
            throw CalculatorError("Dimension mismatch")
        }
        let rest = Array(shape.dropFirst())
        try checkSize(shape.reduce(1, *))
        if items.count == count {
            return .list(try items.map { try expand($0, to: rest) })
        }
        guard items.count == 1 else {
            throw CalculatorError("Dimension mismatch")
        }
        let element = try expand(items[0], to: rest)
        return .list(Array(repeating: element, count: count))
    }

    static func checkSize(_ count: Int) throws {
        if count > maximumElements {
            throw CalculatorError("Matrix too large")
        }
    }

    /// The numbers of a 2-D matrix, or nil when the value is not one.
    static func numberMatrix(_ value: CalculatorValue, in function: String) throws -> [[Double]]? {
        guard case let .list(rows) = value, value.size.count == 2 else {
            return nil
        }
        return try rows.map { row in
            guard case let .list(items) = row else {
                throw CalculatorError("Dimension mismatch")
            }
            return try items.map { try $0.number(in: function) }
        }
    }

    static func numberVector(_ value: CalculatorValue, in function: String) throws -> [Double]? {
        guard case let .list(items) = value, value.size.count == 1 else {
            return nil
        }
        return try items.map { try $0.number(in: function) }
    }

    static func matrixValue(_ rows: [[Double]]) -> CalculatorValue {
        .list(rows.map { .list($0.map { .number($0) }) })
    }

    static func vectorValue(_ items: [Double]) -> CalculatorValue {
        .list(items.map { .number($0) })
    }

    /// mathjs `multiply`: scalars, scalar × matrix and the matrix (or dot) product.
    static func multiply(_ a: CalculatorValue, _ b: CalculatorValue) throws -> CalculatorValue {
        guard a.isList && b.isList else {
            return try elementwise(a, b) { .number(try $0.number(in: "multiply") * $1.number(in: "multiply")) }
        }
        let sizeA = a.size
        let sizeB = b.size
        switch (sizeA.count, sizeB.count) {
        case (1, 1):
            guard let x = try numberVector(a, in: "multiply"), let y = try numberVector(b, in: "multiply"),
                  x.count == y.count, !x.isEmpty else {
                throw CalculatorError("Dimension mismatch in multiplication")
            }
            return .number(dot(x, y))
        case (1, 2):
            guard let x = try numberVector(a, in: "multiply"), let m = try numberMatrix(b, in: "multiply"),
                  x.count == m.count else {
                throw CalculatorError("Dimension mismatch in multiplication")
            }
            let columns = m.first?.count ?? 0
            return vectorValue((0..<columns).map { column in dot(x, m.map { $0[column] }) })
        case (2, 1):
            guard let m = try numberMatrix(a, in: "multiply"), let y = try numberVector(b, in: "multiply"),
                  (m.first?.count ?? 0) == y.count else {
                throw CalculatorError("Dimension mismatch in multiplication")
            }
            return vectorValue(m.map { dot($0, y) })
        case (2, 2):
            guard let x = try numberMatrix(a, in: "multiply"), let y = try numberMatrix(b, in: "multiply") else {
                throw CalculatorError("Dimension mismatch in multiplication")
            }
            return matrixValue(try matrixProduct(x, y))
        default:
            throw CalculatorError("Dimension mismatch in multiplication")
        }
    }

    static func matrixProduct(_ x: [[Double]], _ y: [[Double]]) throws -> [[Double]] {
        let inner = x.first?.count ?? 0
        guard inner == y.count else {
            throw CalculatorError("Dimension mismatch in multiplication")
        }
        let columns = y.first?.count ?? 0
        try checkSize(x.count * columns)
        return x.map { row in
            (0..<columns).map { column in dot(row, y.map { $0[column] }) }
        }
    }

    static func dot(_ x: [Double], _ y: [Double]) -> Double {
        var sum = 0.0
        for (a, b) in zip(x, y) {
            sum += a * b
        }
        return sum
    }

    /// mathjs `divide`: by a scalar element-wise, by a matrix through its inverse.
    static func divide(_ a: CalculatorValue, _ b: CalculatorValue) throws -> CalculatorValue {
        if b.isList {
            return try multiply(a, try inverse(b))
        }
        return try elementwise(a, b) { .number(try $0.number(in: "divide") / $1.number(in: "divide")) }
    }

    /// mathjs `pow` for matrices: a square matrix to an integer power.
    static func matrixPower(_ a: CalculatorValue, _ b: CalculatorValue) throws -> CalculatorValue {
        guard !b.isList, let m = try numberMatrix(a, in: "pow") else {
            throw CalculatorError("Unexpected type of argument in function pow")
        }
        let exponent = try b.number(in: "pow")
        guard isInteger(exponent) else {
            throw CalculatorError("For A^b, b must be an integer")
        }
        guard m.count == (m.first?.count ?? 0) else {
            throw CalculatorError("For A^b, A must be square")
        }
        if exponent < 0 {
            guard let inverted = try numberMatrix(try inverse(a), in: "pow") else {
                throw CalculatorError("For A^b, A must be invertible")
            }
            return matrixValue(try power(inverted, Int(-exponent)))
        }
        guard exponent <= 1_000_000 else {
            throw CalculatorError("Exponent too large")
        }
        return matrixValue(try power(m, Int(exponent)))
    }

    private static func power(_ matrix: [[Double]], _ exponent: Int) throws -> [[Double]] {
        let n = matrix.count
        var result = (0..<n).map { i in (0..<n).map { $0 == i ? 1.0 : 0.0 } }
        var base = matrix
        var remaining = exponent
        while remaining > 0 {
            if remaining & 1 == 1 {
                result = try matrixProduct(result, base)
            }
            remaining >>= 1
            if remaining > 0 {
                base = try matrixProduct(base, base)
            }
        }
        return result
    }

    static func transpose(_ value: CalculatorValue) throws -> CalculatorValue {
        switch value.size.count {
        case 0, 1:
            return value
        case 2:
            guard case let .list(rows) = value else {
                return value
            }
            let columns = value.size[1]
            let items: [[CalculatorValue]] = rows.map { row in
                if case let .list(items) = row {
                    return items
                }
                return []
            }
            return .list((0..<columns).map { column in .list(items.map { $0[column] }) })
        default:
            throw CalculatorError("Matrix must be a vector or two dimensional")
        }
    }

    static func determinant(_ value: CalculatorValue) throws -> Double {
        let size = value.size
        switch size.count {
        case 0:
            return try value.number(in: "det")
        case 1:
            if size[0] == 0 {
                return 1
            }
            guard size[0] == 1, case let .list(items) = value else {
                throw CalculatorError("Matrix must be square")
            }
            return try items[0].number(in: "det")
        case 2:
            if size[1] == 0 {
                return 1
            }
            guard var m = try numberMatrix(value, in: "det"), size[0] == size[1] else {
                throw CalculatorError("Matrix must be square")
            }
            let rows = m.count
            if rows == 0 {
                return 1
            }
            if rows == 1 {
                return m[0][0]
            }
            if rows == 2 {
                return m[0][0] * m[1][1] - m[1][0] * m[0][1]
            }
            // Bareiss algorithm, as in mathjs.
            var negated = false
            var rowIndices = Array(0..<rows)
            for k in 0..<rows {
                var pivotRow = rowIndices[k]
                if m[pivotRow][k] == 0 {
                    var other = k + 1
                    while other < rows {
                        if m[rowIndices[other]][k] != 0 {
                            pivotRow = rowIndices[other]
                            rowIndices[other] = rowIndices[k]
                            rowIndices[k] = pivotRow
                            negated.toggle()
                            break
                        }
                        other += 1
                    }
                    if other == rows {
                        return m[pivotRow][k]
                    }
                }
                let pivot = m[pivotRow][k]
                let previousPivot = k == 0 ? 1 : m[rowIndices[k - 1]][k - 1]
                for i in (k + 1)..<max(k + 1, rows) {
                    let row = rowIndices[i]
                    for j in (k + 1)..<max(k + 1, rows) {
                        m[row][j] = (m[row][j] * pivot - m[row][k] * m[pivotRow][j]) / previousPivot
                    }
                }
            }
            let result = m[rowIndices[rows - 1]][rows - 1]
            return negated ? -result : result
        default:
            throw CalculatorError("Matrix must be two dimensional")
        }
    }

    static func inverse(_ value: CalculatorValue) throws -> CalculatorValue {
        let size = value.size
        switch size.count {
        case 0:
            return .number(1 / (try value.number(in: "inv")))
        case 1:
            guard size[0] == 1, case let .list(items) = value else {
                throw CalculatorError("Matrix must be square")
            }
            // mathjs divides without checking here: inv([0]) is [Infinity].
            return .list([.number(1 / (try items[0].number(in: "inv")))])
        case 2:
            guard let m = try numberMatrix(value, in: "inv"), size[0] == size[1] else {
                throw CalculatorError("Matrix must be square")
            }
            return matrixValue(try inverse(m))
        default:
            throw CalculatorError("Matrix must be two dimensional")
        }
    }

    static func inverse(_ matrix: [[Double]]) throws -> [[Double]] {
        let n = matrix.count
        if n == 0 {
            return []
        }
        if n == 1 {
            guard matrix[0][0] != 0 else {
                throw CalculatorError("Cannot calculate inverse, determinant is zero")
            }
            return [[1 / matrix[0][0]]]
        }
        if n == 2 {
            let d = matrix[0][0] * matrix[1][1] - matrix[1][0] * matrix[0][1]
            guard d != 0 else {
                throw CalculatorError("Cannot calculate inverse, determinant is zero")
            }
            return [[matrix[1][1] / d, -matrix[0][1] / d], [-matrix[1][0] / d, matrix[0][0] / d]]
        }
        // Gauss-Jordan elimination with partial pivoting.
        var a = matrix
        var b = (0..<n).map { i in (0..<n).map { $0 == i ? 1.0 : 0.0 } }
        for c in 0..<n {
            var biggest = abs(a[c][c])
            var biggestRow = c
            for r in (c + 1)..<n where abs(a[r][c]) > biggest {
                biggest = abs(a[r][c])
                biggestRow = r
            }
            guard biggest != 0 else {
                throw CalculatorError("Cannot calculate inverse, determinant is zero")
            }
            if biggestRow != c {
                a.swapAt(c, biggestRow)
                b.swapAt(c, biggestRow)
            }
            let pivot = a[c][c]
            for r in 0..<n where r != c {
                let factor = a[r][c]
                guard factor != 0 else {
                    continue
                }
                for s in c..<n {
                    a[r][s] -= factor * a[c][s] / pivot
                }
                for s in 0..<n {
                    b[r][s] -= factor * b[c][s] / pivot
                }
            }
            for s in c..<n {
                a[c][s] /= pivot
            }
            for s in 0..<n {
                b[c][s] /= pivot
            }
        }
        return b
    }

    /// Eigenvalues of a symmetric matrix by the Jacobi method.
    static func symmetricEigenvalues(_ matrix: [[Double]]) -> [Double] {
        var a = matrix
        let n = a.count
        for _ in 0..<100 {
            var offDiagonal = 0.0
            for i in 0..<n {
                for j in 0..<n where i != j {
                    offDiagonal += a[i][j] * a[i][j]
                }
            }
            if offDiagonal < 1e-30 {
                break
            }
            for p in 0..<n {
                for q in (p + 1)..<max(p + 1, n) where a[p][q] != 0 {
                    let theta = (a[q][q] - a[p][p]) / (2 * a[p][q])
                    let t = (theta >= 0 ? 1.0 : -1.0) / (abs(theta) + (theta * theta + 1).squareRoot())
                    let c = 1 / (t * t + 1).squareRoot()
                    let s = t * c
                    for k in 0..<n {
                        let akp = a[k][p]
                        let akq = a[k][q]
                        a[k][p] = c * akp - s * akq
                        a[k][q] = s * akp + c * akq
                    }
                    for k in 0..<n {
                        let apk = a[p][k]
                        let aqk = a[q][k]
                        a[p][k] = c * apk - s * aqk
                        a[q][k] = s * apk + c * aqk
                    }
                }
            }
        }
        return (0..<n).map { a[$0][$0] }
    }
}
