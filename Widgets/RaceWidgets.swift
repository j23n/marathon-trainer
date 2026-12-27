import SwiftUI
import TrainerCore
import WidgetKit

struct CountdownWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Countdown", provider: PlanProvider()) { CountdownView(entry: $0) }
            .configurationDisplayName("Countdown")
            .description("How many days are left until your race.")
            .supportedFamilies([.systemSmall, .accessoryCircular])
            .contentMarginsDisabled()
    }
}

private struct CountdownView: View {
    @Environment(\.widgetFamily) private var family
    let entry: PlanEntry

    var body: some View {
        if let trainer = entry.trainer {
            let days = max(0, trainer.plan.raceDay - trainer.today)
            if family == .accessoryCircular {
                let all = max(1, trainer.plan.raceDay - trainer.plan.start)
                Dial(value: "\(days)", name: days == 1 ? "day" : "days", share: 1 - min(1, Double(days) / Double(all))).widget(.race, background: .clear)
            } else {
                VStack(alignment: .leading, spacing: 0) {
                    let name = trainer.settings.distance.name
                    Text(days > 0 ? name + " in" : name).font(.footnote.weight(.semibold)).foregroundStyle(Theme.onDeep)
                    Text(days > 0 ? "\(days)" : trainer.stage == .raceDay ? "Today" : "Done").font(.system(size: days > 0 ? 52 : 36, weight: .semibold)).minimumScaleFactor(0.7)
                    if days > 0 { Text(days == 1 ? "day" : "days").font(.subheadline.weight(.semibold)) }
                    Spacer(minLength: 0)
                    if let pace = trainer.pace, days > 0 {
                        Text("Target \(TrainerCore.Formatter.hours(pace.goal * trainer.settings.distance.km))").font(.footnote).foregroundStyle(Theme.onDeep)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .padding(14)
                .background(alignment: .bottomTrailing) { MascotImage(mood: .medal, width: 70).padding(.trailing, 6).offset(y: 6) }
                .foregroundStyle(.white)
                .widget(.race, background: Theme.deep)
            }
        } else {
            NoPlan().widget(.today)
        }
    }
}

/// A number in a ring for the Lock Screen.
private struct Dial: View {
    let value: String
    let name: String
    let share: Double
    var body: some View {
        Gauge(value: min(1, max(0, share))) { Text(name) } currentValueLabel: { Text(value).minimumScaleFactor(0.6) }
            .gaugeStyle(.accessoryCircular)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(value + " " + name)
    }
}

struct WeekWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Week", provider: PlanProvider()) { entry in
            if let trainer = entry.trainer {
                let sessions = (0 ..< 7).flatMap { trainer.sessions(on: trainer.plan.day(week: trainer.week, weekday: $0)) }
                let done = sessions.filter(trainer.isDone).count
                Dial(value: "\(done)/\(sessions.count)", name: "week", share: Double(done) / Double(max(1, sessions.count))).widget(.today, background: .clear)
            } else {
                NoPlan().widget(.today)
            }
        }
        .configurationDisplayName("This week")
        .description("How many of this week’s sessions are done.")
        .supportedFamilies([.accessoryCircular])
    }
}

struct FinishWidget: Widget {
    var body: some WidgetConfiguration {
        StaticConfiguration(kind: "Finish", provider: PlanProvider()) { FinishWidgetView(entry: $0) }
            .configurationDisplayName("Finish estimate")
            .description("How fast you could finish, and how far you have come.")
            .supportedFamilies([.systemSmall, .systemMedium])
            .contentMarginsDisabled()
    }
}

private struct FinishWidgetView: View {
    @Environment(\.widgetFamily) private var family
    let entry: PlanEntry

    var body: some View {
        if let trainer = entry.trainer, let now = trainer.estimates.last {
            let start = trainer.estimates.first?.middle ?? now.middle, isSmall = family == .systemSmall
            let gain = Int(((start - now.middle) / 60).rounded(.down))
            VStack(alignment: .leading, spacing: 0) {
                VStack(alignment: .leading, spacing: 0) {
                    HStack {
                        Text("Finish estimate").font(.footnote.weight(.semibold)).foregroundStyle(Theme.green)
                        Spacer(minLength: 0)
                        if !isSmall { Text(trainer.countdown).font(.footnote) }
                    }
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(TrainerCore.Formatter.hours(now.middle)).font(.system(size: isSmall ? 40 : 34, weight: .semibold)).monospacedDigit().foregroundStyle(Theme.ink)
                        if !isSmall, now.high > now.low { Text(TrainerCore.Formatter.hours(now.low) + " to " + TrainerCore.Formatter.hours(now.high)).font(.subheadline) }
                    }
                    if isSmall { Text(gain >= 1 ? "\(gain) min faster" : trainer.countdown).font(.footnote) }
                }
                .foregroundStyle(Theme.onSky)
                .padding(.horizontal, isSmall ? 14 : 16).padding(.top, 12)
                Spacer(minLength: 0)
                FinishScene(estimate: now, start: isSmall ? nil : start, height: isSmall ? 64 : 80, mascotWidth: isSmall ? 34 : 44)
            }
            .widget(.progress, background: LinearGradient(colors: [Color(hex: 0xD5F2E7), Color(hex: 0xF1FAF6)], startPoint: .top, endPoint: .bottom))
        } else if entry.trainer != nil {
            VStack(spacing: 8) {
                MascotImage(mood: .ready, width: 56)
                Text("Your finish time comes after two weeks of runs").font(.footnote.weight(.semibold)).multilineTextAlignment(.center)
            }
            .padding(12)
            .foregroundStyle(Theme.ink)
            .widget(.today)
        } else {
            NoPlan().widget(.today)
        }
    }
}
