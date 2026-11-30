import Foundation

/// A finish choice binds to the exact session, template, and unit the user reviewed.
/// The session's original version attribution remains unchanged in history.
struct WorkoutTemplateFinishProposal: Equatable {
    let workout: WorkoutSession
    let template: WorkoutTemplate
    let unit: WeightUnit

    fileprivate init(workout: WorkoutSession, template: WorkoutTemplate, unit: WeightUnit) {
        self.workout = workout
        self.template = template
        self.unit = unit
    }

    var templateName: String { template.name }
    var nextVersionNumber: Int { (template.currentVersion?.number ?? 0) + 1 }

    /// Include remaining sets: simply finishing early is not a prescription edit.
    var draft: WorkoutTemplate {
        .draft(from: workout, replacing: template, unit: unit, includingIncompleteSets: true)
    }
}

extension WorkoutStore {
    /// Compare against the selected historical prescription, not a newer default.
    /// Completion flags, notes, timing, and workout renames do not version a plan.
    func workoutTemplateFinishProposal(for workoutID: UUID, requiringCompletedSets: Bool = true) -> WorkoutTemplateFinishProposal? {
        guard let workout = activeWorkout, workout.id == workoutID,
              (!requiringCompletedSets || workout.exercises.contains(where: { $0.sets.contains(where: \.isCompleted) })),
              let template = templates.first(where: { $0.id == workout.templateID }),
              let source = template.versions.first(where: { $0.id == workout.templateVersionID }) else { return nil }
        let proposal = WorkoutTemplateFinishProposal(workout: workout, template: template, unit: unit)
        let draft = proposal.draft
        guard draft.restSeconds != source.restSeconds ||
                !Self.samePrescription(draft.exercises, source.exercises(in: unit)) else { return nil }
        // An independent edit or in-workout reorder may already have saved this plan.
        guard draft.restSeconds != template.restSeconds ||
                !Self.samePrescription(draft.exercises, template.exercises) else { return nil }
        return proposal
    }
}
