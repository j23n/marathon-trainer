import SwiftUI
import TrainerCore

struct TodayView: View {
    @Environment(AppModel.self) private var model
    @State private var path: [String] = []
    @State private var sheet: Sheet?

    enum Sheet: Identifiable {
        case review(String), settings, checkIn(Feeling?), doToday(Session, Trainer.BringForward)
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
            }
        }
    }

    private func page(_ trainer: Trainer) -> some View {
        let day = model.shownDay, sessions = trainer.sessions(on: day)
        let mood = trainer.mood(on: day)
        return ScrollView {
            VStack(spacing: 14) {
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
                    if let first = sessions.first {
                        HeroCard(session: first, trainer: trainer, line: trainer.line(on: day), open: { path.append(first.id) },
                                 rate: { sheet = .review(first.id) }, doToday: { doToday(first) })
                        ForEach(sessions.dropFirst()) { session in
                            SessionRow(session: session, trainer: trainer, open: { path.append(session.id) }) { sheet = .review(session.id) }
                        }
                    } else {
                        VStack(alignment: .leading, spacing: 6) {
                            Text(day < trainer.plan.start ? "Before the plan" : day > trainer.plan.raceDay ? "After the race" : "Rest day").font(.headline)
                            Text(trainer.line(on: day)).font(.subheadline).foregroundStyle(Theme.soft)
                        }
                        .card()
                    }
                    if day == trainer.today {
                        if let body = model.body { BodyCard(report: body, trainer: trainer) }
                        checkIn(trainer, day)
                    }
                    if trainer.stage == .finished {
                        Button("Plan your next race") { sheet = .settings }.buttonStyle(.main)
                    }
                }
                .padding(.horizontal, 20)
            }
            .padding(.bottom, 24)
        }
        .background(Theme.page)
        .foregroundStyle(Theme.ink)
        .toolbar {
            ToolbarItem(placement: .topBarLeading) {
                if day != trainer.today, trainer.stage != .waiting || !trainer.sessions(on: trainer.today).isEmpty {
                    Button("Today") { withAnimation { model.shownDay = trainer.today } }
                }
            }
            ToolbarItem(placement: .topBarTrailing) {
                Button("Settings", systemImage: "gearshape") { sheet = .settings }
            }
        }
        .refreshable { await model.refresh() }
        .sensoryFeedback(.success, trigger: trainer.log.completions.count) { $1 > $0 }
    }

    private func doToday(_ session: Session) {
        if let offer = model.trainer?.bringForward(session) { sheet = .doToday(session, offer) }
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
                ZStack {
                    if sessions.isEmpty { Circle().stroke(Color(hex: 0xDFE8E3), lineWidth: 5) }
                    ForEach(Array(sessions.enumerated()), id: \.element.id) { index, session in
                        let share = 1 / Double(sessions.count), gap = sessions.count > 1 ? 0.03 : 0
                        Circle().trim(from: Double(index) * share + gap, to: Double(index + 1) * share - gap)
                            .stroke(trainer.isDone(session) ? session.activity.color : session.activity.paleColor, lineWidth: 5)
                            .rotationEffect(.degrees(-90))
                    }
                    Text("\(day.components.day ?? 0)").font(.subheadline.weight(.semibold)).monospacedDigit()
                }
                .frame(width: 35, height: 35)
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
    let session: Session
    let trainer: Trainer
    let line: String
    let open: () -> Void
    let rate: () -> Void
    let doToday: () -> Void

    var body: some View {
        let done = trainer.log.completions[session.id]
        VStack(alignment: .leading, spacing: 14) {
            HStack(alignment: .firstTextBaseline) {
                VStack(alignment: .leading, spacing: 3) {
                    Text(session.title).font(.title2.weight(.semibold))
                    Text(session.summary(trainer.format)).font(.subheadline).foregroundStyle(Theme.soft)
                    if let run = trainer.recorded(session) { Text(run).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.green) }
                }
                Spacer()
                if done != nil {
                    Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(session.activity.color).accessibilityLabel("Done")
                } else {
                    Circle().fill(session.activity.color).frame(width: 12, height: 12).accessibilityHidden(true)
                }
            }
            if !session.shape.isEmpty {
                VStack(spacing: 6) {
                    EffortShape(stretches: session.shape)
                    HStack {
                        Text("Start")
                        Spacer()
                        Text("About \(session.minutes) min")
                    }
                    .font(.caption).foregroundStyle(Theme.faint).accessibilityHidden(true)
                }
            }
            Text(line).font(.callout)
            if let target = session.target {
                Text("\(Text("Target: ").fontWeight(.semibold))\(target)").font(.subheadline)
            }
            Button(done == nil ? "See the session" : "Done, see it again", action: open).buttonStyle(.main)
            if let done, done.effort == nil {
                Button("How hard was it?", action: rate).buttonStyle(.side)
            }
            if trainer.bringForward(session) != nil {
                Button("Do this today", action: doToday).buttonStyle(.side)
            }
        }
        .card()
    }
}

private struct SessionRow: View {
    @Environment(AppModel.self) private var model
    let session: Session
    let trainer: Trainer
    let open: () -> Void
    let review: () -> Void

    var body: some View {
        let done = trainer.isDone(session)
        HStack(spacing: 12) {
            Button(action: open) {
                HStack(spacing: 12) {
                    Capsule().fill(session.activity.color).frame(width: 9, height: 34)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(session.title).font(.body.weight(.semibold))
                        Text(session.summary(trainer.format)).font(.footnote).foregroundStyle(Theme.faint)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(.rect)
            }
            .buttonStyle(.plain)
            if done || session.day <= trainer.today {
                Button {
                    if done { model.reopen(session) } else { model.finish(session); review() }
                } label: {
                    Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.title)
                        .foregroundStyle(done ? session.activity.color : Color(hex: 0x74827C))
                        .frame(width: 44, height: 44)
                }
                .buttonStyle(.plain)
                .accessibilityLabel(done ? "Mark \(session.title) not done" : "Mark \(session.title) done")
            }
        }
        .card(padding: 12)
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
                                SessionLines(texts: proposal.planned).foregroundStyle(Theme.soft)
                            }
                            GridRow {
                                Text("Instead").fontWeight(.semibold)
                                SessionLines(texts: proposal.instead).fontWeight(.semibold)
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

/// Shows what changes when a later session is done today. Nothing changes until it's accepted.
struct DoTodaySheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let session: Session
    let offer: Trainer.BringForward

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
                    SessionLines(texts: offer.today).fontWeight(.semibold)
                }
                GridRow {
                    Text(session.day - offer.move.to > 6 ? session.day.text(.short) : session.day.text(.weekday)).foregroundStyle(Theme.soft)
                    SessionLines(texts: offer.after.isEmpty ? ["Rest"] : offer.after).foregroundStyle(Theme.soft)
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

private struct SessionLines: View {
    let texts: [String]
    var body: some View {
        VStack(alignment: .leading, spacing: 4) { ForEach(texts, id: \.self) { Text($0) } }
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
