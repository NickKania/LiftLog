import Foundation
import CryptoKit

extension WorkoutStore {
    var watchWorkoutState: WatchWorkoutState {
        WatchWorkoutState(templates: templates.map { template in
            WatchTemplateSummary(id: template.id, name: template.name,
                                 exerciseCount: template.exercises.count,
                                 setCount: template.exercises.reduce(0) { $0 + $1.sets.count })
        }, active: activeWorkout.map { workout in
            let changedPlan = workoutTemplateFinishProposal(for: workout.id, requiringCompletedSets: false)
            let finishProposal = workout.exercises.contains { $0.sets.contains(where: \.isCompleted) } ? changedPlan : nil
            return WatchActiveWorkout(id: workout.id, name: workout.name, startedAt: workout.startedAt,
                               restSeconds: workout.restSeconds, restEndsAt: workout.restTimer?.endsAt,
                               restTimerID: workout.restTimer?.id, exercises: workout.exercises.map { exercise in
                WatchExerciseState(id: exercise.id, name: exercise.exercise.name, supersetID: exercise.supersetID,
                                   sets: exercise.sets.map { set in
                    WatchSetState(id: set.id, weight: set.weight, reps: set.reps,
                                  targetWeight: set.targetWeight, targetReps: set.targetReps,
                                  isCompleted: set.isCompleted)
                }, restSeconds: exercise.restSeconds)
            }, restDurationSeconds: workout.restTimer.map { workout.restDuration(for: $0) },
               hasTemplateChanges: finishProposal != nil,
               canSaveTemplateVersion: templates.contains { template in
                   template.id == workout.templateID && template.versions.contains { $0.id == workout.templateVersionID }
               },
               hasTemplatePrescriptionChanges: changedPlan != nil,
               templateVersionReview: finishProposal.flatMap(Self.watchTemplateVersionReview))
        }, unitRaw: (activeWorkout?.unit ?? unit).rawValue, revision: revision)
    }

    /// All writes use the same validation, rest derivation and atomic commit as phone edits.
    @discardableResult
    func applyWatchAction(_ action: WatchAction, now: Date = Date()) -> Bool {
        switch action {
        case .startTemplate(let id):
            guard activeWorkout == nil, let template = templates.first(where: { $0.id == id }) else { return false }
            return startWorkout(template: template)
        case .startEmpty:
            guard activeWorkout == nil else { return false }
            return startWorkout(template: nil)
        case .completeSet(let setID, let weight, let reps, let completedAt, let restTimerID, let valuesEdited):
            guard completedAt.timeIntervalSinceReferenceDate.isFinite, now.timeIntervalSinceReferenceDate.isFinite,
                  var workout = activeWorkout,
                  let exerciseIndex = workout.exercises.firstIndex(where: { $0.sets.contains { $0.id == setID } }),
                  let setIndex = workout.exercises[exerciseIndex].sets.firstIndex(where: { $0.id == setID }),
                  !workout.exercises[exerciseIndex].sets[setIndex].isCompleted else { return false }
            // Phone numeric edits apply to every incomplete set in this entry, even earlier
            // ones completed out of order. Completed results and original targets stay fixed.
            let selected = workout.exercises[exerciseIndex].sets[setIndex]
            if valuesEdited ?? (selected.weight != weight || selected.reps != reps) {
                workout.exercises[exerciseIndex].updateSetValues(weight: weight, reps: reps)
            }
            workout.exercises[exerciseIndex].sets[setIndex].isCompleted = true
            return updateActiveWorkout(workout, now: min(completedAt, now), newRestTimerID: restTimerID)
        case .uncompleteSet(let setID):
            guard var workout = activeWorkout,
                  let exerciseIndex = workout.exercises.firstIndex(where: { $0.sets.contains { $0.id == setID } }),
                  let setIndex = workout.exercises[exerciseIndex].sets.firstIndex(where: { $0.id == setID }),
                  workout.exercises[exerciseIndex].sets[setIndex].isCompleted else { return false }
            workout.exercises[exerciseIndex].sets[setIndex].isCompleted = false
            return updateActiveWorkout(workout)
        case .skipRest(let workoutID, let restTimerID):
            guard activeWorkout?.id == workoutID, activeWorkout?.restTimer?.id == restTimerID else { return false }
            return skipRest()
        case .extendRest(let workoutID, let restTimerID, let seconds, let requestedAt, let resultingRestTimerID):
            guard requestedAt.timeIntervalSinceReferenceDate.isFinite, now.timeIntervalSinceReferenceDate.isFinite,
                  activeWorkout?.id == workoutID, activeWorkout?.restTimer?.id == restTimerID else { return false }
            return extendRest(by: seconds, now: min(requestedAt, now), resultingRestTimerID: resultingRestTimerID)
        case .finish(let workoutID):
            guard activeWorkout?.id == workoutID else { return false }
            return finishWorkout()
        case .finishIfUnchanged(let workoutID):
            return finishWorkoutIfNoVersionOffered(workoutID: workoutID, now: now)
        case .finishWithTemplateVersion(let workoutID, let reviewedPrescription):
            guard activeWorkout?.id == workoutID,
                  let proposal = workoutTemplateFinishProposal(for: workoutID),
                  Self.watchTemplateVersionReview(proposal) == reviewedPrescription else { return false }
            return finishWorkout(now: now, savingTemplateVersion: proposal)
        case .discard(let workoutID):
            guard activeWorkout?.id == workoutID else { return false }
            return discardWorkout()
        }
    }
}

private struct WatchVersionReview: Encodable {
    struct Entry: Encodable {
        struct SetValues: Encodable {
            let id: UUID
            let weight: Double
            let reps: Int
        }
        let id: UUID
        let exerciseID: UUID
        let templateExerciseID: UUID?
        let supersetID: UUID?
        let restSeconds: Int?
        let sets: [SetValues]
    }
    let workoutID: UUID
    let sourceVersionID: UUID?
    let workoutUnit: WeightUnit
    let templateUnit: WeightUnit
    let restSeconds: Int
    let templateID: UUID
    let currentTemplateVersionID: UUID?
    let templateRestSeconds: Int
    let templateEntries: [Entry]
    let entries: [Entry]
}

extension WorkoutStore {
    /// Stable across rest/completion updates and process lifetimes, but bound to
    /// the reviewed actual prescription and the source template being updated.
    func watchTemplateVersionReview(for workoutID: UUID) -> Data? {
        workoutTemplateFinishProposal(for: workoutID).flatMap(Self.watchTemplateVersionReview)
    }

    private static func watchTemplateVersionReview(_ proposal: WorkoutTemplateFinishProposal) -> Data? {
        let workout = proposal.workout
        let review = WatchVersionReview(workoutID: workout.id, sourceVersionID: workout.templateVersionID,
            workoutUnit: workout.unit, templateUnit: proposal.unit, restSeconds: workout.restSeconds,
            templateID: proposal.template.id, currentTemplateVersionID: proposal.template.currentVersion?.id,
            templateRestSeconds: proposal.template.restSeconds,
            templateEntries: proposal.template.exercises.map { entry in
                .init(id: entry.id, exerciseID: entry.exercise.id, templateExerciseID: nil,
                      supersetID: entry.supersetID, restSeconds: entry.restSeconds,
                      sets: entry.sets.map { .init(id: $0.id, weight: $0.weight, reps: $0.targetReps) })
            }, entries: workout.exercises.map { entry in
                .init(id: entry.id, exerciseID: entry.exercise.id, templateExerciseID: entry.templateExerciseID,
                      supersetID: entry.supersetID, restSeconds: entry.restSeconds,
                      sets: entry.sets.map { .init(id: $0.id, weight: $0.weight, reps: $0.reps) })
            })
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(review) else { return nil }
        return Data(SHA256.hash(data: data))
    }
}
