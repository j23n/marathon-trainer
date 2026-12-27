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
                    SkyHeader(sky: session.activity == .run ? .mint : session.activity == .yoga ? .warm : .dusk,
                              mood: session.isRace ? .medal : Mood(session.activity),
                              small: session.activity.name + ", " + session.day.text(.full), title: session.title, text: session.summary(trainer.format))
                    VStack(alignment: .leading, spacing: 14) {
                        if let run = trainer.recorded(session) { Text(run).font(.headline).foregroundStyle(Theme.green) }
                        Text(session.why).font(.callout)
                        effort(session.guide)
                        if session.activity == .run { run(session) }
                        if !session.exercises.isEmpty { exercises(session, trainer) }
                        if session.activity != .run, !session.steps.isEmpty { steps(session.steps).card() }
                        VStack(alignment: .leading, spacing: 4) {
                            Text("If it is not going to plan").font(.headline)
                            Text(session.guide.fallback).font(.subheadline).foregroundStyle(Theme.soft)
                        }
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

    private func effort(_ guide: Guide) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text("Effort").font(.headline)
                Spacer()
                Text("\(guide.effort) of 10").font(.headline).monospacedDigit()
            }
            HStack(spacing: 4) {
                ForEach(1 ... 10, id: \.self) { step in
                    RoundedRectangle(cornerRadius: 4).fill(step <= guide.effort ? Theme.heat(Double(step) / 10.5) : Color(hex: 0xE6ECE9)).frame(height: 14)
                }
            }
            .accessibilityHidden(true)
            Text(guide.feeling).font(.subheadline).foregroundStyle(Theme.soft)
        }
        .card()
    }

    private func run(_ session: Session) -> some View {
        VStack(spacing: 6) {
            EffortShape(stretches: session.shape, height: 88)
            HStack {
                Text("Start")
                Spacer()
                Text("About \(session.minutes) min")
            }
            .font(.caption).foregroundStyle(Theme.faint).accessibilityHidden(true)
            steps(session.steps).padding(.top, 8)
        }
        .card()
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

    @ViewBuilder private func exercises(_ session: Session, _ trainer: Trainer) -> some View {
        Text("Tap a set when it is done.").font(.footnote).foregroundStyle(Theme.faint)
        ForEach(Array(session.exercises.enumerated()), id: \.offset) { index, exercise in
            VStack(alignment: .leading, spacing: 10) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(exercise.name).font(.body.weight(.semibold))
                    Text(exercise.cue).font(.footnote).foregroundStyle(Theme.faint)
                }
                HStack(spacing: 8) {
                    ForEach(0 ..< exercise.sets, id: \.self) { set in
                        let key = "\(session.id)/\(index)/\(set)", on = trainer.log.sets.contains(key)
                        Button { model.toggleSet(key) } label: {
                            Text(exercise.amount).font(.subheadline.weight(.semibold)).lineLimit(1).minimumScaleFactor(0.7)
                                .frame(maxWidth: .infinity, minHeight: 44)
                                .foregroundStyle(on ? .white : Theme.ink)
                                .background(on ? Activity.strength.strongColor : .white, in: .rect(cornerRadius: 12))
                                .overlay { RoundedRectangle(cornerRadius: 12).strokeBorder(on ? .clear : Color(hex: 0xC9D1DD), lineWidth: 1.5) }
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("Set \(set + 1), \(exercise.amount)")
                        .accessibilityAddTraits(on ? .isSelected : [])
                    }
                }
            }
            .card()
        }
        .sensoryFeedback(.selection, trigger: trainer.log.sets)
    }

    @ViewBuilder private func actions(_ session: Session, _ trainer: Trainer) -> some View {
        let done = trainer.isDone(session)
        if session.activity == .run, !done, session.day >= trainer.today { watchButton(session, trainer) }
        if trainer.bringForward(session) != nil {
            Button("Do this today") { doToday(session) }.buttonStyle(.side)
        }
        if let day = trainer.broughtForward(session) {
            Button("Put it back on " + (day - trainer.today > 6 ? day.text(.full) : day.text(.weekday))) { withAnimation { model.putBack(session) } }.buttonStyle(.side)
        }
        if session.day <= trainer.today || done {
            if done {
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
        .disabled(isSending || !model.canSend(session) || !WatchRuns.isSupported && !sent)
        .allowsHitTesting(!sent)
        Text(watchNote(session, sent)).font(.footnote).foregroundStyle(Theme.faint).frame(maxWidth: .infinity).multilineTextAlignment(.center)
    }

    private func watchNote(_ session: Session, _ sent: Bool) -> String {
        if sent { return "Open the Workout app on your Watch. The run is waiting there." }
        if !WatchRuns.isSupported { return "This needs an iPhone with a paired Apple Watch." }
        if model.watchAccess == .declined { return "Your Watch did not get the run, because access is off. Turn it on in Settings, under Privacy & Security, Workouts." }
        if !model.canSend(session) { return "Your Watch shows a week ahead. You can send this from \((session.day - 6).text(.short))." }
        return "Opens in Apple’s own Workout app, paces included"
    }
}
