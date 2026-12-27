import SwiftUI
import TrainerCore

/// The whole road to race day, any week one tap away.
struct PlanView: View {
    @Environment(AppModel.self) private var model
    @State private var picked: Int?
    @State private var changesMix = false
    @State private var replans = false

    var body: some View {
        NavigationStack {
            if let trainer = model.trainer { page(trainer) }
        }
    }

    private func page(_ trainer: Trainer) -> some View {
        let plan = trainer.plan, week = picked ?? trainer.week, first = max(plan.monday(of: week), plan.start)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                VStack(alignment: .leading, spacing: 4) {
                    Title(plan.settings.plan.name + " " + (plan.settings.distance == .full ? "marathon" : "half"))
                    Text("Race day " + plan.raceDay.text(.full) + " " + String(plan.raceDay.components.year ?? 0)).font(.footnote).foregroundStyle(Theme.faint)
                }
                Hill(plan: plan, distances: (0 ..< plan.weekCount).map(trainer.plannedKm), now: trainer.stage == .training ? trainer.week : nil, week: Binding { week } set: { picked = $0 }).card(padding: 12)
                if plan.phase(trainer.week) != .taper { ClimbWarning(plan: plan) { replans = true } }
                HStack(alignment: .firstTextBaseline) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Week \(week + 1): \(plan.format.distance(trainer.plannedKm(week), whole: true))").font(.title2.weight(.semibold)).contentTransition(.numericText())
                        Text(plan.focus(week)).font(.footnote).foregroundStyle(Theme.faint)
                    }
                    Spacer()
                    Text(first.text(.short) + " to " + (plan.monday(of: week) + 6).text(.short)).font(.footnote).foregroundStyle(Theme.faint)
                }
                agenda(trainer, week)
                Button("Change strength, core and yoga") { changesMix = true }.buttonStyle(.side)
                if week < plan.weekCount - 1, plan.monday(of: week) + 6 >= trainer.today {
                    let easier = plan.easierWeeks.contains(week)
                    Button(easier ? "Put week \(week + 1) back to normal" : "Make week \(week + 1) easier") { withAnimation { model.toggleEasier(week) } }
                        .buttonStyle(SideButton(isOn: easier))
                    Text("For travel, illness or a rough week. It takes off about 30%, and the week after steps back up gently instead of trying to catch up.").font(.footnote).foregroundStyle(Theme.faint)
                }
            }
            .padding(20)
        }
        .background(Theme.page)
        .foregroundStyle(Theme.ink)
        .sheet(isPresented: $changesMix) { MixSheet(trainer: trainer) }
        .fullScreenCover(isPresented: $replans) { SetupView(replacing: trainer) }
        .sensoryFeedback(.selection, trigger: week)
    }

    private func agenda(_ trainer: Trainer, _ week: Int) -> some View {
        // The first week can begin in the middle.
        let days = (0 ..< 7).map { trainer.plan.day(week: week, weekday: $0) }.filter { $0 >= trainer.plan.start }
        return VStack(spacing: 0) {
            ForEach(days) { day in
                let sessions = trainer.sessions(on: day)
                if day != days.first { Divider() }
                Button {
                    model.shownDay = day
                    model.tab = .today
                } label: {
                    HStack(alignment: .top, spacing: 12) {
                        Text(Day.names[day.weekday]).font(.footnote).foregroundStyle(day == trainer.today ? Theme.green : Theme.faint)
                            .fontWeight(day == trainer.today ? .bold : .regular).fixedSize().frame(minWidth: 34, alignment: .leading).padding(.top, 4)
                        VStack(alignment: .leading, spacing: 6) {
                            if sessions.isEmpty { SessionLines(lines: [.rest]).foregroundStyle(Theme.faint) }
                            ForEach(sessions) { session in
                                HStack(spacing: 8) {
                                    SessionLines(lines: [session.line(trainer.format)])
                                    Spacer(minLength: 0)
                                    if trainer.isDone(session) {
                                        Image(systemName: "checkmark.circle.fill").foregroundStyle(session.activity.color).accessibilityLabel("Done")
                                    }
                                }
                            }
                        }
                        .font(.subheadline)
                        Spacer(minLength: 0)
                        Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Color(hex: 0xA9B4AF)).padding(.top, 6).accessibilityHidden(true)
                    }
                    .padding(.vertical, 12)
                    .contentShape(.rect)
                }
                .buttonStyle(.plain)
            }
        }
        .card(padding: 14)
    }
}

/// Weekly distance as a hill, with the mascot running along it.
private struct Hill: View {
    let plan: TrainingPlan
    let distances: [Double]
    let now: Int?
    @Binding var week: Int

    var body: some View {
        let top = distances.max() ?? 1
        VStack(alignment: .leading, spacing: 6) {
            Text("Running per week. Tap a week.").font(.footnote).foregroundStyle(Theme.faint)
            GeometryReader { area in
                let step = area.size.width / Double(plan.weekCount), base = area.size.height
                let points = distances.enumerated().map { CGPoint(x: (Double($0.offset) + 0.5) * step, y: base - 14 - $0.element / top * (base - 90)) }
                ZStack(alignment: .topLeading) {
                    Path { path in
                        path.move(to: CGPoint(x: points[0].x, y: base))
                        points.forEach { path.addLine(to: $0) }
                        path.addLine(to: CGPoint(x: points[points.count - 1].x, y: base))
                    }
                    .fill(.linearGradient(colors: [Activity.run.color.opacity(0.55), Activity.run.color.opacity(0.08)], startPoint: .top, endPoint: .bottom))
                    Path { $0.addLines(points) }.stroke(Activity.run.color, style: .init(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    ForEach(points.indices, id: \.self) { index in
                        Circle().fill(index == week ? Theme.ink : index == now ? Color(hex: 0xE0701F) : Activity.run.color)
                            .stroke(.white, lineWidth: index == week ? 2.5 : 0)
                            .frame(width: index == week ? 15 : 7, height: index == week ? 15 : 7)
                            .position(points[index])
                    }
                    MascotView(mood: week == plan.weekCount - 1 ? .medal : .run, width: 58)
                        .position(x: min(max(points[week].x, 26), area.size.width - 26), y: points[week].y - 40)
                        .animation(.snappy, value: week)
                        .allowsHitTesting(false)
                }
                .contentShape(.rect)
                .gesture(DragGesture(minimumDistance: 0).onChanged { week = min(plan.weekCount - 1, max(0, Int($0.location.x / step))) })
            }
            .frame(height: 210)
            HStack(spacing: 2) {
                GeometryReader { area in
                    HStack(spacing: 0) {
                        ForEach(plan.phaseLengths, id: \.phase) { phase, weeks in
                            Text(phase.rawValue).font(.caption).foregroundStyle(Theme.soft).lineLimit(1).minimumScaleFactor(0.7)
                                .frame(width: area.size.width * Double(weeks) / Double(plan.weekCount))
                                .overlay(alignment: .top) { Capsule().fill(Theme.line).frame(height: 2).padding(.horizontal, 3).offset(y: -4) }
                        }
                    }
                }
                .frame(height: 18)
            }
            .padding(.top, 6)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Running per week")
        .accessibilityValue("Week \(week + 1), \(plan.format.distance(distances[week], whole: true))")
        .accessibilityAdjustableAction { week = min(plan.weekCount - 1, max(0, week + ($0 == .increment ? 1 : -1))) }
    }
}
