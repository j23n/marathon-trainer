import SwiftUI
import TrainerCore

struct SessionView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let id: String
    let review: (String) -> Void
    let doToday: (Session) -> Void
    @State private var isSending = false

    var body: some View {
        if let trainer = model.trainer, let session = trainer.session(id: id) {
            ScrollView {
                VStack(spacing: 14) {
                    SkyHeader(mood: session.isRace ? .medal : Mood(session.activity), small: session.activity.name + ", " + session.day.text(.full),
                              title: session.title, text: [session.summary(trainer.format), session.movedText].compactMap(\.self).joined(separator: "\n"))
                    VStack(alignment: .leading, spacing: 14) {
                        if let run = trainer.workout(for: session) {
                            VStack(alignment: .leading, spacing: 10) {
                                Text("Your run").font(.headline)
                                WorkoutFigures(figures: run.figures(trainer.format))
                            }
                            .card()
                        }
                        if let goal = session.goal { Text("\(Text("Goal: ").fontWeight(.semibold))\(goal)") }
                        effort(session, trainer)
                        VStack(spacing: 14) {
                            RunShape(session: session, height: 88)
                            steps(session.steps)
                        }
                        .card()
                        actions(session, trainer).padding(.top, 6)
                    }
                    .padding(.horizontal, 20)
                }
                .padding(.bottom, 24)
            }
            .background(Theme.page)
            .foregroundStyle(Theme.ink)
            .navigationBarTitleDisplayMode(.inline)
            .toolbar(.hidden, for: .tabBar)
        } else {
            ContentUnavailableView("This session is no longer in your plan", systemImage: "calendar")
        }
    }

    @ViewBuilder private func effort(_ session: Session, _ trainer: Trainer) -> some View {
        if let done = trainer.log.completions[session.id], trainer.log.effort(of: done) != nil {
            EffortCard(done: done, log: trainer.log)
        } else if let guide = session.guide {
            EffortCard(title: "Effort", effort: guide.effort, text: guide.feeling)
        }
    }

    private func steps(_ steps: [Step]) -> some View {
        VStack(spacing: 0) {
            ForEach(Array(steps.enumerated()), id: \.offset) { index, step in
                if index > 0 { Divider() }
                HStack(alignment: .firstTextBaseline, spacing: 12) {
                    Text(step.name).fontWeight(.semibold)
                    Spacer(minLength: 0)
                    Text(step.detail).foregroundStyle(Theme.soft).multilineTextAlignment(.trailing)
                }
                .font(.subheadline)
                .padding(.vertical, 11)
                .accessibilityElement(children: .combine)
            }
        }
    }

    @ViewBuilder private func actions(_ session: Session, _ trainer: Trainer) -> some View {
        let done = trainer.isDone(session)
        if !done, session.day >= trainer.today || model.isOnWatch(session) { watchButton(session, trainer) }
        if trainer.offerToday(session) != nil {
            Button("Do this today") { doToday(session) }.buttonStyle(.side)
        }
        if let day = trainer.movedFrom(session) {
            PutBackButton(session: session, day: day, today: trainer.today)
        }
        if session.day <= trainer.today || done {
            if done {
                if let completion = trainer.log.completions[session.id], trainer.log.effort(of: completion) == nil {
                    Button("How hard was it?") { review(session.id) }.buttonStyle(.side)
                }
                Button("Mark as not done") { model.reopen(session) }.buttonStyle(.side)
            } else {
                Button("I have done this") {
                    model.finish(session)
                    dismiss()
                    review(session.id)
                }
                .buttonStyle(.side)
            }
        }
    }

    @ViewBuilder private func watchButton(_ session: Session, _ trainer: Trainer) -> some View {
        let sent = model.isOnWatch(session)
        Button {
            isSending = true
            Task {
                await model.send(session)
                isSending = false
            }
        } label: {
            Label(sent ? "On your Apple Watch" : "Send to Apple Watch", systemImage: sent ? "checkmark" : "applewatch")
        }
        .buttonStyle(MainButton(color: sent ? Theme.ink : Theme.green))
        .disabled(isSending || !sent && (!model.canSend(session) || !WatchRuns.isSupported))
        .allowsHitTesting(!sent)
        Text(watchNote(session, sent)).font(.footnote).foregroundStyle(Theme.faint).frame(maxWidth: .infinity).multilineTextAlignment(.center)
    }

    private func watchNote(_ session: Session, _ sent: Bool) -> String {
        if sent, session.day < model.today { return "Still in the Workout app on your Watch today, with the earlier workouts. Start it there, and it counts for today." }
        if sent { return "Open the Workout app on your Watch. The run is waiting there." }
        if !WatchRuns.isSupported { return "This needs an iPhone with a paired Apple Watch." }
        if model.watchAccess == .declined { return "Your Watch did not get the run, because access is off. Turn it on in Settings, under Privacy & Security, Workouts." }
        if !model.canSend(session) { return "Your Watch shows a week ahead. You can send this from \((session.day - 6).text(.short))." }
        if session.isRace { return "Opens in Apple’s own Workout app, paces included" }
        if session.zone == nil { return "Opens in Apple’s own Workout app, step by step" }
        return "Opens in Apple’s own Workout app, and tells you when you leave your zone"
    }
}

/// How hard a run is, or was, on a bar of ten steps.
struct EffortCard: View {
    let title: String
    let effort: Int
    let text: String
    /// What the plan wanted, on the right below the bar.
    var aim: Int?

    init(title: String, effort: Int, text: String, aim: Int? = nil) {
        self.title = title
        self.effort = effort
        self.text = text
        self.aim = aim
    }

    /// For a run that was rated.
    init(done: Completion, log: TrainingLog, showsAim: Bool = false) {
        let isFromWatch = done.workoutID.flatMap { log.workouts[$0]?.effort } != nil
        let source = isFromWatch ? "From your Watch" : "Your own rating"
        let comparison = log.gap(of: done).map(Self.comparison)
        self.init(title: "Your effort", effort: log.effort(of: done) ?? 0,
                  text: showsAim ? source : source + "." + (comparison.map { " " + $0.prefix(1).uppercased() + $0.dropFirst() + "." } ?? ""), aim: showsAim ? done.aim : nil)
    }

    /// "as planned", for how a rating compares with the plan.
    static func comparison(_ gap: Int) -> String { gap >= 2 ? "harder than planned" : gap <= -2 ? "easier than planned" : "just as planned" }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(title)
                Spacer()
                Text("\(effort) of 10").monospacedDigit()
            }
            .font(.headline)
            HStack(spacing: 4) {
                ForEach(1 ... 10, id: \.self) { step in
                    RoundedRectangle(cornerRadius: 4).fill(step <= effort ? Theme.heat(Double(step) / 10.5) : Color(hex: 0xE6ECE9)).frame(height: 14)
                }
            }
            .accessibilityHidden(true)
            HStack {
                Text(text)
                if let aim {
                    Spacer()
                    Text("I was aiming for \(aim)")
                }
            }
            .font(aim == nil ? .subheadline : .footnote).foregroundStyle(aim == nil ? Theme.soft : Theme.faint)
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}
