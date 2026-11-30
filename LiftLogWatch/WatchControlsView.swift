import SwiftUI

struct WatchControlsView: View {
    @Environment(\.watchCompactLayout) private var compactLayout
    let client: WatchSessionClient
    let workout: WatchActiveWorkout
    @State private var confirmingFinish = false
    @State private var confirmingDiscard = false
    @State private var reviewedPrescription: Data?
    @State private var supportsVersionChoice = false
    @State private var waitingForFinishSync = false
    @State private var reviewingTemplateChanges = false

    var body: some View {
        WatchPage {
            stats
        } actions: {
            VStack(spacing: 4) {
                Button("Finish…", action: reviewFinish)
                    .buttonStyle(WatchPill(color: workout.canFinish ? .green : .gray))
                    .disabled(!workout.canFinish)
                    .accessibilityIdentifier("watchFinishButton")
                Button("Discard…", role: .destructive) { confirmingDiscard = true }
                    .buttonStyle(WatchPill(color: .white.opacity(0.12), foreground: .red))
                    .accessibilityIdentifier("watchDiscardButton")
            }
        }
        .sheet(isPresented: $confirmingFinish) {
            WatchPage(showsPages: false) {
                VStack(spacing: compactLayout ? 0 : 4) {
                    Text("Finish \(workout.name)?").font(.headline)
                    ViewThatFits(in: .horizontal) {
                        HStack(spacing: 3) {
                            WatchElapsed(startedAt: workout.startedAt)
                            Text("· \(workout.completedSets) sets · \(WatchPresentation.volume(workout, unit: client.state.unitRaw))")
                        }
                        .fixedSize()
                        VStack(spacing: 2) {
                            WatchElapsed(startedAt: workout.startedAt)
                            Text("\(workout.completedSets) sets · \(WatchPresentation.volume(workout, unit: client.state.unitRaw))")
                        }
                    }
                    .font(.caption2)
                    if waitingForFinishSync { ProgressView().accessibilityLabel("Syncing workout changes") }
                    Text(waitingForFinishSync ? "Sync changes with iPhone before choosing whether to save a new version." : reviewingTemplateChanges ? "Save changes as a new template version?" : "Only completed sets are saved.").font(compactLayout ? .caption2 : .caption).foregroundStyle(.secondary)
                }
                .multilineTextAlignment(.center)
            } actions: {
                VStack(spacing: 4) {
                    if !waitingForFinishSync {
                        if reviewingTemplateChanges {
                            Button("Save New Version") { finish(saveAsNewVersion: true) }
                                .buttonStyle(WatchPill())
                                .accessibilityIdentifier("watchSaveNewVersionButton")
                        }
                        Button(reviewingTemplateChanges ? "Save Workout Only" : "Save Workout") {
                            finish(saveAsNewVersion: false)
                        }
                        .buttonStyle(WatchPill())
                        .accessibilityIdentifier("watchSaveWorkoutButton")
                    }
                    Button("Keep Training", role: .cancel) { confirmingFinish = false }
                        .buttonStyle(WatchPill(color: .white.opacity(0.12), foreground: .white))
                }
            }
        }
        .onChange(of: client.finishRequiresSync) { _, requiresSync in
            guard confirmingFinish else { return }
            if requiresSync { waitingForFinishSync = true }
            else if waitingForFinishSync { captureFinishReview() }
        }
        .confirmationDialog("Discard workout?", isPresented: $confirmingDiscard, titleVisibility: .visible) {
            Button("Discard Workout", role: .destructive) { client.send(.discard(workoutID: workout.id)) }
            Button("Keep Training", role: .cancel) { }
        } message: {
            Text("This workout and all of its logged sets will be deleted.")
        }
        .onAppear {
            #if DEBUG
            if ["finish", "finish-version"].contains(WatchPreviewFixture.screen) { reviewFinish() }
            confirmingDiscard = WatchPreviewFixture.screen == "discard"
            #endif
        }
    }

    private func reviewFinish() {
        waitingForFinishSync = client.finishRequiresSync
        if waitingForFinishSync { client.refreshConnection() }
        if !waitingForFinishSync { captureFinishReview() }
        confirmingFinish = true
    }

    private func captureFinishReview() {
        waitingForFinishSync = false
        supportsVersionChoice = workout.hasTemplateChanges != nil
        reviewedPrescription = workout.templateVersionReview
        reviewingTemplateChanges = workout.hasTemplateChanges == true
    }

    private func finish(saveAsNewVersion: Bool) {
        guard !waitingForFinishSync && !client.finishRequiresSync else { return }
        let action: WatchAction
        if saveAsNewVersion {
            guard let reviewedPrescription else { return }
            action = .finishWithTemplateVersion(workoutID: workout.id, reviewedPrescription: reviewedPrescription)
        } else if !reviewingTemplateChanges && supportsVersionChoice {
            action = .finishIfUnchanged(workoutID: workout.id)
        } else {
            action = .finish(workoutID: workout.id)
        }
        if client.send(action) { confirmingFinish = false }
    }

    private var stats: some View {
        VStack(alignment: .leading, spacing: 4) {
            LabeledContent("Elapsed") { WatchElapsed(startedAt: workout.startedAt) }
            LabeledContent("Sets", value: "\(workout.completedSets)/\(workout.totalSets)")
            LabeledContent("Volume", value: WatchPresentation.volume(workout, unit: client.state.unitRaw))
        }
        .font(.caption2)
    }
}
