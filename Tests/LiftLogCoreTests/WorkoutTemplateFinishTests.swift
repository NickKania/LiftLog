import Foundation
import XCTest
@testable import LiftLogCore

final class WorkoutTemplateFinishTests: XCTestCase {
    private func file() throws -> URL {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("FinishVersions-\(UUID())")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: folder) }
        return folder.appendingPathComponent("workouts.sqlite")
    }

    @MainActor
    private func setup(_ url: URL) throws -> (WorkoutStore, WorkoutTemplate) {
        let store = WorkoutStore(fileURL: url)
        let template = WorkoutTemplate(name: "Bench", exercises: [TemplateExercise(exercise: ExerciseCatalog.all[0], sets: [TemplateSet(weight: 100, targetReps: 8), TemplateSet(weight: 100, targetReps: 8)])])
        XCTAssertTrue(store.saveTemplate(template))
        let saved = try XCTUnwrap(store.templates.first { $0.id == template.id })
        XCTAssertTrue(store.startWorkout(template: saved))
        var workout = try XCTUnwrap(store.activeWorkout)
        workout.exercises[0].sets[0].isCompleted = true
        XCTAssertTrue(store.updateActiveWorkout(workout))
        return (store, saved)
    }

    @MainActor
    func testUnchangedPartialFinishAndMetadataDoNotOfferVersion() async throws {
        let (store, original) = try setup(file())
        var workout = try XCTUnwrap(store.activeWorkout)
        workout.name = "Renamed session"
        workout.notes = "Session notes"
        workout.exercises[0].notes = "Exercise notes"
        XCTAssertTrue(store.updateActiveWorkout(workout))
        XCTAssertNil(store.workoutTemplateFinishProposal(for: workout.id))
        XCTAssertTrue(store.finishWorkout())
        XCTAssertEqual(store.history[0].exercises[0].sets.count, 1)
        XCTAssertEqual(store.templates.first { $0.id == original.id }, original)
    }

    @MainActor
    func testActualValuesBecomeVersionAtomicallyAndRelaunchKeepsOriginalAttribution() async throws {
        let url = try file()
        let (store, original) = try setup(url)
        var workout = try XCTUnwrap(store.activeWorkout)
        workout.exercises[0].sets[0].weight = 110
        workout.exercises[0].sets[0].reps = 6
        workout.exercises[0].sets[1].weight = 105
        XCTAssertTrue(store.updateActiveWorkout(workout))
        let proposal = try XCTUnwrap(store.workoutTemplateFinishProposal(for: workout.id))
        XCTAssertTrue(store.finishWorkout(savingTemplateVersion: proposal))
        let reloaded = WorkoutStore(fileURL: url)
        let saved = try XCTUnwrap(reloaded.templates.first { $0.id == original.id })
        XCTAssertEqual(saved.versions.count, 2)
        XCTAssertEqual(saved.versions[0], original.currentVersion)
        XCTAssertEqual(saved.exercises[0].id, original.exercises[0].id)
        XCTAssertEqual(saved.exercises[0].sets.map(\.id), original.exercises[0].sets.map(\.id))
        XCTAssertEqual(saved.exercises[0].sets.map(\.weight), [110, 105])
        XCTAssertEqual(saved.exercises[0].sets.map(\.targetReps), [6, 8])
        XCTAssertEqual(reloaded.history[0].templateVersionID, original.currentVersion?.id)
        XCTAssertEqual(reloaded.history[0].exercises[0].sets.count, 1)
        XCTAssertEqual(reloaded.history[0].exercises[0].sets[0].targetWeight, 100)
        XCTAssertEqual(reloaded.history[0].exercises[0].sets[0].templateSetID, original.exercises[0].sets[0].id)
        let backup = url.deletingLastPathComponent().appendingPathComponent("linked-backup.sqlite")
        try WorkoutDatabase(url: url).backup(to: backup)
        XCTAssertEqual(try WorkoutDatabase(url: backup).load().history, reloaded.history)
        XCTAssertEqual(try JSONDecoder().decode(WorkoutSession.self, from: JSONEncoder().encode(reloaded.history[0])), reloaded.history[0])
        XCTAssertNil(reloaded.activeWorkout)
    }

    @MainActor
    func testUnchangedFinishRechecksEligibilityAfterAnotherDeviceEditsTheWorkout() throws {
        let (store, _) = try setup(file())
        var workout = try XCTUnwrap(store.activeWorkout)
        XCTAssertNil(store.workoutTemplateFinishProposal(for: workout.id))
        workout.exercises[0].sets[1].reps += 1
        XCTAssertTrue(store.updateActiveWorkout(workout))
        XCTAssertFalse(store.finishWorkoutIfNoVersionOffered(workoutID: workout.id))
        XCTAssertTrue(store.history.isEmpty)
        XCTAssertNotNil(store.workoutTemplateFinishProposal(for: workout.id))
    }

    @MainActor
    func testHistoricalSourceRetainsASetRemovedFromTheCurrentDefault() throws {
        let (store, source) = try setup(file())
        var latest = source
        latest.exercises[0].sets.removeLast()
        XCTAssertTrue(store.saveTemplate(latest))
        var workout = try XCTUnwrap(store.activeWorkout)
        workout.exercises[0].sets[0].reps += 1
        XCTAssertTrue(store.updateActiveWorkout(workout))
        let proposal = try XCTUnwrap(store.workoutTemplateFinishProposal(for: workout.id))
        XCTAssertTrue(store.finishWorkout(savingTemplateVersion: proposal))
        let result = try XCTUnwrap(store.templates.first { $0.id == source.id })
        XCTAssertEqual(result.versions.count, 3)
        XCTAssertEqual(result.exercises[0].sets.map(\.id), source.exercises[0].sets.map(\.id))
    }

    @MainActor
    func testDecliningLeavesTemplateUntouched() async throws {
        let (store, original) = try setup(file())
        var workout = try XCTUnwrap(store.activeWorkout)
        workout.exercises[0].sets.removeLast()
        XCTAssertTrue(store.updateActiveWorkout(workout))
        XCTAssertNotNil(store.workoutTemplateFinishProposal(for: workout.id))
        XCTAssertTrue(store.finishWorkout())
        XCTAssertEqual(store.templates.first { $0.id == original.id }, original)
    }

    @MainActor
    func testHistoricalBaselineAndUnitConversionDoNotManufactureChanges() async throws {
        let (store, original) = try setup(file())
        var changedTemplate = original
        changedTemplate.exercises[0].sets[0].weight = 120
        XCTAssertTrue(store.saveTemplate(changedTemplate))
        let workout = try XCTUnwrap(store.activeWorkout)
        XCTAssertNil(store.workoutTemplateFinishProposal(for: workout.id))
        XCTAssertTrue(store.setUnit(.kg))
        XCTAssertNil(store.workoutTemplateFinishProposal(for: workout.id))
        var changedWorkout = workout
        changedWorkout.exercises[0].sets[0].weight = 110
        XCTAssertTrue(store.updateActiveWorkout(changedWorkout))
        let proposal = try XCTUnwrap(store.workoutTemplateFinishProposal(for: workout.id))
        XCTAssertTrue(store.finishWorkout(savingTemplateVersion: proposal))
        let saved = try XCTUnwrap(store.templates.first { $0.id == original.id })
        XCTAssertEqual(saved.versions.count, 3)
        XCTAssertEqual(saved.currentVersion?.unit, .kg)
        XCTAssertEqual(saved.exercises[0].sets[0].weight, 110 * 0.45359237, accuracy: 1e-10)
    }

    @MainActor
    func testStaleSessionTemplateAndUnitChoicesRejectWithoutFinishing() async throws {
        for kind in 0..<3 {
            let (store, original) = try setup(file())
            var workout = try XCTUnwrap(store.activeWorkout)
            workout.exercises[0].sets[0].reps = 9
            XCTAssertTrue(store.updateActiveWorkout(workout))
            let proposal = try XCTUnwrap(store.workoutTemplateFinishProposal(for: workout.id))
            if kind == 0 {
                workout.notes = "Later edit"
                XCTAssertTrue(store.updateActiveWorkout(workout))
            } else if kind == 1 {
                var renamed = original
                renamed.name = "Later rename"
                XCTAssertTrue(store.saveTemplate(renamed))
            } else {
                XCTAssertTrue(store.setUnit(.kg))
            }
            let before = store.templates
            XCTAssertFalse(store.finishWorkout(savingTemplateVersion: proposal))
            XCTAssertNotNil(store.activeWorkout)
            XCTAssertTrue(store.history.isEmpty)
            XCTAssertEqual(store.templates, before)
        }
    }

    @MainActor
    func testDeletedSourceAndAlreadySavedPrescriptionDoNotOffer() async throws {
        let (store, original) = try setup(file())
        var workout = try XCTUnwrap(store.activeWorkout)
        workout.exercises[0].sets[0].weight = 120
        XCTAssertTrue(store.updateActiveWorkout(workout))
        var revised = original
        revised.exercises[0].sets[0].weight = 120
        XCTAssertTrue(store.saveTemplate(revised))
        XCTAssertNil(store.workoutTemplateFinishProposal(for: workout.id))
        XCTAssertTrue(store.deleteTemplate(id: original.id))
        XCTAssertNil(store.workoutTemplateFinishProposal(for: workout.id))
        XCTAssertTrue(store.finishWorkout())
    }

    @MainActor
    func testFailedWriteRollsBackHistoryAndTemplateAndCanRetry() async throws {
        let url = try file()
        let (store, original) = try setup(url)
        var workout = try XCTUnwrap(store.activeWorkout)
        XCTAssertTrue(store.updateRestSettings(workoutID: workout.id, restSeconds: 90))
        workout = try XCTUnwrap(store.activeWorkout)
        let proposal = try XCTUnwrap(store.workoutTemplateFinishProposal(for: workout.id))
        try FileManager.default.removeItem(at: url)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false)
        XCTAssertFalse(store.finishWorkout(savingTemplateVersion: proposal))
        XCTAssertEqual(store.activeWorkout, workout)
        XCTAssertTrue(store.history.isEmpty)
        XCTAssertEqual(store.templates.first { $0.id == original.id }, original)
        try FileManager.default.removeItem(at: url)
        XCTAssertTrue(store.finishWorkout(savingTemplateVersion: proposal))
        XCTAssertEqual(store.templates.first { $0.id == original.id }?.versions.count, 2)
    }
    @MainActor
    func testRemovingMiddleSetRetainsSurvivingSourceIdentitiesAcrossReload() async throws {
        let url = try file()
        let store = WorkoutStore(fileURL: url)
        let template = WorkoutTemplate(name: "Three", exercises: [TemplateExercise(exercise: ExerciseCatalog.all[0], sets: [50, 65, 75].map { TemplateSet(weight: $0, targetReps: 8) })])
        XCTAssertTrue(store.saveTemplate(template))
        let original = try XCTUnwrap(store.templates.first { $0.id == template.id })
        XCTAssertTrue(store.startWorkout(template: original))
        var workout = try XCTUnwrap(store.activeWorkout)
        workout.exercises[0].sets.remove(at: 1)
        workout.exercises[0].sets[0].isCompleted = true
        XCTAssertTrue(store.updateActiveWorkout(workout))
        let reloaded = WorkoutStore(fileURL: url)
        let proposal = try XCTUnwrap(reloaded.workoutTemplateFinishProposal(for: workout.id))
        XCTAssertTrue(reloaded.finishWorkout(savingTemplateVersion: proposal))
        let saved = try XCTUnwrap(reloaded.templates.first { $0.id == original.id })
        XCTAssertEqual(saved.exercises[0].sets.map(\.weight), [50, 75])
        XCTAssertEqual(saved.exercises[0].sets.map(\.id), [original.exercises[0].sets[0].id, original.exercises[0].sets[2].id])
        XCTAssertEqual(saved.versions[0], original.currentVersion)
    }

    @MainActor
    func testLegacyMissingSetLinksUseFreshIDsAndSchemaMigrationPreservesSnapshots() async throws {
        let url = try file()
        let (store, original) = try setup(url)
        let initial = try XCTUnwrap(store.activeWorkout)
        do {
            let db = try SQLiteConnection(url: url)
            try db.execute("ALTER TABLE workout_sets DROP COLUMN template_set_id")
            try db.execute("PRAGMA user_version = 11")
        }
        let legacy = WorkoutStore(fileURL: url)
        var workout = try XCTUnwrap(legacy.activeWorkout)
        XCTAssertTrue(workout.exercises[0].sets.allSatisfy { $0.templateSetID == nil })
        workout.exercises[0].sets[0].reps = 10
        do {
            let db = try SQLiteConnection(url: url)
            try db.execute("CREATE TRIGGER fail_save BEFORE INSERT ON records BEGIN SELECT RAISE(ABORT, 'synthetic save failure'); END")
        }
        XCTAssertFalse(legacy.updateActiveWorkout(workout))
        do {
            let db = try SQLiteConnection(url: url)
            XCTAssertEqual(try db.rows("PRAGMA user_version").first?.integer("user_version"), 11)
            XCTAssertFalse(try db.rows("PRAGMA table_info(workout_sets)").contains { try $0.text("name") == "template_set_id" })
            try db.execute("DROP TRIGGER fail_save")
        }
        XCTAssertTrue(legacy.updateActiveWorkout(workout))
        let proposal = try XCTUnwrap(legacy.workoutTemplateFinishProposal(for: workout.id))
        XCTAssertTrue(legacy.finishWorkout(savingTemplateVersion: proposal))
        let reloaded = WorkoutStore(fileURL: url)
        let saved = try XCTUnwrap(reloaded.templates.first { $0.id == original.id })
        XCTAssertTrue(Set(saved.exercises[0].sets.map(\.id)).isDisjoint(with: original.exercises[0].sets.map(\.id)))
        XCTAssertEqual(reloaded.history[0].id, initial.id)
        XCTAssertNil(reloaded.history[0].exercises[0].sets[0].templateSetID)
        let json = try JSONEncoder().encode(workout)
        XCTAssertEqual(try JSONDecoder().decode(WorkoutSession.self, from: json), workout)
        let backup = url.deletingLastPathComponent().appendingPathComponent("backup.sqlite")
        try WorkoutDatabase(url: url).backup(to: backup)
        XCTAssertEqual(try WorkoutDatabase(url: backup).load().history, reloaded.history)
    }

    @MainActor
    func testAmbiguousOrStaleSetSourceLinksNeverGuessIdentity() async throws {
        let (store, original) = try setup(file())
        var workout = try XCTUnwrap(store.activeWorkout)
        let sourceID = original.exercises[0].sets[0].id
        workout.exercises[0].sets[0].templateSetID = sourceID
        workout.exercises[0].sets[1].templateSetID = sourceID
        let ambiguous = WorkoutTemplate.draft(from: workout, replacing: original, unit: .lb, includingIncompleteSets: true)
        XCTAssertTrue(Set(ambiguous.exercises[0].sets.map(\.id)).isDisjoint(with: original.exercises[0].sets.map(\.id)))
        workout.exercises[0].sets[1].templateSetID = UUID()
        let stale = WorkoutTemplate.draft(from: workout, replacing: original, unit: .lb, includingIncompleteSets: true)
        XCTAssertEqual(stale.exercises[0].sets[0].id, sourceID)
        XCTAssertFalse(original.exercises[0].sets.map(\.id).contains(stale.exercises[0].sets[1].id))
    }

}
