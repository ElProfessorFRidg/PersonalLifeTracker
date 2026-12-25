import Foundation

extension WidgetSnapshot {
    /// La ville du mois en peu de place : une ligne de nombres par jour, sessions terminées seulement.
    struct City: Codable, Equatable {
        var month: Date
        /// Taf, cours, prévu, sol (0 repos, 1 congé, 2 vide), à confirmer, fini tard.
        var days: [[Int]]

        init(month: Date, blocks: [CityBlock]) {
            self.month = month
            days = blocks.map { (b: CityBlock) -> [Int] in
                // Au quart d'heure : pendant un service, la minute qui passe ne recharge pas les widgets.
                [b.work, b.study, (b.planned + 14) / 15 * 15, b.ground.rawValue, b.isDoubtful ? 1 : 0, b.isLate ? 1 : 0]
            }
        }
    }

    /// Les parcelles à l'heure de l'affichage : le jour a pu changer, et la session en cours compte jusqu'à maintenant.
    /// Vide si le mois a changé depuis l'écriture.
    func cityBlocks(at now: Date, calendar: Calendar) -> [CityBlock] {
        guard let city = city, calendar.isDate(city.month, equalTo: now, toGranularity: .month) else { return [] }
        let today: Date = calendar.startOfDay(for: now)
        let leading: Int = (calendar.component(.weekday, from: city.month) + 5) % 7
        return city.days.enumerated().compactMap { (index: Int, values: [Int]) -> CityBlock? in
            guard values.count == 6, let day = calendar.date(byAdding: .day, value: index, to: city.month) else { return nil }
            var block: CityBlock = CityBlock(day: day, number: index + 1, column: (leading + index) % 7, row: (leading + index) / 7)
            (block.work, block.study) = (values[0], values[1])
            block.planned = day < today ? 0 : values[2]
            block.isToday = day == today
            block.isDoubtful = values[4] == 1
            block.isLate = values[5] == 1
            let isLeave: Bool = values[3] == CityBlock.Ground.leave.rawValue
            block.ground = isLeave ? .leave : (day < today ? .tree : .empty)
            if block.isToday, let live = running { add(live, to: &block, now: now) }
            return block
        }
    }

    private func add(_ live: Running, to block: inout CityBlock, now: Date) {
        let minutes: Int = max(0, Int(now.timeIntervalSince(max(live.start, block.day)) / 60))
        if live.activity == .work { block.work += minutes } else if live.activity == .education { block.study += minutes } else { return }
        block.isRunning = true
        block.planned = max(0, block.planned - max(0, Int(now.timeIntervalSince(max(generatedAt, block.day)) / 60)))
    }
}
