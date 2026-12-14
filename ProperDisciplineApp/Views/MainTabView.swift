import SwiftUI

struct MainTabView: View {
    @EnvironmentObject var firebaseService: FirebaseService
    @StateObject private var taskViewModel = TaskViewModel()
    @State private var selectedTab: Tab = .home

    private enum Tab: Hashable {
        case home, activity, shop
    }

    var body: some View {
        VStack(spacing: 0) {
            if let pigeon = firebaseService.currentPigeon, let nest = firebaseService.currentNest {
                HStack(spacing: 12) {
                    walletItem("\(pigeon.coinBalance) Coins", icon: "circle.hexagongrid.fill",
                               accessibility: "\(pigeon.coinBalance) personal coins")
                    walletItem("\(nest.coinBalance) Nest", icon: "house.fill",
                               accessibility: "\(nest.coinBalance) nest coins")
                    walletItem("\(pigeon.streakShields) Shields", icon: "shield.lefthalf.filled",
                               accessibility: "\(pigeon.streakShields) streak shields")
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .frame(maxWidth: .infinity)
                .background(SoloLevellingTheme.darkPurple)
            }

            TabView(selection: $selectedTab) {
                DashboardView(taskViewModel: taskViewModel, onOpenShop: { selectedTab = .shop })
                    .tabItem { Label("Home", systemImage: "house.fill") }
                    .tag(Tab.home)

                FitnessCalendarView(taskViewModel: taskViewModel, firebaseService: firebaseService)
                    .tabItem { Label("Activity", systemImage: "calendar") }
                    .tag(Tab.activity)

                CoinShopView()
                    .tabItem { Label("Shop", systemImage: "bag.fill") }
                    .tag(Tab.shop)
            }
            .tint(SoloLevellingTheme.brightGold)
        }
        .background(SoloLevellingTheme.deepBlack.ignoresSafeArea())
    }

    private func walletItem(_ text: String, icon: String, accessibility: String) -> some View {
        Label(text, systemImage: icon)
            .font(.system(size: 12, weight: .semibold))
            .foregroundColor(SoloLevellingTheme.progressGold)
            .lineLimit(1)
            .minimumScaleFactor(0.7)
            .frame(maxWidth: .infinity)
            .accessibilityLabel(accessibility)
    }
}
