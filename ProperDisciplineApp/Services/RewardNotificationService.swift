import Foundation
import UserNotifications

private final class RewardNotificationDelegate: NSObject, UNUserNotificationCenterDelegate {
    func userNotificationCenter(
        _ center: UNUserNotificationCenter,
        willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .sound])
    }
}

enum RewardReminderError: LocalizedError {
    case failedToLoadProgress(String)
    case notificationsDisabled

    var errorDescription: String? {
        switch self {
        case .failedToLoadProgress(let message):
            return "Couldn't check reward progress: \(message)"
        case .notificationsDisabled:
            return "Notifications are disabled for Proper Productive Pigeons. Enable them in iOS Settings to receive reward reminders."
        }
    }
}

@MainActor
final class RewardNotificationService {
    static let shared = RewardNotificationService()

    private let center = UNUserNotificationCenter.current()
    private let notificationDelegate = RewardNotificationDelegate()
    private let reminderIdentifier = "upcoming-deservings-reminder"
    private var refreshGeneration = 0

    private init() {
        center.delegate = notificationDelegate
    }

    func requestAuthorization() async throws -> Bool {
        let settings = await center.notificationSettings()
        switch settings.authorizationStatus {
        case .authorized, .provisional, .ephemeral:
            return true
        case .denied:
            return false
        case .notDetermined:
            return try await center.requestAuthorization(options: [.alert, .sound])
        @unknown default:
            return false
        }
    }

    func cancelUpcomingReminder() {
        refreshGeneration += 1
        center.removePendingNotificationRequests(withIdentifiers: [reminderIdentifier])
    }

    func refreshUpcomingReminder(tasks: [Task], pigeonId: String) async throws {
        refreshGeneration += 1
        let generation = refreshGeneration
        guard UserDefaults.standard.bool(forKey: "rewardRemindersEnabled") else {
            center.removePendingNotificationRequests(withIdentifiers: [reminderIdentifier])
            return
        }

        let settings = await center.notificationSettings()
        guard settings.authorizationStatus == .authorized
                || settings.authorizationStatus == .provisional
                || settings.authorizationStatus == .ephemeral else {
            guard generation == refreshGeneration else { return }
            center.removePendingNotificationRequests(withIdentifiers: [reminderIdentifier])
            throw RewardReminderError.notificationsDisabled
        }

        var upcomingRewards: [(task: String, reward: String)] = []
        var atRiskTasks: [String] = []
        let calendar = Calendar.current
        let now = Date()
        for task in tasks where task.taskType == .shared || task.createdBy == pigeonId {
            guard let completions = await FirebaseService.shared.fetchCompletions(
                taskId: task.id,
                pigeonId: pigeonId
            ) else {
                guard generation == refreshGeneration else { return }
                center.removePendingNotificationRequests(withIdentifiers: [reminderIdentifier])
                throw RewardReminderError.failedToLoadProgress(
                    FirebaseService.shared.errorMessage ?? "Please try again."
                )
            }

            let done = completions.filter(\.isComplete)
            let completedCount = done.count
            guard let nextCheckpoint = task.checkpoints
                .sorted(by: { $0.order < $1.order })
                .first(where: { $0.dayThreshold > completedCount }) else {
                let status = MotivationSystem.streak(
                    for: task,
                    completionDates: Set(done.map(\.date)),
                    through: now,
                    calendar: calendar
                )
                if status.isAtRisk { atRiskTasks.append(task.name) }
                continue
            }
            if nextCheckpoint.dayThreshold - completedCount == 1 {
                upcomingRewards.append((task.name, nextCheckpoint.deserving.title))
            }
            let status = MotivationSystem.streak(
                for: task,
                completionDates: Set(done.map(\.date)),
                through: now,
                calendar: calendar
            )
            if status.isAtRisk { atRiskTasks.append(task.name) }
        }

        guard generation == refreshGeneration else { return }
        var todayAtReminder = calendar.dateComponents([.year, .month, .day], from: now)
        todayAtReminder.hour = 19
        todayAtReminder.minute = 0
        todayAtReminder.second = 0
        let isReminderTimeUpcoming = calendar.date(from: todayAtReminder).map { $0 > now } ?? false
        let hasDueAtRisk = !atRiskTasks.isEmpty && isReminderTimeUpcoming
        guard !upcomingRewards.isEmpty || hasDueAtRisk else {
            center.removePendingNotificationRequests(withIdentifiers: [reminderIdentifier])
            return
        }

        let content = UNMutableNotificationContent()
        if hasDueAtRisk {
            content.title = "SYSTEM // Your streak needs you"
            content.body = atRiskTasks.count == 1
                ? "\(atRiskTasks[0]) is scheduled today. A check-in will keep your streak alive."
                : "\(atRiskTasks.count) streaks are at risk today. A check-in will keep them alive."
        } else if let reward = upcomingRewards.first, upcomingRewards.count == 1 {
            content.title = "Your next reward is close!"
            content.body = "Just one more check-in for \(reward.task) unlocks \(reward.reward). You've got this!"
        } else {
            content.title = "Your rewards are within reach!"
            content.body = "\(upcomingRewards.count) deservings are one check-in away. Complete a task today and keep your momentum going!"
        }
        content.sound = .default

        let repeats: Bool
        if hasDueAtRisk {
            repeats = false
        } else {
            repeats = true
        }
        let reminderTime = hasDueAtRisk ? todayAtReminder : DateComponents(hour: 19, minute: 0)
        let trigger = UNCalendarNotificationTrigger(dateMatching: reminderTime, repeats: repeats)
        let request = UNNotificationRequest(
            identifier: reminderIdentifier,
            content: content,
            trigger: trigger
        )
        try await center.add(request)
    }
}
