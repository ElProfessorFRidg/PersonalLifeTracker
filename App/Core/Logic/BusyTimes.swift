import Foundation

/// Des plages rangées une fois, pour savoir vite si une autre en touche une. Pur.
struct BusyTimes {
    private let starts: [Date]
    /// La fin la plus tardive de toutes les plages jusqu'à celle-ci.
    private let ends: [Date]

    init(_ list: [(start: Date, end: Date)]) {
        let sorted: [(start: Date, end: Date)] = list.sorted { $0.start < $1.start }
        starts = sorted.map { $0.start }
        var latest: Date = .distantPast
        ends = sorted.map { (item: (start: Date, end: Date)) -> Date in
            latest = max(latest, item.end)
            return latest
        }
    }

    /// Une plage commence avant `end` et finit après `start`.
    func touches(start: Date, end: Date) -> Bool {
        var low: Int = 0
        var high: Int = starts.count
        while low < high {
            let middle: Int = (low + high) / 2
            if starts[middle] < end { low = middle + 1 } else { high = middle }
        }
        return low > 0 && ends[low - 1] > start
    }
}
