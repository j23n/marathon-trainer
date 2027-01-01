import SwiftUI
import TrainerCore

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var path: [String] = []
    @State private var sheet: Sheet?
    @State private var replans = false

    enum Sheet: Identifiable {
        case review(String), settings, checkIn(Feeling?), doToday(Session, Trainer.TodayOffer)
        var id: String {
            switch self {
            case let .review(id): "review" + id
            case .settings: "settings"
            case .checkIn: "check"
            case let .doToday(session, _): "today" + session.id
            }
        }
    }

    var body: some View {
        NavigationStack(path: $path) {
            if let trainer = model.trainer {
                page(trainer)
                    .navigationDestination(for: String.self) { id in
                        SessionView(id: id, review: { sheet = .review($0) }, doToday: doToday)
                    }
                    .sheet(item: $sheet) { sheet in
                        switch sheet {
                        case let .review(id): ReviewSheet(id: id)
                        case .settings: SettingsView()
                        case let .checkIn(feeling): CheckInSheet(feeling: feeling)
                        case let .doToday(session, offer): DoTodaySheet(session: session, offer: offer)
                        }
                    }
                    .fullScreenCover(isPresented: $replans) { SetupView(replacing: trainer) }
                    .onChange(of: model.link, initial: true) { follow() }
                    #if DEBUG
                    .onAppear { if Demo.opensSettings { sheet = .settings } }
                    #endif
            }
        }
    }

    /// Shows what a notification or a widget was tapped for.
    private func follow() {
        guard let link = model.link else { return }
        model.link = nil
        path = []
        switch link {
        case let .session(id): path = [id]
        case let .review(id): sheet = .review(id)
        }
    }

    private func page(_ trainer: Trainer) -> some View {
        let day = model.shownDay
        let isOver = day == trainer.plan.raceDay && trainer.race.map(trainer.isDone) == true
        return ScrollView {
            if isOver, let race = trainer.race { FinishedView(trainer: trainer, race: race) { replans = true } } else { content(trainer) }
        }
        .background(Theme.page)
        .foregroundStyle(Theme.ink)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if day != trainer.today, trainer.stage != .waiting || !trainer.sessions(on: trainer.today).isEmpty {
                    Button("Today") { withAnimation { model.shownDay = trainer.today } }.tint(isOver ? .white : Theme.green)
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") { sheet = .settings }.tint(isOver ? .white : Theme.green)
            }
        }
        .toolbarColorScheme(isOver ? .dark : nil, for: .navigationBar)
        .refreshable { await model.refresh() }
        .sensoryFeedback(.success, trigger: trainer.log.completions.count) { $1 > $0 }
    }

    private func content(_ trainer: Trainer) -> some View {
        let day = model.shownDay, sessions = trainer.sessions(on: day)
        let mood = trainer.mood(on: day)
        return VStack(spacing: 14) {
            SkyHeader(sky: mood == .rest ? .dusk : mood == .tired || mood == .ache ? .warm : .mint, mood: mood,
                      small: day.text(.full), title: greeting(trainer, day), text: trainer.verdict(on: day, body: model.body))
            VStack(spacing: 14) {
                WeekStrip(trainer: trainer)
                if let backup = model.foundBackup { BackupCard(backup: backup) }
                if day == trainer.today, let complaint = trainer.openComplaint {
                    VStack(alignment: .leading, spacing: 10) {
                        Text(complaint).font(.subheadline)
                        HStack {
                            Button("Better now") { model.setFeeling(.good, on: day) }.buttonStyle(.side)
                            Button("Still there") { sheet = .checkIn(nil) }.buttonStyle(.side)
                        }
                    }
                    .note()
                }
                // Above today's sessions, because below them it's off the screen.
                if day == trainer.today, !trainer.missed.isEmpty { MissedCard(trainer: trainer, open: { path.append($0.id) }, doToday: doToday) }
                if let first = sessions.first {
                    HeroCard(session: first, trainer: trainer, open: { path.append(first.id) }, rate: { sheet = .review(first.id) }, doToday: { doToday(first) })
                    ForEach(sessions.dropFirst()) { session in
                        SessionRow(session: session, trainer: trainer, open: { path.append(session.id) }, rate: { sheet = .review(session.id) }, doToday: { doToday(session) })
                    }
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack(spacing: 10) {
                            BadgeView(badge: .rest, size: 30)
                            Text(emptyTitle(trainer, day)).font(.headline)
                        }
                        Text(trainer.restText(on: day)).font(.subheadline).foregroundStyle(Theme.soft)
                    }
                    .card()
                }
                if day == trainer.today {
                    if let body = model.body, trainer.stage != .waiting { BodyCard(report: body, trainer: trainer) }
                    checkIn(trainer, day)
                }
                if trainer.stage == .finished {
                    Button("Plan your next race") { replans = true }.buttonStyle(.main)
                    if trainer.race.map(trainer.isDone) == true {
                        Button("Look back at your race") { withAnimation { model.shownDay = trainer.plan.raceDay } }.buttonStyle(.side)
                    }
                }
            }
            .padding(.horizontal, 20)
        }
        .padding(.bottom, 24)
    }

    private func emptyTitle(_ trainer: Trainer, _ day: Day) -> String {
        if trainer.log.feeling(on: day) == .pain { return "Rest" }
        return day < trainer.plan.start ? "Before the plan" : day > trainer.plan.raceDay ? "After the race" : "Rest day"
    }

    private func doToday(_ session: Session) {
        if let offer = model.trainer?.offerToday(session) { sheet = .doToday(session, offer) }
    }

    private func greeting(_ trainer: Trainer, _ day: Day) -> String {
        if trainer.stage == .waiting, day == trainer.plan.start { return "Your plan starts here" }
        guard day == trainer.today else { return day == trainer.plan.raceDay ? "Race day" : day.text(.weekday) }
        let hour = Calendar.current.component(.hour, from: model.now)
        let hello = hour < 12 ? "Good morning" : hour < 18 ? "Good afternoon" : "Good evening"
        return trainer.settings.name.isEmpty ? hello : hello + ", " + trainer.settings.name
    }

    @ViewBuilder private func checkIn(_ trainer: Trainer, _ day: Day) -> some View {
        let feeling = trainer.log.feeling(on: day), open = trainer.sessions(on: day).contains { !trainer.isDone($0) }
        if open || feeling != .good {
            VStack(alignment: .leading, spacing: 10) {
                Text("Anything I should know today?").font(.headline)
                Grid(horizontalSpacing: 10, verticalSpacing: 10) {
                    GridRow {
                        Button("All good") { model.setFeeling(.good, on: day) }.buttonStyle(SideButton(isOn: feeling == .good))
                        Button("Tired") { sheet = .checkIn(.tired) }.buttonStyle(SideButton(isOn: feeling == .tired))
                    }
                    GridRow {
                        Button("Ache or pain") { sheet = .checkIn(nil) }.buttonStyle(SideButton(isOn: feeling == .ache || feeling == .pain))
                        Button("Short on time") { sheet = .checkIn(.short) }.buttonStyle(SideButton(isOn: feeling == .short))
                    }
                }
                if feeling != .good {
                    Button("Go back to the original plan") { model.setFeeling(.good, on: day) }
                        .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity, minHeight: 44)
                }
            }
            .padding(.top, 6)
        }
    }
}

/// The week around the shown day. A ring fills in as sessions get done.
private struct WeekStrip: View {
    @Environment(AppModel.self) private var model
    let trainer: Trainer

    var body: some View {
        let plan = trainer.plan, week = min(max(plan.week(of: model.shownDay), 0), plan.weekCount - 1)
        VStack(spacing: 4) {
            HStack {
                arrow("chevron.left", "Previous week", week > 0) { move(-7) }
                Text("Week \(week + 1) of \(plan.weekCount), " + (week == plan.weekCount - 1 ? "race week" : plan.phase(week).rawValue.lowercased() + " phase"))
                    .font(.subheadline.weight(.semibold)).frame(maxWidth: .infinity)
                arrow("chevron.right", "Next week", week < plan.weekCount - 1) { move(7) }
            }
            HStack(spacing: 2) {
                ForEach(0 ..< 7, id: \.self) { index in
                    let day = plan.day(week: week, weekday: index)
                    DayButton(day: day, sessions: trainer.sessions(on: day), trainer: trainer, isOn: day == model.shownDay) { model.shownDay = day }
                }
            }
        }
    }

    private func move(_ days: Int) {
        let plan = trainer.plan
        withAnimation { model.shownDay = min(max(model.shownDay + days, plan.start), plan.monday(of: plan.weekCount - 1) + 6) }
    }

    private func arrow(_ symbol: String, _ label: String, _ enabled: Bool, _ action: @escaping () -> Void) -> some View {
        Button(action: action) { Image(systemName: symbol).font(.body.weight(.semibold)).frame(width: 44, height: 44) }
            .foregroundStyle(Theme.ink).disabled(!enabled).opacity(enabled ? 1 : 0.25).accessibilityLabel(label)
    }
}

private struct DayButton: View {
    let day: Day
    let sessions: [Session]
    let trainer: Trainer
    let isOn: Bool
    let pick: () -> Void

    var body: some View {
        Button(action: pick) {
            VStack(spacing: 4) {
                Text(Day.names[day.weekday]).font(.caption).foregroundStyle(day == trainer.today ? Theme.green : Theme.faint)
                    .fontWeight(day == trainer.today ? .bold : .regular)
                DayRing(day: day, trainer: trainer)
            }
            // Seven days have to fit side by side.
            .dynamicTypeSize(...DynamicTypeSize.xLarge)
            .padding(.vertical, 7)
            .frame(maxWidth: .infinity)
            .background(isOn ? Color(hex: 0xCBEADD) : .clear, in: .rect(cornerRadius: 14))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(day.text(.full) + ": " + (sessions.isEmpty ? "rest" : sessions.map { $0.title + (trainer.isDone($0) ? ", done" : "") }.joined(separator: ", ")))
        .accessibilityAddTraits(isOn ? [.isButton, .isSelected] : .isButton)
    }
}

private struct HeroCard: View {
    @Environment(AppModel.self) private var model
    let session: Session
    let trainer: Trainer
    let open: () -> Void
    let rate: () -> Void
    let doToday: () -> Void

    var body: some View {
        let done = trainer.log.completions[session.id]
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 12) {
                BadgeView(badge: session.badge, size: 44)
                VStack(alignment: .leading, spacing: 2) {
                    Text(session.title).font(.title2.weight(.semibold))
                    if let summary = session.summary(trainer.format) { Text(summary).font(.subheadline).foregroundStyle(Theme.soft) }
                    if let moved = session.movedText { Text(moved).font(.footnote).foregroundStyle(Theme.faint) }
                }
                Spacer(minLength: 0)
                if done != nil {
                    if session.activity == .run {
                        Image(systemName: "checkmark.circle.fill").font(.title).foregroundStyle(session.activity.color).accessibilityLabel("Done")
                    } else {
                        CheckButton(session: session, isDone: true, alignment: .trailing)
                    }
                }
            }
            if session.activity == .run { run(done) } else { other(done) }
            if trainer.offerToday(session) != nil { Button("Do this today", action: doToday).buttonStyle(.side) }
        }
        .card()
    }

    @ViewBuilder private func run(_ done: Completion?) -> some View {
        let figures = trainer.figures(for: session)
        if figures.isEmpty { RunShape(session: session) } else { WorkoutFigures(figures: figures) }
        if let done {
            Button("Session details", action: open).buttonStyle(.side)
            if trainer.log.effort(of: done) == nil { Button("How hard was it?", action: rate).buttonStyle(.side) }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                if let goal = session.goal { Text("\(Text("Goal: ").fontWeight(.semibold))\(goal)") }
                if let target = session.target, !session.isRace { Text("\(Text("Target: ").fontWeight(.semibold))\(target)") }
            }
            .font(.callout)
            Button("See the session", action: open).buttonStyle(.main)
        }
    }

    @ViewBuilder private func other(_ done: Completion?) -> some View {
        if done != nil {
            let figures = trainer.figures(for: session)
            if !figures.isEmpty { WorkoutFigures(figures: figures) }
        } else {
            Text("Do your own routine. Record it on your Watch, or tick it off here.").font(.callout)
            if session.day <= trainer.today { Button("Done") { withAnimation { model.finish(session) } }.buttonStyle(.main) }
            if let day = trainer.movedFrom(session) { PutBackButton(session: session, day: day, today: trainer.today) }
        }
    }
}

/// How hard a run is from start to end, with its length.
struct RunShape: View {
    let session: Session
    var height: CGFloat = 64

    var body: some View {
        VStack(spacing: 6) {
            EffortShape(stretches: session.shape, height: height)
            HStack {
                Text("Start")
                Spacer()
                if let minutes = session.minutes { Text("About " + TrainerCore.Formatter.duration(minutes)) }
            }
            .font(.caption).foregroundStyle(Theme.faint).accessibilityHidden(true)
        }
    }
}

struct PutBackButton: View {
    @Environment(AppModel.self) private var model
    let session: Session
    let day: Day
    let today: Day
    var body: some View {
        Button("Put it back on " + (day - today > 6 ? day.text(.full) : day.text(.weekday))) { withAnimation { model.putBack(session) } }.buttonStyle(.side)
    }
}

/// The circle that ticks a session off, or opens it again.
private struct CheckButton: View {
    @Environment(AppModel.self) private var model
    let session: Session
    let isDone: Bool
    /// Where the circle sits in the room for a finger.
    var alignment = Alignment.center
    var finished: () -> Void = {}

    var body: some View {
        Button {
            withAnimation { if isDone { model.reopen(session) } else { model.finish(session) } }
            if !isDone { finished() }
        } label: {
            Image(systemName: isDone ? "checkmark.circle.fill" : "circle").font(.title)
                .foregroundStyle(isDone ? session.activity.color : Color(hex: 0x74827C))
                .frame(width: 44, height: 44, alignment: alignment)
                .contentShape(.rect)
        }
        .buttonStyle(.plain)
        .accessibilityLabel(isDone ? "Mark \(session.title) not done" : "Mark \(session.title) done")
    }
}

/// A session after the day's first one. Only runs have a page of their own.
private struct SessionRow: View {
    @Environment(AppModel.self) private var model
    let session: Session
    let trainer: Trainer
    let open: () -> Void
    let rate: () -> Void
    let doToday: () -> Void

    var body: some View {
        let done = trainer.isDone(session), isRun = session.activity == .run
        VStack(spacing: 10) {
            HStack(spacing: 12) {
                let label = SessionLabel(session: session, trainer: trainer)
                if isRun { Button(action: open) { label }.buttonStyle(.plain) } else { label }
                if done || session.day <= trainer.today {
                    CheckButton(session: session, isDone: done) { if isRun { rate() } }
                } else if !isRun, trainer.offerToday(session) != nil {
                    Button("Do today", action: doToday).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.green).frame(minHeight: 44)
                }
            }
            let figures = trainer.figures(for: session)
            if !figures.isEmpty { WorkoutFigures(figures: figures) }
            if !isRun, trainer.isMissed(session) { Button("Do this today", action: doToday).buttonStyle(.side) }
            if !isRun, let day = trainer.movedFrom(session) { PutBackButton(session: session, day: day, today: trainer.today) }
        }
        .card(padding: 12)
    }
}

/// What was left open on the days before, to do it today after all. Only runs have a page of their own.
private struct MissedCard: View {
    let trainer: Trainer
    let open: (Session) -> Void
    let doToday: (Session) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Still open").font(.headline)
            ForEach(trainer.missed) { session in
                HStack(spacing: 12) {
                    let label = SessionLabel(session: session, trainer: trainer, note: "From " + (session.day == trainer.today - 1 ? "yesterday" : session.day.text(.weekday)))
                    if session.activity == .run { Button { open(session) } label: { label }.buttonStyle(.plain) } else { label }
                    Button("Do today") { doToday(session) }.font(.subheadline.weight(.semibold)).foregroundStyle(Theme.green).frame(minHeight: 44)
                        .accessibilityLabel("Do \(session.title) today")
                }
            }
        }
        .card(padding: 14)
    }
}

/// A session's badge, name and length in a row.
private struct SessionLabel: View {
    let session: Session
    let trainer: Trainer
    /// Said in place of where the session was moved from.
    var note: String?

    var body: some View {
        HStack(spacing: 12) {
            BadgeView(badge: session.badge, size: 36)
            VStack(alignment: .leading, spacing: 1) {
                Text(session.title).font(.body.weight(.semibold))
                if let summary = session.summary(trainer.format) { Text(summary).font(.footnote).foregroundStyle(Theme.faint) }
                if let note = note ?? session.movedText { Text(note).font(.footnote).foregroundStyle(Theme.faint) }
            }
            Spacer(minLength: 0)
        }
        .contentShape(.rect)
    }
}

/// What Apple Health says about this morning. Parts without data stay away.
private struct BodyCard: View {
    let report: BodyReport
    let trainer: Trainer

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your body this morning").font(.headline)
            HStack(alignment: .top, spacing: 14) {
                if let sleep = report.sleep {
                    column("Sleep", hours(sleep.last), sleep.text) {
                        HStack(alignment: .bottom, spacing: 3) {
                            ForEach(Array(sleep.nights.enumerated()), id: \.offset) { index, night in
                                RoundedRectangle(cornerRadius: 3)
                                    .fill(index == sleep.nights.count - 1 ? Activity.strength.color : Color(hex: 0xC5C9F6))
                                    .frame(maxWidth: 10).frame(height: max(4, 44 * min(1, night / 9)))
                            }
                        }
                    }
                }
                if let pulse = report.pulse {
                    column("Resting pulse", "\(Int(pulse.value.rounded()))", pulse.text) {
                        GeometryReader { area in
                            let usual = pulse.usual ?? pulse.value - 5 ... pulse.value + 5
                            let low = min(usual.lowerBound, pulse.value) - 4, high = max(usual.upperBound, pulse.value) + 4
                            let y = { (value: Double) in area.size.height * (high - value) / (high - low) }
                            if pulse.usual != nil {
                                RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0xFBE3D6))
                                    .frame(height: y(usual.lowerBound) - y(usual.upperBound)).offset(y: y(usual.upperBound))
                            }
                            Circle().fill(Activity.yoga.color).stroke(.white, lineWidth: 2).frame(width: 11, height: 11)
                                .position(x: area.size.width - 10, y: y(pulse.value))
                        }
                    }
                }
                let load = trainer.load
                column("Last 7 days", trainer.format.distance(load.km, whole: true), load.text) {
                    ZStack(alignment: .bottom) {
                        Arc(to: 1).stroke(Color(hex: 0xD3EFE4), style: .init(lineWidth: 8, lineCap: .round))
                        Arc(to: min(1, load.share / 1.5)).stroke(Activity.run.color, style: .init(lineWidth: 8, lineCap: .round))
                    }
                    .padding(4)
                }
            }
            Text("From Apple Health").font(.footnote).foregroundStyle(Theme.faint)
        }
        .card()
    }

    private func hours(_ hours: Double) -> String {
        let minutes = Int((hours * 60).rounded())
        return "\(minutes / 60) h \(String(format: "%02d", minutes % 60))"
    }

    private func column(_ name: String, _ value: String, _ verdict: String, @ViewBuilder _ chart: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(name).font(.footnote).foregroundStyle(Theme.faint)
            Text(value).font(.title3.weight(.semibold)).monospacedDigit()
            chart().frame(maxWidth: .infinity, alignment: .leading).frame(height: 46).accessibilityHidden(true)
            Text(verdict).font(.footnote.weight(.semibold))
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .combine)
    }
}

nonisolated private struct Arc: Shape {
    let to: Double
    func path(in rect: CGRect) -> Path {
        let radius = min(rect.width / 2, rect.height)
        return Path { $0.addArc(center: CGPoint(x: rect.midX, y: rect.maxY), radius: radius, startAngle: .degrees(180), endAngle: .degrees(180 + 180 * max(0.01, to)), clockwise: false) }
    }
}

/// Shows the planned and the changed day together. Nothing changes until it's accepted.
struct CheckInSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    /// `nil` asks how bad the ache is first.
    @State var feeling: Feeling?

    var body: some View {
        if let trainer = model.trainer {
            VStack(alignment: .leading, spacing: 16) {
                if let feeling {
                    if let proposal = trainer.proposal(for: feeling, on: trainer.today) {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(proposal.title).font(.title3.weight(.semibold))
                            Text(proposal.why).font(.subheadline)
                        }
                        Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 12) {
                            GridRow {
                                Text("Planned").foregroundStyle(Theme.soft)
                                SessionLines(lines: proposal.planned).foregroundStyle(Theme.soft)
                            }
                            GridRow {
                                Text("Instead").fontWeight(.semibold)
                                SessionLines(lines: proposal.instead).fontWeight(.semibold)
                            }
                        }
                        .font(.subheadline)
                        HStack {
                            Button("Change today") { model.setFeeling(feeling, on: trainer.today); dismiss() }.buttonStyle(.main)
                            Button("Keep the plan") { dismiss() }.buttonStyle(.side)
                        }
                    } else {
                        Text("Nothing is left to change today").font(.title3.weight(.semibold))
                        Text(feeling == .pain
                            ? "I have noted the pain and will ask again tomorrow. If it has not settled in two or three days, see a physio or doctor before running again."
                            : "I have noted it and will keep it in mind for your weekly review.").font(.subheadline)
                        Button("OK") { model.setFeeling(feeling, on: trainer.today); dismiss() }.buttonStyle(.main)
                    }
                } else {
                    Text("How bad is it?").font(.title3.weight(.semibold))
                    Button("Mild. I move normally") { feeling = .ache }.buttonStyle(.side)
                    Button("It changes how I walk or run") { feeling = .pain }.buttonStyle(.side)
                }
            }
            .foregroundStyle(Theme.ink)
            .padding(20)
            .padding(.top, 14)
            .frame(maxWidth: .infinity, alignment: .leading)
            .fittedSheet()
        }
    }
}

/// Shows what changes when a session of another day is done today. Nothing changes until it's accepted.
struct DoTodaySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let session: Session
    let offer: Trainer.TodayOffer

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                Text("Do this today?").font(.title3.weight(.semibold))
                Text(offer.text).font(.subheadline)
            }
            if let caution = offer.caution {
                Label(caution, systemImage: "exclamationmark.triangle").font(.subheadline).note()
            }
            Grid(alignment: .topLeading, horizontalSpacing: 12, verticalSpacing: 12) {
                GridRow {
                    Text("Today").fontWeight(.semibold)
                    SessionLines(lines: offer.today).fontWeight(.semibold)
                }
                if !offer.after.isEmpty {
                    GridRow {
                        Text(session.day - offer.move.to > 6 ? session.day.text(.short) : session.day.text(.weekday)).foregroundStyle(Theme.soft)
                        SessionLines(lines: offer.after).foregroundStyle(Theme.soft)
                    }
                }
            }
            .font(.subheadline)
            HStack {
                Button("Do it today") { withAnimation { model.doToday(session) }; dismiss() }.buttonStyle(.main)
                Button("Keep the plan") { dismiss() }.buttonStyle(.side)
            }
        }
        .foregroundStyle(Theme.ink)
        .padding(20)
        .padding(.top, 14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .fittedSheet()
    }
}

extension View {
    /// Makes a sheet as tall as its content.
    func fittedSheet() -> some View { modifier(FittedSheet()) }
}

private struct FittedSheet: ViewModifier {
    @State private var height = 300.0
    func body(content: Content) -> some View {
        ScrollView {
            content.onGeometryChange(for: Double.self) { $0.size.height } action: { height = $0 }
        }
        .scrollBounceBehavior(.basedOnSize)
        .presentationDetents([.height(height)])
        .presentationDragIndicator(.visible)
    }
}
