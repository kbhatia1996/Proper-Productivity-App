import Foundation

enum MotivationSystem {
    static let coinsPerCheckIn = 10
    static let sharedNestCoinsPerCheckIn = 5
    static let togetherBonusCoins = 5
    private static let weightedChestRewards: [(reward: ChestReward, weight: Int)] = [
        (.coins(25), 60),
        (.cosmetic("pigeon_aura"), 25),
        (.streakShield, 15)
    ]

    static func coinAward(
        taskType: Task.TaskType,
        newlyCompleted: Bool,
        completedMembers: Int,
        participantCount: Int
    ) -> CoinAward {
        guard newlyCompleted else { return CoinAward(pigeonCoins: 0, nestCoins: 0, togetherBonusCoins: 0) }
        let isShared = taskType == .shared
        let hasTogetherBonus = isShared && participantCount == 2 && completedMembers >= participantCount
        return CoinAward(
            pigeonCoins: coinsPerCheckIn,
            nestCoins: isShared ? sharedNestCoinsPerCheckIn : 0,
            togetherBonusCoins: hasTogetherBonus ? togetherBonusCoins : 0
        )
    }

    static func sharedCredit(completedMembers: Int, participantCount: Int) -> Double {
        guard participantCount > 0 else { return 0 }
        return Double(min(max(completedMembers, 0), participantCount)) / Double(participantCount)
    }

    static func isScheduled(_ task: Task, on date: Date, calendar: Calendar) -> Bool {
        let day = calendar.startOfDay(for: date)
        let created = calendar.startOfDay(for: task.createdAt)
        guard day >= created else { return false }
        switch task.frequency {
        case .daily, .custom:
            return true
        case .weekly:
            return calendar.component(.weekday, from: day) == calendar.component(.weekday, from: created)
        }
    }

    static func streak(
        for task: Task,
        completionDates: Set<String>,
        shieldedDates: Set<String> = [],
        through now: Date,
        calendar: Calendar
    ) -> StreakStatus {
        let today = calendar.startOfDay(for: now)
        let created = calendar.startOfDay(for: task.createdAt)
        guard created <= today else { return StreakStatus(days: 0, isAtRisk: false) }

        var days = 0
        var atRisk = false
        var day = created
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"

        while day <= today {
            if isScheduled(task, on: day, calendar: calendar) {
                let key = formatter.string(from: day)
                let shieldKey = "\(task.id)_\(key)"
                if completionDates.contains(key) || shieldedDates.contains(key) || shieldedDates.contains(shieldKey) {
                    days += 1
                } else if calendar.isDate(day, inSameDayAs: today) && days > 0 {
                    atRisk = true
                } else {
                    days = 0
                }
            }
            guard let nextDay = calendar.date(byAdding: .day, value: 1, to: day), nextDay > day else {
                break
            }
            day = nextDay
        }
        return StreakStatus(days: days, isAtRisk: atRisk)
    }

    static func chestReward(for checkInId: String) -> ChestReward {
        let roll = Int(stableHash(checkInId) % 100)
        var cumulativeWeight = 0
        for entry in weightedChestRewards {
            cumulativeWeight += entry.weight
            if roll < cumulativeWeight { return entry.reward }
        }
        return weightedChestRewards[weightedChestRewards.count - 1].reward
    }

    static func cosmeticActivity(
        tasks: [Task],
        completions: [String: [TaskCompletion]],
        pigeonId: String,
        memberIds: [String],
        shieldedDates: Set<String> = [],
        shared: Bool,
        through now: Date,
        calendar: Calendar
    ) -> CosmeticActivity {
        let relevant = tasks.filter {
            shared ? $0.taskType == .shared : ($0.taskType == .shared || $0.createdBy == pigeonId)
        }
        guard !relevant.isEmpty else { return .active }
        guard relevant.allSatisfy({ completions[$0.id] != nil }) else { return .unknown }
        let members = Set(memberIds + [pigeonId])
        let today = calendar.startOfDay(for: now)
        guard let earliest = relevant.map({ calendar.startOfDay(for: $0.createdAt) }).min() else { return .active }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.calendar = calendar
        formatter.timeZone = calendar.timeZone
        formatter.dateFormat = "yyyy-MM-dd"
        var day = today
        var missed = 0
        while day >= earliest {
            let scheduled = relevant.filter { isScheduled($0, on: day, calendar: calendar) }
            let key = formatter.string(from: day)
            let records = scheduled.flatMap { completions[$0.id] ?? [] }.filter {
                $0.date == key && (shared ? members.contains($0.pigeonId) : $0.pigeonId == pigeonId)
            }
            if records.contains(where: \.isComplete) { return .active }
            let protected = records.contains(where: \.shieldProtected) || scheduled.contains {
                shieldedDates.contains(key) || shieldedDates.contains("\($0.id)_\(key)")
            }
            if day < today && !scheduled.isEmpty && !protected {
                missed += 1
                if missed == 3 { return .paused }
            }
            guard let previous = calendar.date(byAdding: .day, value: -1, to: day), previous < day else {
                break
            }
            day = previous
        }
        return .active
    }

    private static func stableHash(_ value: String) -> UInt64 {
        value.utf8.reduce(UInt64(14_695_981_039_346_656_037)) { hash, byte in
            (hash ^ UInt64(byte)) &* 1_099_511_628_211
        }
    }
}

enum CosmeticActivity: Equatable {
    case active, paused, unknown
}

struct CoinAward: Equatable {
    let pigeonCoins: Int
    let nestCoins: Int
    let togetherBonusCoins: Int
}

struct StreakStatus: Equatable {
    let days: Int
    let isAtRisk: Bool
}

enum ChestReward: Equatable {
    case coins(Int)
    case cosmetic(String)
    case streakShield

    var title: String {
        switch self {
        case .coins(let amount): return "\(amount) coins"
        case .cosmetic: return "A new pigeon aura"
        case .streakShield: return "A streak shield"
        }
    }
}
