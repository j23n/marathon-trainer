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

    init(replacing trainer: Trainer? = nil) {
        isRedo = trainer != nil
        let today = Day(.now), settings = trainer?.settings
        // Eighteen weeks away on a Sunday, until the person picks their race.
        var made = settings ?? PlanSettings(raceDay: today.monday + 18 * 7 + 6, today: today)
        if settings != nil, made.raceDay < today + 28 { made.raceDay = today.monday + 18 * 7 + 6 }
        // A new plan goes on from the paces the last one ended with.
        if let choice = trainer?.paceChoice { made.setPace(choice, from: nil) }
        _draft = State(initialValue: made)
        _watch = State(initialValue: made.sendRunsToWatch)
        #if DEBUG
        if !isRedo { _step = State(initialValue: Step(rawValue: Demo.step) ?? .race) }
        #endif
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
            #if DEBUG
            .defaultScrollAnchor(Demo.showsEnd ? .bottom : nil)
            #endif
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
                .background(alignment: .top) {
                    LinearGradient(colors: [Theme.page.opacity(0), Theme.page], startPoint: .top, endPoint: .bottom).frame(height: 24).offset(y: -24).allowsHitTesting(false)
                }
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
        // The setup can have been left open since yesterday.
        draft.restart(today: model.today)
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
        FieldRow(title: "Your name") {
            TextField("First name", text: $draft.name)
                .multilineTextAlignment(.trailing)
                .textContentType(.givenName)
                .submitLabel(.done)
        }
        ForEach(RaceDistance.allCases, id: \.self) { distance in
            SelectCard(isOn: draft.distance == distance) { draft.distance = distance } content: {
                HStack {
                    Text(distance.name).font(.body.weight(.semibold))
                    Spacer()
                    Text(plan.format.distance(distance.km)).monospacedDigit()
                }
                .frame(minHeight: 32)
            }
        }
        DatePicker(selection: raceDate, in: (model.today + 21).date() ... (model.today + 730).date(), displayedComponents: .date) {
            Text("Race day").font(.body.weight(.semibold))
        }
        // Dates look the same on every page, whatever the iPhone's region.
        .environment(\.locale, Locale(identifier: "en_GB"))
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
        if plan.isShort { return "weeks of training, starting today. That is short for this distance, so the plan aims for a comfortable finish, not a fast one." }
        if plan.steadyWeeks > 1 { return "weeks of training, starting today. The first \(plan.steadyWeeks) stay close to what you run now, and then the distance grows." }
        return "weeks of training, starting today."
    }

    @ViewBuilder private var healthStep: some View {
        Title("Start from your past runs")
        if case let .found(baseline) = health {
            found(baseline)
        } else {
            Text("With Apple Health connected, your plan begins at your real fitness, and finished workouts tick themselves off.").foregroundStyle(Theme.soft)
            VStack(alignment: .leading, spacing: 8) {
                Text("I read").font(.headline)
                Text("Workouts with their distance, elevation, calories and effort, heart rate, heart rate zones, resting heart rate, and sleep.").font(.subheadline).foregroundStyle(Theme.soft)
                Text("I never save anything to Apple Health.").font(.subheadline.weight(.semibold))
            }
            .card()
            if health == .nothing {
                Text("I found no runs from the last 8 weeks. Enter your numbers on the next page.").font(.subheadline).note()
            } else if !Health.isAvailable {
                Text("Apple Health isn’t available on this device.").font(.subheadline).note()
            }
        }
    }

    @ViewBuilder private func found(_ baseline: Baseline) -> some View {
        let top = max(1, baseline.weeks.max() ?? 1)
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 8) {
                VStack(alignment: .leading, spacing: 0) {
                    Text("Found in the last 8 weeks").font(.footnote).foregroundStyle(Theme.onSky)
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(plan.format.distance(baseline.weeklyKm, whole: true)).font(.system(size: 44, weight: .semibold)).monospacedDigit()
                        Text("a week").foregroundStyle(Theme.onSky)
                    }
                    .lineLimit(1).minimumScaleFactor(0.7)
                }
                Spacer(minLength: 0)
                MascotView(mood: .cheer, width: 84)
            }
            HStack(alignment: .bottom, spacing: 6) {
                ForEach(Array(baseline.weeks.enumerated()), id: \.offset) { week, km in
                    RoundedRectangle(cornerRadius: 6).fill(week == 7 ? Activity.run.color : Color(hex: 0x8FD3BA)).frame(height: max(3, km / top * 72))
                }
            }
            .frame(height: 72, alignment: .bottom)
            .accessibilityHidden(true)
            HStack {
                Text("8 weeks ago")
                Spacer()
                Text("Last week")
            }
            .font(.caption).foregroundStyle(Theme.faint).accessibilityHidden(true)
        }
        .padding(16)
        .background(LinearGradient(colors: [Color(hex: 0xC4ECDD), Color(hex: 0xF4FBF8)], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 20))
        .shadow(color: Color(hex: 0x0B3B2C).opacity(0.07), radius: 10, y: 5)
        HStack(spacing: 12) {
            fact(.long, plan.format.distance(baseline.longestKm), "Longest run")
            if let pace = baseline.easyPace(for: draft.distance) { fact(.easy, plan.format.pace(pace), "Easy pace") }
        }
    }

    private func fact(_ badge: Badge, _ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            BadgeView(badge: badge, size: 36).padding(.bottom, 6)
            Text(value).font(.title2.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.7)
            Text(name).font(.footnote).foregroundStyle(Theme.faint)
        }
        .card()
        .accessibilityElement(children: .combine)
    }

    private func use(_ baseline: Baseline) {
        draft.weeklyKm = min(90, max(10, (baseline.weeklyKm / 5).rounded() * 5))
        guard let pace = baseline.easyPace(for: draft.distance) else { return }
        let easy = plan.format.stepped(min(660, max(240, pace)), by: 0)
        draft.setPace(PaceChoice(easy: easy, target: realistic(easy)), from: nil)
    }

    /// The target that fits an easy pace, on the scale the buttons use.
    private func realistic(_ easy: Double) -> Double { plan.format.stepped(PaceChoice(easy: easy, for: draft.distance).target, by: 0) }

    @ViewBuilder private var you: some View {
        let choice = draft.latestPace
        Title("Where are you now?")
        Text(isFilled && !choice.isBeginner ? "Filled in from Apple Health. Change anything that looks off." : "A rough guess is fine. You can correct it as you train.")
            .font(.subheadline).foregroundStyle(Theme.soft)
        Choice(options: [(.km, "Kilometers"), (.mi, "Miles")], selection: $draft.unit)
        StepRow(title: "Running per week now", value: plan.format.distance(draft.weeklyKm, whole: true), canLower: draft.weeklyKm > 10, canRaise: draft.weeklyKm < 90) {
            draft.weeklyKm = min(90, max(10, draft.weeklyKm + Double($0) * 5))
        }
        PaceEditor(format: plan.format, distance: draft.distance, choice: Binding { draft.latestPace } set: { draft.setPace($0, from: nil) })
        if choice.isBeginner {
            FeelNote()
        } else {
            FinishCard(title: "Your finish estimate today", estimate: EstimatePoint(start: estimate(choice)))
            TargetNote(choice: choice, distance: draft.distance)
        }
    }

    /// The last page works with the target, so a realistic one has to say the same finish here.
    private func estimate(_ choice: PaceChoice) -> Pace {
        let isRealistic = choice.target == realistic(choice.easy)
        return (isRealistic ? choice.pace(for: draft.distance) : nil) ?? choice.estimate(for: draft.distance)
    }

    private var isFilled: Bool { if case .found = health { true } else { false } }

    private var suggested: PlanKind {
        draft.weeklyKm >= PlanKind.allRound.suggestedMinimum ? .allRound : draft.weeklyKm >= PlanKind.finish.suggestedMinimum ? .finish : .runWalk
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
        ClimbWarning(plan: plan) { withAnimation { step = .race } }
    }

    @ViewBuilder private var mix: some View {
        Title("Build the rest of your week")
        Text("How often do you want to exercise besides running? I pick the days.").font(.subheadline).foregroundStyle(Theme.soft)
        MixEditor(plan: plan, mix: Binding { draft.latestMix } set: { draft.setMix($0, from: nil) })
        Choice(title: "Long run on", options: Array(Day.names.enumerated()).map { ($0.offset, $0.element) }, selection: $draft.longRunDay)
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
        Title("\(plan.weekCount) weeks to your \(draft.distance.name.lowercased())")
        if let pace = plan.pace(on: plan.start) { FinishCard(estimate: EstimatePoint(start: pace)) } else { FeelNote() }
        Text("Why this plan suits you").font(.headline)
        HStack(alignment: .top, spacing: 10) {
            ForEach(plan.reasons, id: \.text) { reason in
                VStack(alignment: .leading, spacing: 2) {
                    if let badge = reason.badge { BadgeView(badge: badge, size: 32) } else { Image("Badge/growth").resizable().frame(width: 32, height: 32).accessibilityHidden(true) }
                    Text(reason.title).font(.headline).lineLimit(1).minimumScaleFactor(0.6).padding(.top, 6)
                    Text(reason.text).font(.caption).foregroundStyle(Theme.soft)
                }
                .frame(maxHeight: .infinity, alignment: .top)
                .card(padding: 12)
                .accessibilityElement(children: .combine)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        ZoneCard(format: plan.format, lines: ZoneLine.all(for: draft.distance, zones: model.zones, pace: plan.pace(on: plan.start)))
        RoadCard(plan: plan)
        Text("This plan is general advice, not medical advice. If you have a health condition or have not exercised for a while, see a doctor before you start.")
            .font(.footnote).foregroundStyle(Theme.faint)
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
            content.card(padding: 14)
                .overlay { RoundedRectangle(cornerRadius: 20).strokeBorder(isOn ? Theme.green : .clear, lineWidth: 2.5) }
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isOn ? .isSelected : [])
    }
}
