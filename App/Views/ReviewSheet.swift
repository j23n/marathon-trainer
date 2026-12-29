import Charts
import SwiftUI
import TrainerCore

/// Right after a run: how hard it was, the trainer's answer, and what comes next. It asks only when the Watch has no rating.
struct ReviewSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var pulse: [(minute: Double, beats: Double)] = []
    /// Set to rate a run again.
    @State private var changes = false

    var body: some View {
        if let trainer = model.trainer, let done = trainer.log.completions[id] {
            let response = changes ? nil : trainer.response(to: done)
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(done.title).font(.footnote).foregroundStyle(Theme.faint)
                                Title(response?.title ?? "How hard was that?")
                                if response == nil {
                                    Text(changes ? "1 is a stroll, 10 is everything you have." : "There is no effort rating from your Watch, so I ask you.").font(.subheadline).foregroundStyle(Theme.soft)
                                }
                            }
                            Spacer(minLength: 0)
                            MascotView(mood: response?.mood ?? .ready, width: 104)
                        }
                        if let response {
                            EffortCard(done: done, log: trainer.log, showsAim: true)
                            Text(response.text).font(.callout)
                            if done.workoutID.flatMap({ trainer.log.workouts[$0]?.effort }) == nil {
                                Button("Change my rating") { withAnimation { changes = true } }.font(.subheadline.weight(.semibold)).foregroundStyle(Theme.green).frame(minHeight: 44)
                            }
                        } else {
                            scale
                        }
                        if let workout = done.workoutID.flatMap({ trainer.log.workouts[$0] }) { recording(workout, done, trainer) }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("Next up").font(.headline)
                            Text(trainer.next(after: done.day)).font(.subheadline).foregroundStyle(Theme.soft)
                        }
                    }
                    .padding(20)
                }
                .background(Theme.page)
                .foregroundStyle(Theme.ink)
                .safeAreaInset(edge: .bottom) {
                    Button("Finish") { dismiss() }.buttonStyle(.main).padding(.horizontal, 20).padding(.vertical, 10).background(Theme.page)
                }
            }
            .task { if let workout = done.workoutID { pulse = await model.pulse(during: workout) } }
        }
    }

    private var scale: some View {
        LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: 5), spacing: 8) {
            ForEach(1 ... 10, id: \.self) { effort in
                Button {
                    withAnimation {
                        model.rate(id, effort: effort)
                        changes = false
                    }
                } label: {
                    Text("\(effort)").font(.body.weight(.semibold)).monospacedDigit()
                        .frame(maxWidth: .infinity, minHeight: 50)
                        .background(.white, in: .rect(cornerRadius: 14))
                        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(Color(hex: 0xBFC9C5), lineWidth: 1.5) }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Effort \(effort) of 10")
            }
        }
    }

    private func recording(_ workout: RecordedWorkout, _ done: Completion, _ trainer: Trainer) -> some View {
        let format = trainer.format
        // Only an even run is in one zone from start to end.
        let zone = trainer.session(id: id).flatMap { $0.steps.count == 1 ? $0.zone : nil }
        return VStack(alignment: .leading, spacing: 12) {
            if pulse.count > 5 {
                HStack {
                    Text("Heart rate").font(.headline)
                    Spacer()
                    if let peak = workout.peakPulse { Text("Peak \(Int(peak.rounded()))").font(.footnote).foregroundStyle(Theme.faint) }
                }
                let low = (pulse.map(\.beats).min() ?? 60) - 10, high = (pulse.map(\.beats).max() ?? 180) + 5
                let bounds = zone.flatMap { trainer.log.zones?.bounds(of: $0) }
                let from = max(low, bounds?.from ?? low), to = min(high, bounds?.to ?? high), hasBand = bounds != nil && from < to
                Chart {
                    if hasBand {
                        RectangleMark(yStart: .value("From", from), yEnd: .value("To", to)).foregroundStyle(Theme.green.opacity(0.16))
                    }
                    ForEach(Array(pulse.enumerated()), id: \.offset) { _, point in
                        AreaMark(x: .value("Minute", point.minute), yStart: .value("Low", low), yEnd: .value("Heart rate", point.beats))
                            .foregroundStyle(.linearGradient(colors: [Color(hex: 0xE4476B).opacity(0.35), Color(hex: 0xE4476B).opacity(0.02)], startPoint: .top, endPoint: .bottom))
                        LineMark(x: .value("Minute", point.minute), y: .value("Heart rate", point.beats))
                            .foregroundStyle(Color(hex: 0xE4476B)).lineStyle(.init(lineWidth: 2.5, lineJoin: .round))
                    }
                }
                .chartYScale(domain: low ... high)
                .chartXAxis {
                    AxisMarks { value in
                        AxisValueLabel { if let minute = value.as(Int.self) { Text("\(minute) min") } }
                    }
                }
                .frame(height: 130)
                if let zone, hasBand { Text("The green band is \(zone.name.lowercased()), where this run belongs.").font(.footnote).foregroundStyle(Theme.faint) }
            }
            Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 9) {
                GridRow {
                    Text("From Apple Health")
                    Text("Planned")
                    Text("You")
                }
                .font(.footnote).foregroundStyle(Theme.faint)
                Divider()
                row("Distance", done.km.map { format.distance($0) } ?? "", workout.km.map { format.distance($0) } ?? "")
                row("Time", done.minutes.map { "About " + TrainerCore.Formatter.duration($0) } ?? "", TrainerCore.Formatter.clock(workout.seconds))
                if let pace = workout.pace { row("Average pace", "", format.pace(pace)) }
                if let beats = workout.averagePulse { row("Average heart rate", zone.flatMap { trainer.log.zones?.text($0) } ?? "", "\(Int(beats.rounded()))") }
                if let calories = TrainerCore.Formatter.calories(workout.calories) { row("Calories", "", calories) }
                if let elevation = format.elevation(workout.elevation) { row("Elevation", "", elevation) }
            }
            .font(.subheadline)
        }
        .card()
    }

    private func row(_ name: String, _ planned: String, _ actual: String) -> some View {
        GridRow {
            Text(name)
            Text(planned).foregroundStyle(Theme.soft)
            Text(actual).fontWeight(.semibold).monospacedDigit()
        }
    }
}
