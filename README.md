# Proper Productive Pigeons App – iOS (Solo Levelling Theme)

A collaborative habit-tracking app for couples ("pigeons") with exponential checkpoint progression, personal and shared goals, and Solo Levelling theming.

## Project Structure

```
ProperDisciplineApp/
├── ProperDisciplineApp/
│   ├── App/
│   │   ├── ProperDisciplineAppApp.swift          # Entry point
│   │   └── AppDelegate.swift
│   │
│   ├── Views/
│   │   ├── AuthenticationView.swift              # Login/Sign up
│   │   ├── OnboardingView.swift                  # Nest creation & first task
│   │   ├── DashboardView.swift                   # Main home screen
│   │   ├── TaskListView.swift                    # Personal & shared tasks
│   │   ├── TaskDetailView.swift                  # Task progress & history
│   │   ├── CheckpointRewardView.swift            # Deserving unlock celebration
│   │   ├── ProfileView.swift                     # Pigeon profile & settings
│   │   └── SettingsView.swift                    # Nest settings, theme, etc.
│   │
│   ├── ViewModels/
│   │   ├── AuthViewModel.swift
│   │   ├── NestViewModel.swift                   # Nest/partner management
│   │   ├── TaskViewModel.swift                   # Task CRUD & completion
│   │   ├── DashboardViewModel.swift              # Dashboard state
│   │   └── RewardViewModel.swift                 # Checkpoint & deserving logic
│   │
│   ├── Models/
│   │   ├── Pigeon.swift                          # User model
│   │   ├── Nest.swift                            # Shared space
│   │   ├── Task.swift                            # Task definition
│   │   ├── Checkpoint.swift                      # Milestone config
│   │   ├── Deserving.swift                       # Reward/permission
│   │   ├── TaskCompletion.swift                  # Daily check-in record
│   │   ├── Streak.swift                          # Streak tracking
│   │   └── Achievement.swift                     # Badges & unlocks
│   │
│   ├── Services/
│   │   ├── FirebaseService.swift                 # Firebase CRUD & auth
│   │   ├── SyncService.swift                     # Real-time sync
│   │   ├── NotificationService.swift             # Local & push notifications
│   │   ├── StorageService.swift                  # Local UserDefaults/Keychain
│   │   └── AnalyticsService.swift                # Event tracking (optional)
│   │
│   ├── Utils/
│   │   ├── Colors.swift                          # Solo Levelling color palette
│   │   ├── SoloLevellingTheme.swift              # Design system
│   │   ├── Animations.swift                      # Reusable animations
│   │   ├── Constants.swift                       # App constants
│   │   └── Extensions.swift                      # Swift extensions
│   │
│   └── Assets/
│       ├── Colors.xcassets
│       ├── Fonts/                                # Solo Levelling fonts (if custom)
│       └── Images/                               # Icons, badges, animations
│
├── ProperDisciplineAppTests/
│   ├── ViewModelTests.swift
│   ├── ServiceTests.swift
│   └── ModelTests.swift
│
├── .gitignore
├── Package.swift                                 # Dependencies (if using SPM)
└── README.md                                     # This file

## Tech Stack

- **UI Framework:** SwiftUI
- **Backend:** Firebase (Firestore, Authentication, Realtime Database)
- **State Management:** @StateObject, @EnvironmentObject (SwiftUI native)
- **Networking:** URLSession + Firebase SDK
- **Local Storage:** UserDefaults, Keychain
- **Notifications:** UserNotifications framework
- **Testing:** XCTest

## Setup Instructions

### Prerequisites
- macOS 12+ with Xcode 13+ (or Command Line Tools)
- Swift 5.7+
- CocoaPods (for Firebase dependency management)
- Firebase project credentials (GoogleService-Info.plist)

### 1. Install Dependencies

```bash
# Using CocoaPods
cd ProperDisciplineApp
pod init
# Edit Podfile to include Firebase dependencies
pod install
```

### 2. Configure Firebase

1. Go to [Firebase Console](https://console.firebase.google.com/)
2. Create a new project: "ProperDisciplineApp"
3. Add iOS app with bundle ID: `com.properProductivePigeons.app`
4. Download `GoogleService-Info.plist`
5. Add to Xcode project (under ProperDisciplineApp target)

### 3. Build & Run

**In Xcode:**
- Open `ProperDisciplineApp.xcworkspace` (not .xcodeproj)
- Select target device
- Press Cmd+R to build and run

**On Command Line:**
```bash
xcodebuild -workspace ProperDisciplineApp.xcworkspace -scheme ProperDisciplineApp -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath build build
```

## Development Workflow

### Phase 1: MVP (Week 1-2)
- [ ] Authentication (Firebase Auth)
- [ ] Nest creation & invite code
- [ ] Task CRUD
- [ ] Daily check-in UI
- [ ] Streak & XP calculation
- [ ] Basic Dashboard

### Phase 2: Rewards & Animations (Week 2-3)
- [ ] Checkpoint unlocks
- [ ] Deserving display & tracking
- [ ] Checkpoint celebration animations
- [ ] Solo Levelling theme refinements

### Phase 3: Sync & Polish (Week 3)
- [ ] Real-time sync between pigeons
- [ ] Notifications
- [ ] Settings & profile customization
- [ ] Bug fixes & optimizations

## Testing

Run tests with:
```bash
xcodebuild test -workspace ProperDisciplineApp.xcworkspace -scheme ProperDisciplineApp
```

## Deployment (Testing)

For internal testing distribution:
1. Create provisioning profiles in Apple Developer
2. Build for testflight or direct IPA distribution
3. Install on test devices

## Website deployment (Render)

The responsive website in [`web/`](./web/) uses Firebase Authentication and the same Firestore collections as the iOS app. It supports account sign-in/sign-up, creating or joining a nest, personal and shared daily/weekly goals, check-ins, monthly activity history, a daily pathway, coins, checkpoint chests, deservings, shields, a reward shop and achievements. A Firebase Web app is required in addition to the registered iOS app; both can use the same Firebase project.

Coin balances and available shields appear above the main screens. Open the **Shop** tab to browse rewards; the question-mark button explains the item and balance icons.

### Cosmetic activity

Purchases remain owned permanently. Pigeon Aura and Crown temporarily rest after **three consecutive scheduled days with zero check-ins by their owner** (personal or shared goals). Nest Banner rests after **three shared-task days with zero check-ins from either current member**. One qualifying check-in restores the relevant cosmetics immediately, without repurchasing. These are inactivity rules, not percentage targets: missing one of several goals does not penalize someone who checked in on another scheduled goal.

Today, future days, days before task creation, unscheduled days, and shield-protected days are not counted as missed. A skipped day does not itself restore a paused cosmetic. Failed/loading history leaves activity unverified, never treated as missed; the shop shows **Checking activity**, **Active**, or **Resting** for owned items. Coins, achievements, shields, and uploaded cover photos are not removed. Banner styling includes gold outlines on the nest/cover and a cover star.

Activity is derived in memory from the existing scheduled tasks and check-in history on both clients; there is no scheduled backend job, balance deduction, extra collection, or manual migration. Live history listeners update activity after either partner checks in; local date changes are reevaluated without periodic Firestore reads. Shield use now atomically adds a backward-compatible `shield_protected` marker to the existing task-person-date completion document without marking the task complete or awarding coins. This lets members honor shared shields without access to each other's private profiles. Legacy own shield dates still work; older partner-only shields cannot be inferred from private profiles and become visible to the shared activity calculation only if recorded by an updated client. Deploy both clients together for consistent shield markers. Existing Firestore owner/member rules already allow these fields; no additional rules change is needed for cosmetic activity.

### Shared nest cover photos

On Today, open the cover's **options icon (⋯)** to add/change, adjust, or remove its photo. Goal cards are aligned consistently; horizontal indentation does not indicate task type or priority. The editor shows a fixed, bright 4:1 crop frame with the photo continuing into a dimmed area outside it. Drag anywhere on the photo, including the dimmed area, and zoom with the slider (or pinch on iOS), then choose **Save cover**. Only the framed area is displayed on the cover. Web users can also focus the preview and use arrow keys to reposition it; mouse/touch drags can continue beyond the crop frame. **Adjust cover** reopens the editor without picking a new file, and **Cancel** leaves the saved photo/layout unchanged. Either nest member can adjust, replace or remove it; changes sync to both clients. Zoom ranges from the minimum that fills the crop frame (1×) to 4×, and dragging is bounded to prevent empty edges inside the saved cover.

Originals must be at most 15 MiB and 50 megapixels. The app keeps the full photo composition as an optimized JPEG (up to 1600 pixels on its longest side, at most 180 KiB), not a permanently cropped strip. Normalized `layout.position_x`, `layout.position_y` and `layout.zoom` settings are saved alongside it so the crop survives reloads, scales across devices, and can be re-edited without cumulative recompression. Older covers without layout settings default to centered at 1×; older already-cropped photos need replacing to recover content outside their saved strip. If a browser cannot decode an original (for example HEIC), export it as JPEG or PNG first.

The cover is free to use and separate from the shop's **Nest Banner**, which adds gold nest/cover outlines and a star while active. No Firebase Storage bucket, new dependency or billing-plan upgrade is needed. Compressed photos are stored in the member-only Firestore document `nests/{nestId}/private/cover` with `image_base64`, `content_type`, `layout`, `updated_by`, and `updated_at` fields. They are intentionally **not** stored on the nest document, which signed-in non-members can read during invite lookup. There is no public photo URL; like other synced data, a photo already downloaded by a member cannot be remotely revoked.

**Before deploying either client, publish the complete updated [`firestore.rules`](./firestore.rules) in Firebase Console → Firestore Database → Rules.** Without these rules, cover reads and writes show permission errors; layout editing requires the rules that allow and validate the `layout` map. No manual documents or migration are needed; the first upload creates the cover document. Replacing it overwrites the previous photo, and removing it deletes the document. No full-resolution original or photo history is stored. Photo document reads, writes, storage and transfer count toward existing Firestore quotas, so monitor usage.

Run cover validation and web regression tests with `node --test Tests/web-*.test.mjs`. For access-rule tests, start an isolated emulator with the repository rules and project ID `demo-nest-cover`, then run `FIRESTORE_EMULATOR_HOST=127.0.0.1:8080 node --test Tests/firestore-cover.test.mjs`. The rule tests refuse non-local hosts and do not use live Firebase data.

1. In Firebase Console, open the same project used by iOS. Under **Project settings → General → Your apps**, select **Add app → Web** and register a web app.
2. In **Authentication → Sign-in method**, enable **Email/Password** and **Google**. In **Firestore Database → Rules**, publish the current rules from [`firestore.rules`](./firestore.rules). If check-ins show `permission-denied`, confirm these rules are published to the same Firebase project configured for the Web app.
3. In **Authentication → Settings → Authorized domains**, add the Render domain after the first deployment (for example, `proper-productive-pigeons.onrender.com`).
4. In Render, choose **New → Blueprint**, connect this repository, and select [`render.yaml`](./render.yaml). Map Firebase's `apiKey`, `authDomain`, `projectId`, `storageBucket`, `messagingSenderId`, and `appId` values to `FIREBASE_API_KEY`, `FIREBASE_AUTH_DOMAIN`, `FIREBASE_PROJECT_ID`, `FIREBASE_STORAGE_BUCKET`, `FIREBASE_MESSAGING_SENDER_ID`, and `FIREBASE_APP_ID`, respectively. The Firebase web config is client-visible by design; never use a service-account key or Admin SDK credentials here.
5. Deploy. Render runs `scripts/write-firebase-config.mjs` to generate the ignored client config and publishes the `web/` directory. Sign up or sign in with the same account used in iOS to access its profile, nest, goals, and check-ins.

The Firebase Spark (no-cost) plan is generally enough to get started; Firebase applies usage quotas and may require billing if the project outgrows them. Render's free static sites can host the frontend, subject to Render's current plan limits. No Firebase Admin credentials or paid app server are required.

For local development, set the same six `FIREBASE_*` variables in the shell and run `node scripts/write-firebase-config.mjs`, then serve the `web/` directory from a local HTTP server. Do not open `index.html` as a `file://` URL: browser modules and Firebase Auth require an HTTP origin.

### Updating an existing Firestore project

Before deploying the new website or iOS build, open **Firebase Console → Firestore Database → Rules** in the project used by the app, replace the rules with the complete contents of [`firestore.rules`](./firestore.rules), review them, and click **Publish**. Publishing rules does not delete existing documents. The new rules allow the `coin_transactions` collection and check for existing reward claims; without them the new check-in and claim transactions can fail with permission errors. Rules are deployed separately from Render.

No manual schema migration or new collection creation is needed. The app creates ledger records as new actions occur; existing profiles and nests without balances start at zero, and past check-ins are not retroactively rewarded. Use the updated website or iOS build for future check-ins: older clients do not create coin transactions. Check usage in Firebase Console because the additional transaction and listener reads count toward the Spark plan's quotas.

Browser reminders are a separate, browser-local opt-in and require notification permission. They are checked around 7 p.m. only while the site is open; they cannot notify when it is closed. The iOS reminder setting is separate.

Run the browser logic checks with `node --test Tests/web-motivation.test.mjs`; set `TZ` to test other local time zones. Test Firestore rules and transactions with an emulator or separate test project before relying on them with real data.

## Future Enhancements

- Health app integration (steps, workouts)
- Advanced analytics & reporting
- Couple achievements/global leaderboards
- Custom checkpoint formulas per task
- Multiple nests support
- Dark/light theme toggle

## Contact & Questions

Reach out with any clarifications on the spec or architecture.
