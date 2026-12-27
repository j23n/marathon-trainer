import SwiftUI
import TrainerCore

/// The weekly review: how it went, how the target moved, and one suggestion.
struct ProgressPage: View {
    @Environment(AppModel.self) private var model
    @State private var bar: Int?

    var body: some View {
        NavigationStack {
            if let trainer = model.trainer {
                ScrollView {
                    if trainer.hasHistory { history(trainer) } else { empty(trainer) }
                }
                .background(Theme.page)
                .foregroundStyle(Theme.ink)
            }
        }
    }

    private func empty(_ trainer: Trainer) -> some View {
        VStack(spacing: 16) {
            SkyHeader(mood: .wave, small: "Your progress", title: trainer.stage == .waiting ? "Your first week is still ahead" : "Your first week has begun", text: "I will have something to show you after your first session.")
            Text("Once you have trained, this shows how your finish estimate moves and whether running, strength and yoga stay in balance.")
                .font(.subheadline).foregroundStyle(Theme.soft).card().padding(.horizontal, 20)
            CompletedTile(count: trainer.log.completions.count).padding(.horizontal, 20)
        }
    }

    private func history(_ trainer: Trainer) -> some View {
        let week = trainer.finishedWeek, review = trainer.review(week ?? 0), estimates = trainer.estimates
        let isSlower = week.flatMap { trainer.targetMove(after: $0) }.map { $0.to.goal > ($0.from?.goal ?? .infinity) } == true
        let isGood = (review.done[.run] ?? 1) >= 0.8 && !isSlower
        return VStack(spacing: 14) {
            SkyHeader(mood: isGood && week != nil ? .cheer : .ready, small: week.map { "Review of week \($0 + 1)" } ?? "Week 1 so far", title: week == nil ? "Your first week" : review.title,
                      text: week == nil ? "Your first review comes on Monday." : review.text)
            VStack(spacing: 14) {
                if let answer = trainer.log.answers[review.week] {
                    Text(answer ? "Done. Your plan is changed from this week on." : "Understood. Your plan stays as it is.").font(.subheadline).note()
                } else if let offer = review.offer {
                    OfferCard(offer: offer, format: trainer.format) { accept in withAnimation { model.answer(review, accept: accept) } }
                }
                if let week, trainer.log.keptPaces.contains(week + 1), let pace = trainer.pace {
                    Text("Understood. Your target stays at \(trainer.format.pace(pace.goal)).").font(.subheadline).note()
                } else if let week, let move = trainer.targetMove(after: week) {
                    MoveCard(move: move, trainer: trainer) { withAnimation { model.keepTarget(from: move.week) } }
                }
                rings(review)
                if let now = estimates.last {
                    FinishCard(estimate: now, start: estimates.first?.middle) {
                        Funnel(points: estimates, trainer: trainer).padding(.horizontal, 16).padding(.top, 12).padding(.bottom, 14).background(.white)
                    }
                } else {
                    FeelNote()
                }
                if week != nil { weeks(trainer) }
                CompletedTile(count: trainer.log.completions.count)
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

/// Tells a beginner when their paces and finish time come.
struct FeelNote: View {
    var body: some View {
        HStack(spacing: 12) {
            MascotView(mood: .ready, width: 76)
            Text("No pace needed. You run by feel at first. After two weeks I work out your paces and a finish time from your runs.").font(.subheadline)
        }
        .note()
        .accessibilityElement(children: .combine)
    }
}

/// A name with its old value crossed out and the new one next to it.
private struct ChangeRow: View {
    let change: Offer.Change
    var body: some View {
        HStack(spacing: 8) {
            Text(change.name).foregroundStyle(Theme.soft).frame(maxWidth: .infinity, alignment: .leading)
            Text(change.from).foregroundStyle(Theme.faint).strikethrough()
            Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(Color(hex: 0x8A938F))
            Text(change.to).font(.headline).frame(minWidth: 52, alignment: .trailing)
        }
        .font(.subheadline).monospacedDigit()
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(change.name)
        .accessibilityValue("\(change.to) instead of \(change.from)")
    }
}

/// The mascot's face with a heading, then white room for the details, then buttons.
private struct AdviceCard<Details: View, Buttons: View>: View {
    let small: String
    let title: String
    @ViewBuilder let details: Details
    @ViewBuilder let buttons: Buttons

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack(spacing: 12) {
                MascotFace(size: 40)
                VStack(alignment: .leading, spacing: 0) {
                    Text(small).font(.footnote).foregroundStyle(Theme.faint)
                    Text(title).font(.title3.weight(.semibold)).accessibilityAddTraits(.isHeader)
                }
            }
            VStack(alignment: .leading, spacing: 8) { details }
                .padding(.horizontal, 14).padding(.vertical, 12)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(.white, in: .rect(cornerRadius: 16))
            buttons
        }
        .note()
    }
}

/// A change to the plan that waits for a yes.
private struct OfferCard: View {
    let offer: Offer
    let format: TrainerCore.Formatter
    let answer: (Bool) -> Void

    var body: some View {
        AdviceCard(small: "My suggestion", title: offer.title) {
            if let text = offer.text { Text(text).font(.subheadline).foregroundStyle(Theme.soft) }
            if let ran = offer.ran, let planned = offer.planned {
                HStack {
                    Text("Last two weeks").foregroundStyle(Theme.soft)
                    Spacer()
                    Text("\(format.number(ran)) of \(format.distance(planned, whole: true))").fontWeight(.semibold)
                }
                .font(.subheadline)
                GeometryReader { area in
                    Capsule().fill(Color(hex: 0xCDEBDF))
                    Capsule().fill(Activity.run.color).frame(width: area.size.width * min(1, ran / max(1, planned)))
                }
                .frame(height: 10)
                .accessibilityHidden(true)
            }
            ForEach(offer.changes) { ChangeRow(change: $0) }
            if let caution = offer.caution {
                Label(caution, systemImage: "exclamationmark.triangle").font(.footnote).foregroundStyle(Color(hex: 0x7A3B0B))
            }
        } buttons: {
            HStack {
                Button(offer.accept) { answer(true) }.buttonStyle(.main)
                Button(offer.decline) { answer(false) }.buttonStyle(.side)
            }
        }
    }
}

/// How the target pace moved by itself, with a way to keep the old one.
private struct MoveCard: View {
    let move: TargetMove
    let trainer: Trainer
    let keep: () -> Void

    var body: some View {
        let format = trainer.format, km = trainer.settings.distance.km
        AdviceCard(small: move.from == nil ? "Your first target" : "Your target moved", title: format.pace(move.to.goal)) {
            Text(move.reason).font(.subheadline).foregroundStyle(Theme.soft)
            if let from = move.from {
                ChangeRow(change: .init(name: "Target pace", from: short(from.goal), to: short(move.to.goal)))
                ChangeRow(change: .init(name: "Finish", from: TrainerCore.Formatter.hours(from.goal * km), to: TrainerCore.Formatter.hours(move.to.goal * km)))
            }
        } buttons: {
            if let from = move.from { Button("Keep " + format.pace(from.goal), action: keep).buttonStyle(.side) }
        }
    }

    private func short(_ pace: Double) -> String { trainer.format.pace(pace).components(separatedBy: " ")[0] }
}
