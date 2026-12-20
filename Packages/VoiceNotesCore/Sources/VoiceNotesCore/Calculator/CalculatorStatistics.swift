import Foundation

/// Statistics and matrix functions of mathjs 15 for numbers: `sum(above)`, `mean`, `max`, `zeros`, `inv`…
/// Dimensions are one-based, as in mathjs expressions.
enum CalculatorStatistics {
    static func call(_ name: String, _ args: [CalculatorValue]) throws -> CalculatorValue {
        switch name {
        case "sum", "prod":
            // mathjs adds or multiplies from the first item, so one boolean comes back as is: sum(true) is true.
            if let only = try? items(name, args), only.count == 1, !(args.count == 2 && args[0].isList) {
                switch only[0] {
                case .boolean, .null:
                    return only[0]
                default:
                    break
                }
            }
            if name == "sum" {
                return try reduction(name, args, dimension: .reduces, empty: 0) { $0.reduce(0, +) }
            }
            return try reduction(name, args, dimension: .rejects, empty: nil, flattensArguments: true) {
                $0.reduce(1, *)
            }
        case "mean":
            return try reduction(name, args, dimension: .reduces, empty: nil) { $0.reduce(0, +) / Double($0.count) }
        case "min", "max":
            return try extreme(name, args)
        case "median":
            return try reduction(name, args, dimension: .rejects, empty: nil, median)
        case "std", "variance":
            return try spread(name, args)
        case "mode":
            return try mode(args)
        case "mad":
            return try reduction(name, args, dimension: .ignores, empty: nil, flattensArguments: true) { values in
                let center = median(values)
                return median(values.map { abs($0 - center) })
            }
        case "quantileSeq":
            return try quantileSeq(args)
        case "cumsum":
            return try cumulativeSum(args)
        case "count":
            let value = try single(name, args)
            switch value {
            case .list:
                return .number(Double(value.flattened.count))
            case let .string(text):
                return .number(Double(text.utf16.count))
            case let .boolean(flag):
                // mathjs converts a boolean to a string here: count(true) is 4.
                return .number(flag ? 4 : 5)
            default:
                throw CalculatorError("Unexpected type of argument in function count")
            }
        case "size":
            let value = try single(name, args)
            if case let .string(text) = value {
                return .list([.number(Double(text.utf16.count))])
            }
            return CalculatorMath.vectorValue(value.size.map(Double.init))
        case "det":
            let value = try single(name, args)
            // mathjs returns a scalar, or the only item of a vector, as is: det(false) is false.
            if !value.isList {
                return value
            }
            if value.size == [1] {
                return value.flattened[0]
            }
            return .number(try CalculatorMath.determinant(value))
        case "inv":
            return try CalculatorMath.inverse(try single(name, args))
        case "trace":
            return try trace(try single(name, args))
        case "diag":
            return try diagonal(try single(name, args))
        case "identity", "zeros", "ones":
            return try filled(name, args)
        case "range":
            return try range(args)
        case "concat":
            return try concat(args)
        case "flatten":
            let value = try single(name, args)
            guard value.isList else {
                throw CalculatorError("Unexpected type of argument in function flatten")
            }
            return .list(value.flattened)
        case "sort":
            return try sort(args)
        case "dot":
            return try dot(args)
        case "cross":
            return try cross(args)
        case "norm":
            return try norm(args)
        default:
            throw CalculatorError("Undefined function \(name)")
        }
    }

    private static func single(_ name: String, _ args: [CalculatorValue]) throws -> CalculatorValue {
        guard args.count == 1 else {
            throw CalculatorError("Wrong number of arguments in function \(name)")
        }
        return args[0]
    }

    private static func numbers(_ values: [CalculatorValue], _ name: String) throws -> [Double] {
        try values.map { try $0.number(in: name) }
    }

    /// The items a statistics function works on: the elements of one list, or several scalars.
    private static func items(_ name: String, _ args: [CalculatorValue]) throws -> [CalculatorValue] {
        if args.count == 1, args[0].isList {
            return args[0].flattened
        }
        guard !args.isEmpty else {
            throw CalculatorError("Too few arguments in function \(name)")
        }
        guard !args.contains(where: \.isList) else {
            throw CalculatorError("Scalar values expected in function \(name)")
        }
        return args
    }

    /// With `flattensArguments`, lists among the scalars add their elements, as mathjs does for a plain array
    /// such as `above` in prod(2, above). mathjs fails on a literal list there instead; flattening it too gives
    /// a meaningful result rather than none.
    private static func values(_ name: String, _ args: [CalculatorValue], flattensArguments: Bool = false) throws -> [Double] {
        try numbers(flattensArguments ? flattened(args) : try items(name, args), name)
    }

    private static func flattened(_ args: [CalculatorValue]) -> [CalculatorValue] {
        args.flatMap { $0.isList ? $0.flattened : [$0] }
    }

    /// The one-based dimension of `sum(matrix, dim)` and the like. The mathjs expression transform only shifts
    /// numbers to zero-based, so a boolean or a string is already zero-based: `sum(matrix, true)` sums the rows.
    static func dimension(_ value: CalculatorValue, in name: String) throws -> Double {
        if case let .number(dimension) = value {
            return dimension
        }
        return try value.number(in: name) + 1
    }

    /// What `f(list, n)` means to a statistics function.
    private enum DimensionRule {
        /// `n` is a dimension: `sum([[1, 2], [3, 4]], 1)`.
        case reduces
        /// mathjs throws "not yet supported".
        case rejects
        /// `n` is one more value.
        case ignores
    }

    /// Reduces a list (or scalars) to one number, or a matrix along a dimension: `sum([[1, 2], [3, 4]], 1)`.
    private static func reduction(
        _ name: String, _ args: [CalculatorValue], dimension rule: DimensionRule, empty: Double?,
        flattensArguments: Bool = false, _ reduce: ([Double]) throws -> Double
    ) throws -> CalculatorValue {
        if args.count == 2, args[0].isList, !args[1].isList, rule != .ignores {
            guard rule == .reduces else {
                throw CalculatorError("Function \(name) does not support a dimension")
            }
            return try alongDimension(name, args[0], try dimension(args[1], in: name)) { values in
                guard !values.isEmpty else {
                    throw CalculatorError("Cannot calculate \(name) of an empty array")
                }
                return try reduce(values)
            }
        }
        let list = try values(name, args, flattensArguments: flattensArguments)
        guard !list.isEmpty else {
            guard let empty else {
                throw CalculatorError("Cannot calculate \(name) of an empty array")
            }
            return .number(empty)
        }
        return .number(try reduce(list))
    }

    private static func alongDimension(
        _ name: String, _ value: CalculatorValue, _ dimension: Double, _ reduce: ([Double]) throws -> Double
    ) throws -> CalculatorValue {
        let size = value.size
        if size.count == 1 {
            guard dimension == 1 else {
                throw CalculatorError("Index out of range")
            }
            return .number(try reduce(try numbers(value.flattened, name)))
        }
        guard let matrix = try CalculatorMath.numberMatrix(value, in: name) else {
            throw CalculatorError("Only vectors and two dimensional matrices are supported")
        }
        switch dimension {
        case 1:
            let columns = size[1]
            return CalculatorMath.vectorValue(try (0..<columns).map { column in try reduce(matrix.map { $0[column] }) })
        case 2:
            return CalculatorMath.vectorValue(try matrix.map { try reduce($0) })
        default:
            throw CalculatorError("Index out of range")
        }
    }

    static func median(_ values: [Double]) -> Double {
        if values.contains(where: \.isNaN) {
            return .nan
        }
        let sorted = values.sorted()
        let middle = sorted.count / 2
        if sorted.count % 2 == 1 {
            return sorted[middle]
        }
        return (sorted[middle - 1] + sorted[middle]) / 2
    }

    /// `min` and `max` keep the winning item as it is, so `max(true, false)` is `true`.
    private static func extreme(_ name: String, _ args: [CalculatorValue]) throws -> CalculatorValue {
        let isMax = name == "max"
        func wins(_ x: Double, over y: Double) -> Bool {
            (isMax ? x > y : x < y) && !CalculatorMath.nearlyEqual(x, y)
        }
        if args.count == 2, args[0].isList, !args[1].isList {
            // mathjs reduces pairwise here, so a NaN only wins when it comes last.
            return try alongDimension(name, args[0], try dimension(args[1], in: name)) { values in
                guard var result = values.first else {
                    throw CalculatorError("Cannot calculate \(name) of an empty array")
                }
                for value in values.dropFirst() where !wins(result, over: value) {
                    result = value
                }
                return result
            }
        }
        var result: (item: CalculatorValue, number: Double)?
        for item in try items(name, args) {
            let number = try item.number(in: name)
            if let current = result, current.number.isNaN || !(number.isNaN || wins(number, over: current.number)) {
                continue
            }
            result = (item, number)
        }
        guard let result else {
            throw CalculatorError("Cannot calculate \(name) of an empty array")
        }
        if case .string = result.item {
            return .number(result.number)
        }
        return result.item
    }

    private static func spread(_ name: String, _ args: [CalculatorValue]) throws -> CalculatorValue {
        var arguments = args
        var normalization = "unbiased"
        if (2...3).contains(args.count), args[0].isList, case let .string(text) = args[args.count - 1] {
            guard ["unbiased", "uncorrected", "biased"].contains(text) else {
                throw CalculatorError("Unknown normalization \"\(text)\"")
            }
            normalization = text
            arguments.removeLast()
        }
        let compute: ([Double]) throws -> Double = { values in
            let count = Double(values.count)
            let mean = values.reduce(0, +) / count
            let sum = values.reduce(0) { $0 + ($1 - mean) * ($1 - mean) }
            let variance: Double
            if sum.isNaN {
                variance = sum
            } else {
                switch normalization {
                case "uncorrected":
                    variance = sum / count
                case "biased":
                    variance = sum / (count + 1)
                default:
                    variance = values.count == 1 ? 0 : sum / (count - 1)
                }
            }
            return name == "std" ? variance.squareRoot() : variance
        }
        return try reduction(name, arguments, dimension: .reduces, empty: nil, flattensArguments: true, compute)
    }

    /// mathjs counts items by their JavaScript string, so `1` and `"1"` are the same item but `true` is not.
    private static func mode(_ args: [CalculatorValue]) throws -> CalculatorValue {
        let items = flattened(args)
        guard !items.isEmpty else {
            throw CalculatorError("Cannot calculate mode of an empty array")
        }
        var counts: [String: Int] = [:]
        var modes: [CalculatorValue] = []
        var highest = 0
        for item in items {
            if case let .number(x) = item, x.isNaN {
                throw CalculatorError("Cannot calculate mode of an array containing NaN values")
            }
            let key: String
            switch item {
            case let .number(x):
                key = CalculatorSheet.javaScriptString(x)
            case let .boolean(b):
                key = b ? "true" : "false"
            case let .string(s):
                key = s
            case .null:
                key = "null"
            default:
                throw CalculatorError("Unexpected type of argument in function mode")
            }
            let count = counts[key, default: 0] + 1
            counts[key] = count
            if count == highest {
                modes.append(item)
            } else if count > highest {
                highest = count
                modes = [item]
            }
        }
        return .list(modes)
    }

    private static func quantileSeq(_ args: [CalculatorValue]) throws -> CalculatorValue {
        guard (2...3).contains(args.count), args[0].isList else {
            throw CalculatorError("Unexpected type of argument in function quantileSeq")
        }
        var sorted = false
        if args.count == 3 {
            guard case let .boolean(flag) = args[2] else {
                throw CalculatorError("Unexpected type of argument in function quantileSeq")
            }
            sorted = flag
        }
        let items = args[0].flattened
        let keys = try numbers(items, "quantileSeq")
        // An exact position gives the item itself, as in mathjs: a boolean stays a boolean.
        let order = sorted ? Array(keys.indices) : keys.indices.sorted { keys[$0] < keys[$1] || (keys[$0] == keys[$1] && $0 < $1) }
        func quantile(_ probability: Double) throws -> CalculatorValue {
            guard !items.isEmpty else {
                throw CalculatorError("Cannot calculate quantile of an empty sequence")
            }
            guard probability >= 0 && probability <= 1 else {
                throw CalculatorError("Probability must be between 0 and 1")
            }
            let index = probability * Double(items.count - 1)
            if CalculatorMath.isInteger(index) {
                return items[order[Int(index)]]
            }
            let integerPart = Int(index.rounded(.down))
            let fraction = index.truncatingRemainder(dividingBy: 1)
            return .number(keys[order[integerPart]] * (1 - fraction) + keys[order[integerPart + 1]] * fraction)
        }
        switch args[1] {
        case .list:
            return .list(try numbers(args[1].flattened, "quantileSeq").map(quantile))
        default:
            let probability = try args[1].number(in: "quantileSeq")
            if probability < 0 && !CalculatorMath.nearlyEqual(probability, 0) {
                throw CalculatorError("N/prob must be non-negative")
            }
            if probability <= 1 || CalculatorMath.nearlyEqual(probability, 1) {
                return try quantile(min(max(probability, 0), 1))
            }
            guard CalculatorMath.isInteger(probability), probability <= 10_000 else {
                throw CalculatorError("N must be a positive integer")
            }
            let count = Int(probability)
            return .list(try (0..<count).map { try quantile(Double($0 + 1) / (probability + 1)) })
        }
    }

    private static func cumulativeSum(_ args: [CalculatorValue]) throws -> CalculatorValue {
        guard !args.isEmpty else {
            throw CalculatorError("Wrong number of arguments in function cumsum")
        }
        let value = args[0]
        func running(_ values: [Double]) -> [Double] {
            var total = 0.0
            return values.enumerated().map { index, value in
                total = index == 0 ? value : total + value
                return total
            }
        }
        if !value.isList {
            guard !args.contains(where: \.isList) else {
                throw CalculatorError("Scalar values expected in function cumsum")
            }
            return CalculatorMath.vectorValue(running(try args.map { try $0.number(in: "cumsum") }))
        }
        guard args.count <= 2 else {
            throw CalculatorError("All values expected to be scalar in function cumsum")
        }
        let dimension = args.count == 2 ? try dimension(args[1], in: "cumsum") : 1
        if let vector = try CalculatorMath.numberVector(value, in: "cumsum") {
            guard dimension == 1 else {
                throw CalculatorError("Index out of range")
            }
            return CalculatorMath.vectorValue(running(vector))
        }
        guard let matrix = try CalculatorMath.numberMatrix(value, in: "cumsum") else {
            throw CalculatorError("Only vectors and two dimensional matrices are supported")
        }
        switch dimension {
        case 1:
            let columns = value.size[1]
            let sums = (0..<columns).map { column in running(matrix.map { $0[column] }) }
            return CalculatorMath.matrixValue(matrix.indices.map { row in (0..<columns).map { sums[$0][row] } })
        case 2:
            return CalculatorMath.matrixValue(matrix.map(running))
        default:
            throw CalculatorError("Index out of range")
        }
    }

    private static func trace(_ value: CalculatorValue) throws -> CalculatorValue {
        let size = value.size
        switch size.count {
        case 0:
            // mathjs returns anything that is not a matrix as is: trace(true) is true.
            return value
        case 1:
            guard size[0] == 1 else {
                throw CalculatorError("Matrix must be square")
            }
            return value.flattened[0]
        case 2:
            guard let matrix = try CalculatorMath.numberMatrix(value, in: "trace"), size[0] == size[1] else {
                throw CalculatorError("Matrix must be square")
            }
            return .number(matrix.indices.reduce(0) { $0 + matrix[$1][$1] })
        default:
            throw CalculatorError("Matrix must be two dimensional")
        }
    }

    private static func diagonal(_ value: CalculatorValue) throws -> CalculatorValue {
        if let vector = try CalculatorMath.numberVector(value, in: "diag") {
            try CalculatorMath.checkSize(vector.count * vector.count)
            return CalculatorMath.matrixValue(vector.indices.map { row in
                vector.indices.map { $0 == row ? vector[row] : 0 }
            })
        }
        guard let matrix = try CalculatorMath.numberMatrix(value, in: "diag") else {
            throw CalculatorError("Matrix must be a vector or two dimensional")
        }
        let count = min(matrix.count, matrix.first?.count ?? 0)
        return CalculatorMath.vectorValue((0..<count).map { matrix[$0][$0] })
    }

    /// `zeros`, `ones` and `identity` take sizes as arguments or as one list.
    private static func filled(_ name: String, _ args: [CalculatorValue]) throws -> CalculatorValue {
        var sizeValues = args
        if args.count == 1, case let .list(items) = args[0] {
            sizeValues = items
        }
        let sizes = try sizeValues.map { value -> Int in
            let x = try value.number(in: name)
            guard CalculatorMath.isInteger(x), x >= 0 else {
                throw CalculatorError("Parameters in function \(name) must be positive integers")
            }
            guard x <= Double(CalculatorMath.maximumElements) else {
                throw CalculatorError("Matrix too large")
            }
            return Int(x)
        }
        try CalculatorMath.checkSize(sizes.reduce(1, *))
        if name == "identity" {
            guard !sizes.isEmpty, sizes.count <= 2 else {
                throw CalculatorError("Wrong number of arguments in function identity")
            }
            let rows = sizes[0]
            let columns = sizes.count == 2 ? sizes[1] : sizes[0]
            return CalculatorMath.matrixValue((0..<rows).map { row in (0..<columns).map { $0 == row ? 1 : 0 } })
        }
        let fill = CalculatorValue.number(name == "ones" ? 1 : 0)
        func build(_ dimensions: ArraySlice<Int>) -> CalculatorValue {
            guard let first = dimensions.first else {
                return fill
            }
            return .list(Array(repeating: build(dimensions.dropFirst()), count: first))
        }
        return sizes.isEmpty ? .list([]) : build(sizes[...])
    }

    private static func range(_ args: [CalculatorValue]) throws -> CalculatorValue {
        var arguments = args
        var includeEnd = true
        if let last = arguments.last, case let .boolean(flag) = last {
            includeEnd = flag
            arguments.removeLast()
        }
        guard (2...3).contains(arguments.count), !arguments.contains(where: \.isList) else {
            throw CalculatorError("Unexpected type of argument in function range")
        }
        let start = try arguments[0].number(in: "range")
        let end = try arguments[1].number(in: "range")
        let step = arguments.count == 3 ? try arguments[2].number(in: "range") : 1
        return try CalculatorBuiltins.range(start, end, step, includeEnd: includeEnd)
    }

    private static func concat(_ args: [CalculatorValue]) throws -> CalculatorValue {
        var lists = args
        var dimension: Int?
        if let last = lists.last, !last.isList {
            let value = try last.number(in: "concat")
            guard CalculatorMath.isInteger(value) else {
                throw CalculatorError("Integer number expected for dimension")
            }
            dimension = Int(value) - 1
            lists.removeLast()
        }
        guard let first = lists.first, lists.allSatisfy(\.isList) else {
            throw CalculatorError("At least one matrix expected in function concat")
        }
        let rank = first.size.count
        guard lists.allSatisfy({ $0.size.count == rank }) else {
            throw CalculatorError("Dimension mismatch")
        }
        let axis = dimension ?? rank - 1
        guard axis >= 0 && axis < rank else {
            throw CalculatorError("Index out of range")
        }
        func join(_ values: [CalculatorValue], _ axis: Int) throws -> CalculatorValue {
            let itemLists: [[CalculatorValue]] = values.map {
                if case let .list(items) = $0 {
                    return items
                }
                return []
            }
            if axis == 0 {
                let rest = values.map { Array($0.size.dropFirst()) }
                guard rest.allSatisfy({ $0 == rest[0] || itemsAreEmpty($0) }) else {
                    throw CalculatorError("Dimension mismatch")
                }
                return .list(itemLists.flatMap { $0 })
            }
            let count = itemLists[0].count
            guard itemLists.allSatisfy({ $0.count == count }) else {
                throw CalculatorError("Dimension mismatch")
            }
            return .list(try (0..<count).map { index in try join(itemLists.map { $0[index] }, axis - 1) })
        }
        let result = try join(lists, axis)
        try CalculatorMath.checkSize(result.flattened.count)
        return result
    }

    private static func itemsAreEmpty(_ size: [Int]) -> Bool {
        size.contains(0)
    }

    /// Sorts a vector by value, keeping its items as they are: `sort([true, 0.5])` is `[0.5, true]`.
    private static func sort(_ args: [CalculatorValue]) throws -> CalculatorValue {
        guard (1...2).contains(args.count), case let .list(items) = args[0], !items.contains(where: \.isList) else {
            throw CalculatorError("Only one dimensional matrices supported")
        }
        var descending = false
        if args.count == 2 {
            guard case let .string(order) = args[1], ["asc", "desc", "natural"].contains(order) else {
                throw CalculatorError("String \"asc\", \"desc\" or \"natural\" expected")
            }
            descending = order == "desc"
        }
        let keys = try numbers(items, "sort")
        let order = keys.indices.sorted { a, b in
            let comparison = CalculatorBuiltins.compare(keys[a], keys[b]) * (descending ? -1 : 1)
            return comparison == 0 ? a < b : comparison < 0
        }
        return .list(order.map { items[$0] })
    }

    private static func columnOrVector(_ value: CalculatorValue) throws -> [Double]? {
        if let vector = try CalculatorMath.numberVector(value, in: "dot") {
            return vector
        }
        if let matrix = try CalculatorMath.numberMatrix(value, in: "dot"), matrix.allSatisfy({ $0.count == 1 }) {
            return matrix.map { $0[0] }
        }
        return nil
    }

    private static func dot(_ args: [CalculatorValue]) throws -> CalculatorValue {
        guard args.count == 2, let x = try columnOrVector(args[0]), let y = try columnOrVector(args[1]),
              x.count == y.count else {
            throw CalculatorError("Vectors of the same length expected in function dot")
        }
        guard !x.isEmpty else {
            throw CalculatorError("Cannot calculate the dot product of empty vectors")
        }
        return .number(CalculatorMath.dot(x, y))
    }

    private static func cross(_ args: [CalculatorValue]) throws -> CalculatorValue {
        guard args.count == 2, let a = try CalculatorMath.numberVector(args[0], in: "cross"),
              let b = try CalculatorMath.numberVector(args[1], in: "cross"), a.count == 3, b.count == 3 else {
            throw CalculatorError("Vectors with length 3 expected in function cross")
        }
        return CalculatorMath.vectorValue([
            a[1] * b[2] - a[2] * b[1],
            a[2] * b[0] - a[0] * b[2],
            a[0] * b[1] - a[1] * b[0],
        ])
    }

    private static func norm(_ args: [CalculatorValue]) throws -> CalculatorValue {
        guard (1...2).contains(args.count) else {
            throw CalculatorError("Wrong number of arguments in function norm")
        }
        let value = args[0]
        var p: Double = 2
        var frobenius = false
        if args.count == 2 {
            switch args[1] {
            case let .string(text) where text == "fro":
                frobenius = true
            case let .string(text) where text == "inf":
                p = .infinity
            case let .string(text) where text == "-inf":
                p = -.infinity
            default:
                p = try args[1].number(in: "norm")
            }
        }
        if !value.isList {
            guard args.count == 1 else {
                throw CalculatorError("Too many arguments in function norm")
            }
            return .number(abs(try value.number(in: "norm")))
        }
        if let vector = try CalculatorMath.numberVector(value, in: "norm") {
            if frobenius {
                p = 2
            }
            if p == .infinity {
                return .number(vector.map(abs).max() ?? 0)
            }
            if p == -.infinity {
                return .number(vector.map(abs).min() ?? 0)
            }
            if p == 0 {
                return .number(.infinity)
            }
            var total = 0.0
            for x in vector where x != 0 {
                total = Foundation.pow(abs(x), p) + total
            }
            return .number(Foundation.pow(total, 1 / p))
        }
        guard let matrix = try CalculatorMath.numberMatrix(value, in: "norm") else {
            throw CalculatorError("Only vectors and two dimensional matrices are supported")
        }
        if frobenius {
            return .number(matrix.joined().reduce(0) { $0 + $1 * $1 }.squareRoot())
        }
        switch p {
        case 1:
            let columns = matrix.first?.count ?? 0
            return .number((0..<columns).map { column in matrix.reduce(0) { $0 + abs($1[column]) } }.max() ?? 0)
        case .infinity:
            return .number(matrix.map { $0.reduce(0) { $0 + abs($1) } }.max() ?? 0)
        case 2:
            let product = try CalculatorMath.matrixProduct(
                (0..<(matrix.first?.count ?? 0)).map { column in matrix.map { $0[column] } }, matrix
            )
            let largest = CalculatorMath.symmetricEigenvalues(product).max() ?? 0
            return .number(abs(largest.squareRoot()))
        default:
            throw CalculatorError("Unsupported parameter value")
        }
    }
}
