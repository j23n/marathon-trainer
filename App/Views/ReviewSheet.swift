import Charts
import SwiftUI
import TrainerCore

/// Right after a session: how hard it was, the trainer's answer, and what comes next.
struct ReviewSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: String
    @State private var pulse: [(minute: Double, beats: Double)] = []

    var body: some View {
        if let trainer = model.trainer, let done = trainer.log.completions[id] {
            let response = trainer.response(to: done)
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        HStack {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(done.title).font(.footnote).foregroundStyle(Theme.faint)
                                Title("How hard was that?")
                                Text("1 is a stroll, 10 is everything you have. I was aiming for about \(done.aim).").font(.subheadline).foregroundStyle(Theme.soft)
                            }
                            Spacer(minLength: 0)
                            MascotView(mood: response?.mood ?? .ready, width: 104)
                        }
                        LazyVGrid(columns: Array(repeating: GridItem(spacing: 8), count: 5), spacing: 8) {
                            ForEach(1 ... 10, id: \.self) { effort in
                                let on = done.effort == effort
                                Button { withAnimation { model.rate(id, effort: effort) } } label: {
                                    Text("\(effort)").font(.body.weight(.semibold)).monospacedDigit()
                                        .frame(maxWidth: .infinity, minHeight: 50)
                                        .foregroundStyle(on ? .white : Theme.ink)
                                        .background(on ? Theme.ink : .white, in: .rect(cornerRadius: 14))
                                        .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(on ? .clear : Color(hex: 0xBFC9C5), lineWidth: 1.5) }
                                }
                                .buttonStyle(.plain)
                                .accessibilityLabel("Effort \(effort) of 10")
                                .accessibilityAddTraits(on ? .isSelected : [])
                            }
                        }
                        if let response {
                            VStack(alignment: .leading, spacing: 5) {
                                Text(response.title).font(.headline)
                                Text(response.text).font(.subheadline)
                            }
                            .note()
                        }
                        if let workout = done.workoutID.flatMap({ trainer.log.workouts[$0] }), done.activity == .run { recording(workout, done, trainer) }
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

    private func recording(_ workout: RecordedWorkout, _ done: Completion, _ trainer: Trainer) -> some View {
        let format = trainer.format, session = trainer.session(id: id)
        return VStack(alignment: .leading, spacing: 12) {
            if pulse.count > 5 {
                HStack {
                    Text("Heart rate").font(.headline)
                    Spacer()
                    if let peak = workout.peakPulse { Text("Peak \(Int(peak.rounded()))").font(.footnote).foregroundStyle(Theme.faint) }
                }
                let low = (pulse.map(\.beats).min() ?? 60) - 10
                Chart(Array(pulse.enumerated()), id: \.offset) { _, point in
                    AreaMark(x: .value("Minute", point.minute), yStart: .value("Low", low), yEnd: .value("Heart rate", point.beats))
                        .foregroundStyle(.linearGradient(colors: [Color(hex: 0xE4476B).opacity(0.35), Color(hex: 0xE4476B).opacity(0.02)], startPoint: .top, endPoint: .bottom))
                    LineMark(x: .value("Minute", point.minute), y: .value("Heart rate", point.beats))
                        .foregroundStyle(Color(hex: 0xE4476B)).lineStyle(.init(lineWidth: 2.5, lineJoin: .round))
                }
                .chartYScale(domain: low ... (pulse.map(\.beats).max() ?? 180) + 5)
                .chartXAxis {
                    AxisMarks { value in
                        AxisValueLabel { if let minute = value.as(Int.self) { Text("\(minute) min") } }
                    }
                }
                .frame(height: 130)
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
                row("Time", "About \(done.minutes) min", TrainerCore.Formatter.clock(workout.seconds))
                if let pace = workout.pace { row("Average pace", session?.role == .easy || session?.role == .long || session?.role == .recovery ? format.pace(trainer.plan.pace(on: done.day).easy) : "", format.pace(pace)) }
                if let beats = workout.averagePulse { row("Average heart rate", "", "\(Int(beats.rounded()))") }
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
