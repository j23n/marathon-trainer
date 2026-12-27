import SwiftUI
import TrainerCore

struct RaceView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            if let trainer = model.trainer {
                ScrollView {
                    page(trainer, RacePlan(plan: trainer.plan, on: max(trainer.today, trainer.plan.start)))
                }
                .background(Theme.page)
                .foregroundStyle(Theme.ink)
            }
        }
    }

    private func countdown(_ trainer: Trainer) -> String {
        let days = trainer.plan.raceDay - trainer.today, name = trainer.settings.distance.name
        if days < 0 { return "It is done. I hope it was a good one." }
        if days == 0 { return "Today is the day. Start slowly." }
        return "\(name) in " + (days < 14 ? days == 1 ? "1 day" : "\(days) days" : "\((days + 3) / 7) weeks") + "." + (trainer.pace == nil ? "" : " I have your pacing ready.")
    }

    private func page(_ trainer: Trainer, _ race: RacePlan?) -> some View {
        VStack(spacing: 14) {
            SkyHeader(mood: .medal, small: "Race day", title: trainer.plan.raceDay.text(.long), text: countdown(trainer))
            VStack(spacing: 14) {
                if let race {
                    target(trainer, race)
                    VStack(alignment: .leading, spacing: 10) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Closing in on your target").font(.headline)
                            Text(trainer.today >= trainer.plan.raceDay ? "The range has closed. This is your pace." : "The range narrows every week until race day.").font(.footnote).foregroundStyle(Theme.faint)
                        }
                        Funnel(points: trainer.estimates, trainer: trainer)
                    }
                    .card()
                    paces(trainer, race)
                } else {
                    FeelNote()
                }
            }
            .padding(.horizontal, 20)
        }
        .padding(.bottom, 24)
    }

    private func target(_ trainer: Trainer, _ race: RacePlan) -> some View {
        let first = trainer.estimates.first?.middle ?? race.time, hasMoved = abs(first - race.time) >= 30
        let start = trainer.format.pace(first / trainer.settings.distance.km), now = trainer.format.pace(race.pace)
        return VStack(alignment: .leading, spacing: 2) {
            Text("Your target").font(.footnote).foregroundStyle(Theme.onDeep)
            HStack(alignment: .firstTextBaseline, spacing: 10) {
                Text(TrainerCore.Formatter.hours(race.time)).font(.system(size: 52, weight: .semibold))
                Text(now).font(.title3.weight(.semibold))
            }
            .monospacedDigit()
            Text(hasMoved ? "You started at \(start). Your training moved it to \(now)." : "I adjust it every week, from how your training goes.").font(.subheadline).foregroundStyle(Theme.onDeep)
        }
        .foregroundStyle(.white)
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.deep, in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .combine)
    }

    private func paces(_ trainer: Trainer, _ race: RacePlan) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Pace plan").font(.headline)
            Text("Taller is faster.").font(.footnote).foregroundStyle(Theme.faint)
            course(race)
            HStack {
                Text("Start")
                Spacer()
                Text(trainer.format.distance(trainer.settings.distance.km))
            }
            .font(.caption).foregroundStyle(Theme.faint)
            ForEach(race.splits) { split in
                Divider()
                HStack {
                    Text(split.name).fontWeight(.semibold).frame(maxWidth: .infinity, alignment: .leading)
                    Text(split.paceText).foregroundStyle(Theme.soft).frame(maxWidth: .infinity, alignment: .leading)
                    Text(split.clock).fontWeight(.semibold).frame(width: 70, alignment: .trailing)
                }
                .font(.subheadline).monospacedDigit()
                .accessibilityElement(children: .combine)
            }
        }
        .card()
    }

    private func course(_ race: RacePlan) -> some View {
        let slow = race.splits.map(\.factor).max() ?? 1, fast = race.splits.map(\.factor).min() ?? 1
        let total = race.splits.last?.to ?? 1
        return GeometryReader { area in
            HStack(alignment: .bottom, spacing: 3) {
                ForEach(race.splits) { split in
                    let speed = (slow - split.factor) / max(0.0001, slow - fast)
                    RoundedRectangle(cornerRadius: 8).fill(Theme.heat(0.35 + speed * 0.6))
                        .frame(width: (area.size.width - 9) * (split.to - split.from) / total, height: 84 * (0.42 + speed * 0.58))
                }
            }
            .frame(height: 84, alignment: .bottom)
        }
        .frame(height: 84)
        .accessibilityElement()
        .accessibilityLabel("Pace by section of the race")
    }
}
