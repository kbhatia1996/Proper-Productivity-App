import Foundation
import FirebaseCore
import FirebaseAuth
import FirebaseFirestore
import GoogleSignIn
import UIKit

/// Firebase access for auth, nests, tasks and completions.
/// `FirebaseApp.configure()` is called once from the App entry point, before this singleton is first used.
class FirebaseService: NSObject, ObservableObject {
    static let shared = FirebaseService()
    
    /// A nest is a couple: the creator plus one partner
    static let maxNestMembers = 2
    
    @Published var currentPigeon: Pigeon?
    @Published var currentNest: Nest? {
        didSet {
            if oldValue?.id != currentNest?.id {
                observeNestCover(nestId: currentNest?.id)
            }
        }
    }
    @Published var nestCoverImage: UIImage?
    @Published var nestCoverData: Data?
    @Published var nestCoverLayout = NestCover.Layout()
    @Published var nestCoverError: String?
    @Published var isNestCoverLoading = false
    @Published var isAuthenticated = false
    @Published var errorMessage: String?
    
    // Computed so it is only touched after FirebaseApp.configure()
    private var db: Firestore { Firestore.firestore() }
    private var authHandle: NSObjectProtocol?
    private var pigeonListener: ListenerRegistration?
    private var nestCoverListener: ListenerRegistration?
    
    override init() {
        super.init()
        setupAuthStateListener()
    }
    
    // MARK: - Authentication
    
    private func setupAuthStateListener() {
        authHandle = Auth.auth().addStateDidChangeListener { [weak self] _, user in
            guard let self = self else { return }
            // Always drop the previous user's listener first so it can't write stale state
            self.pigeonListener?.remove()
            self.pigeonListener = nil
            self.currentNest = nil
            
            if let user = user {
                self.isAuthenticated = true
                self.fetchCurrentPigeon(uid: user.uid)
            } else {
                self.isAuthenticated = false
                self.currentPigeon = nil
                self.currentNest = nil
            }
        }
    }
    
    /// Returns true on success; on failure `errorMessage` explains why.
    @discardableResult
    func signUp(email: String, password: String, name: String, avatar: String) async -> Bool {
        errorMessage = nil
        let authResult: AuthDataResult
        do {
            authResult = try await Auth.auth().createUser(withEmail: email, password: password)
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
        
        let pigeon = Pigeon(
            id: authResult.user.uid,
            email: email,
            name: name,
            avatar: avatar,
            createdAt: Date(),
            lastActiveAt: Date()
        )
        do {
            try await db.collection("pigeons").document(pigeon.id).setData(from: pigeon)
            self.currentPigeon = pigeon
            return true
        } catch {
            // Edge case: account exists but profile write failed. Remove the account so the user can retry
            // with the same email instead of being stuck signed in without a profile.
            errorMessage = error.localizedDescription
            try? await authResult.user.delete()
            return false
        }
    }
    
    @discardableResult
    func signIn(email: String, password: String) async -> Bool {
        errorMessage = nil
        do {
            _ = try await Auth.auth().signIn(withEmail: email, password: password)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }
    
    /// Signs in (or up) with Google and creates the profile on first use. Returns false if cancelled or failed;
    /// on failure `errorMessage` explains why (it stays nil when the user just closes the Google sheet).
    @MainActor
    @discardableResult
    func signInWithGoogle(avatar: String) async -> Bool {
        errorMessage = nil
        guard let clientID = FirebaseApp.app()?.options.clientID else {
            errorMessage = "Google sign-in isn't set up. Enable Google in Firebase Authentication, then download a fresh GoogleService-Info.plist."
            return false
        }
        guard let presenter = Self.topViewController() else {
            errorMessage = "Couldn't open Google sign-in. Please try again."
            return false
        }
        GIDSignIn.sharedInstance.configuration = GIDConfiguration(clientID: clientID)
        do {
            let result = try await GIDSignIn.sharedInstance.signIn(withPresenting: presenter)
            guard let idToken = result.user.idToken?.tokenString else {
                errorMessage = "Google didn't return a sign-in token. Please try again."
                return false
            }
            let credential = GoogleAuthProvider.credential(withIDToken: idToken, accessToken: result.user.accessToken.tokenString)
            let authResult = try await Auth.auth().signIn(with: credential)
            try await createProfileIfMissing(for: authResult.user, avatar: avatar)
            return true
        } catch {
            let nsError = error as NSError
            if nsError.domain == kGIDSignInErrorDomain && nsError.code == GIDSignInError.canceled.rawValue {
                return false
            }
            errorMessage = error.localizedDescription
            return false
        }
    }
    
    private func createProfileIfMissing(for user: User, avatar: String) async throws {
        let ref = db.collection("pigeons").document(user.uid)
        guard !(try await ref.getDocument()).exists else { return }
        let email = user.email ?? ""
        let fallbackName = email.split(separator: "@").first.map(String.init) ?? "Pigeon"
        let displayName = (user.displayName ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
        let pigeon = Pigeon(
            id: user.uid,
            email: email,
            name: displayName.isEmpty ? fallbackName : displayName,
            avatar: avatar,
            createdAt: Date(),
            lastActiveAt: Date()
        )
        try await ref.setData(from: pigeon)
    }
    
    @MainActor
    private static func topViewController() -> UIViewController? {
        let scene = UIApplication.shared.connectedScenes
            .compactMap { $0 as? UIWindowScene }
            .first { $0.activationState == .foregroundActive }
        var top = scene?.windows.first(where: \.isKeyWindow)?.rootViewController
        while let presented = top?.presentedViewController { top = presented }
        return top
    }
    
    func signOut() {
        GIDSignIn.sharedInstance.signOut()
        do {
            try Auth.auth().signOut()
        } catch {
            errorMessage = error.localizedDescription
        }
    }
    
    // MARK: - Pigeon Operations
    
    private func fetchCurrentPigeon(uid: String) {
        pigeonListener = db.collection("pigeons").document(uid).addSnapshotListener { [weak self] snapshot, error in
            guard let self = self else { return }
            if let error = error {
                self.errorMessage = error.localizedDescription
                return
            }
            guard let snapshot = snapshot, snapshot.exists else { return }
            do {
                let pigeon = try snapshot.data(as: Pigeon.self)
                self.currentPigeon = pigeon
                
                // Restore the nest after a relaunch / sign-in
                if let nestId = pigeon.nestId {
                    if self.currentNest?.id != nestId {
                        _Concurrency.Task { await self.fetchNest(nestId: nestId) }
                    }
                } else {
                    self.currentNest = nil
                }
            } catch {
                self.errorMessage = error.localizedDescription
            }
        }
    }
    
    // MARK: - Nest Operations
    
    func createNest(name: String, theme: String) async -> Nest? {
        guard let pigeon = currentPigeon else { return nil }
        
        let nestId = UUID().uuidString
        let inviteCode = generateInviteCode()
        let inviteExpiresAt = Calendar.current.date(byAdding: .day, value: 7, to: Date()) ?? Date()
        
        let nest = Nest(
            id: nestId,
            name: name,
            theme: theme,
            createdBy: pigeon.id,
            pigeons: [pigeon.id],
            inviteCode: inviteCode,
            inviteExpiresAt: inviteExpiresAt,
            createdAt: Date(),
            updatedAt: Date()
        )
        
        do {
            try await db.collection("nests").document(nest.id).setData(from: nest)
            try await db.collection("pigeons").document(pigeon.id).updateData([
                "nest_id": nest.id
            ])
            self.currentNest = nest
            return nest
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
    
    func joinNest(inviteCode: String) async -> Nest? {
        guard let pigeon = currentPigeon else { return nil }
        errorMessage = nil
        
        let code = inviteCode.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard !code.isEmpty else {
            errorMessage = "Invite code is required"
            return nil
        }
        
        do {
            let querySnapshot = try await db.collection("nests")
                .whereField("invite_code", isEqualTo: code)
                .limit(to: 1)
                .getDocuments()
            
            guard let doc = querySnapshot.documents.first else {
                errorMessage = "Invalid invite code"
                return nil
            }
            
            let nest = try doc.data(as: Nest.self)
            
            guard nest.isInviteValid else {
                errorMessage = "Invite code expired"
                return nil
            }
            
            // Edge cases: joining twice, or a nest that already has both partners
            if nest.pigeons.contains(pigeon.id) {
                try await db.collection("pigeons").document(pigeon.id).updateData(["nest_id": nest.id])
                self.currentNest = nest
                return nest
            }
            guard nest.pigeons.count < Self.maxNestMembers else {
                errorMessage = "This nest is already full"
                return nil
            }
            
            try await db.collection("nests").document(nest.id).updateData([
                "pigeons": FieldValue.arrayUnion([pigeon.id]),
                "updated_at": Date()
            ])
            try await db.collection("pigeons").document(pigeon.id).updateData([
                "nest_id": nest.id
            ])
            
            var joinedNest = nest
            joinedNest.pigeons = nest.pigeons + [pigeon.id]
            self.currentNest = joinedNest
            return joinedNest
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
    
    func fetchNest(nestId: String) async {
        do {
            let doc = try await db.collection("nests").document(nestId).getDocument()
            self.currentNest = try doc.data(as: Nest.self)
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    func observeNestCover(nestId: String?) {
        nestCoverListener?.remove()
        nestCoverListener = nil
        nestCoverImage = nil
        nestCoverData = nil
        nestCoverLayout = NestCover.Layout()
        nestCoverError = nil
        isNestCoverLoading = nestId != nil
        guard let nestId = nestId, let uid = Auth.auth().currentUser?.uid else {
            isNestCoverLoading = false
            return
        }
        nestCoverListener = db.collection("nests").document(nestId)
            .collection("private").document("cover").addSnapshotListener { [weak self] snapshot, error in
                DispatchQueue.main.async {
                    guard let self = self, self.currentNest?.id == nestId,
                          Auth.auth().currentUser?.uid == uid else { return }
                    self.isNestCoverLoading = false
                    if let error = error {
                        self.nestCoverImage = nil
                        self.nestCoverData = nil
                        self.nestCoverError = "Could not load nest cover. \(error.localizedDescription)"
                        return
                    }
                    do {
                        guard let snapshot = snapshot else { throw NestCover.PhotoError.invalidImage }
                        guard snapshot.exists else {
                            self.nestCoverImage = nil
                            self.nestCoverData = nil
                            self.nestCoverLayout = NestCover.Layout()
                            self.nestCoverError = nil
                            return
                        }
                        let photo = try snapshot.data(as: NestCover.Photo.self)
                        let data = try NestCover.jpegData(from: photo.imageBase64)
                        guard photo.contentType == "image/jpeg", let image = UIImage(data: data) else {
                            throw NestCover.PhotoError.invalidImage
                        }
                        self.nestCoverImage = image
                        self.nestCoverData = data
                        self.nestCoverLayout = photo.layout
                        self.nestCoverError = nil
                    } catch {
                        self.nestCoverImage = nil
                        self.nestCoverData = nil
                        self.nestCoverError = "Could not load nest cover. \(error.localizedDescription)"
                    }
                }
            }
    }

    func saveNestCover(jpegData: Data?, nestId: String, layout: NestCover.Layout = NestCover.Layout()) async throws {
        guard let uid = Auth.auth().currentUser?.uid,
              currentNest?.id == nestId, currentNest?.pigeons.contains(uid) == true else {
            throw NestCover.PhotoError.noMembership
        }
        let ref = db.collection("nests").document(nestId).collection("private").document("cover")
        if let jpegData = jpegData {
            guard layout.isValid else { throw NestCover.PhotoError.invalidLayout }
            let encoded = jpegData.base64EncodedString()
            _ = try NestCover.jpegData(from: encoded)
            try await ref.setData([
                "image_base64": encoded,
                "content_type": "image/jpeg",
                "layout": ["position_x": layout.positionX, "position_y": layout.positionY, "zoom": layout.zoom],
                "updated_by": uid,
                "updated_at": FieldValue.serverTimestamp()
            ])
        } else {
            try await ref.delete()
        }
    }
    
    // MARK: - Task Operations
    
    func createTask(nestId: String, name: String, description: String, type: Task.TaskType, frequency: Task.Frequency, checkpoints: [Checkpoint]) async -> Task? {
        guard let pigeon = currentPigeon else { return nil }
        
        let taskId = UUID().uuidString
        let task = Task(
            id: taskId,
            nestId: nestId,
            name: name,
            description: description,
            taskType: type,
            frequency: frequency,
            createdBy: pigeon.id,
            createdAt: Date(),
            updatedAt: Date(),
            checkpoints: checkpoints
        )
        
        do {
            try await db.collection("tasks").document(task.id).setData(from: task)
            return task
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
    
    func fetchTasks(nestId: String) async -> [Task]? {
        do {
            let querySnapshot = try await db.collection("tasks")
                .whereField("nest_id", isEqualTo: nestId)
                .getDocuments()
            
            return try querySnapshot.documents.map { try $0.data(as: Task.self) }
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
    
    // MARK: - Task Completion
    
    @discardableResult
    func markTaskComplete(taskId: String, pigeonId: String, date: String, isComplete: Bool) async -> Bool {
        errorMessage = nil
        let completionId = "\(taskId)_\(pigeonId)_\(date)"
        do {
            let taskSnapshot = try await db.collection("tasks").document(taskId).getDocument()
            let task = try taskSnapshot.data(as: Task.self)
            let nestSnapshot = try await db.collection("nests").document(task.nestId).getDocument()
            let nest = try nestSnapshot.data(as: Nest.self)
            let partnerId = task.taskType == .shared
                ? nest.pigeons.first(where: { $0 != pigeonId })
                : nil
            let completionRef = db.collection("task_completions").document(completionId)
            let pigeonRef = db.collection("pigeons").document(pigeonId)
            let nestRef = db.collection("nests").document(task.nestId)
            let partnerRef = partnerId.map { db.collection("task_completions").document("\(taskId)_\($0)_\(date)") }
            let now = Date(timeIntervalSince1970: (Date().timeIntervalSince1970 * 1_000).rounded(.down) / 1_000)
            let nowVersion = String(Int64((now.timeIntervalSince1970 * 1_000).rounded(.down)))

            try await runTransaction { transaction, errorPointer in
                do {
                    let completion = try transaction.getDocument(completionRef)
                    let pigeonDocument = try transaction.getDocument(pigeonRef)
                    let nestDocument = try transaction.getDocument(nestRef)
                    let partnerDocument = try partnerRef.map { try transaction.getDocument($0) }
                    guard pigeonDocument.exists, nestDocument.exists else {
                        throw NSError(domain: "FirebaseService", code: 404, userInfo: [
                            NSLocalizedDescriptionKey: "Your profile or nest could not be found."
                        ])
                    }

                    let wasComplete = completion.data()?["is_complete"] as? Bool ?? false
                    let changed = wasComplete != isComplete
                    guard changed else { return nil }

                    let partnerIsComplete = partnerDocument?.data()?["is_complete"] as? Bool == true
                    let currentVersion = isComplete
                        ? nowVersion
                        : Self.transactionVersion(from: completion.data()?["updated_at"] ?? completion.data()?["created_at"])
                            ?? "legacy"
                    let personalLedgerRef = db.collection("coin_transactions")
                        .document("checkin_\(completionId)_\(currentVersion)")
                    let nestLedgerRef = db.collection("coin_transactions")
                        .document("nest_checkin_\(completionId)_\(currentVersion)")
                    let personalReversalRef = db.collection("coin_transactions")
                        .document("reversal_checkin_\(completionId)_\(currentVersion)")
                    let nestReversalRef = db.collection("coin_transactions")
                        .document("reversal_nest_checkin_\(completionId)_\(currentVersion)")

                    let hasPairHistory = task.taskType == .shared && partnerIsComplete && (isComplete || wasComplete)
                    let pairVersion: String? = hasPairHistory
                        ? [currentVersion, Self.transactionVersion(from: partnerDocument?.data()?["updated_at"]) ?? "legacy"]
                            .sorted()
                            .joined(separator: "_")
                        : nil
                    let togetherLedgerRef = pairVersion.map {
                        db.collection("coin_transactions").document("together_\(taskId)_\(date)_\($0)")
                    }
                    let togetherReversalRef = pairVersion.map {
                        db.collection("coin_transactions").document("reversal_together_\(taskId)_\(date)_\($0)")
                    }
                    let personalLedger = try transaction.getDocument(personalLedgerRef)
                    let nestLedger = try transaction.getDocument(nestLedgerRef)
                    let personalReversal = try transaction.getDocument(personalReversalRef)
                    let nestReversal = try transaction.getDocument(nestReversalRef)
                    let togetherLedger = try togetherLedgerRef.map { try transaction.getDocument($0) }
                    let togetherReversal = try togetherReversalRef.map { try transaction.getDocument($0) }

                    let createdAt = completion.data()?["created_at"] ?? now
                    transaction.setData([
                        "id": completionId,
                        "task_id": taskId,
                        "pigeon_id": pigeonId,
                        "date": date,
                        "is_complete": isComplete,
                        "shield_protected": completion.data()?["shield_protected"] as? Bool ?? false,
                        "created_at": createdAt,
                        "updated_at": now
                    ], forDocument: completionRef)

                    let delta = isComplete ? 1 : -1
                    transaction.updateData([
                        "total_tasks_completed": FieldValue.increment(Int64(delta)),
                        "last_active_at": now
                    ], forDocument: pigeonRef)

                    guard isComplete else {
                        if personalLedger.exists && !personalReversal.exists {
                            transaction.updateData([
                                "coin_balance": FieldValue.increment(Int64(-MotivationSystem.coinsPerCheckIn))
                            ], forDocument: pigeonRef)
                            transaction.setData([
                                "pigeon_id": pigeonId,
                                "nest_id": task.nestId,
                                "scope": "pigeon",
                                "amount": -MotivationSystem.coinsPerCheckIn,
                                "reason": "check_in_reversal",
                                "check_in_id": completionId,
                                "created_at": now
                            ], forDocument: personalReversalRef)
                        }
                        if nestLedger.exists && !nestReversal.exists {
                            transaction.updateData([
                                "coin_balance": FieldValue.increment(Int64(-MotivationSystem.sharedNestCoinsPerCheckIn))
                            ], forDocument: nestRef)
                            transaction.setData([
                                "pigeon_id": pigeonId,
                                "nest_id": task.nestId,
                                "scope": "nest",
                                "amount": -MotivationSystem.sharedNestCoinsPerCheckIn,
                                "reason": "shared_check_in_reversal",
                                "check_in_id": completionId,
                                "created_at": now
                            ], forDocument: nestReversalRef)
                        }
                        if let togetherLedgerRef,
                           let togetherReversalRef,
                           togetherLedger?.exists == true,
                           togetherReversal?.exists == false {
                            transaction.updateData([
                                "coin_balance": FieldValue.increment(Int64(-MotivationSystem.togetherBonusCoins))
                            ], forDocument: nestRef)
                            transaction.setData([
                                "pigeon_id": pigeonId,
                                "nest_id": task.nestId,
                                "scope": "nest",
                                "amount": -MotivationSystem.togetherBonusCoins,
                                "reason": "together_bonus_reversal",
                                "check_in_id": "\(taskId)_\(date)",
                                "created_at": now
                            ], forDocument: togetherReversalRef)
                        }
                        return nil
                    }
                    let award = MotivationSystem.coinAward(
                        taskType: task.taskType,
                        newlyCompleted: true,
                        completedMembers: 1 + (partnerIsComplete ? 1 : 0),
                        participantCount: nest.pigeons.count
                    )
                    if !personalLedger.exists {
                        transaction.updateData([
                            "coin_balance": FieldValue.increment(Int64(award.pigeonCoins))
                        ], forDocument: pigeonRef)
                        transaction.setData([
                            "pigeon_id": pigeonId,
                            "nest_id": task.nestId,
                            "scope": "pigeon",
                            "amount": award.pigeonCoins,
                            "reason": "check_in",
                            "check_in_id": completionId,
                            "created_at": now
                        ], forDocument: personalLedgerRef)
                    }

                    if task.taskType == .shared && !nestLedger.exists {
                        transaction.updateData([
                            "coin_balance": FieldValue.increment(Int64(award.nestCoins))
                        ], forDocument: nestRef)
                        transaction.setData([
                            "pigeon_id": pigeonId,
                            "nest_id": task.nestId,
                            "scope": "nest",
                            "amount": award.nestCoins,
                            "reason": "shared_check_in",
                            "check_in_id": completionId,
                            "created_at": now
                        ], forDocument: nestLedgerRef)
                    }

                    if award.togetherBonusCoins > 0,
                       let togetherLedgerRef,
                       togetherLedger?.exists != true {
                        transaction.updateData([
                            "coin_balance": FieldValue.increment(Int64(award.togetherBonusCoins))
                        ], forDocument: nestRef)
                        transaction.setData([
                            "pigeon_id": pigeonId,
                            "nest_id": task.nestId,
                            "scope": "nest",
                            "amount": award.togetherBonusCoins,
                            "reason": "together_bonus",
                            "check_in_id": "\(taskId)_\(date)",
                            "created_at": now
                        ], forDocument: togetherLedgerRef)
                    }

                    return nil
                } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }
            }
            await fetchNest(nestId: task.nestId)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func awardChest(checkInId: String, pigeonId: String, nestId: String, reward: ChestReward) async -> Bool {
        errorMessage = nil
        let eventRef = db.collection("coin_transactions").document("chest_\(checkInId)")
        let pigeonRef = db.collection("pigeons").document(pigeonId)
        let now = Date()
        do {
            let result = try await runTransaction { transaction, errorPointer in
                do {
                    let event = try transaction.getDocument(eventRef)
                    let pigeon = try transaction.getDocument(pigeonRef)
                    guard pigeon.exists else {
                        throw NSError(domain: "FirebaseService", code: 404, userInfo: [
                            NSLocalizedDescriptionKey: "Your profile could not be found."
                        ])
                    }
                    if event.exists { return true }

                    var ledger: [String: Any] = [
                        "pigeon_id": pigeonId,
                        "nest_id": nestId,
                        "scope": "pigeon",
                        "amount": 0,
                        "reason": "checkpoint_chest",
                        "check_in_id": checkInId,
                        "created_at": now
                    ]
                    switch reward {
                    case .coins(let amount):
                        transaction.updateData([
                            "coin_balance": FieldValue.increment(Int64(amount))
                        ], forDocument: pigeonRef)
                        ledger["amount"] = amount
                        ledger["reward_type"] = "coins"
                    case .cosmetic(let cosmetic):
                        transaction.updateData([
                            "unlocked_cosmetics": FieldValue.arrayUnion([cosmetic])
                        ], forDocument: pigeonRef)
                        ledger["reward_type"] = "cosmetic"
                        ledger["reward_value"] = cosmetic
                    case .streakShield:
                        transaction.updateData([
                            "streak_shields": FieldValue.increment(Int64(1))
                        ], forDocument: pigeonRef)
                        ledger["reward_type"] = "streak_shield"
                    }
                    transaction.setData(ledger, forDocument: eventRef)
                    return true
                } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }
            }
            guard let awarded = result as? Bool else {
                errorMessage = "The checkpoint chest reward couldn't be confirmed."
                return false
            }
            return awarded
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func purchaseShopItem(_ itemId: String, pigeonId: String, nestId: String) async -> Bool {
        errorMessage = nil
        let pigeonItems: [String: Int] = ["pigeon_aura": 60, "pigeon_crown": 100, "streak_shield": 40]
        let nestItems: [String: Int] = ["nest_banner": 80]
        let isNestItem = nestItems[itemId] != nil
        guard let price = (isNestItem ? nestItems[itemId] : pigeonItems[itemId]) else {
            errorMessage = "That shop item is unavailable."
            return false
        }
        let balanceRef = isNestItem ? db.collection("nests").document(nestId) : db.collection("pigeons").document(pigeonId)
        let pigeonRef = db.collection("pigeons").document(pigeonId)
        let transactionRef = db.collection("coin_transactions").document("purchase_\(UUID().uuidString)")
        let purchasedAt = Date()
        do {
            let result = try await runTransaction { transaction, errorPointer in
                do {
                    let document = try transaction.getDocument(balanceRef)
                    let profile = try transaction.getDocument(pigeonRef)
                    let priorPurchase = try transaction.getDocument(transactionRef)
                    guard document.exists, profile.exists else {
                        throw NSError(domain: "FirebaseService", code: 404, userInfo: [
                            NSLocalizedDescriptionKey: "Your profile or nest could not be found."
                        ])
                    }
                    let owned = document.data()?["unlocked_cosmetics"] as? [String] ?? []
                    if itemId != "streak_shield" && owned.contains(itemId) { return false }
                    let balance = document.data()?["coin_balance"] as? Int ?? 0
                    guard balance >= price else {
                        throw NSError(domain: "FirebaseService", code: 402, userInfo: [
                            NSLocalizedDescriptionKey: "You need \(price - balance) more coins for this item."
                        ])
                    }
                    guard !priorPurchase.exists else {
                        throw NSError(domain: "FirebaseService", code: 409, userInfo: [
                            NSLocalizedDescriptionKey: "This purchase was already recorded."
                        ])
                    }

                    var fields: [String: Any] = [
                        "coin_balance": FieldValue.increment(Int64(-price)),
                        "updated_at": purchasedAt
                    ]
                    if itemId == "streak_shield" {
                        transaction.updateData([
                            "coin_balance": FieldValue.increment(Int64(-price)),
                            "streak_shields": FieldValue.increment(Int64(1)),
                            "last_active_at": purchasedAt
                        ], forDocument: balanceRef)
                    } else {
                        fields["unlocked_cosmetics"] = FieldValue.arrayUnion([itemId])
                        transaction.updateData(fields, forDocument: balanceRef)
                    }
                    transaction.setData([
                        "pigeon_id": pigeonId,
                        "nest_id": nestId,
                        "scope": isNestItem ? "nest" : "pigeon",
                        "amount": -price,
                        "reason": "shop_purchase",
                        "item_id": itemId,
                        "created_at": purchasedAt
                    ], forDocument: transactionRef)
                    return true
                } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }
            }
            guard let purchased = result as? Bool else {
                errorMessage = "The shop purchase couldn't be confirmed."
                return false
            }
            if !purchased {
                errorMessage = "You already own that item."
                return false
            }
            await fetchNest(nestId: nestId)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func useStreakShield(pigeonId: String, taskId: String, date: String) async -> Bool {
        errorMessage = nil
        let pigeonRef = db.collection("pigeons").document(pigeonId)
        let shieldKey = "\(taskId)_\(date)"
        let eventRef = db.collection("coin_transactions").document("shield_use_\(pigeonId)_\(shieldKey)")
        let completionId = "\(taskId)_\(pigeonId)_\(date)"
        let completionRef = db.collection("task_completions").document(completionId)
        do {
            let result = try await runTransaction { transaction, errorPointer in
                do {
                    let profileSnapshot = try transaction.getDocument(pigeonRef)
                    let event = try transaction.getDocument(eventRef)
                    let completion = try transaction.getDocument(completionRef)
                    let profile = try profileSnapshot.data(as: Pigeon.self)
                    guard profile.streakShields > 0 else {
                        throw NSError(domain: "FirebaseService", code: 402, userInfo: [
                            NSLocalizedDescriptionKey: "You don't have a streak shield available."
                        ])
                    }
                    guard !profile.shieldedDates.contains(shieldKey), !event.exists else { return false }
                    transaction.updateData([
                        "streak_shields": FieldValue.increment(Int64(-1)),
                        "shielded_dates": FieldValue.arrayUnion([shieldKey])
                    ], forDocument: pigeonRef)
                    // A non-completing marker lets nest members honor shields without reading private profiles.
                    transaction.setData([
                        "id": completionId,
                        "task_id": taskId,
                        "pigeon_id": pigeonId,
                        "date": date,
                        "is_complete": completion.data()?["is_complete"] as? Bool ?? false,
                        "shield_protected": true,
                        "created_at": completion.data()?["created_at"] ?? Date(),
                        "updated_at": completion.data()?["updated_at"] ?? Date()
                    ], forDocument: completionRef, merge: true)
                    transaction.setData([
                        "pigeon_id": pigeonId,
                        "nest_id": profile.nestId ?? "",
                        "scope": "pigeon",
                        "amount": 0,
                        "reason": "streak_shield_used",
                        "item_id": "streak_shield",
                        "shielded_date": date,
                        "task_id": taskId,
                        "created_at": Date()
                    ], forDocument: eventRef)
                    return true
                } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }
            }
            guard let used = result as? Bool else {
                errorMessage = "The streak shield use couldn't be confirmed."
                return false
            }
            if !used {
                errorMessage = "A streak shield has already been used for this task and date."
                return false
            }
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func claimDeserving(task: Task, checkpoint: Checkpoint, pigeonId: String) async -> Bool {
        errorMessage = nil
        guard let completions = await fetchCompletions(taskId: task.id, pigeonId: pigeonId) else {
            errorMessage = errorMessage ?? "Couldn't load check-ins to verify this checkpoint."
            return false
        }
        guard completions.filter(\.isComplete).count >= checkpoint.dayThreshold else {
            errorMessage = "Complete \(checkpoint.dayThreshold) check-ins to claim this deserving."
            return false
        }
        let claimId = "\(task.id)_\(pigeonId)_\(checkpoint.id)"
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd"
        let claim = ClaimedDeserving(
            id: claimId,
            taskId: task.id,
            deserving: checkpoint.deserving,
            pigeonId: pigeonId,
            dateClaimedString: formatter.string(from: Date()),
            claimedAt: Date(),
            taskType: task.taskType
        )
        let ref = db.collection("claimed_deservings").document(claimId)
        do {
            let existing = try await ref.getDocument()
            guard !existing.exists else {
                errorMessage = "This deserving has already been claimed."
                return false
            }
            try await ref.setData(from: claim)
            return true
        } catch {
            errorMessage = error.localizedDescription
            return false
        }
    }

    func unlockAchievement(_ type: Achievement.AchievementType, nestId: String, pigeonId: String) async {
        errorMessage = nil
        let pigeonRef = db.collection("pigeons").document(pigeonId)
        let unlockedAt = Date()
        do {
            try await runTransaction { transaction, errorPointer in
                do {
                    let snapshot = try transaction.getDocument(pigeonRef)
                    let pigeon = try snapshot.data(as: Pigeon.self)
                    let achievementId = "\(pigeonId)_\(type.rawValue)"
                    guard !pigeon.achievements.contains(where: { $0.id == achievementId }) else { return nil }
                    let achievement = Achievement(
                        id: achievementId,
                        nestId: nestId,
                        pigeonId: pigeonId,
                        type: type,
                        title: Self.achievementTitle(type),
                        description: Self.achievementDescription(type),
                        unlockedAt: unlockedAt
                    )
                    let encoded = try Firestore.Encoder().encode(achievement)
                    transaction.updateData([
                        "achievements": FieldValue.arrayUnion([encoded])
                    ], forDocument: pigeonRef)
                    return nil
                } catch {
                    errorPointer?.pointee = error as NSError
                    return nil
                }
            }
        } catch {
            errorMessage = error.localizedDescription
        }
    }

    private static func achievementTitle(_ type: Achievement.AchievementType) -> String {
        switch type {
        case .firstCheckIn: return "First Flight"
        case .firstSharedCompletion: return "In Sync"
        case .sevenDayStreak: return "Seven-Day Momentum"
        case .firstCheckpoint: return "First Milestone"
        default: return "Milestone"
        }
    }

    private static func achievementDescription(_ type: Achievement.AchievementType) -> String {
        switch type {
        case .firstCheckIn: return "Completed your first task check-in."
        case .firstSharedCompletion: return "Completed a shared task with your nest."
        case .sevenDayStreak: return "Kept a task streak alive for seven scheduled days."
        case .firstCheckpoint: return "Reached your first task checkpoint."
        default: return "Unlocked a productivity milestone."
        }
    }

    private static func transactionVersion(from value: Any?) -> String? {
        if let timestamp = value as? Timestamp {
            let milliseconds = Int64(timestamp.seconds) * 1_000 + Int64(timestamp.nanoseconds / 1_000_000)
            return String(milliseconds)
        }
        if let date = value as? Date {
            return String(Int64((date.timeIntervalSince1970 * 1_000).rounded(.down)))
        }
        return nil
    }

    private func runTransaction(
        _ updateBlock: @escaping (Transaction, NSErrorPointer) -> Any?
    ) async throws -> Any? {
        try await withCheckedThrowingContinuation { continuation in
            db.runTransaction(updateBlock) { result, error in
                if let error {
                    continuation.resume(throwing: error)
                } else {
                    continuation.resume(returning: result)
                }
            }
        }
    }
    
    func fetchClaimedDeservings(pigeonId: String) async -> [ClaimedDeserving]? {
        do {
            let snapshot = try await db.collection("claimed_deservings")
                .whereField("pigeon_id", isEqualTo: pigeonId)
                .getDocuments()
            return snapshot.documents.compactMap { try? $0.data(as: ClaimedDeserving.self) }
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }
    
    func fetchCompletions(taskId: String, pigeonId: String) async -> [TaskCompletion]? {
        do {
            let querySnapshot = try await db.collection("task_completions")
                .whereField("task_id", isEqualTo: taskId)
                .whereField("pigeon_id", isEqualTo: pigeonId)
                .getDocuments()
            
            return try querySnapshot.documents.map { try $0.data(as: TaskCompletion.self) }
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
    }

    @MainActor
    func observeCompletions(taskId: String, onChange: @escaping @MainActor (Result<[TaskCompletion], Error>) -> Void) -> () -> Void {
        let listener = db.collection("task_completions")
            .whereField("task_id", isEqualTo: taskId)
            .addSnapshotListener(includeMetadataChanges: true) { snapshot, error in
                let result: Result<[TaskCompletion], Error>
                if let error {
                    result = .failure(error)
                } else if snapshot?.metadata.isFromCache == true {
                    result = .failure(NSError(domain: "FirebaseService", code: 503, userInfo: [
                        NSLocalizedDescriptionKey: "Connect to verify reward activity. Cached history is not counted as missed days."
                    ]))
                } else if let snapshot {
                    result = Result { try snapshot.documents.map { try $0.data(as: TaskCompletion.self) } }
                } else {
                    result = .failure(NSError(domain: "FirebaseService", code: 500, userInfo: [
                        NSLocalizedDescriptionKey: "Check-in history was unavailable."
                    ]))
                }
                _Concurrency.Task { @MainActor in onChange(result) }
            }
        return { listener.remove() }
    }
    
    // MARK: - Helper Functions
    
    private func generateInviteCode() -> String {
        let characters = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789"
        return String((0..<6).map { _ in characters.randomElement()! })
    }
}
