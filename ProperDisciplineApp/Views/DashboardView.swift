import SwiftUI

struct DashboardView: View {
    @EnvironmentObject var firebaseService: FirebaseService
    @ObservedObject var taskViewModel: TaskViewModel
    var onOpenShop: () -> Void = {}
    @State private var showNewTaskSheet = false
    @State private var showSettings = false
    @State private var activeCelebration: CelebrationMoment?
    @State private var completedTodayTaskIDs: Set<String> = []
    @State private var notificationError: String?
    @AppStorage("rewardRemindersEnabled") private var rewardRemindersEnabled = false
    
    var body: some View {
        ZStack {
            SoloLevellingTheme.deepBlack.ignoresSafeArea()
            
            VStack(spacing: 0) {
                // Header with Nest & Pigeon Info
                VStack(spacing: firebaseService.nestCoverImage == nil ? 12 : 24) {
                    if let pigeon = firebaseService.currentPigeon {
                        HStack {
                            PigeonCompanionView(
                                emoji: pigeon.avatarEmoji,
                                mood: .idle,
                                hasAura: pigeon.unlockedCosmetics.contains("pigeon_aura") && taskViewModel.personalCosmeticActivity != .paused,
                                hasCrown: pigeon.unlockedCosmetics.contains("pigeon_crown") && taskViewModel.personalCosmeticActivity != .paused
                            )
                            VStack(alignment: .leading, spacing: 4) {
                                Text(pigeon.name)
                                    .font(.system(size: 18, weight: .bold))
                                    .foregroundColor(SoloLevellingTheme.brightGold)
                                HStack(spacing: 8) {
                                    Text(pigeon.consistencyLevel)
                                        .font(.system(size: 12, weight: .semibold))
                                        .foregroundColor(SoloLevellingTheme.progressAccent)
                                    Text("\(pigeon.totalTasksCompleted) completed")
                                        .font(.system(size: 12))
                                        .foregroundColor(SoloLevellingTheme.silverWhite.opacity(0.7))
                                }
                            }
                            Spacer()
                            Button(action: onOpenShop) {
                                Image(systemName: "bag.fill")
                                    .font(.system(size: 16))
                                    .foregroundColor(SoloLevellingTheme.brightGold)
                                    .padding(8)
                                    .background(SoloLevellingTheme.silverWhite.opacity(0.1))
                                    .clipShape(Circle())
                            }
                            .accessibilityLabel("Open reward shop")
                            Button {
                                showSettings = true
                            } label: {
                                Image(systemName: "gearshape.fill")
                                    .font(.system(size: 19))
                                    .foregroundColor(SoloLevellingTheme.silverWhite.opacity(0.8))
                                    .padding(8)
                                    .background(SoloLevellingTheme.silverWhite.opacity(0.1))
                                    .clipShape(Circle())
                            }
                            .accessibilityLabel("Settings")
                        }
                        .padding()
                        .themeCard()
                    }
                    
                    if let nest = firebaseService.currentNest {
                        let bannerActive = nest.unlockedCosmetics.contains("nest_banner") && taskViewModel.nestCosmeticActivity != .paused
                        VStack(spacing: 12) {
                            NestCoverView(nestId: nest.id, hasBanner: bannerActive)
                                .id(nest.id)
                            HStack {
                                VStack(alignment: .leading, spacing: 4) {
                                    Text("\(bannerActive ? "✦ " : "")\(nest.name)")
                                        .font(.system(size: 14, weight: .semibold))
                                        .foregroundColor(SoloLevellingTheme.silverWhite)
                                    Text("Invite: \(nest.inviteCode)")
                                        .font(.system(size: 11, design: .monospaced))
                                        .foregroundColor(SoloLevellingTheme.silverWhite.opacity(0.6))
                                }
                                Spacer()
                                Image(systemName: bannerActive ? "flag.fill" : "house.fill")
                                    .font(.system(size: 20))
                                    .foregroundColor(SoloLevellingTheme.progressAccent)
                            }
                        }
                        .padding()
                        .themeCard()
                        .overlay {
                            if bannerActive {
                                RoundedRectangle(cornerRadius: SoloLevellingTheme.cornerRadius)
                                    .strokeBorder(SoloLevellingTheme.brightGold, lineWidth: 2)
                                    .allowsHitTesting(false)
                            }
                        }
                    }
                }
                .padding()
                
                if let pigeon = firebaseService.currentPigeon {
                    achievementShelf(pigeon.achievements)
                        .padding(.horizontal)
                }
                if (taskViewModel.personalCosmeticActivity == .paused
                    && firebaseService.currentPigeon?.unlockedCosmetics.contains(where: { ["pigeon_aura", "pigeon_crown"].contains($0) }) == true)
                    || (taskViewModel.nestCosmeticActivity == .paused && firebaseService.currentNest?.unlockedCosmetics.contains("nest_banner") == true) {
                    Text("Cosmetics are resting, not lost. One check-in restores your aura and crown; either partner's shared check-in restores the banner.")
                        .font(.caption)
                        .foregroundColor(SoloLevellingTheme.silverWhite.opacity(0.7))
                        .padding(.horizontal)
                }

                let todayTasks = taskViewModel.tasks.filter {
                    MotivationSystem.isScheduled($0, on: Date(), calendar: Calendar.current)
                        && ($0.taskType == .shared || $0.createdBy == firebaseService.currentPigeon?.id)
                }
                if todayTasks.isEmpty {
                    VStack(spacing: 16) {
                        Image(systemName: "checkmark.circle.fill")
                            .font(.system(size: 48))
                            .foregroundColor(SoloLevellingTheme.brightGold.opacity(0.5))
                        Text(taskViewModel.tasks.isEmpty ? "No Tasks Yet" : "Clear Path Today")
                            .font(.system(size: 16, weight: .semibold))
                            .foregroundColor(SoloLevellingTheme.silverWhite)
                        Text(taskViewModel.tasks.isEmpty
                             ? "Create your first task to begin your discipline journey"
                             : "No tasks are scheduled for today. Your progress is safe.")
                            .font(.system(size: 12))
                            .foregroundColor(SoloLevellingTheme.silverWhite.opacity(0.6))
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxHeight: .infinity)
                    .padding()
                } else {
                    ScrollView {
                        VStack(spacing: 16) {
                            HStack {
                                VStack(alignment: .leading, spacing: 3) {
                                    Text("TODAY'S PATH")
                                        .font(.system(size: 12, weight: .bold, design: .monospaced))
                                        .tracking(1.5)
                                        .foregroundColor(SoloLevellingTheme.progressAccent)
                                    Text("\(todayTasks.count) scheduled nodes")
                                        .font(.system(size: 12))
                                        .foregroundColor(SoloLevellingTheme.silverWhite.opacity(0.65))
                                }
                                Spacer()
                                Text("✦")
                                    .font(.system(size: 20))
                                    .foregroundColor(SoloLevellingTheme.brightGold)
                            }
                            .padding(.horizontal, 12)

                            ForEach(todayTasks) { task in
                                TaskCardView(
                                    task: task,
                                    allTasks: taskViewModel.tasks,
                                    cosmeticsActive: taskViewModel.personalCosmeticActivity != .paused,
                                    isNextNode: task.id == todayTasks.first(where: { !completedTodayTaskIDs.contains($0.id) })?.id,
                                    onStateChange: { taskId, isComplete in
                                        if isComplete {
                                            completedTodayTaskIDs.insert(taskId)
                                        } else {
                                            completedTodayTaskIDs.remove(taskId)
                                        }
                                    },
                                    onCelebration: { activeCelebration = $0 }
                                )
                                .padding(.leading, 30)
                                .padding(.horizontal, 8)
                                .overlay(alignment: .leading) {
                                    Image(systemName: "circle.hexagongrid.fill")
                                        .font(.system(size: 17))
                                        .foregroundColor(SoloLevellingTheme.progressAccent)
                                        .padding(.horizontal, 6)
                                }
                            }
                        }
                        .padding()
                    }
                }
                
                Spacer()
                
                // New Task Button
                Button(action: { showNewTaskSheet = true }) {
                    HStack {
                        Image(systemName: "plus.circle.fill")
                        Text("New Task")
                    }
                    .frame(maxWidth: .infinity)
                    .modifier(ThemeButton(style: .primary))
                }
                .padding()
            }
        }
        .onAppear {
            if firebaseService.currentNest != nil {
                _Concurrency.Task { @MainActor in
                    await refreshRewardReminder()
                }
            }
        }
        .sheet(isPresented: $showNewTaskSheet) {
            NewTaskSheet(taskViewModel: taskViewModel, nestId: firebaseService.currentNest?.id ?? "")
        }
        .sheet(isPresented: $showSettings) {
            AppearanceSettingsView(taskViewModel: taskViewModel)
        }
        .fullScreenCover(item: $activeCelebration) { moment in
            MotivationCelebrationView(moment: moment)
        }
        .onChange(of: taskViewModel.tasks.count) { _ in
            guard rewardRemindersEnabled else { return }
            _Concurrency.Task { @MainActor in await refreshRewardReminder() }
        }
        .alert("Reward reminder couldn't be updated", isPresented: Binding(
            get: { notificationError != nil },
            set: { if !$0 { notificationError = nil } }
        )) {
            Button("OK", role: .cancel) { notificationError = nil }
        } message: {
            Text(notificationError ?? "")
        }
    }

    @ViewBuilder
    private func achievementShelf(_ achievements: [Achievement]) -> some View {
        let starterSet: [(Achievement.AchievementType, String)] = [
            (.firstCheckIn, "First Flight"),
            (.firstSharedCompletion, "In Sync"),
            (.sevenDayStreak, "Seven-Day Momentum"),
            (.firstCheckpoint, "First Milestone")
        ]
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("MILESTONES")
                    .font(.system(size: 11, weight: .bold, design: .monospaced))
                    .tracking(1)
                    .foregroundColor(SoloLevellingTheme.progressAccent)
                Spacer()
                Text("\(starterSet.filter { item in achievements.contains(where: { $0.type == item.0 }) }.count)/\(starterSet.count) unlocked")
                    .font(.system(size: 11))
                    .foregroundColor(SoloLevellingTheme.silverWhite.opacity(0.65))
            }
            HStack(spacing: 8) {
                ForEach(starterSet.indices, id: \.self) { index in
                    let type = starterSet[index].0
                    let title = starterSet[index].1
                    let unlocked = achievements.contains(where: { $0.type == type })
                    VStack(spacing: 5) {
                        Image(systemName: unlocked ? "seal.fill" : "lock.fill")
                            .font(.system(size: 16))
                            .foregroundColor(unlocked ? SoloLevellingTheme.brightGold : SoloLevellingTheme.silverWhite.opacity(0.3))
                        Text(title)
                            .font(.system(size: 9, weight: .medium))
                            .foregroundColor(SoloLevellingTheme.silverWhite.opacity(unlocked ? 0.9 : 0.45))
                            .lineLimit(1)
                            .minimumScaleFactor(0.75)
                    }
                    .frame(maxWidth: .infinity)
                    .accessibilityElement(children: .combine)
                    .accessibilityLabel("\(title), \(unlocked ? "unlocked" : "locked")")
                }
            }
        }
        .padding(12)
        .themeCard()
    }

    @MainActor
    private func refreshRewardReminder() async {
        guard rewardRemindersEnabled, let pigeonId = firebaseService.currentPigeon?.id else { return }
        do {
            try await RewardNotificationService.shared.refreshUpcomingReminder(
                tasks: taskViewModel.tasks,
                pigeonId: pigeonId
            )
        } catch {
            notificationError = error.localizedDescription
        }
    }
}

struct TaskCardView: View {
    let task: Task
    let allTasks: [Task]
    let cosmeticsActive: Bool
    let isNextNode: Bool
    let onStateChange: (String, Bool) -> Void
    let onCelebration: (CelebrationMoment) -> Void
    @EnvironmentObject var firebaseService: FirebaseService
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isComplete = false
    @State private var completedDays = 0
    @State private var streakDays = 0
    @State private var streakAtRisk = false
    @State private var partnerComplete = false
    @State private var didJustComplete = false
    @State private var pulseNextNode = false
    @State private var claimedDeservingIds: Set<String> = []
    @State private var pendingChestId: String?
    @State private var isSaving = false
    @State private var operationError: String?
    @AppStorage("rewardRemindersEnabled") private var rewardRemindersEnabled = false
    
    private static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyy-MM-dd"
        return f
    }()
    private var todayKey: String { Self.dayFormatter.string(from: Date()) }
    
    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                PigeonCompanionView(
                    emoji: firebaseService.currentPigeon?.avatarEmoji ?? "🐦",
                    mood: companionMood,
                    hasAura: firebaseService.currentPigeon?.unlockedCosmetics.contains("pigeon_aura") == true && cosmeticsActive,
                    hasCrown: firebaseService.currentPigeon?.unlockedCosmetics.contains("pigeon_crown") == true && cosmeticsActive
                )
                .scaleEffect(0.78)
                .frame(width: 44, height: 48)
                VStack(alignment: .leading, spacing: 4) {
                    Text(task.name)
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(SoloLevellingTheme.brightGold)
                    Text(task.description)
                        .font(.system(size: 12))
                        .foregroundColor(SoloLevellingTheme.silverWhite.opacity(0.7))
                }
                Spacer()
                Button(action: toggleToday) {
                    Image(systemName: isComplete ? "checkmark.circle.fill" : "circle")
                        .font(.system(size: 25))
                        .foregroundColor(isComplete ? SoloLevellingTheme.successGreen : SoloLevellingTheme.silverWhite.opacity(0.4))
                }
                .disabled(isSaving)
                .accessibilityLabel(isComplete ? "Undo today's check-in" : "Complete today's task")
            }
            if isNextNode && !isComplete {
                HStack(spacing: 5) {
                    Circle()
                        .stroke(SoloLevellingTheme.progressAccent, lineWidth: 2)
                        .frame(width: 8, height: 8)
                        .scaleEffect(pulseNextNode && !reduceMotion ? 1.5 : 1)
                        .opacity(pulseNextNode && !reduceMotion ? 0.6 : 1)
                        .animation(
                            reduceMotion ? nil : .easeInOut(duration: 0.8).repeatForever(autoreverses: true),
                            value: pulseNextNode
                        )
                    Text("NEXT NODE")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .tracking(1)
                        .foregroundColor(SoloLevellingTheme.progressAccent)
                }
            }

            HStack(spacing: 8) {
                Label("\(streakDays)-day streak", systemImage: "flame.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(streakAtRisk ? SoloLevellingTheme.warningOrange : SoloLevellingTheme.progressAccent)
                if streakAtRisk {
                    Text("AT RISK")
                        .font(.system(size: 9, weight: .bold, design: .monospaced))
                        .foregroundColor(SoloLevellingTheme.warningOrange)
                    Spacer(minLength: 0)
                    Button("Use shield (\(firebaseService.currentPigeon?.streakShields ?? 0))") {
                        protectToday()
                    }
                    .font(.system(size: 10, weight: .semibold))
                    .foregroundColor(SoloLevellingTheme.brightGold)
                    .disabled(isSaving || (firebaseService.currentPigeon?.streakShields ?? 0) == 0)
                }
            }

            let sortedCheckpoints = task.checkpoints.sorted { $0.order < $1.order }
            if let next = sortedCheckpoints.first(where: { completedDays < $0.dayThreshold }) ?? sortedCheckpoints.last {
                HStack(spacing: 8) {
                    Text("Next: \(next.deserving.title)")
                        .font(.system(size: 11))
                        .foregroundColor(SoloLevellingTheme.progressGold)
                    Spacer()
                    Text("\(min(completedDays, next.dayThreshold))/\(next.dayThreshold) days")
                        .font(.system(size: 11))
                        .foregroundColor(SoloLevellingTheme.silverWhite.opacity(0.6))
                }
            }
            if !sortedCheckpoints.isEmpty {
                HStack(spacing: 5) {
                    ForEach(sortedCheckpoints) { checkpoint in
                        let reached = completedDays >= checkpoint.dayThreshold
                        Image(systemName: reached ? "seal.fill" : "seal")
                            .font(.system(size: 13))
                            .foregroundColor(reached ? SoloLevellingTheme.brightGold : SoloLevellingTheme.silverWhite.opacity(0.3))
                            .accessibilityLabel("Checkpoint \(checkpoint.order), \(reached ? "reached" : "locked")")
                    }
                    Spacer()
                    if let claimable = sortedCheckpoints.first(where: {
                        completedDays >= $0.dayThreshold && !claimedDeservingIds.contains($0.deserving.id)
                    }) {
                        Button("Claim \(claimable.deserving.title)") {
                            claim(claimable)
                        }
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundColor(SoloLevellingTheme.progressGold)
                        .disabled(isSaving)
                    }
                }
            }
            if let operationError {
                Text(operationError)
                    .font(.system(size: 11))
                    .foregroundColor(SoloLevellingTheme.errorRed)
            }
            if pendingChestId != nil {
                Button("Retry checkpoint chest") { retryChest() }
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundColor(SoloLevellingTheme.progressGold)
                    .disabled(isSaving)
            }
        }
        .padding()
        .themeCard()
        .onAppear {
            pulseNextNode = isNextNode
            _Concurrency.Task { @MainActor in await loadState() }
        }
        .onChange(of: isNextNode) { isNext in pulseNextNode = isNext }
        .alert("Task update couldn't be completed", isPresented: Binding(
            get: { operationError != nil },
            set: { if !$0 { operationError = nil } }
        )) {
            Button("OK", role: .cancel) { operationError = nil }
        } message: {
            Text(operationError ?? "")
        }
    }
    
    private func loadState() async {
        guard let pigeon = firebaseService.currentPigeon else { return }
        guard let completions = await firebaseService.fetchCompletions(taskId: task.id, pigeonId: pigeon.id) else {
            operationError = firebaseService.errorMessage ?? "Check-ins couldn't be loaded. Progress was left unchanged."
            return
        }
        let done = completions.filter { $0.isComplete }
        completedDays = done.count
        isComplete = done.contains { $0.date == todayKey }
        onStateChange(task.id, isComplete)
        let status = MotivationSystem.streak(
            for: task,
            completionDates: Set(done.map(\.date)),
            shieldedDates: Set(pigeon.shieldedDates),
            through: Date(),
            calendar: Calendar.current
        )
        streakDays = status.days
        streakAtRisk = status.isAtRisk

        if task.taskType == .shared,
           let partnerId = firebaseService.currentNest?.pigeons.first(where: { $0 != pigeon.id }) {
            guard let partnerCompletions = await firebaseService.fetchCompletions(taskId: task.id, pigeonId: partnerId) else {
                operationError = firebaseService.errorMessage ?? "Your partner's check-ins couldn't be loaded."
                return
            }
            partnerComplete = partnerCompletions.contains { $0.date == todayKey && $0.isComplete }
        } else {
            partnerComplete = false
        }

        guard let claims = await firebaseService.fetchClaimedDeservings(pigeonId: pigeon.id) else {
            operationError = firebaseService.errorMessage ?? "Claim history couldn't be loaded."
            return
        }
        claimedDeservingIds = Set(claims.filter { $0.taskId == task.id }.map { $0.deserving.id })
    }
    
    private func toggleToday() {
        guard !isSaving, let pigeonId = firebaseService.currentPigeon?.id else { return }
        operationError = nil
        isSaving = true
        let newValue = !isComplete
        let previousCount = completedDays
        let previousStreak = streakDays
        _Concurrency.Task { @MainActor in
            let priorHistory: (hasAny: Bool?, hasToday: Bool?, hasShared: Bool?)?
            if newValue {
                priorHistory = await priorCheckInHistory(pigeonId: pigeonId)
            } else {
                priorHistory = nil
            }
            firebaseService.errorMessage = nil
            let saved = await firebaseService.markTaskComplete(
                taskId: task.id,
                pigeonId: pigeonId,
                date: todayKey,
                isComplete: newValue
            )
            guard saved else {
                operationError = firebaseService.errorMessage ?? "The check-in couldn't be saved."
                isSaving = false
                return
            }
            if let refreshError = firebaseService.errorMessage { operationError = refreshError }
            await loadState()
            guard newValue else {
                didJustComplete = false
                isSaving = false
                return
            }
            didJustComplete = true
            if !reduceMotion {
                try? await _Concurrency.Task.sleep(nanoseconds: 1_200_000_000)
                didJustComplete = false
            } else {
                didJustComplete = false
            }

            let checkpoint = task.checkpoints
                .sorted { $0.order < $1.order }
                .first { previousCount < $0.dayThreshold && completedDays >= $0.dayThreshold }
            let streakMilestone = [7, 14, 30].first { previousStreak < $0 && streakDays >= $0 }
            var chestReward: ChestReward?
            if let checkpoint {
                let checkInId = "\(task.id)_\(pigeonId)_\(todayKey)"
                let reward = MotivationSystem.chestReward(for: checkInId)
                if await firebaseService.awardChest(
                    checkInId: checkInId,
                    pigeonId: pigeonId,
                    nestId: task.nestId,
                    reward: reward
                ) {
                    pendingChestId = nil
                    chestReward = reward
                    await unlockAchievement(.firstCheckpoint, pigeonId: pigeonId)
                } else {
                    pendingChestId = checkInId
                    operationError = firebaseService.errorMessage ?? "The chest couldn't be awarded. Please retry."
                }
            }
            if previousStreak < 7 && streakDays >= 7 {
                await unlockAchievement(.sevenDayStreak, pigeonId: pigeonId)
            }
            if priorHistory?.hasAny == false {
                await unlockAchievement(.firstCheckIn, pigeonId: pigeonId)
            }
            if task.taskType == .shared && priorHistory?.hasShared == false {
                await unlockAchievement(.firstSharedCompletion, pigeonId: pigeonId)
            }

            if priorHistory?.hasToday == false || checkpoint != nil || streakMilestone != nil {
                let title = checkpoint != nil ? "Checkpoint reached"
                    : streakMilestone != nil ? "\(streakMilestone!)-day momentum"
                    : partnerComplete ? "In sync" : "Check-in complete"
                let message = checkpoint.map { "You've reached \($0.dayThreshold) check-ins for \(task.name)." }
                    ?? (partnerComplete ? "Both members checked in. Your shared progress is complete." : "Your progress is recorded. Keep the path moving.")
                onCelebration(CelebrationMoment(title: title, message: message, reward: chestReward?.title))
            }

            if rewardRemindersEnabled {
                do {
                    try await RewardNotificationService.shared.refreshUpcomingReminder(
                        tasks: allTasks,
                        pigeonId: pigeonId
                    )
                } catch {
                    operationError = error.localizedDescription
                }
            }
            isSaving = false
        }
    }

    private var companionMood: CompanionMood {
        if isComplete && task.taskType == .shared && partnerComplete { return .together }
        if didJustComplete { return .celebrating }
        return streakAtRisk ? .atRisk : .idle
    }

    private func priorCheckInHistory(pigeonId: String) async -> (hasAny: Bool?, hasToday: Bool?, hasShared: Bool?) {
        var foundAny = false
        var foundToday = false
        var foundShared = false
        var hasFetchGap = false
        for candidate in allTasks where candidate.taskType == .shared || candidate.createdBy == pigeonId {
            guard let completions = await firebaseService.fetchCompletions(taskId: candidate.id, pigeonId: pigeonId) else {
                operationError = firebaseService.errorMessage ?? "Check-in history couldn't be checked."
                hasFetchGap = true
                continue
            }
            let done = completions.filter(\.isComplete)
            if !done.isEmpty {
                foundAny = true
                if candidate.taskType == .shared { foundShared = true }
            }
            if MotivationSystem.isScheduled(candidate, on: Date(), calendar: Calendar.current),
               done.contains(where: { $0.date == todayKey }) {
                foundToday = true
            }
        }
        return (
            foundAny ? true : (hasFetchGap ? nil : false),
            foundToday ? true : (hasFetchGap ? nil : false),
            foundShared ? true : (hasFetchGap ? nil : false)
        )
    }

    private func claim(_ checkpoint: Checkpoint) {
        guard let pigeonId = firebaseService.currentPigeon?.id else { return }
        operationError = nil
        isSaving = true
        _Concurrency.Task { @MainActor in
            let success = await firebaseService.claimDeserving(task: task, checkpoint: checkpoint, pigeonId: pigeonId)
            if success {
                claimedDeservingIds.insert(checkpoint.deserving.id)
                await unlockAchievement(.firstCheckpoint, pigeonId: pigeonId)
            } else {
                operationError = firebaseService.errorMessage ?? "This deserving couldn't be claimed."
            }
            isSaving = false
        }
    }

    private func unlockAchievement(_ type: Achievement.AchievementType, pigeonId: String) async {
        await firebaseService.unlockAchievement(type, nestId: task.nestId, pigeonId: pigeonId)
        if let error = firebaseService.errorMessage { operationError = error }
    }

    private func retryChest() {
        guard let checkInId = pendingChestId,
              let pigeonId = firebaseService.currentPigeon?.id else { return }
        isSaving = true
        operationError = nil
        _Concurrency.Task { @MainActor in
            let reward = MotivationSystem.chestReward(for: checkInId)
            if await firebaseService.awardChest(
                checkInId: checkInId,
                pigeonId: pigeonId,
                nestId: task.nestId,
                reward: reward
            ) {
                pendingChestId = nil
                await unlockAchievement(.firstCheckpoint, pigeonId: pigeonId)
                onCelebration(CelebrationMoment(
                    title: "Checkpoint reward",
                    message: "Your checkpoint reward is ready.",
                    reward: reward.title
                ))
            } else {
                operationError = firebaseService.errorMessage ?? "The chest couldn't be opened. Please retry."
            }
            isSaving = false
        }
    }

    private func protectToday() {
        guard let pigeonId = firebaseService.currentPigeon?.id else { return }
        operationError = nil
        isSaving = true
        _Concurrency.Task { @MainActor in
            if await firebaseService.useStreakShield(pigeonId: pigeonId, taskId: task.id, date: todayKey) {
                await loadState()
                if rewardRemindersEnabled {
                    do {
                        try await RewardNotificationService.shared.refreshUpcomingReminder(
                            tasks: allTasks,
                            pigeonId: pigeonId
                        )
                    } catch {
                        operationError = error.localizedDescription
                    }
                }
            } else {
                operationError = firebaseService.errorMessage ?? "The streak shield couldn't be used."
            }
            isSaving = false
        }
    }
}

struct NewTaskSheet: View {
    @ObservedObject var taskViewModel: TaskViewModel
    let nestId: String
    @Environment(\.dismiss) var dismiss
    @State private var deservingTitles: [String] = ["", "", ""]
    @State private var deservingDescriptions: [String] = ["", "", ""]
    
    var body: some View {
        ZStack {
            SoloLevellingTheme.darkPurple.ignoresSafeArea()
            
            ScrollView {
                VStack(spacing: 16) {
                    Text("Create New Task")
                        .font(.system(size: 20, weight: .bold))
                        .foregroundColor(SoloLevellingTheme.brightGold)
                    
                    TextField("Task Name", text: $taskViewModel.taskName)
                        .textFieldStyle(.roundedBorder)
                    
                    TextField("Description", text: $taskViewModel.taskDescription)
                        .textFieldStyle(.roundedBorder)
                    
                    Picker("Type", selection: $taskViewModel.taskType) {
                        Text("Personal").tag(Task.TaskType.personal)
                        Text("Shared").tag(Task.TaskType.shared)
                    }
                    .pickerStyle(.segmented)
                    .tint(SoloLevellingTheme.brightGold)
                    
                    Text("Checkpoints & Deservings")
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(SoloLevellingTheme.brightGold)
                    
                    ForEach(0..<3, id: \.self) { index in
                        VStack(spacing: 8) {
                            TextField("Days", value: Binding(
                                get: { taskViewModel.checkpointThresholds[safe: index] ?? 0 },
                                set: {
                                    if index < taskViewModel.checkpointThresholds.count {
                                        taskViewModel.checkpointThresholds[index] = $0
                                    }
                                }
                            ), format: .number)
                                .textFieldStyle(.roundedBorder)
                                .keyboardType(.numberPad)
                            
                            TextField("Deserving Title", text: Binding(
                                get: { deservingTitles[safe: index] ?? "" },
                                set: {
                                    if index < deservingTitles.count {
                                        deservingTitles[index] = $0
                                    }
                                }
                            ))
                            .textFieldStyle(.roundedBorder)
                        }
                    }
                    
                    Button(action: {
                        _Concurrency.Task {
                            let deserving = deservingTitles.enumerated().map { index, title in
                                (title: title, description: index < deservingDescriptions.count ? deservingDescriptions[index] : "")
                            }
                            await taskViewModel.createTask(nestId: nestId, deserving: deserving)
                            dismiss()
                        }
                    }) {
                        if taskViewModel.isLoading {
                            ProgressView()
                        } else {
                            Text("Create Task")
                        }
                    }
                    .modifier(ThemeButton(style: .primary))
                    .disabled(taskViewModel.isLoading)
                    
                    Button(action: { dismiss() }) {
                        Text("Cancel")
                            .modifier(ThemeButton(style: .secondary))
                    }
                }
                .padding()
            }
        }
    }
}

#Preview {
    DashboardView(taskViewModel: TaskViewModel())
        .environmentObject(FirebaseService.shared)
}
