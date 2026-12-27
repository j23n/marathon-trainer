import SwiftUI
import TrainerCore

/// Opens the list of finished sessions, once there is one.
struct CompletedTile: View {
    let count: Int

    var body: some View {
        if count > 0 {
            NavigationLink { CompletedView() } label: { label }.buttonStyle(.plain)
        } else {
            label
        }
    }

    private var label: some View {
        HStack(spacing: 12) {
            HStack(spacing: -9) {
                ForEach([Badge.easy, .strength, .yoga], id: \.self) { badge in
                    BadgeView(badge: badge, size: 30).padding(2).background(.white, in: .rect(cornerRadius: 11))
                }
            }
            .opacity(count > 0 ? 1 : 0.35)
            VStack(alignment: .leading, spacing: 1) {
                Text("Completed workouts").font(.headline)
                Text(count > 0 ? "\(count) so far" : "Your first one will show up here.").font(.footnote).foregroundStyle(Theme.faint)
            }
            Spacer(minLength: 0)
            if count > 0 {
                Image(systemName: "chevron.right").font(.subheadline.weight(.semibold)).foregroundStyle(Color(hex: 0xA9B4AF)).accessibilityHidden(true)
            }
        }
        .card(padding: 14)
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }
}

/// Every finished session of the plan, newest first.
struct CompletedView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dynamicTypeSize) private var size

    var body: some View {
        if let trainer = model.trainer {
            let weeks = trainer.completedWeeks, sessions = weeks.flatMap(\.sessions)
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 12) {
                    Title("Completed workouts")
                    // Side by side, large text has no room.
                    let layout = size.isAccessibilitySize ? AnyLayout(VStackLayout(spacing: 10)) : AnyLayout(HStackLayout(spacing: 10))
                    layout {
                        total("\(sessions.count)", "workouts")
                        total(trainer.format.distance(weeks.reduce(0) { $0 + $1.km }, whole: true), "running")
                        total("\(sessions.filter { $0.completion.activity != .run }.count)", "other")
                    }
                    ForEach(weeks) { section($0, trainer.format) }
                }
                .padding(.horizontal, 20)
                .padding(.bottom, 24)
            }
            .background(Theme.page)
            .foregroundStyle(Theme.ink)
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    private func total(_ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            Text(value).font(.title2.weight(.semibold)).monospacedDigit()
            Text(name).font(.footnote).foregroundStyle(Theme.faint)
        }
        .lineLimit(1)
        .minimumScaleFactor(0.6)
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }

    private func section(_ week: CompletedWeek, _ format: TrainerCore.Formatter) -> some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(alignment: .firstTextBaseline) {
                Text("Week \(week.week + 1)").font(.headline).accessibilityAddTraits(.isHeader)
                Spacer()
                if week.km > 0 { Text(format.distance(week.km, whole: true)).font(.footnote).foregroundStyle(Theme.faint) }
            }
            VStack(spacing: 0) {
                ForEach(week.sessions) { session in
                    if session.id != week.sessions.first?.id { Divider() }
                    row(session, format)
                }
            }
            .card(padding: 14)
        }
        .padding(.top, 6)
    }

    private func row(_ session: CompletedSession, _ format: TrainerCore.Formatter) -> some View {
        let day = session.completion.day
        return HStack(spacing: 12) {
            BadgeView(badge: session.badge, size: 36)
            VStack(alignment: .leading, spacing: 2) {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(session.completion.title).font(.subheadline.weight(.semibold))
                    Spacer(minLength: 0)
                    Text(Day.names[day.weekday] + " " + day.text(.short)).font(.footnote).foregroundStyle(Theme.faint).fixedSize()
                }
                Text(session.text(format)).font(.footnote).foregroundStyle(Theme.soft).monospacedDigit()
            }
        }
        .padding(.vertical, 12)
        .accessibilityElement(children: .combine)
    }
}
