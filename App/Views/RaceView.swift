import SwiftUI
import TrainerCore

struct RaceView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            if let trainer = model.trainer {
                ScrollView {
                    page(trainer, RacePlan(plan: trainer.plan, target: trainer.settings.target, on: max(trainer.today, trainer.plan.start)))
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
        return "\(name) in " + (days < 14 ? days == 1 ? "1 day" : "\(days) days" : "\(days / 7) weeks") + ". I have your pacing ready."
    }

    private func page(_ trainer: Trainer, _ race: RacePlan) -> some View {
        let format = trainer.format, target = trainer.settings.target
        return VStack(spacing: 14) {
            SkyHeader(mood: .medal, small: "Race day", title: trainer.plan.raceDay.text(.long), text: countdown(trainer))
            VStack(spacing: 14) {
                Choice(options: [(0, "Ambitious"), (1, "Realistic"), (2, "Cautious")], selection: Binding { target } set: { new in model.update { $0.target = new } })
                VStack(alignment: .leading, spacing: 2) {
                    Text(["Possible if training goes well", "My recommendation today", "A pace you can count on"][min(max(target, 0), 2)]).font(.footnote).foregroundStyle(Theme.onDeep)
                    Text(TrainerCore.Formatter.hours(race.time)).font(.system(size: 52, weight: .semibold)).monospacedDigit().contentTransition(.numericText())
                    Text("\(format.pace(race.pace)) on average").font(.callout)
                }
                .foregroundStyle(.white)
                .padding(16)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(Theme.deep, in: .rect(cornerRadius: 20))
                if let latest = trainer.estimates.last?.middle, latest < trainer.plan.pace(on: trainer.today).finish[1] - 60 {
                    Text("Your recent runs point to \(TrainerCore.Formatter.hours(latest)). This page follows once you update your paces in Progress.")
                        .font(.subheadline).note()
                }
                VStack(alignment: .leading, spacing: 10) {
                    Text("Pace plan").font(.headline)
                    Text("Taller is faster. Dots are gels.").font(.footnote).foregroundStyle(Theme.faint)
                    course(race)
                    HStack {
                        Text("Start")
                        Spacer()
                        Text(format.distance(trainer.settings.distance.km))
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
                StepRow(title: "Carbs per hour", value: "\(trainer.settings.carbs) g", canLower: trainer.settings.carbs > 30, canRaise: trainer.settings.carbs < 90) { by in
                    model.update { $0.carbs = min(90, max(30, $0.carbs + by * 5)) }
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text((race.gelCount == 1 ? "1 gel" : "\(race.gelCount) gels") + ", one every \(race.minutesBetweenGels) min").font(.headline)
                    Text("Based on gels with 25 g of carbs, starting 30 minutes in. On long runs, “Take a gel” shows up on your Watch every half hour so you can practice.").font(.subheadline).foregroundStyle(Theme.soft)
                }
                .card()
            }
            .padding(.horizontal, 20)
        }
        .padding(.bottom, 24)
    }

    private func course(_ race: RacePlan) -> some View {
        let slow = race.splits.map(\.factor).max() ?? 1, fast = race.splits.map(\.factor).min() ?? 1
        let total = race.splits.last?.to ?? 1
        return GeometryReader { area in
            let width = area.size.width - 9
            VStack(spacing: 10) {
                HStack(alignment: .bottom, spacing: 3) {
                    ForEach(race.splits) { split in
                        let speed = (slow - split.factor) / max(0.0001, slow - fast)
                        RoundedRectangle(cornerRadius: 8).fill(Theme.heat(0.35 + speed * 0.6))
                            .frame(width: width * (split.to - split.from) / total, height: 84 * (0.42 + speed * 0.58))
                    }
                }
                .frame(height: 84, alignment: .bottom)
                ZStack(alignment: .leading) {
                    Capsule().fill(Color(hex: 0xDCE7E2)).frame(height: 2)
                    ForEach(race.gels, id: \.self) { Circle().fill(Activity.yoga.color).frame(width: 10, height: 10).offset(x: $0 * width - 5) }
                }
                .frame(height: 12)
            }
        }
        .frame(height: 106)
        .accessibilityElement()
        .accessibilityLabel("Pace by section of the race, with \(race.gelCount) gels")
    }
}
