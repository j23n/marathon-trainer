import SwiftUI
import TrainerCore
import WidgetKit

@main
struct TrainerWidgets: WidgetBundle {
    var body: some Widget {
        TodayWidget()
        NextDaysWidget()
        CountdownWidget()
        WeekWidget()
        FinishWidget()
    }
}

/// The plan as it is on one day.
nonisolated struct PlanEntry: TimelineEntry {
    let date: Date
    /// `nil` until a plan was made in the app.
    let trainer: Trainer?
}

/// Reads the plan's copy that the app leaves for the widgets. The app asks for a new timeline after every change.
nonisolated struct PlanProvider: TimelineProvider {
    func placeholder(in _: Context) -> PlanEntry { Self.example }

    func getSnapshot(in context: Context, completion: @escaping @Sendable (PlanEntry) -> Void) {
        let now = entry(from: Storage.forWidgets()?.peek(), at: .now)
        completion(context.isPreview && now.trainer == nil ? Self.example : now)
    }

    func getTimeline(in _: Context, completion: @escaping @Sendable (Timeline<PlanEntry>) -> Void) {
        let saved = Storage.forWidgets()?.peek(), today = Day(.now)
        // Every midnight brings a new day, also when the app isn't opened for a while.
        let dates = [Date.now] + (1 ... 6).map { (today + $0).date() }
        completion(Timeline(entries: dates.map { entry(from: saved, at: $0) }, policy: .after((today + 7).date())))
    }

    private func entry(from saved: Storage.Contents?, at date: Date) -> PlanEntry {
        PlanEntry(date: date, trainer: saved.map { Trainer($0.settings, log: $0.log, today: Day(date)) })
    }

    /// A made-up plan for the widget gallery, halfway to its race.
    private static var example: PlanEntry {
        let today = Day(.now), start = today.monday - 56
        return PlanEntry(date: .now, trainer: Trainer(PlanSettings(raceDay: start + 118, today: start), log: TrainingLog(), today: today))
    }
}

/// Stands in until there is a plan.
struct NoPlan: View {
    @Environment(\.widgetFamily) private var family
    var body: some View {
        switch family {
        case .accessoryInline, .accessoryCircular, .accessoryRectangular: Text("No plan yet")
        default:
            VStack(spacing: 8) {
                MascotImage(mood: .wave, width: 64)
                Text("Open the app to make a plan").font(.footnote.weight(.semibold)).multilineTextAlignment(.center)
            }
            .foregroundStyle(Theme.ink)
        }
    }
}

extension View {
    /// What every widget has: its background, and the page a tap opens.
    func widget(_ link: WidgetLink, background: some ShapeStyle = Color.white) -> some View {
        widgetURL(link.url).containerBackground(background, for: .widget)
    }
}

extension Trainer {
    /// "61 days to go"
    var countdown: String {
        let days = plan.raceDay - today
        return days > 1 ? "\(days) days to go" : days == 1 ? "Race day tomorrow" : days == 0 ? "Race day" : "Race done"
    }

    /// "9 km, then Core"
    func detail(_ sessions: [Session]) -> String {
        if sessions.count == 1, sessions[0].km == nil { return "Your own routine" }
        let others = sessions.dropFirst().map(\.title), km = sessions.first?.km.map { format.distance($0) }
        return [km, others.isEmpty ? nil : (km == nil ? "Then " : "then ") + TrainerCore.Formatter.list(others)].compactMap(\.self).joined(separator: ", ")
    }
}
