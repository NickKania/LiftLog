import Charts
import SwiftUI

struct WorkoutHeartRateView: View {
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let workout: WorkoutSession
    @State private var health: WorkoutHeartRateStore
    @State private var filter: SetHeartRateFilter = .allTimestamped
    @State private var selectedSetID: UUID?

    init(workout: WorkoutSession, healthDataProvider: (any WorkoutHealthDataProviding)? = nil) {
        self.workout = workout
        _health = State(initialValue: WorkoutHeartRateStore(provider: healthDataProvider ?? Self.makeProvider()))
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            if health.isLoading {
                ProgressView("Reading Apple Health…")
                Button("Cancel") { health.cancel() }
                    .liftGlassButton()
                    .accessibilityIdentifier("cancelWorkoutHeartRateButton")
            } else if let error = health.errorMessage {
                Text(error).foregroundStyle(.secondary)
                Button("Retry", action: load).liftGlassButton(prominent: true)
            } else if let correlation = health.correlation {
                if correlation.heartRateSamples.isEmpty {
                    Text("Apple Health returned no heart rate readings for this workout. Check your read permissions and allow time for Apple Watch to sync. Readings may also be unavailable if a Watch workout wasn’t recorded.")
                        .font(.subheadline).foregroundStyle(.secondary)
                    Button("Retry", action: load).liftGlassButton()
                } else {
                    results(correlation)
                }
            } else {
                Text("Load Apple Health to align heart rate readings with your sets. Readings stay in memory on this device and aren't saved or backed up.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Load Apple Health", systemImage: "heart", action: load)
                    .labelStyle(InlineButtonLabelStyle())
                    .liftGlassButton(
                        prominent: true,
                        borderShape: dynamicTypeSize.isAccessibilitySize ? .roundedRectangle(radius: 20) : .capsule
                    )
                    .accessibilityIdentifier("loadWorkoutHeartRateButton")
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.vertical, 4)
        .onAppear { health.updateWorkout(workout) }
        .onChange(of: workout) { _, workout in health.updateWorkout(workout) }
        .onDisappear { health.cancel() }
        .onChange(of: health.correlation?.hasMarkedSets) { _, hasMarkedSets in
            filter = hasMarkedSets == true ? .markedOnly : .allTimestamped
            selectedSetID = nil
        }
    }

    private static func makeProvider() -> any WorkoutHealthDataProviding {
        #if DEBUG
        if HealthDashboardUITestFixture.isEnabled { return HealthDashboardUITestFixture.makeHealthDataProvider() }
        #endif
        return AppleHealthDataProvider()
    }

    private func load() {
        health.updateWorkout(workout)
        health.load()
    }

    private var metricsLayout: AnyLayout {
        dynamicTypeSize.isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .leading, spacing: 8))
            : AnyLayout(HStackLayout(alignment: .top, spacing: 8))
    }

    private func results(_ correlation: WorkoutHeartRateCorrelation) -> some View {
        let sets = correlation.sets.filter { filter == .allTimestamped || $0.isMarked }
        let selectedIndex = sets.firstIndex { $0.id == selectedSetID } ?? sets.startIndex
        let selectedSet = sets.indices.contains(selectedIndex) ? sets[selectedIndex] : nil

        return VStack(alignment: .leading, spacing: 12) {
            sessionStats(correlation)
            if correlation.hasTimestampedSets {
                Picker("Show sets", selection: Binding(get: { filter }, set: {
                    filter = $0
                    selectedSetID = nil
                })) {
                    ForEach(SetHeartRateFilter.allCases) { filter in
                        Text(filter.label).tag(filter)
                    }
                }
                .pickerStyle(.menu)
                .buttonStyle(.borderless)
                .accessibilityIdentifier("workoutHeartRateFilterPicker")
            }

            Text("Heart Rate Timeline").font(.headline)
            timeline(correlation, sets: sets, selection: selectedSet?.id)

            if selectedSet != nil {
                setPager(sets, selectedIndex: selectedIndex)
                    .id(filter)

                Text("Set Breakdown").font(.headline)
                ForEach(sets) { set in
                    Divider()
                    setMetrics(set)
                }
            } else if correlation.hasTimestampedSets {
                Text("There are no marked sets with timestamps. Choose All sets to see the available set breakdown.")
                    .font(.subheadline).foregroundStyle(.secondary)
            } else {
                Text("This workout was recorded without per-set timestamps. Future completed workouts will align sets automatically.")
                    .font(.subheadline).foregroundStyle(.secondary)
            }

            Text("Negative 60s recovery values show how many bpm heart rate fell after the set peak. Apple Watch measures heart rate about every five seconds during an active Watch workout; background readings are less frequent.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func sessionStats(_ correlation: WorkoutHeartRateCorrelation) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Label {
                Text("Session Heart Rate")
            } icon: {
                Image(systemName: "heart.fill")
                    .foregroundStyle(.pink)
            }
            .font(.subheadline.weight(.semibold))
            .accessibilityAddTraits(.isHeader)
            metricsLayout {
                metric("Average", value: correlation.sessionAverageHeartRate, readingFont: .title3)
                    .frame(maxWidth: .infinity, alignment: .leading)
                metric("Peak", value: correlation.sessionPeakHeartRate, readingFont: .title3)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(LiftTheme.insetSurface, in: RoundedRectangle(cornerRadius: 12))
    }

    private func setPager(_ sets: [SetHeartRateMetrics], selectedIndex: Int) -> some View {
        let position = Text("Set \(selectedIndex + 1) of \(sets.count)")
            .font(.caption.weight(.semibold))
            .monospacedDigit()

        return VStack(alignment: .leading, spacing: 6) {
            if sets.count > 1 {
                metricsLayout {
                    position
                    if !dynamicTypeSize.isAccessibilitySize { Spacer() }
                    swipeHint
                }
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityElement(children: .ignore)
                .accessibilityLabel("Selected set")
                .accessibilityValue("Set \(selectedIndex + 1) of \(sets.count)")
                .accessibilityIdentifier("workoutHeartRateSetPosition")
                .accessibilityAdjustableAction { direction in
                    switch direction {
                    case .increment: moveSet(in: sets, from: selectedIndex, by: 1)
                    case .decrement: moveSet(in: sets, from: selectedIndex, by: -1)
                    @unknown default: break
                    }
                }
                .focusable()
                .onKeyPress(.leftArrow) {
                    moveSet(in: sets, from: selectedIndex, by: layoutDirection == .leftToRight ? -1 : 1)
                    return .handled
                }
                .onKeyPress(.rightArrow) {
                    moveSet(in: sets, from: selectedIndex, by: layoutDirection == .leftToRight ? 1 : -1)
                    return .handled
                }
            } else {
                position
            }

            ScrollView(.horizontal) {
                HStack(spacing: 0) {
                    ForEach(sets) { set in
                        setMetrics(set)
                            .fixedSize(horizontal: false, vertical: true)
                            .padding(10)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                            .background(LiftTheme.insetSurface, in: RoundedRectangle(cornerRadius: 12))
                            .containerRelativeFrame(.horizontal)
                            .accessibilityHidden(set.id != sets[selectedIndex].id)
                            .id(set.id)
                    }
                }
                .scrollTargetLayout()
            }
            .scrollTargetBehavior(.paging)
            .scrollPosition(id: Binding(get: { sets[selectedIndex].id }, set: { id in
                if let id { selectedSetID = id }
            }))
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize, axes: .horizontal)
            .accessibilityIdentifier("workoutHeartRateSetPager")
        }
    }

    private var swipeHint: some View {
        Label("Swipe for sets", systemImage: "arrow.left.and.right")
            .font(.caption)
            .foregroundStyle(.secondary)
    }

    private func moveSet(in sets: [SetHeartRateMetrics], from index: Int, by offset: Int) {
        let destination = index + offset
        guard sets.indices.contains(destination) else { return }
        withAnimation(reduceMotion ? nil : .easeInOut) {
            selectedSetID = sets[destination].id
        }
    }

    private func timeline(_ correlation: WorkoutHeartRateCorrelation, sets: [SetHeartRateMetrics],
                          selection: UUID?) -> some View {
        let end = max(correlation.endedAt, correlation.startedAt.addingTimeInterval(1))
        let singleSample = correlation.heartRateSamples.count == 1

        return Chart {
            ForEach(sets) { set in
                let selected = set.id == selection
                let color = set.isMarked || selected ? Color.pink : Color.secondary
                if set.windowKind == .timed && set.duration > 0 {
                    RectangleMark(xStart: .value("Set start", set.windowStart),
                                  xEnd: .value("Set finish", set.windowEnd))
                        .foregroundStyle(color.opacity(selected ? 0.36 : 0.16))
                        .accessibilityHidden(true)
                } else {
                    RuleMark(x: .value("Set finish", set.windowEnd))
                        .foregroundStyle(color.opacity(selected ? 1 : 0.6))
                        .lineStyle(StrokeStyle(lineWidth: selected ? 2 : 1, dash: [4, 3]))
                        .accessibilityHidden(true)
                }
            }
            ForEach(Array(correlation.heartRateSamples.enumerated()), id: \.offset) { _, sample in
                if singleSample {
                    PointMark(x: .value("Time", sample.date), y: .value("Heart rate", sample.value))
                        .foregroundStyle(Color.pink)
                } else {
                    AreaMark(x: .value("Time", sample.date), y: .value("Heart rate", sample.value))
                        .foregroundStyle(Color.pink.opacity(0.10))
                        .accessibilityHidden(true)
                    LineMark(x: .value("Time", sample.date), y: .value("Heart rate", sample.value))
                        .foregroundStyle(Color.pink)
                }
            }
        }
        .chartXScale(domain: correlation.startedAt...end)
        .chartXAxis {
            AxisMarks(values: .automatic(desiredCount: 3)) { _ in
                AxisGridLine().foregroundStyle(.secondary.opacity(0.15))
                AxisTick()
                AxisValueLabel(format: .dateTime.hour().minute(), centered: true)
                    .font(.caption2)
            }
        }
        .chartYAxisLabel("bpm")
        .frame(height: dynamicTypeSize.isAccessibilitySize ? 240 : 170)
        .accessibilityLabel("Workout heart rate timeline")
        .accessibilityIdentifier("workoutHeartRateChart")
    }

    private func setMetrics(_ set: SetHeartRateMetrics) -> some View {
        let weight = set.weight.formatted(.number.precision(.fractionLength(0...2)))
        let window = set.windowKind == .timed ? "Timed \(workoutSetDuration(set.duration))" : "Est. window"
        return VStack(alignment: .leading, spacing: 5) {
            Text("\(set.exerciseName) · Set \(set.setNumber)").font(.subheadline.weight(.semibold))
            Text("\(weight) \(set.unit.rawValue) × \(set.reps) · \(window)")
                .font(.caption).foregroundStyle(.secondary)
            metricsLayout {
                metric("Avg HR", value: set.averageHeartRate)
                metric("Peak HR", value: set.peakHeartRate)
                metric("60s Recovery", value: set.recoveryDrop60s.map { -$0 }, signed: true)
            }
        }
    }

    private func metric(_ title: String, value: Double?, signed: Bool = false, readingFont: Font = .caption) -> some View {
        let format = FloatingPointFormatStyle<Double>.number.precision(.fractionLength(0))
        let reading = value.map {
            "\($0.formatted(signed ? format.sign(strategy: .always(includingZero: false)) : format)) bpm"
        } ?? "Unavailable"

        return VStack(alignment: .leading, spacing: 2) {
            Text(title).foregroundStyle(.secondary)
            Text(reading).font(readingFont.weight(.semibold)).monospacedDigit()
        }
        .font(.caption)
        .accessibilityElement(children: .combine)
    }
}

private struct InlineButtonLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon
                .accessibilityHidden(true)
            configuration.title
                .multilineTextAlignment(.leading)
        }
    }
}
