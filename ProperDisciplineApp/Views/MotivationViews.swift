import SwiftUI
import UIKit
import AudioToolbox

enum CompanionMood: Equatable {
    case idle
    case celebrating
    case atRisk
    case together
}

struct PigeonCompanionView: View {
    let emoji: String
    let mood: CompanionMood
    let hasAura: Bool
    var hasCrown = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isAnimating = false

    var body: some View {
        ZStack {
            if hasAura {
                Circle()
                    .stroke(SoloLevellingTheme.progressAccent.opacity(0.7), lineWidth: 2)
                    .frame(width: 56, height: 56)
                    .shadow(color: SoloLevellingTheme.progressAccent.opacity(0.8), radius: 8)
            }
            if hasCrown {
                Image(systemName: "crown.fill")
                    .font(.system(size: 12, weight: .bold))
                    .foregroundColor(SoloLevellingTheme.brightGold)
                    .offset(y: -24)
            }
            Text(emoji)
                .font(.system(size: 38))
                .scaleEffect(reduceMotion ? 1 : (isAnimating ? 1.12 : 0.96))
                .rotationEffect(.degrees(mood == .together && isAnimating ? 8 : 0))
                .animation(
                    reduceMotion ? nil : .easeInOut(duration: mood == .atRisk ? 1.8 : 0.65).repeatForever(autoreverses: true),
                    value: isAnimating
                )
                .overlay(alignment: .topTrailing) {
                    if mood == .atRisk {
                        Image(systemName: "moon.zzz.fill")
                            .font(.system(size: 13))
                            .foregroundColor(SoloLevellingTheme.warningOrange)
                            .offset(x: 5, y: -3)
                    } else if mood == .together {
                        Image(systemName: "sparkles")
                            .font(.system(size: 13, weight: .bold))
                            .foregroundColor(SoloLevellingTheme.brightGold)
                            .offset(x: 6, y: -5)
                    }
                }
        }
        .frame(width: 58, height: 58)
        .onAppear { isAnimating = true }
        .accessibilityLabel(companionLabel)
    }

    private var companionLabel: String {
        switch mood {
        case .idle: return "Pigeon companion"
        case .celebrating: return "Pigeon companion celebrating"
        case .atRisk: return "Pigeon companion resting; streak at risk"
        case .together: return "Pigeon companion celebrating together"
        }
    }
}

struct CelebrationMoment: Identifiable {
    let id = UUID()
    let title: String
    let message: String
    let reward: String?
}

struct MotivationCelebrationView: View {
    let moment: CelebrationMoment
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var chestOpened = false

    var body: some View {
        ZStack {
            SoloLevellingTheme.deepBlack.ignoresSafeArea()
            if moment.reward != nil {
                Circle()
                    .stroke(SoloLevellingTheme.progressAccent.opacity(0.45), lineWidth: 2)
                    .frame(width: 220, height: 220)
                    .shadow(color: SoloLevellingTheme.progressAccent.opacity(0.75), radius: 24)
                Image(systemName: chestOpened ? "sparkles" : "shippingbox.fill")
                    .font(.system(size: 72, weight: .light))
                    .foregroundColor(SoloLevellingTheme.brightGold)
                    .scaleEffect(reduceMotion ? 1 : (chestOpened ? 1.1 : 1))
            } else {
                Image(systemName: "sparkles")
                    .font(.system(size: 72, weight: .light))
                    .foregroundColor(SoloLevellingTheme.brightGold)
                    .scaleEffect(reduceMotion ? 1 : 1.1)
            }
            VStack(spacing: 18) {
                HStack {
                    Spacer()
                    Button("Skip") { dismiss() }
                        .font(.system(size: 14, weight: .semibold))
                        .foregroundColor(SoloLevellingTheme.silverWhite.opacity(0.75))
                }
                Spacer()
                Text("SYSTEM // MILESTONE")
                    .font(.system(size: 12, weight: .bold, design: .monospaced))
                    .tracking(2)
                    .foregroundColor(SoloLevellingTheme.progressAccent)
                Text(moment.title)
                    .font(.system(size: 30, weight: .bold))
                    .foregroundColor(SoloLevellingTheme.brightGold)
                    .multilineTextAlignment(.center)
                Text(moment.message)
                    .font(.system(size: 16))
                    .foregroundColor(SoloLevellingTheme.silverWhite)
                    .multilineTextAlignment(.center)
                if chestOpened, let reward = moment.reward {
                    Text("CHEST OPENED  •  \(reward.uppercased())")
                        .font(.system(size: 13, weight: .semibold, design: .monospaced))
                        .foregroundColor(SoloLevellingTheme.progressGold)
                        .padding()
                        .themeCard()
                }
                Spacer()
                Button(moment.reward != nil && !chestOpened ? "Open chest" : "Continue") {
                    if moment.reward != nil && !chestOpened {
                        withAnimation(reduceMotion ? nil : .spring(response: 0.35, dampingFraction: 0.65)) {
                            chestOpened = true
                        }
                        UINotificationFeedbackGenerator().notificationOccurred(.success)
                    } else {
                        dismiss()
                    }
                }
                    .frame(maxWidth: .infinity)
                    .modifier(ThemeButton(style: .primary))
                    .padding(.bottom, 24)
            }
            .padding(28)
        }
        .overlay {
            if !reduceMotion {
                CelebrationConfetti()
                    .allowsHitTesting(false)
            }
        }
        .onAppear {
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            AudioServicesPlaySystemSound(1025)
        }
        .accessibilityAddTraits(.isModal)
    }
}

private struct CelebrationConfetti: View {
    private let colors: [Color] = [
        SoloLevellingTheme.brightGold,
        SoloLevellingTheme.progressAccent,
        SoloLevellingTheme.calendarPersonalAccent
    ]

    var body: some View {
        GeometryReader { geometry in
            ForEach(0..<18, id: \.self) { index in
                Circle()
                    .fill(colors[index % colors.count])
                    .frame(width: index.isMultiple(of: 3) ? 7 : 4, height: index.isMultiple(of: 3) ? 7 : 4)
                    .position(
                        x: CGFloat((index * 47 + 23) % max(Int(geometry.size.width), 1)),
                        y: CGFloat((index * 83 + 17) % max(Int(geometry.size.height), 1))
                    )
                    .opacity(0.65)
            }
        }
        .accessibilityHidden(true)
    }
}

struct CoinShopView: View {
    @EnvironmentObject private var firebaseService: FirebaseService
    @ObservedObject var taskViewModel: TaskViewModel
    @State private var message: String?
    @State private var isPurchasing = false
    @State private var showHelp = false

    private let items: [(id: String, title: String, detail: String, icon: String, cost: Int, nest: Bool)] = [
        ("pigeon_aura", "Pigeon Aura", "A glowing companion sigil", "sparkles", 60, false),
        ("pigeon_crown", "Pigeon Crown", "A crown for your companion", "crown.fill", 100, false),
        ("streak_shield", "Streak Shield", "Protect one scheduled day", "shield.lefthalf.filled", 40, false),
        ("nest_banner", "Nest Banner", "Gold nest and cover outlines with a star", "flag.fill", 80, true)
    ]

    var body: some View {
        ZStack {
            SoloLevellingTheme.deepBlack.ignoresSafeArea()
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    HStack {
                        VStack(alignment: .leading, spacing: 5) {
                            Text("REWARDS")
                                .font(.system(size: 11, weight: .bold, design: .monospaced))
                                .foregroundColor(SoloLevellingTheme.progressAccent)
                            Text("Reward Shop")
                                .font(.system(size: 26, weight: .bold))
                                .foregroundColor(SoloLevellingTheme.brightGold)
                        }
                        Spacer()
                        Button { showHelp.toggle() } label: {
                            Image(systemName: "questionmark.circle")
                                .font(.system(size: 22))
                        }
                        .foregroundColor(SoloLevellingTheme.brightGold)
                        .accessibilityLabel("Explain shop icons")
                        .accessibilityValue(showHelp ? "Expanded" : "Collapsed")
                    }

                    Text("Spend your coins on a little something for your journey.")
                        .font(.system(size: 13))
                        .foregroundColor(SoloLevellingTheme.silverWhite.opacity(0.7))

                    Text("Purchased cosmetics stay yours. Aura and crown rest after 3 scheduled days with no check-ins; one check-in restores them. The banner rests after 3 shared-task days with no check-ins from either partner; one shared check-in restores it. Unscheduled and shield-protected days are skipped. Today never counts as missed. Coins, achievements, shields, and cover photos are never removed.")
                        .font(.system(size: 12))
                        .foregroundColor(SoloLevellingTheme.silverWhite.opacity(0.7))

                    if showHelp {
                        VStack(alignment: .leading, spacing: 10) {
                            Text("Icon guide").font(.headline)
                            helpRow("circle.hexagongrid.fill", "Personal coins: spend on pigeon items and shields.")
                            helpRow("house.fill", "Nest coins: spend on shared nest items.")
                            ForEach(items.indices, id: \.self) { index in
                                let item = items[index]
                                helpRow(item.icon, "\(item.title): \(item.detail).")
                            }
                        }
                        .foregroundColor(SoloLevellingTheme.silverWhite)
                        .themeCard()
                    }

                    ForEach(items.indices, id: \.self) { index in
                        let item = items[index]
                        let owned = item.id != "streak_shield" && (
                            item.nest
                                ? firebaseService.currentNest?.unlockedCosmetics.contains(item.id) == true
                                : firebaseService.currentPigeon?.unlockedCosmetics.contains(item.id) == true
                        )
                        let activity = item.nest ? taskViewModel.nestCosmeticActivity : taskViewModel.personalCosmeticActivity
                        let status = activity == .paused ? "Owned - Resting" : activity == .unknown ? "Owned - Checking activity" : "Owned - Active"
                        HStack(spacing: 12) {
                            Image(systemName: item.icon)
                                .font(.system(size: 22))
                                .foregroundColor(SoloLevellingTheme.progressAccent)
                                .frame(width: 32)
                                .accessibilityHidden(true)
                            VStack(alignment: .leading, spacing: 4) {
                                Text(item.title).font(.system(size: 15, weight: .semibold))
                                Text(item.detail).font(.system(size: 12))
                                Text(item.nest ? "Nest coins" : "Personal coins")
                                    .font(.system(size: 11, weight: .semibold))
                                if owned {
                                    Text(status)
                                        .font(.system(size: 11, weight: .semibold))
                                        .foregroundColor(SoloLevellingTheme.brightGold)
                                }
                            }
                            .foregroundColor(SoloLevellingTheme.silverWhite)
                            Spacer(minLength: 4)
                            Button(owned ? "Owned" : "\(item.cost) coins") { purchase(item.id) }
                                .font(.system(size: 12, weight: .bold))
                                .foregroundColor(SoloLevellingTheme.deepBlack)
                                .padding(.horizontal, 12)
                                .padding(.vertical, 8)
                                .background(SoloLevellingTheme.brightGold)
                                .clipShape(Capsule())
                                .disabled(isPurchasing || owned)
                                .accessibilityLabel(owned
                                    ? "\(item.title), \(status)"
                                    : "Buy \(item.title) for \(item.cost) \(item.nest ? "nest" : "personal") coins")
                        }
                        .themeCard()
                    }
                    if let message {
                        Text(message)
                            .font(.system(size: 13))
                            .foregroundColor(SoloLevellingTheme.warningOrange)
                            .accessibilityAddTraits(.isStaticText)
                    }
                }
                .padding(20)
            }
        }
    }

    private func helpRow(_ icon: String, _ description: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: icon)
                .frame(width: 24)
                .foregroundColor(SoloLevellingTheme.progressAccent)
                .accessibilityHidden(true)
            Text(description)
                .font(.system(size: 12))
        }
    }

    private func purchase(_ itemId: String) {
        guard let pigeonId = firebaseService.currentPigeon?.id,
              let nestId = firebaseService.currentNest?.id else { return }
        isPurchasing = true
        _Concurrency.Task { @MainActor in
            let success = await firebaseService.purchaseShopItem(itemId, pigeonId: pigeonId, nestId: nestId)
            message = success
                ? (firebaseService.errorMessage ?? "Unlocked. Your balance has been updated.")
                : firebaseService.errorMessage
            isPurchasing = false
        }
    }
}
