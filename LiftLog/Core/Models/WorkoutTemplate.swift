import Foundation

struct WorkoutTemplate: Codable, Equatable, Identifiable {
    var id: UUID
    var name: String
    var exercises: [TemplateExercise]
    var restSeconds: Int
    var versions: [WorkoutTemplateVersion]
    var currentVersion: WorkoutTemplateVersion? { versions.last }

    init(id: UUID = UUID(), name: String = "", exercises: [TemplateExercise] = [], restSeconds: Int = 120, versions: [WorkoutTemplateVersion] = []) {
        self.id = id
        self.name = name
        self.exercises = exercises
        self.restSeconds = restSeconds
        self.versions = versions
    }

    private enum CodingKeys: String, CodingKey { case id, name, exercises, restSeconds, versions }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        name = try values.decode(String.self, forKey: .name)
        exercises = try values.decode([TemplateExercise].self, forKey: .exercises)
        restSeconds = try values.decodeIfPresent(Int.self, forKey: .restSeconds) ?? 120
        versions = try values.decodeIfPresent([WorkoutTemplateVersion].self, forKey: .versions) ?? []
    }
}

/// A saved prescription. Its loads always retain the unit used when it was saved.
struct WorkoutTemplateVersion: Codable, Equatable, Identifiable {
    let id: UUID
    let number: Int
    let createdAt: Date
    let name: String
    let exercises: [TemplateExercise]
    let restSeconds: Int
    let unit: WeightUnit

    init(id: UUID = UUID(), number: Int, createdAt: Date = Date(), name: String, exercises: [TemplateExercise], unit: WeightUnit, restSeconds: Int = 120) {
        self.id = id
        self.number = number
        self.createdAt = createdAt
        self.name = name
        self.exercises = exercises
        self.restSeconds = restSeconds
        self.unit = unit
    }

    private enum CodingKeys: String, CodingKey { case id, number, createdAt, name, exercises, unit, restSeconds }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        number = try values.decode(Int.self, forKey: .number)
        createdAt = try values.decode(Date.self, forKey: .createdAt)
        name = try values.decode(String.self, forKey: .name)
        exercises = try values.decode([TemplateExercise].self, forKey: .exercises)
        unit = try values.decode(WeightUnit.self, forKey: .unit)
        restSeconds = try values.decodeIfPresent(Int.self, forKey: .restSeconds) ?? 120
    }

    func exercises(in unit: WeightUnit) -> [TemplateExercise] {
        guard unit != self.unit else { return exercises }
        let factor = unit == .kg ? 0.45359237 : 1 / 0.45359237
        return exercises.map { exercise in
            var converted = exercise
            for index in converted.sets.indices { converted.sets[index].weight *= factor }
            return converted
        }
    }
}

struct TemplateExercise: Codable, Equatable, SupersetExercise {
    var id: UUID
    var exercise: Exercise
    var sets: [TemplateSet]
    var supersetID: UUID?
    /// Nil inherits the workout default; zero explicitly disables rest.
    var restSeconds: Int?

    init(id: UUID = UUID(), exercise: Exercise, sets: [TemplateSet] = [TemplateSet()], supersetID: UUID? = nil, restSeconds: Int? = nil) {
        self.id = id
        self.exercise = exercise
        self.sets = sets
        self.supersetID = supersetID
        self.restSeconds = restSeconds
    }

    /// Applies the same weight and target reps to every set, preserving set IDs.
    mutating func updateSetValues(weight: Double, targetReps: Int) {
        for index in sets.indices {
            sets[index].weight = weight
            sets[index].targetReps = targetReps
        }
    }
}

struct TemplateSet: Codable, Equatable, Identifiable {
    var id: UUID
    var weight: Double
    var targetReps: Int

    init(id: UUID = UUID(), weight: Double = 0, targetReps: Int = 8) {
        self.id = id
        self.weight = weight
        self.targetReps = targetReps
    }

    // Older saved templates called the planned count "reps".
    private enum CodingKeys: String, CodingKey {
        case id, weight, targetReps, reps
    }

    init(from decoder: Decoder) throws {
        let values = try decoder.container(keyedBy: CodingKeys.self)
        id = try values.decode(UUID.self, forKey: .id)
        weight = try values.decode(Double.self, forKey: .weight)
        targetReps = try values.decodeIfPresent(Int.self, forKey: .targetReps)
            ?? values.decode(Int.self, forKey: .reps)
    }

    func encode(to encoder: Encoder) throws {
        var values = encoder.container(keyedBy: CodingKeys.self)
        try values.encode(id, forKey: .id)
        try values.encode(weight, forKey: .weight)
        try values.encode(targetReps, forKey: .targetReps)
    }
}

extension WorkoutTemplate {
    /// Builds an independent prescription from actual values, never the original targets.
    /// History uses completed sets; finish reviews can also include the remaining plan.
    static func draft(from workout: WorkoutSession, replacing template: WorkoutTemplate? = nil, unit: WeightUnit, includingIncompleteSets: Bool = false) -> WorkoutTemplate {
        var draft = template ?? WorkoutTemplate(name: workout.name)
        let factor = workout.unit == unit ? 1 : (unit == .kg ? 0.45359237 : 1 / 0.45359237)
        let sourceEntries = template?.versions.first { $0.id == workout.templateVersionID }?.exercises ?? template?.exercises
        var usedIDs: Set<UUID> = []
        draft.exercises = workout.exercises.compactMap { entry in
            let sets = includingIncompleteSets ? entry.sets : entry.sets.filter(\.isCompleted)
            guard !sets.isEmpty else { return nil }
            // Only explicit source links can identify repeated movements safely.
            let previous = sourceEntries?.first {
                workout.templateID == template?.id && $0.id == entry.templateExerciseID &&
                $0.exercise.id == entry.exercise.id && !usedIDs.contains($0.id)
            }
            let id = previous?.id ?? UUID()
            usedIDs.insert(id)
            let sourceSetCounts = Dictionary(grouping: sets.compactMap(\.templateSetID), by: { $0 }).mapValues(\.count)
            return TemplateExercise(id: id, exercise: entry.exercise,
                sets: sets.map { set in
                    let sourceID = set.templateSetID.flatMap { sourceID in
                        sourceSetCounts[sourceID] == 1 && previous?.sets.contains(where: { $0.id == sourceID }) == true ? sourceID : nil
                    }
                    return TemplateSet(id: sourceID ?? UUID(), weight: set.weight * factor, targetReps: set.reps)
                }, supersetID: entry.supersetID, restSeconds: entry.restSeconds)
        }
        SupersetGrouping.normalize(&draft.exercises)
        draft.restSeconds = workout.restSeconds
        return draft
    }
}
