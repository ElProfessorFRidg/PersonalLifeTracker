import Foundation

/// Une journée du mois, vue comme une parcelle de la ville.
struct CityBlock: Equatable, Identifiable {
    enum Ground: Equatable {
        /// Jour passé sans rien : un arbre.
        case tree
        case leave
        /// Pas encore vécu.
        case empty
    }

    let day: Date
    let number: Int
    /// 0 lundi à 6 dimanche, et la semaine dans le mois.
    let column: Int
    let row: Int
    var work: Int = 0
    var study: Int = 0
    /// Ce qui reste prévu, au-dessus de ce qui est fait.
    var planned: Int = 0
    var isDoubtful: Bool = false
    /// Fini à 20 h ou plus tard : les fenêtres sont allumées.
    var isLate: Bool = false
    var isRunning: Bool = false
    var isToday: Bool = false
    var ground: Ground = .empty

    var id: Date { return day }
    var built: Int { return work + study }
    var isBuilding: Bool { return built + planned > 0 }
}

/// Le mois en ville. Pur, Foundation seulement.
enum CityMonth {
    static let lateHour: Int = 20

    static func blocks(facts: AppFacts, month: DateInterval, now: Date, calendar: Calendar) -> [CityBlock] {
        let days: [Date] = FactPeriods.days(in: month, calendar: calendar)
        guard let first = days.first else { return [] }
        let leading: Int = BilansStats.weekdayIndex(first, calendar: calendar) - 1
        let cells: [Date: BLCell] = BilansStats.cells(facts: facts, in: month, now: now, calendar: calendar)
        let today: Date = calendar.startOfDay(for: now)
        var result: [CityBlock] = days.enumerated().map { (index: Int, day: Date) -> CityBlock in
            var block: CityBlock = CityBlock(day: day, number: index + 1, column: (leading + index) % 7, row: (leading + index) / 7)
            let cell: BLCell = cells[day] ?? BLCell()
            block.work = cell.work
            block.study = cell.study
            block.isDoubtful = cell.doubt
            block.isToday = day == today
            if facts.leaves.contains(where: { $0.startDay <= day && $0.endDay >= day }) {
                block.ground = .leave
            } else if day < today {
                block.ground = .tree
            }
            return block
        }
        func index(of date: Date) -> Int? {
            let day: Date = calendar.startOfDay(for: date)
            return result.firstIndex { $0.day == day }
        }
        for s in BilansStats.tracked(facts, in: month) {
            guard let i = index(of: s.start) else { continue }
            if s.end == nil { result[i].isRunning = true }
            let end: Date = s.end ?? now
            if !calendar.isDate(end, inSameDayAs: s.start) || calendar.component(.hour, from: end) >= lateHour { result[i].isLate = true }
        }
        for shift in facts.shifts where shift.end > now && shift.start < month.end && shift.start >= month.start {
            guard let i = index(of: shift.start), result[i].ground != .leave else { continue }
            result[i].planned += shift.minutesLeft(now)
        }
        return result
    }
}

struct CityPoint: Equatable {
    var x: Double
    var y: Double
}

/// Le plan de la ville : où se pose chaque parcelle, vue de biais. La largeur commande tout, la hauteur ne bouge pas d'un mois à l'autre.
struct CityMap: Equatable {
    static let aspect: Double = 0.74
    /// Le plus haut immeuble, en part de la largeur.
    private static let ceiling: Double = 0.16
    /// Au-delà, l'immeuble ne monte plus : il cacherait ses voisins.
    static let tallest: Int = 600

    let width: Double
    let halfWidth: Double
    let halfDepth: Double
    private let rows: Int

    init(width: Double, blocks: [CityBlock]) {
        self.width = width
        rows = (blocks.map { $0.row }.max() ?? 4) + 1
        halfWidth = width / Double(7 + rows)
        halfDepth = halfWidth * 0.55
    }

    /// Demi-largeur et demi-profondeur des murs, rue comprise.
    var wall: Double { return halfWidth * 0.7 }
    var depth: Double { return halfDepth * 0.7 }

    func center(_ block: CityBlock) -> CityPoint {
        return CityPoint(x: (Double(rows) + Double(block.column) - Double(block.row)) * halfWidth,
                         y: width * CityMap.ceiling + Double(block.column + block.row + 1) * halfDepth)
    }

    /// Un quart d'heure se voit déjà.
    func height(minutes: Int) -> Double {
        if minutes <= 0 { return 0 }
        return max(width * 0.012, width * CityMap.ceiling * Double(min(minutes, CityMap.tallest)) / Double(CityMap.tallest))
    }

    /// De l'arrière vers l'avant.
    static func ordered(_ blocks: [CityBlock]) -> [CityBlock] {
        return blocks.sorted { ($0.column + $0.row, $0.column) < ($1.column + $1.row, $1.column) }
    }

    /// La parcelle touchée : l'immeuble le plus en avant d'abord, puis le sol.
    func hit(_ point: CityPoint, blocks: [CityBlock]) -> CityBlock? {
        let front: [CityBlock] = CityMap.ordered(blocks).reversed()
        return front.first { covers($0, point, height: height(minutes: $0.built + $0.planned), wall: wall, depth: depth) }
            ?? front.first { covers($0, point, height: 0, wall: halfWidth, depth: halfDepth) }
    }

    private func covers(_ block: CityBlock, _ point: CityPoint, height: Double, wall: Double, depth: Double) -> Bool {
        let base: CityPoint = center(block)
        let side: Double = abs(point.x - base.x) / wall
        if side > 1 { return false }
        let slope: Double = depth * (1 - side)
        return point.y <= base.y + slope && point.y >= base.y - height - slope
    }
}
