import SwiftUI
import TrainerCore
import WidgetKit

struct TodayWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Today", provider: PlanProvider()) { TodayWidgetView(entry: $0) }
            .configurationDisplayName("Today")
            .description("What is on today, and how your week is going.")
            .supportedFamilies([.systemSmall, .systemMedium, .systemLarge, .accessoryRectangular, .accessoryInline])
            .contentMarginsDisabled()
    }
}

private struct TodayWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: PlanEntry

    var body: some View {
        if let trainer = entry.trainer {
            let sessions = trainer.sessions(on: trainer.today)
            switch family {
            case .accessoryInline: Text(inline(trainer, sessions)).widget(.today)
            case .accessoryRectangular: rectangle(trainer, sessions).widget(.today, background: .clear)
            case .systemMedium: MediumDay(trainer: trainer, sessions: sessions).widget(.today)
            case .systemLarge: LargeDay(trainer: trainer, sessions: sessions).widget(.today)
            default: small(trainer, sessions)
            }
        } else {
            NoPlan().widget(.today)
        }
    }

    private func inline(_ trainer: Trainer, _ sessions: [Session]) -> String {
        if trainer.isDone(trainer.today) { return "All done today" }
        return sessions.first { !trainer.isDone($0) }?.text(trainer.format) ?? trainer.emptyTitle
    }

    private func rectangle(_ trainer: Trainer, _ sessions: [Session]) -> some View {
        let open = sessions.filter { !trainer.isDone($0) }
        return VStack(alignment: .leading, spacing: 0) {
            if let first = open.first {
                Text(first.title).font(.headline).widgetAccentable()
                Text(first.km.map { trainer.format.distance($0) } ?? "Your own routine")
                if open.count > 1 { Text("Then " + TrainerCore.Formatter.list(open.dropFirst().map(\.title))).foregroundStyle(.secondary) }
            } else {
                Text(sessions.isEmpty ? trainer.emptyTitle : "All done").font(.headline).widgetAccentable()
                Text(trainer.tomorrow == nil ? "Nothing planned tomorrow" : "Tomorrow").foregroundStyle(.secondary)
                if let next = trainer.tomorrow { Text(next).foregroundStyle(.secondary) }
            }
        }
        .lineLimit(1)
        .minimumScaleFactor(0.8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    @ViewBuilder private func small(_ trainer: Trainer, _ sessions: [Session]) -> some View {
        if sessions.isEmpty {
            corner(.rest) {
                Text(trainer.today.text(.weekday)).font(.footnote.weight(.semibold)).foregroundStyle(Activity.strength.strongColor)
                Text(trainer.emptyTitle).font(.subheadline.weight(.semibold)).padding(.top, 8)
                Text(trainer.tomorrow == nil ? "Nothing planned tomorrow" : "Tomorrow").font(.footnote).foregroundStyle(Theme.soft).padding(.top, 6)
                if let next = trainer.tomorrow { Text(next).font(.footnote.weight(.semibold)).foregroundStyle(Theme.soft).lineLimit(1).minimumScaleFactor(0.75) }
            }
            .widget(.today, background: LinearGradient(colors: [Color(hex: 0xE3E5FC), Color(hex: 0xF6F6FF)], startPoint: .top, endPoint: .bottom))
        } else if trainer.isDone(trainer.today) {
            corner(.cheer) {
                HStack {
                    Text("Today").font(.footnote.weight(.semibold)).foregroundStyle(Theme.green)
                    Spacer()
                    Image(systemName: "checkmark.circle.fill").font(.title2).foregroundStyle(Activity.run.color)
                }
                Text("All done. Nice work.").font(.subheadline.weight(.semibold)).padding(.top, 8).frame(maxWidth: 90, alignment: .leading)
            }
            .widget(.today)
        } else if let first = sessions.first(where: { !trainer.isDone($0) }), first.shape.isEmpty {
            corner(.ready, width: 60) {
                HStack {
                    Text("Today").font(.footnote.weight(.semibold)).foregroundStyle(Theme.green)
                    Spacer()
                    BadgeView(badge: first.badge, size: 28)
                }
                Text(TrainerCore.Formatter.list(sessions.filter { !trainer.isDone($0) }.map(\.title))).font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8).padding(.top, 8)
                Text("Your own routine").font(.footnote).foregroundStyle(Theme.faint).padding(.top, 2)
            }
            .widget(.today)
        } else if let first = sessions.first(where: { !trainer.isDone($0) }) {
            VStack(alignment: .leading, spacing: 0) {
                HStack {
                    Text("Today").font(.footnote.weight(.semibold)).foregroundStyle(Theme.green)
                    Spacer()
                    BadgeView(badge: first.badge, size: 28)
                }
                EffortShape(stretches: first.shape, height: 34).padding(.top, 10).padding(.bottom, 8)
                Text(first.title).font(.subheadline.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
                Text(trainer.detail([first] + sessions.filter { !trainer.isDone($0) && $0.id != first.id })).font(.footnote).foregroundStyle(Theme.faint).lineLimit(2).minimumScaleFactor(0.8)
                Spacer(minLength: 0)
            }
            .padding(14)
            .foregroundStyle(Theme.ink)
            .widget(.today)
        }
    }

    /// Words at the top, with the mascot in the lower right corner.
    private func corner(_ mood: Mood, width: CGFloat = 74, @ViewBuilder _ words: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 0) { words() }
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            .padding(14)
            .background(alignment: .bottomTrailing) { MascotImage(mood: mood, width: width).padding(.trailing, 8).offset(y: 6) }
            .foregroundStyle(Theme.ink)
    }
}

/// Seven rings, one for each day of this week.
private struct WeekRow: View {
    let trainer: Trainer
    var body: some View {
        HStack(spacing: 0) {
            ForEach(0 ..< 7, id: \.self) { weekday in
                let day = trainer.plan.day(week: trainer.week, weekday: weekday), isToday = day == trainer.today
                VStack(spacing: 4) {
                    Text(Day.names[weekday].prefix(1)).font(.caption.weight(isToday ? .bold : .regular)).foregroundStyle(isToday ? Theme.green : Theme.faint)
                    DayRing(day: day, trainer: trainer)
                }
                .frame(maxWidth: .infinity)
            }
        }
        .dynamicTypeSize(...DynamicTypeSize.large)
    }
}

private struct MediumDay: View {
    let trainer: Trainer
    let sessions: [Session]

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 1) {
                    Text(sessions.first?.title ?? trainer.emptyTitle).font(.headline).lineLimit(1)
                    Text(sessions.isEmpty ? trainer.tomorrowLine : trainer.isDone(trainer.today) ? "All done. Nice work." : trainer.detail(sessions)).font(.footnote).foregroundStyle(Theme.faint).lineLimit(1)
                }
                Spacer(minLength: 8)
                MascotFace(size: 32)
            }
            Spacer(minLength: 4)
            WeekRow(trainer: trainer)
            Text("Week \(trainer.week + 1) of \(trainer.plan.weekCount), \(trainer.format.distance(trainer.plannedKm(trainer.week), whole: true))").font(.caption).foregroundStyle(Theme.faint).padding(.top, 8)
        }
        .padding(.horizontal, 16).padding(.vertical, 14)
        .foregroundStyle(Theme.ink)
    }
}

private struct LargeDay: View {
    let trainer: Trainer
    let sessions: [Session]

    var body: some View {
        VStack(spacing: 0) {
            HStack(alignment: .top) {
                VStack(alignment: .leading, spacing: 2) {
                    Text(trainer.today.text(.full)).font(.footnote).foregroundStyle(Theme.onSky)
                    Text(sessions.first?.title ?? trainer.emptyTitle).font(.title2.weight(.semibold)).lineLimit(2).minimumScaleFactor(0.8)
                    Text(sessions.first?.summary(trainer.format) ?? (sessions.isEmpty ? trainer.tomorrow.map { "Tomorrow\n" + $0 } ?? "Nothing planned tomorrow" : "Your own routine")).font(.subheadline).foregroundStyle(Color(hex: 0x24332D))
                }
                Spacer(minLength: 100)
            }
            .padding(16)
            .frame(height: 122, alignment: .top)
            .background(alignment: .bottomTrailing) {
                ZStack(alignment: .bottomTrailing) {
                    LinearGradient(colors: [Color(hex: 0xC4ECDD), Color(hex: 0xEDF8F2)], startPoint: .top, endPoint: .bottom)
                    Hills(far: true).fill(Color(hex: 0xA5DCC6)).frame(height: 56)
                    Hills(far: false).fill(Color(hex: 0x6FC6A5)).frame(height: 34)
                    MascotImage(mood: trainer.mood(on: trainer.today), width: 88).padding(.trailing, 12).padding(.bottom, 2)
                }
            }
            VStack(alignment: .leading, spacing: 10) {
                if sessions.count < 2, sessions.first?.shape.isEmpty != false {
                    // One session without a run is all said above, which leaves room for the days ahead.
                    Text("Coming up").font(.footnote.weight(.semibold)).foregroundStyle(Theme.green)
                    DayRows(trainer: trainer, days: 1 ... 3, isShort: false)
                } else if let first = sessions.first {
                    if !first.shape.isEmpty { EffortShape(stretches: first.shape, height: 50) }
                    if let target = first.target { Text("\(Text("Target: ").fontWeight(.semibold))\(target)").font(.subheadline).lineLimit(1).minimumScaleFactor(0.7) }
                    ForEach(first.activity == .run ? Array(sessions.dropFirst().prefix(2)) : Array(sessions.prefix(3))) { session in
                        Divider()
                        HStack(spacing: 10) {
                            BadgeView(badge: session.badge)
                            Text(session.title).font(.subheadline.weight(.semibold))
                            Spacer()
                            let done = trainer.isDone(session)
                            Image(systemName: done ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(done ? session.activity.color : Color(hex: 0x74827C))
                        }
                    }
                }
                Spacer(minLength: 0)
                WeekRow(trainer: trainer)
            }
            .padding(.horizontal, 16).padding(.vertical, 12)
        }
        .foregroundStyle(Theme.ink)
    }
}

extension Trainer {
    /// What today is when nothing is planned.
    var emptyTitle: String { today < plan.start ? "Before the plan" : today > plan.raceDay ? "After the race" : "Rest day" }

    /// "Hills, 6 km", or `nil` when nothing is planned tomorrow.
    var tomorrow: String? { sessions(on: today + 1).first?.text(format) }
    var tomorrowLine: String { tomorrow.map { "Tomorrow: " + $0 } ?? "Nothing planned tomorrow" }
}

struct NextDaysWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "NextDays", provider: PlanProvider()) { entry in
            if let trainer = entry.trainer { NextDays(trainer: trainer).widget(.today) } else { NoPlan().widget(.today) }
        }
        .configurationDisplayName("Next three days")
        .description("Today and the two days after it.")
        .supportedFamilies([.systemMedium])
        .contentMarginsDisabled()
    }
}

private struct NextDays: View {
    let trainer: Trainer

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Next three days").font(.footnote.weight(.semibold)).foregroundStyle(Theme.green)
                Spacer()
                Text(trainer.countdown).font(.footnote).foregroundStyle(Theme.faint)
            }
            // Smaller iPhones have smaller widgets, with room for one line a day.
            ViewThatFits(in: .vertical) {
                DayRows(trainer: trainer, days: 0 ... 2, isShort: false)
                DayRows(trainer: trainer, days: 0 ... 2, isShort: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, 16).padding(.vertical, 12)
        .foregroundStyle(Theme.ink)
        .dynamicTypeSize(...DynamicTypeSize.large)
    }
}

/// Days below each other with their sessions, on two lines at most, or on one when it's short.
private struct DayRows: View {
    let trainer: Trainer
    /// Counted from today.
    let days: ClosedRange<Int>
    let isShort: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 5) {
            ForEach(Array(days), id: \.self) { ahead in
                let day = trainer.today + ahead
                HStack(alignment: .top, spacing: 8) {
                    Text(Day.names[day.weekday]).fontWeight(ahead == 0 ? .bold : .regular).foregroundStyle(ahead == 0 ? Theme.green : Theme.faint).frame(width: 34, alignment: .leading)
                    VStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(lines(trainer.sessions(on: day)).enumerated()), id: \.offset) { _, line in SessionLines(lines: [line], size: 16) }
                    }
                }
            }
        }
        .font(.footnote)
        .lineLimit(1)
        .minimumScaleFactor(0.85)
    }

    private func lines(_ sessions: [Session]) -> [Line] {
        guard let first = sessions.first else { return [.rest] }
        let others = sessions.dropFirst().map(\.title), line = first.line(trainer.format)
        if others.isEmpty { return [line] }
        if isShort { return [Line(badge: line.badge, text: first.title + ", then " + TrainerCore.Formatter.list(others))] }
        return [line, Line(badge: sessions[1].badge, text: TrainerCore.Formatter.list(others))]
    }
}
