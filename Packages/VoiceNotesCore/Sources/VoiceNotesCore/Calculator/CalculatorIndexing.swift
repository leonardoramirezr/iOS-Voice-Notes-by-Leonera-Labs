import Foundation

/// One-based matrix indexing as in mathjs expressions: `x[2]`, `m[1, :]`, `x[2:3]`, `x[[1, 3]]`.
enum CalculatorIndexing {
    /// Zero-based positions for one dimension; a scalar index removes its dimension from the result.
    private struct Positions {
        let values: [Int]
        let isScalar: Bool
    }

    private static func positions(_ index: CalculatorValue, size: Int) throws -> Positions {
        switch index {
        case let .number(value):
            return Positions(values: [try position(value)], isScalar: true)
        case let .list(items):
            if items.allSatisfy({ if case .boolean = $0 { return true } else { return false } }) && !items.isEmpty {
                guard items.count == size else {
                    throw CalculatorError("Dimension mismatch in index")
                }
                return Positions(
                    values: items.enumerated().compactMap { $0.element == .boolean(true) ? $0.offset : nil },
                    isScalar: false
                )
            }
            return Positions(values: try items.map {
                guard case let .number(value) = $0 else {
                    throw CalculatorError("Index must be a number")
                }
                return try position(value)
            }, isScalar: false)
        default:
            throw CalculatorError("Index must be a number")
        }
    }

    private static func position(_ value: Double) throws -> Int {
        guard CalculatorMath.isInteger(value), value >= 1, value <= Double(Int32.max) else {
            throw CalculatorError("Index out of range")
        }
        return Int(value) - 1
    }

    static func subset(_ object: CalculatorValue, _ indices: [CalculatorValue]) throws -> CalculatorValue {
        guard object.isList else {
            throw CalculatorError("Cannot apply an index to this value")
        }
        let size = object.size
        guard indices.count == size.count else {
            throw CalculatorError("Dimension mismatch")
        }
        let all = try indices.enumerated().map { try positions($0.element, size: size[$0.offset]) }
        for (dimension, positions) in all.enumerated() {
            guard positions.values.allSatisfy({ $0 < size[dimension] }) else {
                throw CalculatorError("Index out of range")
            }
        }
        func build(_ value: CalculatorValue, _ dimension: Int) -> CalculatorValue {
            guard dimension < all.count, case let .list(items) = value else {
                return value
            }
            let positions = all[dimension]
            if positions.isScalar {
                return build(items[positions.values[0]], dimension + 1)
            }
            return .list(positions.values.map { build(items[$0], dimension + 1) })
        }
        return build(object, 0)
    }

    /// Sets one element, growing the matrix with zeros when the index is past its end.
    static func assign(
        _ object: CalculatorValue, _ indices: [CalculatorValue], _ value: CalculatorValue
    ) throws -> CalculatorValue {
        guard !value.isList, case let .list(items) = object else {
            throw CalculatorError("Only single elements of a matrix can be assigned")
        }
        let size = object.size
        guard indices.count == size.count else {
            throw CalculatorError("Dimension mismatch")
        }
        let all = try indices.enumerated().map { try positions($0.element, size: size[$0.offset]) }
        guard all.allSatisfy(\.isScalar) else {
            throw CalculatorError("Only single elements of a matrix can be assigned")
        }
        switch all.count {
        case 1:
            let index = all[0].values[0]
            try CalculatorMath.checkSize(index + 1)
            var result = items
            while result.count <= index {
                result.append(.number(0))
            }
            result[index] = value
            return .list(result)
        case 2:
            let row = all[0].values[0]
            let column = all[1].values[0]
            let rows = max(size[0], row + 1)
            let columns = max(size[1], column + 1)
            try CalculatorMath.checkSize(rows * columns)
            var matrix: [[CalculatorValue]] = items.map {
                if case let .list(cells) = $0 {
                    return cells
                }
                return []
            }
            while matrix.count < rows {
                matrix.append([])
            }
            for index in matrix.indices {
                while matrix[index].count < columns {
                    matrix[index].append(.number(0))
                }
            }
            matrix[row][column] = value
            return .list(matrix.map { .list($0) })
        default:
            throw CalculatorError("Only vectors and two dimensional matrices can be assigned")
        }
    }
}
