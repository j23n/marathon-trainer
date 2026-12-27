import SwiftUI
import TrainerCore

/// The intake: seven short steps from "which race" to a plan.
struct SetupView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var draft: PlanSettings
    @State private var step = Step.race
    @State private var health = HealthState.open
    @State private var watch: Bool
    /// The backup that was on the first page when the person went on. One that arrives later still shows.
    @State private var passedBackup: UUID?
    /// Set when a plan already exists, so the intake can be left without changing it.
    private let isRedo: Bool

    enum Step: Int, CaseIterable { case race, health, you, plan, mix, reminders, ready }
    enum HealthState: Equatable { case open, asking, noPrompt, found(Baseline), nothing }

    init(replacing settings: PlanSettings? = nil) {
        isRedo = settings != nil
        let today = Day(.now)
        // Eighteen weeks away on a Sunday, until the person picks their race.
        var made = settings ?? PlanSettings(raceDay: today.monday + 18 * 7 + 6, today: today)
        if settings != nil, made.raceDay < today + 28 { made.raceDay = today.monday + 18 * 7 + 6 }
        _draft = State(initialValue: made)
        _watch = State(initialValue: made.sendRunsToWatch)
    }

    private var plan: TrainingPlan { TrainingPlan(draft) }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    if !isRedo, let backup = model.foundBackup, step == .race || backup.plan != passedBackup { BackupCard(backup: backup) }
                    switch step {
                    case .race: race
                    case .health: healthStep
                    case .you: you
                    case .plan: planStep
                    case .mix: mix
                    case .reminders: reminders
                    case .ready: ready
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .id(step)
                .transition(.opacity)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Theme.page)
            .foregroundStyle(Theme.ink)
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 4) {
                    if step == .health, canConnect {
                        Button(action: connect) {
                            BusyLabel(title: health == .noPrompt ? "Try again" : "Connect Apple Health", isBusy: health == .asking)
                                .tint(.white)
                        }
                        .buttonStyle(.main)
                        Button("Skip for now", action: next)
                            .font(.subheadline.weight(.semibold))
                            .frame(minHeight: 44)
                    } else {
                        Button(step == .ready ? "Start training" : "Continue", action: next)
                            .buttonStyle(.main)
                            .disabled(plan.isTooSoon)
                    }
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 10)
                .background(Theme.page)
            }
            .toolbar {
                ToolbarItem(placement: .topBarLeading) {
                    if step != .race {
                        Button("Back", systemImage: "chevron.left") { move(-1) }
                    } else if isRedo {
                        Button("Cancel", systemImage: "xmark") { dismiss() }
                    }
                }
                ToolbarItem(placement: .principal) {
                    ProgressView(value: Double(step.rawValue + 1), total: 7)
                        .frame(width: 190)
                        .accessibilityLabel("Step \(step.rawValue + 1) of 7")
                }
            }
            .navigationBarTitleDisplayMode(.inline)
        }
        .onAppear { draft.restart(today: model.today) }
    }

    /// Connecting is the main button until there is an answer, so that nobody passes it by without noticing.
    private var canConnect: Bool {
        switch health {
        case .open, .asking, .noPrompt: Health.isAvailable
        case .found, .nothing: false
        }
    }

    private func connect() {
        // The button isn't disabled meanwhile, because that would dim its spinner.
        guard health != .asking else { return }
        health = .asking
        Task {
            switch await model.connectHealth() {
            case .noPrompt: health = .noPrompt
            case let .answered(baseline?):
                use(baseline)
                health = .found(baseline)
            case .answered(nil): health = .nothing
            }
        }
    }

    private func move(_ by: Int) { withAnimation { step = Step(rawValue: step.rawValue + by) ?? step } }

    private func next() {
        if step == .race { passedBackup = model.foundBackup?.plan }
        guard step == .ready else { return move(1) }
        draft.name = draft.name.trimmingCharacters(in: .whitespaces)
        draft.sendRunsToWatch = watch
        model.begin(draft)
        dismiss()
    }

    // MARK: Steps

    @ViewBuilder private var race: some View {
        HStack(alignment: .center) {
            VStack(alignment: .leading, spacing: 6) {
                Text(Mascot.greeting).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.green)
                Title("What are we training for?")
            }
            Spacer()
            MascotView(mood: .wave, width: 104)
        }
        LabeledContent {
            TextField("First name", text: $draft.name)
                .multilineTextAlignment(.trailing)
                .textContentType(.givenName)
                .submitLabel(.done)
        } label: { Text("Your name").font(.subheadline.weight(.semibold)) }
            .frame(minHeight: 32)
            .card(padding: 14)
        ForEach(RaceDistance.allCases, id: \.self) { distance in
            SelectCard(isOn: draft.distance == distance) { draft.distance = distance } content: {
                HStack {
                    Text(distance.name).font(.title3.weight(.semibold))
                    Spacer()
                    Text(plan.format.distance(distance.km)).font(.title2.weight(.semibold)).monospacedDigit()
                }
            }
        }
        DatePicker(selection: raceDate, in: (model.today + 21).date() ... (model.today + 730).date(), displayedComponents: .date) {
            Text("Race day").font(.subheadline.weight(.semibold))
        }
        .card(padding: 14)
        HStack(spacing: 14) {
            Text("\(plan.weekCount)").font(.system(size: 44, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.green)
                .contentTransition(.numericText())
            Text(runway).font(.subheadline).foregroundStyle(Theme.soft)
        }
        .accessibilityElement(children: .combine)
    }

    private var raceDate: Binding<Date> {
        Binding { draft.raceDay.date(minutes: 12 * 60) } set: { draft.raceDay = Day($0) }
    }

    private var runway: String {
        if plan.isTooSoon { return "weeks is the least I can work with. Pick a date at least four weeks away." }
        if plan.isShort { return "weeks of training. That is short for this distance, so the plan aims for a comfortable finish, not a fast one." }
        if plan.available > plan.weekCount { return "weeks of training, starting \(plan.start.text(.full)). Until then, keep your current routine." }
        return "weeks of training, starting \(plan.start.text(.full))."
    }

    @ViewBuilder private var healthStep: some View {
        Title("Start from what your Watch already knows")
        Text("With Apple Health connected, your plan begins at your real fitness, and finished workouts tick themselves off.").foregroundStyle(Theme.soft)
        VStack(alignment: .leading, spacing: 8) {
            Text("I read").font(.headline)
            Text("Workouts and their distance, heart rate, resting heart rate, and sleep.").foregroundStyle(Theme.soft)
            Text("I save").font(.headline)
            Text("Strength, core and yoga sessions you finish here, so they count towards your rings. Your Watch saves the runs itself.").foregroundStyle(Theme.soft)
            Text("Health data stays on your iPhone. You can say no to any of it and type your numbers in instead.").font(.footnote).foregroundStyle(Theme.faint)
        }
        .font(.subheadline)
        .card()
        switch health {
        case .open, .asking:
            if !Health.isAvailable { Text("Apple Health isn’t available on this device.").font(.subheadline).note() }
        case .noPrompt:
            NoHealthPrompt()
        case let .found(baseline):
            VStack(alignment: .leading, spacing: 4) {
                Text("Found in the last 8 weeks").font(.footnote).foregroundStyle(Theme.faint)
                Text("\(plan.format.distance(baseline.weeklyKm, whole: true)) a week on average")
                Text("Longest run: \(plan.format.distance(baseline.longestKm))")
                if let best = baseline.best { Text("Best run is worth a \(best.reference.rawValue) in \(TrainerCore.Formatter.clock(best.seconds))") }
            }
            .font(.callout.weight(.medium))
            .card()
        case .nothing:
            Text("I found no runs from the last 8 weeks. If you did run, check what this app may read in the Settings app, under Privacy & Security, Health. Otherwise, enter your numbers on the next page.").font(.subheadline).note()
        }
    }

    private func use(_ baseline: Baseline) {
        draft.weeklyKm = min(90, max(10, (baseline.weeklyKm / 5).rounded() * 5))
        if let best = baseline.best { draft.setEffort(Effort(best.reference, seconds: min(12000, max(780, best.seconds))), from: nil) }
    }

    @ViewBuilder private var you: some View {
        Title("Where are you now?")
        Text(isFilled ? "Filled in from Apple Health. Change anything that looks off." : "A rough guess is fine. You can correct it as you train.")
            .font(.subheadline).foregroundStyle(Theme.soft)
        Choice(options: [(.km, "Kilometers"), (.mi, "Miles")], selection: $draft.unit)
        StepRow(title: "Running per week now", value: plan.format.distance(draft.weeklyKm, whole: true), canLower: draft.weeklyKm > 10, canRaise: draft.weeklyKm < 90) {
            draft.weeklyKm = min(90, max(10, draft.weeklyKm + Double($0) * 5))
        }
        EffortEditor(effort: Binding { draft.latestEffort } set: { draft.setEffort($0, from: nil) })
        Choice(title: "Any injury in the last year?", options: Injury.allCases.map { ($0, $0.name) }, selection: $draft.injury)
        estimate
    }

    private var isFilled: Bool { if case .found = health { true } else { false } }

    private var estimate: some View {
        let pace = plan.pace(on: plan.start)
        return VStack(alignment: .leading, spacing: 4) {
            Text("Finish estimate today").font(.footnote)
            Text(TrainerCore.Formatter.hours(pace.finish[0]) + " to " + TrainerCore.Formatter.hours(pace.finish[2])).font(.title.weight(.semibold)).monospacedDigit().foregroundStyle(.white)
            Text(draft.distance == .full
                ? "The classic formula says \(TrainerCore.Formatter.hours(pace.formula)), but it runs about 10 minutes too fast for a typical marathoner, so you get a realistic range."
                : "Based on your recent effort. It tightens as you train.").font(.footnote)
        }
        .foregroundStyle(Theme.onDeep)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.deep, in: .rect(cornerRadius: 20))
    }

    private var suggested: PlanKind {
        if draft.injury != .none, draft.weeklyKm < 20 { return .runWalk }
        return draft.weeklyKm >= PlanKind.allRound.suggestedMinimum ? .allRound : draft.weeklyKm >= PlanKind.finish.suggestedMinimum ? .finish : .runWalk
    }

    @ViewBuilder private var planStep: some View {
        Title("Choose your plan")
        ForEach(PlanKind.allCases, id: \.self) { kind in
            SelectCard(isOn: draft.plan == kind) { draft.plan = kind } content: {
                VStack(alignment: .leading, spacing: 5) {
                    HStack {
                        Text(kind.name).font(.headline)
                        Spacer()
                        if kind == suggested {
                            Text("My pick for you").font(.caption.weight(.semibold)).foregroundStyle(Theme.green)
                                .padding(.horizontal, 9).padding(.vertical, 4).background(Theme.note, in: .capsule)
                        }
                    }
                    Text(kind.summary).font(.subheadline).foregroundStyle(Theme.soft)
                    Text("\(kind.runsPerWeek) runs a week, up to \(plan.format.distance(kind.ceiling(draft.distance), whole: true))").font(.subheadline.weight(.medium))
                    if draft.weeklyKm < kind.suggestedMinimum {
                        Text("A big step from \(plan.format.distance(draft.weeklyKm, whole: true)) a week. Better once you run about \(plan.format.distance(kind.suggestedMinimum, whole: true)).")
                            .font(.footnote).foregroundStyle(Activity.yoga.strongColor)
                    }
                }
            }
        }
        AmbitionNote(plan: plan)
    }

    @ViewBuilder private var mix: some View {
        Title("Build the rest of your week")
        Text("Choose how often you want each one. I find the days that keep your legs fresh for key runs.").font(.subheadline).foregroundStyle(Theme.soft)
        MixEditor(plan: plan, mix: Binding { draft.latestMix } set: { draft.setMix($0, from: nil) })
        HStack(alignment: .top, spacing: 12) {
            Choice(title: "Strength kit", options: [(.home, "Home"), (.gym, "Gym")], selection: $draft.kit)
            Choice(title: "Long run", options: [(5, "Sat"), (6, "Sun")], selection: $draft.longRunDay)
        }
        TypicalWeek(plan: plan, mix: draft.latestMix)
    }

    @ViewBuilder private var reminders: some View {
        Title("When should I check in?")
        ReminderEditor(settings: $draft.reminders, preview: Trainer(draft, log: TrainingLog(), today: plan.start).morning(firstRunDay))
        if WatchRuns.isSupported {
            SwitchRow(title: "Send runs to my Watch", detail: "The coming week’s runs go to Apple’s Workout app by themselves", isOn: $watch)
        }
    }

    private var firstRunDay: Day { (0 ..< 7).map { plan.start + $0 }.first { plan.sessions(on: $0).contains { $0.activity == .run } } ?? plan.start }

    @ViewBuilder private var ready: some View {
        let pace = plan.pace(on: plan.start)
        Title("\(plan.weekCount) weeks to your \(draft.distance.name.lowercased())")
        HStack {
            VStack(alignment: .leading, spacing: 4) {
                Text("Finish estimate").font(.footnote).foregroundStyle(Theme.onDeep)
                Text(TrainerCore.Formatter.hours(pace.finish[0]) + " to " + TrainerCore.Formatter.hours(pace.finish[2])).font(.title.weight(.semibold)).monospacedDigit()
                Text("Goal pace \(plan.format.pace(pace.goal))").font(.subheadline)
            }
            Spacer(minLength: 0)
            MascotView(mood: .cheer, width: 92)
        }
        .foregroundStyle(.white)
        .padding(16)
        .background(Theme.deep, in: .rect(cornerRadius: 20))
        AmbitionNote(plan: plan)
        Text("Why this plan suits you").font(.headline)
        ForEach(plan.reasons, id: \.title) { reason in
            VStack(alignment: .leading, spacing: 2) {
                Text(reason.title).font(.subheadline.weight(.semibold))
                Text(reason.text).font(.subheadline).foregroundStyle(Theme.soft)
            }
        }
        PaceCard(plan: plan, pace: pace)
        VStack(alignment: .leading, spacing: 10) {
            Text("The road there").font(.headline)
            ForEach(plan.phaseRows, id: \.weeks) { row in
                HStack(alignment: .firstTextBaseline) {
                    Text(row.weeks).fontWeight(.semibold).frame(width: 104, alignment: .leading)
                    Text(row.text).foregroundStyle(Theme.soft)
                }
                .font(.subheadline)
            }
        }
        .card()
        Text("This plan is general advice, not medical advice. If you have a health condition or have not exercised for a while, see a doctor before you start.")
            .font(.footnote).foregroundStyle(Theme.faint)
    }
}

/// Warns when the plan has to build up very fast, and is empty when it doesn't.
struct AmbitionNote: View {
    let plan: TrainingPlan
    var body: some View {
        if let warning = plan.warning {
            VStack(alignment: .leading, spacing: 5) {
                Label("This plan is very ambitious", systemImage: "exclamationmark.triangle.fill").font(.headline)
                Text(warning).font(.subheadline)
            }
            .note()
            .accessibilityElement(children: .combine)
        }
    }
}

struct Title: View {
    let text: String
    init(_ text: String) { self.text = text }
    var body: some View {
        Text(text).font(.title.weight(.semibold)).fixedSize(horizontal: false, vertical: true).accessibilityAddTraits(.isHeader)
    }
}

struct SelectCard<Content: View>: View {
    let isOn: Bool
    let pick: () -> Void
    @ViewBuilder let content: Content
    var body: some View {
        Button(action: pick) {
            content.card()
                .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(isOn ? Theme.green : .clear, lineWidth: 2.5) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}

/// A recent race or hard effort, as a distance and a time.
struct EffortEditor: View {
    @Binding var effort: Effort
    var body: some View {
        Choice(title: "A recent race or hard effort", options: Reference.allCases.map { ($0, $0.rawValue) },
               selection: Binding { effort.reference } set: { effort = effort.converted(to: $0) })
        StepRow(title: "Finish time", value: TrainerCore.Formatter.clock(effort.seconds), canLower: effort.seconds > 780, canRaise: effort.seconds < 12000) {
            effort.seconds = min(12000, max(780, effort.seconds + Double($0) * effort.reference.step))
        }
    }
}

struct PaceCard: View {
    let plan: TrainingPlan
    let pace: Pace
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Your training paces").font(.headline)
            row("Easy and long runs", plan.format.pace(pace.easy))
            row("Goal pace", plan.format.pace(pace.goal))
            row("Threshold", plan.format.pace(pace.threshold))
            row("Intervals", plan.format.pace(pace.interval))
        }
        .card()
    }

    private func row(_ name: String, _ value: String) -> some View {
        LabeledContent { Text(value).fontWeight(.semibold).monospacedDigit().foregroundStyle(Theme.ink) } label: { Text(name).foregroundStyle(Theme.soft) }
            .font(.subheadline)
    }
}
