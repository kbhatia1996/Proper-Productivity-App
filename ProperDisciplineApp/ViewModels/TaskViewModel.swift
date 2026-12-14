import SwiftUI

@MainActor
class TaskViewModel: ObservableObject {
    @Published var tasks: [Task] = []
    @Published var isLoading = false
    @Published var errorMessage = ""
    @Published private(set) var personalCosmeticActivity: CosmeticActivity = .unknown
    @Published private(set) var nestCosmeticActivity: CosmeticActivity = .unknown
    @Published private(set) var cosmeticActivityError: String?
    
    @Published var taskName = ""
    @Published var taskDescription = ""
    @Published var taskType: Task.TaskType = .personal
    @Published var taskFrequency: Task.Frequency = .daily
    @Published var checkpointThresholds: [Int] = [4, 8, 16]
    
    private let firebaseService = FirebaseService.shared
    private var completionHistory: [String: [TaskCompletion]] = [:]
    private var completionErrors: [String: String] = [:]
    private var historyCancellations: [() -> Void] = []
    private var historyGeneration = UUID()
    private var hasLoadedTasks = false

    deinit {
        historyCancellations.forEach { $0() }
    }
    
    func fetchTasks(nestId: String) async {
        isLoading = true
        let pigeonId = firebaseService.currentPigeon?.id
        let fetchedTasks = await firebaseService.fetchTasks(nestId: nestId)
        guard firebaseService.currentPigeon?.id == pigeonId,
              firebaseService.currentNest?.id == nestId else {
            isLoading = false
            return
        }
        if let fetchedTasks {
            self.tasks = fetchedTasks
            hasLoadedTasks = true
            observeCosmeticActivity()
        } else {
            historyGeneration = UUID()
            historyCancellations.forEach { $0() }
            historyCancellations = []
            hasLoadedTasks = false
            updateCosmeticActivity()
            cosmeticActivityError = firebaseService.errorMessage ?? "Goals couldn't be loaded to check reward activity."
        }
        isLoading = false
    }

    private func observeCosmeticActivity() {
        historyCancellations.forEach { $0() }
        historyCancellations = []
        historyGeneration = UUID()
        let generation = historyGeneration
        let pigeonId = firebaseService.currentPigeon?.id
        let nestId = firebaseService.currentNest?.id
        completionHistory = [:]
        completionErrors = [:]
        cosmeticActivityError = nil
        updateCosmeticActivity()
        for task in tasks where task.taskType == .shared || task.createdBy == pigeonId {
            let cancel = firebaseService.observeCompletions(taskId: task.id) { [weak self] result in
                guard let self, self.historyGeneration == generation,
                      self.firebaseService.currentPigeon?.id == pigeonId,
                      self.firebaseService.currentNest?.id == nestId else { return }
                switch result {
                case .success(let records):
                    self.completionHistory[task.id] = records
                    self.completionErrors[task.id] = nil
                case .failure(let error):
                    self.completionHistory[task.id] = nil
                    self.completionErrors[task.id] = "Couldn't check reward activity for \(task.name): \(error.localizedDescription)"
                }
                self.cosmeticActivityError = self.completionErrors.values.sorted().first
                self.updateCosmeticActivity()
            }
            historyCancellations.append(cancel)
        }
    }

    func updateCosmeticActivity(now: Date = Date()) {
        guard hasLoadedTasks, let pigeon = firebaseService.currentPigeon,
              let nest = firebaseService.currentNest else {
            personalCosmeticActivity = .unknown
            nestCosmeticActivity = .unknown
            return
        }
        personalCosmeticActivity = MotivationSystem.cosmeticActivity(
            tasks: tasks, completions: completionHistory, pigeonId: pigeon.id, memberIds: nest.pigeons,
            shieldedDates: Set(pigeon.shieldedDates), shared: false, through: now, calendar: .current
        )
        nestCosmeticActivity = MotivationSystem.cosmeticActivity(
            tasks: tasks, completions: completionHistory, pigeonId: pigeon.id, memberIds: nest.pigeons,
            shieldedDates: Set(pigeon.shieldedDates), shared: true, through: now, calendar: .current
        )
    }
    
    func createTask(nestId: String, deserving: [(title: String, description: String)]) async {
        guard !taskName.isEmpty else {
            errorMessage = "Task name is required"
            return
        }
        
        var checkpoints: [Checkpoint] = []
        for (index, threshold) in checkpointThresholds.enumerated() {
            let checkpointId = UUID().uuidString
            let deserv = Deserving(
                id: UUID().uuidString,
                taskId: "", // Will be set by backend
                checkpointOrder: index + 1,
                title: deserving[safe: index]?.title ?? "Reward",
                description: deserving[safe: index]?.description ?? "",
                createdBy: firebaseService.currentPigeon?.id ?? "",
                createdAt: Date()
            )
            checkpoints.append(Checkpoint(
                id: checkpointId,
                taskId: "",
                order: index + 1,
                dayThreshold: threshold,
                deserving: deserv
            ))
        }
        
        let task = await firebaseService.createTask(
            nestId: nestId,
            name: taskName,
            description: taskDescription,
            type: taskType,
            frequency: taskFrequency,
            checkpoints: checkpoints
        )
        
        if task != nil {
            await fetchTasks(nestId: nestId)
            resetForm()
        } else {
            errorMessage = firebaseService.errorMessage ?? "Failed to create task"
        }
    }
    
    func markTaskComplete(taskId: String, pigeonId: String, date: String) async {
        let saved = await firebaseService.markTaskComplete(taskId: taskId, pigeonId: pigeonId, date: date, isComplete: true)
        if !saved || firebaseService.errorMessage != nil {
            errorMessage = firebaseService.errorMessage ?? "Failed to save task check-in"
        }
    }
    
    private func resetForm() {
        taskName = ""
        taskDescription = ""
        taskType = .personal
        taskFrequency = .daily
        checkpointThresholds = [4, 8, 16]
    }
}

extension Array {
    subscript(safe index: Int) -> Element? {
        return indices.contains(index) ? self[index] : nil
    }
}
