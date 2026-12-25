// Open Reframe. AGPL-3.0 with the additional permission in APP-STORE-PERMISSION.md

/// Finds who is who between two pictures: as many pairs as possible, and of those the ones that cost least together
/// (Hungarian method). Taking the closest one first would mix up two people who walk behind each other.
enum Matching {
    /// - Parameter costs: a row for each head, with a column for everybody it may be. Nil if it cannot be.
    /// - Returns: the column of each row, nil if there is none for it.
    static func pairs(_ costs: [[Double?]]) -> [Int?] {
        guard let columns = costs.first?.count, columns > 0 else { return costs.map { _ in nil } }
        // Behind the real columns there is one for each row that finds nobody.
        let cost = { (row: Int, column: Int) in column < columns ? costs[row][column] ?? 1e6 : 1e3 }
        let width = columns + costs.count
        // Row and column 0 are helpers of the method, so everything else counts from 1.
        var rowPrice = [Double](repeating: 0, count: costs.count + 1), columnPrice = [Double](repeating: 0, count: width + 1)
        var owner = [Int](repeating: 0, count: width + 1)
        for row in 1 ... costs.count {
            var least = [Double](repeating: .infinity, count: width + 1), from = [Int](repeating: 0, count: width + 1)
            var isUsed = [Bool](repeating: false, count: width + 1)
            var column = 0
            owner[0] = row
            repeat {
                isUsed[column] = true
                let current = owner[column]
                var (step, next) = (Double.infinity, 0)
                for other in 1 ... width where !isUsed[other] {
                    let rest = cost(current - 1, other - 1) - rowPrice[current] - columnPrice[other]
                    if rest < least[other] { (least[other], from[other]) = (rest, column) }
                    if least[other] < step { (step, next) = (least[other], other) }
                }
                for other in 0 ... width {
                    if isUsed[other] {
                        rowPrice[owner[other]] += step
                        columnPrice[other] -= step
                    } else {
                        least[other] -= step
                    }
                }
                column = next
            } while owner[column] != 0
            while column != 0 {
                owner[column] = owner[from[column]]
                column = from[column]
            }
        }
        var result = [Int?](repeating: nil, count: costs.count)
        for column in 1 ... columns where owner[column] > 0 && costs[owner[column] - 1][column - 1] != nil { result[owner[column] - 1] = column - 1 }
        return result
    }
}
