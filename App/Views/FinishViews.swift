import SwiftUI
import TrainerCore

/// The finish estimate with the mascot on its way there.
struct FinishCard<More: View>: View {
    var title = "Your finish estimate"
    let estimate: EstimatePoint
    /// The estimate the plan started with.
    var start: Double?
    @ViewBuilder var more: More

    var body: some View {
        let gain = Int((((start ?? estimate.middle) - estimate.middle) / 60).rounded(.down))
        VStack(spacing: 0) {
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.footnote).foregroundStyle(Theme.onSky)
                HStack(alignment: .firstTextBaseline, spacing: 10) {
                    Text(TrainerCore.Formatter.hours(estimate.middle)).font(.system(size: 44, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
                    if estimate.high > estimate.low {
                        Text(TrainerCore.Formatter.hours(estimate.low) + " to " + TrainerCore.Formatter.hours(estimate.high)).font(.subheadline).foregroundStyle(Theme.onSky)
                    }
                    Spacer(minLength: 0)
                    if gain >= 1 {
                        Text("\(gain) min faster").font(.footnote.weight(.semibold)).foregroundStyle(.white)
                            .padding(.horizontal, 10).padding(.vertical, 5).background(Theme.green, in: .capsule)
                    }
                }
                .lineLimit(1)
                .minimumScaleFactor(0.8)
            }
            .padding([.horizontal, .top], 16)
            FinishScene(estimate: estimate, start: start)
            more
        }
        .background(LinearGradient(colors: [Color(hex: 0xD5F2E7), Color(hex: 0xF1FAF6)], startPoint: .top, endPoint: .bottom))
        .clipShape(.rect(cornerRadius: 20))
        .shadow(color: Color(hex: 0x0B3B2C).opacity(0.07), radius: 10, y: 5)
        .accessibilityElement(children: .combine)
    }
}

extension FinishCard where More == EmptyView {
    init(title: String = "Your finish estimate", estimate: EstimatePoint, start: Double? = nil) {
        self.init(title: title, estimate: estimate, start: start) { EmptyView() }
    }
}

/// How the range around the estimate narrows week by week, until only the target is left on race day.
struct Funnel: View {
    let points: [EstimatePoint]
    let trainer: Trainer

    private struct Band {
        let name: String
        let color: Color
        let value: KeyPath<EstimatePoint, Double>
    }

    private static let bands = [
        Band(name: "Ambitious", color: Color(hex: 0x00573F), value: \.low),
        Band(name: "Realistic", color: Color(hex: 0x0A9A6E), value: \.middle),
        Band(name: "Cautious", color: Color(hex: 0x8FD3BA), value: \.high),
    ]

    var body: some View {
        if let now = points.last {
            let weeks = trainer.plan.weekCount, isOver = now.week >= weeks
            VStack(spacing: 8) {
                Canvas { context, size in draw(context, size, now: now, weeks: weeks, isOver: isOver) }
                    .frame(height: 132)
                    .accessibilityHidden(true)
                if !isOver {
                    HStack(alignment: .top, spacing: 8) {
                        ForEach(Self.bands, id: \.name) { band in
                            let seconds = now[keyPath: band.value]
                            VStack(alignment: .leading, spacing: 1) {
                                HStack(spacing: 6) {
                                    Circle().fill(band.color).frame(width: 9, height: 9)
                                    Text(band.name).font(.footnote).foregroundStyle(Theme.soft)
                                }
                                Text(TrainerCore.Formatter.hours(seconds)).font(.headline).monospacedDigit()
                                Text(trainer.format.pace(seconds / trainer.settings.distance.km)).font(.footnote).monospacedDigit().foregroundStyle(Theme.faint)
                            }
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .accessibilityElement(children: .combine)
                        }
                    }
                }
            }
        }
    }

    private func draw(_ context: GraphicsContext, _ size: CGSize, now: EstimatePoint, weeks: Int, isOver: Bool) {
        let low = (points.map(\.low).min() ?? 0) - 60, high = (points.map(\.high).max() ?? 1) + 60
        let x = { (week: Int) in 8 + Double(week) / Double(max(1, weeks)) * (size.width - 34) }
        // Up is faster.
        let y = { (seconds: Double) in 12 + (size.height - 34) * (seconds - low) / (high - low) }
        let end = CGPoint(x: x(weeks), y: y(now.middle))
        let places = { (value: KeyPath<EstimatePoint, Double>) in points.map { CGPoint(x: x($0.week), y: y($0[keyPath: value])) } }
        let green = Activity.run.color

        var ahead = Path()
        ahead.addLines([CGPoint(x: x(now.week), y: y(now.low)), end, CGPoint(x: x(now.week), y: y(now.high))])
        context.fill(ahead, with: .color(green.opacity(0.1)))
        var behind = Path()
        behind.addLines(places(\.low) + places(\.high).reversed())
        context.fill(behind, with: .color(green.opacity(0.22)))

        for band in Self.bands {
            let line = places(band.value), isMiddle = band.name == "Realistic"
            var past = Path()
            past.addLines(line)
            context.stroke(past, with: .color(band.color), style: .init(lineWidth: isMiddle ? 3.5 : 2.5, lineCap: .round, lineJoin: .round))
            guard !isOver, let last = line.last else { continue }
            var next = Path()
            next.addLines([last, end])
            context.stroke(next, with: .color(band.color), style: .init(lineWidth: 2, lineCap: .round, dash: [2, 6]))
            let radius = isMiddle ? 6.0 : 4.0
            let dot = Path(ellipseIn: CGRect(x: last.x - radius, y: last.y - radius, width: radius * 2, height: radius * 2))
            context.fill(dot, with: .color(band.color))
            context.stroke(dot, with: .color(.white), lineWidth: 2)
        }

        let dark = Color(hex: 0x00573F)
        var flag = Path()
        flag.addLines([end, CGPoint(x: end.x, y: end.y - 24), CGPoint(x: end.x + 16, y: end.y - 24), CGPoint(x: end.x + 12, y: end.y - 18.5), CGPoint(x: end.x + 16, y: end.y - 13), CGPoint(x: end.x, y: end.y - 13)])
        context.fill(flag, with: .color(dark))
        context.stroke(flag, with: .color(dark), style: .init(lineWidth: 2, lineJoin: .round))
        let finish = Path(ellipseIn: CGRect(x: end.x - 4.5, y: end.y - 4.5, width: 9, height: 9))
        context.fill(finish, with: .color(.white))
        context.stroke(finish, with: .color(dark), lineWidth: 2.5)

        let label = { (text: String, x: Double, anchor: UnitPoint) in
            context.draw(Text(text).font(.system(size: 12)).foregroundStyle(Theme.faint), at: CGPoint(x: x, y: size.height), anchor: anchor)
        }
        if now.week == 0 || x(now.week) > 75 { label("Start", 8, .bottomLeading) }
        if now.week > 0, now.week < weeks - 2 { label("Now", x(now.week), .bottom) }
        label("Race day", size.width - 2, .bottomTrailing)
    }
}

/// Sets the easy pace and the target pace, or says that someone is a beginner.
struct PaceEditor: View {
    let format: TrainerCore.Formatter
    let distance: RaceDistance
    @Binding var choice: PaceChoice

    var body: some View {
        Choice(title: "How fast are you?", options: [(false, "I know my pace"), (true, "I am a beginner")], selection: $choice.isBeginner)
        if !choice.isBeginner {
            StepRow(title: "Easy pace now", value: format.pace(choice.easy), canLower: choice.easy > 240, canRaise: choice.easy < 660, step: changeEasy)
            StepRow(title: "Target pace for the race", value: format.pace(choice.target), canLower: choice.target > 170, canRaise: choice.target < 640) {
                choice.target = format.stepped(choice.target, by: $0)
            }
            Text("I adjust your target every week, from how your training goes.").font(.footnote).foregroundStyle(Theme.faint)
        }
    }

    /// The target follows until the person has picked one of their own.
    private func changeEasy(_ by: Int) {
        let follows = abs(choice.target - PaceChoice(easy: choice.easy, for: distance).target) < 4
        choice.easy = format.stepped(choice.easy, by: by)
        if follows { choice.target = format.stepped(PaceChoice(easy: choice.easy, for: distance).target, by: 0) }
    }
}

/// What the chosen target means as a finish time, and whether it's a sensible one.
struct TargetNote: View {
    let choice: PaceChoice
    let distance: RaceDistance

    var body: some View {
        let seconds = choice.target * distance.km, time = TrainerCore.Formatter.hours(seconds)
        if choice.isTooFast(for: distance) {
            VStack(alignment: .leading, spacing: 4) {
                Text("Your target means \(time)").font(.headline)
                Text("That is faster than I expect today. I start you at a realistic pace and raise it when your runs show you are ready.").font(.subheadline)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.orange, in: .rect(cornerRadius: 20))
            .accessibilityElement(children: .combine)
        } else {
            Text("Your target means \(time). That is " + (seconds > choice.estimate(for: distance).finish[2] ? "comfortable." : "realistic."))
                .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.green)
                .frame(maxWidth: .infinity).multilineTextAlignment(.center)
        }
    }
}

/// The five heart rate zones, with what each is for and the pace that goes with it.
struct ZoneCard: View {
    let format: TrainerCore.Formatter
    let lines: [ZoneLine]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Your training zones").font(.headline)
            ForEach(lines) { line in
                HStack(spacing: 12) {
                    Text("\(line.zone.rawValue)").font(.headline).foregroundStyle(line.zone.rawValue > 2 ? .white : Theme.ink)
                        .frame(width: 34, height: 34).background(Theme.heat(Double(line.zone.rawValue) / 5 - 0.1), in: .circle)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(line.beats ?? line.zone.name).font(.subheadline.weight(.semibold)).monospacedDigit()
                        Text(line.use).font(.footnote).foregroundStyle(Theme.soft)
                    }
                    Spacer(minLength: 0)
                    if let pace = line.pace {
                        Text((line.isMeasured ? "" : "about ") + format.pace(pace)).font(.subheadline).fontWeight(line.isMeasured ? .semibold : .regular)
                            .foregroundStyle(line.isMeasured ? Theme.ink : Theme.soft).monospacedDigit()
                    }
                }
                .accessibilityElement(children: .combine)
                .accessibilityLabel("\(line.zone.name), " + [line.beats, line.use, line.pace.map { (line.isMeasured ? "" : "about ") + format.pace($0) }].compactMap(\.self).joined(separator: ", "))
            }
            Text(note).font(.footnote).foregroundStyle(Theme.faint)
        }
        .card()
    }

    private var note: String {
        guard lines.contains(where: { $0.beats != nil }) else {
            if #available(iOS 27, *) { return "I could not read your zones from Apple Health. Your Watch still knows them and guides you by them." }
            return "Your Watch knows your zones and guides you by them. From iOS 27 on, I can read them too and learn your pace in each."
        }
        let source = "The zones come from Apple Health."
        if lines.contains(where: \.isMeasured) { return source + " The paces in bold are what you ran there in the last six weeks." }
        return lines.contains { $0.pace != nil } ? source + " The paces are estimates until your runs show them." : source
    }
}

/// The weekly distance up to the race, colored by phase.
struct RoadCard: View {
    let plan: TrainingPlan

    var body: some View {
        let km = (0 ..< plan.weekCount).map(plan.km), top = max(1, km.max() ?? 1), peak = km.firstIndex(of: top) ?? 0
        // The first few days say little when the plan starts in the middle of a week.
        let first = plan.firstWholeWeek
        let colors: [Phase: Color] = [.base: Color(hex: 0x8FD3BA), .build: Color(hex: 0x3DB68D), .peak: Color(hex: 0x0A9A6E), .taper: Color(hex: 0x8FD3BA)]
        VStack(alignment: .leading, spacing: 10) {
            HStack(alignment: .firstTextBaseline) {
                Text("The road to your race").font(.headline)
                Spacer()
                Text(plan.format.unit.rawValue + " per week").font(.footnote).foregroundStyle(Theme.faint)
            }
            GeometryReader { area in
                let step = area.size.width / Double(km.count)
                let points = km.enumerated().map { CGPoint(x: (Double($0.offset) + 0.5) * step, y: 96 - $0.element / top * 66) }
                ZStack(alignment: .topLeading) {
                    HStack(spacing: 0) {
                        ForEach(plan.phaseLengths, id: \.phase) { phase, weeks in
                            Rectangle().fill(colors[phase] ?? Theme.green).padding(.horizontal, 1.5).frame(width: Double(weeks) * step)
                        }
                    }
                    .mask {
                        Path { path in
                            path.move(to: CGPoint(x: 0, y: 100))
                            path.addLine(to: CGPoint(x: 0, y: points[0].y))
                            points.forEach { path.addLine(to: $0) }
                            path.addLine(to: CGPoint(x: area.size.width, y: points[points.count - 1].y))
                            path.addLine(to: CGPoint(x: area.size.width, y: 100))
                        }
                    }
                    Text(plan.format.number(km[first])).position(x: max(14, points[first].x), y: points[first].y - 11)
                    if peak > first + 1 { Text(plan.format.number(top)).position(x: points[peak].x, y: points[peak].y - 11) }
                    BadgeView(badge: .race).position(x: area.size.width - 13, y: 20)
                }
                .font(.footnote.weight(.semibold))
            }
            .frame(height: 100)
            HStack(alignment: .top, spacing: 8) {
                ForEach(plan.phaseLengths, id: \.phase) { phase, _ in
                    VStack(alignment: .leading, spacing: 1) {
                        Text(phase.rawValue).font(.footnote.weight(.semibold))
                        Text(phase.focus).font(.caption).foregroundStyle(Theme.soft)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        }
        .card()
        .accessibilityElement(children: .combine)
    }
}

/// Warns when the plan has to build up very fast, and is empty when it doesn't.
struct ClimbWarning: View {
    let plan: TrainingPlan
    let pickLater: () -> Void

    var body: some View {
        if let warning = plan.warning {
            let top = max(1, warning.longest.max() ?? 1), peak = warning.longest.firstIndex(of: top)
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 4) {
                        Text(warning.title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                        Text(warning.text).font(.subheadline).foregroundStyle(Color(hex: 0x4A3A2E))
                    }
                    Spacer(minLength: 0)
                    MascotView(mood: .tired, width: 84)
                }
                HStack(alignment: .bottom, spacing: 5) {
                    ForEach(Array(warning.longest.enumerated()), id: \.offset) { week, km in
                        VStack(spacing: 3) {
                            Text(week == 0 || week == peak ? plan.format.number(km) : " ").font(.footnote.weight(.semibold)).foregroundStyle(Color(hex: 0x8A3F08)).fixedSize()
                            RoundedRectangle(cornerRadius: 6).fill(km == top ? Activity.yoga.color : Color(hex: 0xF3B68C)).frame(height: km / top * 70)
                        }
                        .frame(maxWidth: .infinity)
                    }
                }
                .accessibilityHidden(true)
                Text("Longest run each week, in \(plan.format.unit.rawValue)").font(.caption).foregroundStyle(Color(hex: 0x6B5443))
                Button("Pick a later race", action: pickLater).buttonStyle(.side)
            }
            .padding(16)
            .background(LinearGradient(colors: [Theme.orange, Color(hex: 0xFFF7F0)], startPoint: .top, endPoint: .bottom), in: .rect(cornerRadius: 20))
            .shadow(color: Color(hex: 0x0B3B2C).opacity(0.07), radius: 10, y: 5)
        }
    }
}
