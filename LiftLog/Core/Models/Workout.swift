import Foundation

struct WorkoutSession: Codable, Equatable, Identifiable {
    var id: UUID
    var templateID: UUID?
    var templateVersionID: UUID?
    var templateVersionNumber: Int?
    var name: String
    var startedAt: Date
    var finishedAt: Date?
    var unit: WeightUnit
    var exercises: [WorkoutExercise]
    var restSeconds: Int
    var restTimer: WorkoutRestTimer?
    var importSourceKey: String?
    var notes: String?
    /// Completed workout-only coaching; Health-assisted responses are never archived.
    var summary: String?

    init(id: UUID = UUID(), templateID: UUID? = nil, templateVersionID: UUID? = nil, templateVersionNumber: Int? = nil, name: String = "Workout", startedAt: Date = Date(), finishedAt: Date? = nil, unit: WeightUnit = .lb, importSourceKey: String? = nil, exercises: [WorkoutExercise] = [], restSeconds: Int = 120, restTimer: WorkoutRestTimer? = nil, notes: String? = nil, summary: String? = nil) {
        self.id = id
        self.templateID = templateID
        self.templateVersionID = templateVersionID
        self.templateVersionNumber = templateVersionNumber
        self.name = name
        self.startedAt = startedAt
        self.finishedAt = finishedAt
        self.unit = unit
        self.exercises = exercises
        self.importSourceKey = importSourceKey
        self.restSeconds = restSeconds
        self.restTimer = restTimer
        self.notes = notes
        self.summary = summary
    }

    /// Generated coaching is presentation data, never evidence for a later inference.
    var inferenceSnapshot: WorkoutSession {
        var snapshot = self
        snapshot.summary = nil
        return snapshot
    }

    private enum CodingKeys: String, CodingKey {
        case id, templateID, templateVersionID, templateVersionNumber, name, startedAt, finishedAt, unit, exercises, importSourceKey, restSeconds, restTimer, notes, summary
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        templateID = try values.decodeIfPresent(UUID.self, forKey: .templateID)
        templateVersionID = try values.decodeIfPresent(UUID.self, forKey: .templateVersionID)
        templateVersionNumber = try values.decodeIfPresent(Int.self, forKey: .templateVersionNumber)
        name = try values.decode(String.self, forKey: .name)
        startedAt = try values.decode(Date.self, forKey: .startedAt)
        finishedAt = try values.decodeIfPresent(Date.self, forKey: .finishedAt)
        unit = try values.decode(WeightUnit.self, forKey: .unit)
        exercises = try values.decode([WorkoutExercise].self, forKey: .exercises)
        importSourceKey = try values.decodeIfPresent(String.self, forKey: .importSourceKey)
        restSeconds = try values.decodeIfPresent(Int.self, forKey: .restSeconds) ?? 120
        notes = try values.decodeIfPresent(String.self, forKey: .notes)
        summary = try values.decodeIfPresent(String.self, forKey: .summary)
        restTimer = try values.decodeIfPresent(WorkoutRestTimer.self, forKey: .restTimer)
    }

}

struct WorkoutExercise: Codable, Equatable, SupersetExercise {
    var id: UUID
    var exercise: Exercise
    var sets: [WorkoutSet]
    var supersetID: UUID?
    /// Nil inherits the workout default; zero explicitly disables rest.
    var restSeconds: Int?
    /// Stable source entry identity, including repeated occurrences of a catalog exercise.
    var templateExerciseID: UUID?
    var notes: String?

    init(id: UUID = UUID(), exercise: Exercise, sets: [WorkoutSet] = [WorkoutSet()], supersetID: UUID? = nil, templateExerciseID: UUID? = nil, notes: String? = nil, restSeconds: Int? = nil) {
        self.id = id
        self.exercise = exercise
        self.sets = sets
        self.supersetID = supersetID
        self.restSeconds = restSeconds
        self.templateExerciseID = templateExerciseID
        self.notes = notes
    }

    /// Numeric edits apply only to remaining sets, preserving completed results.
    mutating func updateSetValues(weight: Double, reps: Int) {
        for index in sets.indices where !sets[index].isCompleted {
            sets[index].weight = weight
            sets[index].reps = reps
        }
    }
}

struct WorkoutSet: Codable, Equatable, Identifiable {
    var id: UUID
    var weight: Double
    var reps: Int
    var targetReps: Int?
    var targetWeight: Double?
    /// Immutable source set identity; absent in legacy and session-only sets.
    var templateSetID: UUID?
    var isCompleted: Bool

    var startedAt: Date?
    var completedAt: Date?
    var isMarkedForHeartRate: Bool

    init(id: UUID = UUID(), weight: Double = 0, reps: Int = 8, targetReps: Int? = nil,
         targetWeight: Double? = nil, templateSetID: UUID? = nil, isCompleted: Bool = false, startedAt: Date? = nil,
         completedAt: Date? = nil, isMarkedForHeartRate: Bool = false) {
        self.id = id
        self.weight = weight
        self.reps = reps
        self.targetReps = targetReps
        self.targetWeight = targetWeight
        self.templateSetID = templateSetID
        self.isCompleted = isCompleted
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.isMarkedForHeartRate = isMarkedForHeartRate
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        weight = try values.decode(Double.self, forKey: .weight)
        reps = try values.decode(Int.self, forKey: .reps)
        targetReps = try values.decodeIfPresent(Int.self, forKey: .targetReps)
        targetWeight = try values.decodeIfPresent(Double.self, forKey: .targetWeight)
        templateSetID = try values.decodeIfPresent(UUID.self, forKey: .templateSetID)
        isCompleted = try values.decode(Bool.self, forKey: .isCompleted)
        startedAt = try values.decodeIfPresent(Date.self, forKey: .startedAt)
        completedAt = try values.decodeIfPresent(Date.self, forKey: .completedAt)
        isMarkedForHeartRate = try values.decodeIfPresent(Bool.self, forKey: .isMarkedForHeartRate) ?? false
    }
}
