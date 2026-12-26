import Charts
import SwiftUI
import TrainerCore

/// The weekly review: how it went, how the estimate moved, and one suggestion.
struct ProgressPage: View {
    @Environment(AppModel.self) private var model
    @State private var bar: Int?

    var body: some View {
        NavigationStack {
            if let trainer = model.trainer {
                ScrollView {
                    if trainer.hasHistory { history(trainer) } else { empty }
                }
                .background(Theme.page)
                .foregroundStyle(Theme.ink)
            }
        }
    }

    private var empty: some View {
        VStack(spacing: 16) {
            SkyHeader(mood: .wave, small: "Your progress", title: "Your first week is still ahead", text: "I will have something to show you after your first session.")
            Text("Once you have trained, this shows how your finish estimate moves and whether running, strength and mobility stay in balance.")
                .font(.subheadline).foregroundStyle(Theme.soft).card().padding(.horizontal, 20)
        }
    }

    private func history(_ trainer: Trainer) -> some View {
        let week = trainer.finishedWeek, review = trainer.review(week ?? 0), estimates = trainer.estimates
        let gain = estimates[0].middle - estimates[estimates.count - 1].middle
        let title = week == nil ? "Your first week" : gain >= 60 ? "\(Int(gain / 60)) min faster than week 1" : gain <= -60 ? "A more careful target" : "Steady as planned"
        return VStack(spacing: 14) {
            SkyHeader(mood: (review.done[.run] ?? 1) >= 0.5 ? .cheer : .ready, small: week.map { "Review of week \($0 + 1)" } ?? "Week 1 so far", title: title,
                      text: week == nil ? "Your first review comes on Monday." : review.summary)
            VStack(spacing: 14) {
                if let suggestion = review.suggestion, trainer.log.answers[review.week] == nil {
                    VStack(alignment: .leading, spacing: 12) {
                        Text("\(Text("My suggestion: ").fontWeight(.semibold))\(suggestion.text)").font(.subheadline)
                        HStack {
                            Button(suggestion.accept) { withAnimation { model.answer(review, accept: true) } }.buttonStyle(.main)
                            Button(suggestion.decline) { withAnimation { model.answer(review, accept: false) } }.buttonStyle(.side)
                        }
                    }
                    .note()
                } else if let answer = trainer.log.answers[review.week] {
                    Text(answer ? "Done. Your plan is changed from this week on." : "Understood. Your plan stays as it is.").font(.subheadline).note()
                }
                rings(review)
                estimate(estimates)
                if week != nil { weeks(trainer) }
            }
            .padding(.horizontal, 20)
        }
        .padding(.bottom, 24)
    }

    private func rings(_ review: WeekReview) -> some View {
        let groups = WeekReview.Group.allCases.filter { review.done[$0] != nil }
        return HStack(spacing: 18) {
            ZStack {
                ForEach(Array(groups.enumerated()), id: \.element) { index, group in
                    let size = 119 - Double(index) * 32, share = review.done[group] ?? 0
                    Circle().stroke(group.color.opacity(0.18), lineWidth: 13).frame(width: size, height: size)
                    Circle().trim(from: 0, to: share).stroke(share > 0 ? group.color : .clear, style: .init(lineWidth: 13, lineCap: .round))
                        .rotationEffect(.degrees(-90)).frame(width: size, height: size)
                }
            }
            .frame(width: 132, height: 132)
            .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(groups, id: \.self) { group in
                    HStack(spacing: 10) {
                        Capsule().fill(group.color).frame(width: 9, height: 32)
                        VStack(alignment: .leading, spacing: 0) {
                            Text("\(Int(((review.done[group] ?? 0) * 100).rounded()))%").font(.title3.weight(.semibold)).monospacedDigit()
                            Text(group.name).font(.footnote).foregroundStyle(Theme.soft)
                        }
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Spacer(minLength: 0)
        }
        .card()
    }

    private func estimate(_ points: [EstimatePoint]) -> some View {
        let last = points[points.count - 1], gain = points[0].middle - last.middle
        return VStack(alignment: .leading, spacing: 10) {
            Text("Your finish estimate").font(.footnote).foregroundStyle(Theme.faint)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(TrainerCore.Formatter.hours(last.middle)).font(.system(size: 40, weight: .semibold)).monospacedDigit()
                Text(TrainerCore.Formatter.hours(last.low) + " to " + TrainerCore.Formatter.hours(last.high)).font(.footnote).foregroundStyle(Theme.faint)
                Spacer()
                if gain >= 60 {
                    Text("\(Int(gain / 60)) min faster").font(.footnote.weight(.semibold)).foregroundStyle(Color(hex: 0x00573F))
                        .padding(.horizontal, 10).padding(.vertical, 5).background(Theme.note, in: .capsule)
                }
            }
            if points.count > 1 {
                let low = points.map(\.low).min() ?? 0, high = points.map(\.high).max() ?? 1
                Chart(points) { point in
                    // Turned around, so that up is faster.
                    AreaMark(x: .value("Week", point.week), yStart: .value("Slow", -point.high), yEnd: .value("Fast", -point.low)).foregroundStyle(Activity.run.color.opacity(0.18))
                    LineMark(x: .value("Week", point.week), y: .value("Estimate", -point.middle)).foregroundStyle(Activity.run.color).lineStyle(.init(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                    if point.id == last.id { PointMark(x: .value("Week", point.week), y: .value("Estimate", -point.middle)).foregroundStyle(Activity.run.color).symbolSize(110) }
                }
                .chartYScale(domain: -high - 60 ... -low + 60)
                .chartXAxis(.hidden)
                .chartYAxis {
                    AxisMarks(values: .automatic(desiredCount: 3)) { value in
                        AxisGridLine()
                        AxisValueLabel { if let seconds = value.as(Double.self) { Text(TrainerCore.Formatter.hours(-seconds)) } }
                    }
                }
                .frame(height: 140)
                HStack {
                    Text("At the start: \(TrainerCore.Formatter.hours(points[0].middle))")
                    Spacer()
                    Text("Now: \(TrainerCore.Formatter.hours(last.middle))")
                }
                .font(.footnote).foregroundStyle(Theme.faint)
            }
            Text("Higher is faster. It moves when a recorded run beats the effort your paces come from, and the range narrows with every week you run as planned.").font(.footnote).foregroundStyle(Theme.faint)
        }
        .card()
    }

    private func weeks(_ trainer: Trainer) -> some View {
        let count = (trainer.finishedWeek ?? 0) + 1, picked = min(bar ?? count - 1, count - 1)
        let planned = (0 ..< count).map(trainer.plannedKm), done = (0 ..< count).map(trainer.doneKm)
        let top = max(1, (planned + done).max() ?? 1)
        return VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 2) {
                Text("Week \(picked + 1): \(trainer.format.distance(done[picked], whole: true)) of \(trainer.format.distance(planned[picked], whole: true))").font(.headline)
                Text("Solid is what you ran, pale is what was planned. Tap a week.").font(.footnote).foregroundStyle(Theme.faint)
            }
            HStack(alignment: .bottom, spacing: 5) {
                ForEach(0 ..< count, id: \.self) { week in
                    Button { bar = week } label: {
                        ZStack(alignment: .bottom) {
                            RoundedRectangle(cornerRadius: 6).fill(Color(hex: 0xCDEBDF)).frame(height: max(3, planned[week] / top * 106))
                            RoundedRectangle(cornerRadius: 6).fill(week == picked ? Color(hex: 0x00573F) : Activity.run.color).frame(height: done[week] / top * 106)
                        }
                        .frame(maxWidth: 34, maxHeight: .infinity, alignment: .bottom)
                        .contentShape(.rect)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Week \(week + 1): ran \(trainer.format.distance(done[week], whole: true)) of \(trainer.format.distance(planned[week], whole: true))")
                }
            }
            .frame(height: 110)
        }
        .card()
    }
}
