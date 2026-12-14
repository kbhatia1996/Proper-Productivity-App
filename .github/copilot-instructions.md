# Copilot instructions

This repository contains Proper Productive Pigeons, a habit and goal-tracking product for two people who share a private space. Use the current source code as the behavioral source of truth; older planning documents describe features and terminology that may no longer match the app.

## Functional and domain guide

### Product and people

- **Pigeon**: a signed-in person's profile in the app. It has a name, email, avatar, and optional nest membership. “Pigeon” is the product's friendly word for a user, not a separate account type.
- **Nest**: the shared space for a pair. It contains the member IDs, nest name and theme, and an invite code. The current service allows at most two members; invite codes are six characters and expire after seven days.
- **Personal task** (also called a personal goal): a habit tracked for its creator. A partner's personal task is not counted in the current user's calendar.
- **Shared task** (also called a shared goal): a habit visible to nest members. The calendar gives each member an equal share of the day's progress, so one of two members checking in contributes half credit and both contribute full credit.
- **Task frequency**: `daily`, `weekly`, or `custom`. Calendar scheduling currently treats `daily` and `custom` as every day. A `weekly` task is scheduled on the weekday matching its creation date.

### Progress and rewards

- **Check-in / task completion**: one person's completion state for one task on one calendar date. The app stores it under a stable task-person-date ID; changing the state for that date updates the existing check-in rather than creating another one. Dates use `yyyy-MM-dd`.
- **Checkpoint**: a task milestone at a configured number of completed check-ins. New tasks default to thresholds of 4, 8, and 16, but use the task's stored thresholds rather than assuming those defaults.
- **Deserving**: the reward text attached to a checkpoint. It describes what a person can look forward to; it is not XP or a rank.
- **Claimed deserving**: a record of a reward claim, including the person and claim date. The calendar uses these records for reward history. Check the current claim flow before assuming a checkpoint automatically awards or claims a reward.
- **Consistency level**: the dashboard label derived from a profile's total completed check-ins (Growing, Impressive, Remarkable, Exceptional, Unstoppable). The current profile/dashboard uses this, not the rank/XP system described in some older documents.
- **Streak**: consecutive completed scheduled days. Calendar summaries derive streak runs for the visible period from check-in history. Do not treat the `Task.consecutiveDaysCompleted` stored field as the calendar's source of truth without verifying its update path.
- **Achievement**: an achievement data model exists, but do not assume there is an active award, persistence, or display flow unless one is present in the implementation.

### Calendar and reminders

- **Activity / Progress Circle**: the calendar view of personal and shared task completion. It supports weekly, monthly, quarterly, and yearly periods, plus personal, shared, or combined filters.
- A day with no task scheduled is **no data**, not a missed check-in. Tasks are not scheduled before their creation date; future days do not count toward totals.
- Period progress is calculated from fetched tasks, nest members, check-ins, and claimed deservings. Changing the period or filter recalculates in memory; reopening the view reloads its source data.
- **Reward reminder**: an optional daily local notification when a task's next checkpoint is one check-in away. It is controlled by the persisted `rewardRemindersEnabled` preference and requires notification permission.

## Technical guide

### Stack and architecture

- The native app is SwiftUI, organized into `Models`, `ViewModels`, `Services`, `Views`, and `Utils`. It uses Firebase Authentication and Cloud Firestore, plus Google Sign-In.
- `ProperDisciplineAppApp` is the root router: it handles missing Firebase configuration, authentication, profile loading, nest setup, and the main tabs.
- `FirebaseService.shared` owns Firebase Auth and Firestore access and publishes the current pigeon, nest, authentication state, and errors. The app injects it through the SwiftUI environment; view models use it for reads and writes.
- View models own presentation state and feature logic. `MainTabView` shares one `TaskViewModel` between Home and Activity; `CalendarViewModel` derives calendar progress from the shared task state and fetched check-in/claim records.
- `RewardNotificationService` owns local reward-reminder permission and scheduling. Keep reminder refresh/cancellation aligned with changes to check-ins, tasks, preferences, or checkpoint logic.
- `web/` is a browser companion using Firebase client SDKs and the same Firestore data. Keep shared collection names and serialized field names compatible across native and web clients.

### Data and behavior invariants

- Codable models explicitly map Swift properties to Firestore snake_case fields with `CodingKeys`. Preserve those persisted names and decode older documents compatibly where the model already provides defaults.
- Firestore collections used by the app include `pigeons`, `nests`, `tasks`, `task_completions`, and `claimed_deservings`. `Achievement` and `ProgressAnalytics` model types are not proof that corresponding collections or flows are active.
- Keep data access changes consistent with the root [`firestore.rules`](../firestore.rules): profiles are owner-only; nest members access tasks; a signed-in user writes their own check-ins; nest members can read check-ins for their tasks; claimed deservings are owner-scoped.
- Calendar calculations must use `Calendar`, not fixed 24-hour arithmetic. The logic harness runs across four time zones and covers daylight-saving transitions. Preserve `yyyy-MM-dd` date keys and the existing local-calendar scheduling semantics.
- Shared-task calendar credit is divided by the nest's participant count. Personal-task progress is limited to the creator. A failed completion fetch is a data gap, not evidence that the person missed the task.
- Surface operation failures through the existing published error state or user-facing notification/error UI. Avoid silent success-shaped fallbacks.
- Profile avatars are stored as emoji strings; `Pigeon.avatarEmoji` maps the older `pigeon_1`–`pigeon_4` values used by legacy profiles.
- Appearance and reminder preferences use `@AppStorage`. Shared visual colors and styling live in `Utils/SoloLevellingTheme.swift`; reuse that theme and its adaptive colors.

### Project map

- `ProperDisciplineApp/App/`: app entry point and root routing.
- `ProperDisciplineApp/Models/`: Codable Firestore models and calendar-derived data types.
- `ProperDisciplineApp/ViewModels/`: authentication, nest, task, and calendar state/logic.
- `ProperDisciplineApp/Services/`: Firebase operations and local reward notifications.
- `ProperDisciplineApp/Views/`: authentication, nest setup, Home dashboard, Activity calendar, and appearance settings.
- `Tests/LogicHarness/`: executable logic scenarios and an in-memory Firebase service substitute.
- `project.yml`: XcodeGen source of truth. The generated `.xcodeproj` is ignored.

### Build and test

- Generate the Xcode project with `xcodegen generate`, then build with:
  `xcodebuild -project ProperDisciplineApp.xcodeproj -scheme ProperDisciplineApp -destination 'generic/platform=iOS Simulator' build`
- Firebase is resolved through Swift Package Manager from `project.yml`. To launch a configured app, add the Firebase project's `GoogleService-Info.plist` as described in [`INSTALL_ON_IPHONE.md`](../INSTALL_ON_IPHONE.md); it is intentionally gitignored.
- Run the macOS logic suite with `Tests/run_logic_tests.sh`. It compiles the production models and view models against `Tests/LogicHarness/StubFirebaseService.swift`; it requires Swift but not Firebase or Xcode.
- The logic harness runs as one suite under four time zones. Scenarios and assertions are in `Tests/LogicHarness/main.swift`; there is no test-name filter or separate XCTest target.
- If a view model starts using a new service method or property, keep the test stub in sync.
- CI runs the logic suite before generating and archiving the iOS app. The archive workflow also requires the `GOOGLE_SERVICE_INFO_PLIST_BASE64` GitHub Actions secret; see [`build-ios.yml`](./workflows/build-ios.yml) and [`INSTALL_ON_IPHONE.md`](../INSTALL_ON_IPHONE.md).
