import SwiftUI
import TrainerCore

/// The day of the race, once it's done: the result, what it took, and a goodbye.
struct FinishedView: View {
    @Environment(AppModel.self) private var model
    let trainer: Trainer
    let race: Session
    let planNext: () -> Void
    @State private var halves: (first: Double, second: Double)?
    @State private var picture: Image?

    var body: some View {
        let totals = trainer.totals
        VStack(spacing: 20) {
            Celebration(trainer: trainer)
                .background(alignment: .top) { Color(hex: 0x004F3A).frame(height: 600).offset(y: -600) }
            VStack(alignment: .leading, spacing: 14) {
                if let halves { pacing(halves) }
                Text("How you got here").font(.headline).padding(.top, 4)
                HStack(spacing: 10) {
                    fact(.race, "\(totals.weeks)", "weeks")
                    fact(.long, trainer.format.distance(totals.km, whole: true), "running")
                    fact(.strength, "\(totals.sessions)", "sessions")
                }
                HStack(spacing: 12) {
                    MascotView(mood: .wave, width: 84)
                    VStack(alignment: .leading, spacing: 4) {
                        Text("Goodbye for now").font(.headline)
                        Text("It was a joy to train you. Eat, sleep and walk a little this week. When you want to run again, I will be here.").font(.subheadline)
                        Text(Mascot.name).font(.subheadline.weight(.semibold)).foregroundStyle(Theme.green)
                    }
                }
                .note()
                if let picture {
                    ShareLink(item: picture, preview: SharePreview(race.title, image: picture)) { Text("Share my race") }.buttonStyle(.main)
                }
                Button("Plan your next race", action: planNext).buttonStyle(.side)
                Button("Mark as not done") { withAnimation { model.reopen(race) } }
                    .font(.subheadline.weight(.semibold)).foregroundStyle(Theme.green).frame(maxWidth: .infinity, minHeight: 44)
            }
            .padding(.horizontal, 20)
        }
        .padding(.bottom, 24)
        .task(id: trainer.log.completions[race.id]) {
            let renderer = ImageRenderer(content: Celebration(trainer: trainer, isPicture: true).frame(width: 402))
            renderer.scale = 3
            picture = renderer.uiImage.map { Image(uiImage: $0) }
            if let id = trainer.log.completions[race.id]?.workoutID { halves = await model.halves(of: id) }
        }
    }

    private func pacing(_ halves: (first: Double, second: Double)) -> some View {
        let longest = max(halves.first, halves.second)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Your race").font(.headline)
            half("First half", halves.first, longest)
            half("Second half", halves.second, longest)
            Text(RaceResult.pacing(first: halves.first, second: halves.second)).font(.subheadline).foregroundStyle(Theme.soft)
        }
        .card()
    }

    private func half(_ name: String, _ seconds: Double, _ longest: Double) -> some View {
        HStack(spacing: 10) {
            Text(name).foregroundStyle(Theme.soft).frame(width: 92, alignment: .leading)
            GeometryReader { area in
                Capsule().fill(Color(hex: 0xE6ECE9))
                Capsule().fill(Activity.run.color).frame(width: area.size.width * seconds / max(1, longest))
            }
            .frame(height: 12)
            Text(TrainerCore.Formatter.clock(seconds)).fontWeight(.semibold).monospacedDigit().frame(width: 62, alignment: .trailing)
        }
        .font(.subheadline)
        .lineLimit(1)
        .minimumScaleFactor(0.7)
        .accessibilityElement(children: .combine)
    }

    private func fact(_ badge: Badge, _ value: String, _ name: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            BadgeView(badge: badge, size: 32).padding(.bottom, 6)
            Text(value).font(.title2.weight(.semibold)).monospacedDigit().lineLimit(1).minimumScaleFactor(0.6)
            Text(name).font(.footnote).foregroundStyle(Theme.faint)
        }
        .card(padding: 14)
        .accessibilityElement(children: .combine)
    }
}

/// The result under confetti. It's also the picture to share, which has no name on it.
private struct Celebration: View {
    let trainer: Trainer
    var isPicture = false
    @State private var hasFallen = false
    @Environment(\.accessibilityReduceMotion) private var still

    var body: some View {
        let result = trainer.raceResult, name = trainer.settings.name, settings = trainer.settings
        VStack(spacing: 2) {
            if isPicture { MascotImage(mood: .medal, width: 170) } else { MascotView(mood: .medal, width: 170) }
            Text(isPicture ? "I did it!" : name.isEmpty ? "You did it!" : "You did it, \(name)!").font(.title.weight(.semibold)).padding(.top, 6)
            Text(settings.distance.name + ", " + settings.raceDay.text(.long)).font(.subheadline).foregroundStyle(Theme.onDeep)
            if let result {
                Text(TrainerCore.Formatter.clock(result.seconds)).font(.system(size: 52, weight: .semibold)).monospacedDigit().padding(.top, 4)
                Text(trainer.format.pace(result.pace) + (isPicture ? "" : result.comparison.map { ", " + $0 } ?? "")).font(.subheadline).foregroundStyle(Theme.onDeep)
            }
        }
        .multilineTextAlignment(.center)
        .foregroundStyle(.white)
        .padding(.horizontal, 20)
        .padding(.top, isPicture ? 40 : 8)
        .padding(.bottom, 30)
        .frame(maxWidth: .infinity)
        .background {
            Confetti().offset(y: isPicture || hasFallen || still ? 0 : -400).opacity(isPicture || hasFallen || still ? 1 : 0)
        }
        // From top to bottom, so that it goes on from the plain color above it.
        .background(LinearGradient(colors: [Color(hex: 0x004F3A), Color(hex: 0x00825F)], startPoint: .top, endPoint: .bottom))
        .clipShape(.rect(bottomLeadingRadius: isPicture ? 0 : 32, bottomTrailingRadius: isPicture ? 0 : 32))
        .onAppear { withAnimation(.easeOut(duration: 1.6)) { hasFallen = true } }
        .accessibilityElement(children: .combine)
    }
}

private struct Confetti: View {
    private static let colors: [UInt32] = [0xE0701F, 0x5A63E0, 0xFFD166, 0xFFFFFF, 0x8FD3BA, 0xE4476B]

    var body: some View {
        Canvas { context, size in
            // The same pieces every time, spread by numbers that share no pattern.
            for piece in 0 ..< 70 {
                let spread = { (step: Int, count: Int) in Double(piece * step % count) / Double(count) }
                var layer = context
                let down = spread(23, 67) * 0.75
                var across = spread(37, 71)
                // Beside the words the pieces keep to the edges.
                if down > 0.36 { across = across < 0.5 ? across * 0.2 : 0.88 + (across - 0.5) * 0.2 }
                layer.translateBy(x: across * size.width, y: down * size.height)
                layer.rotate(by: .degrees(spread(41, 73) * 80))
                let shape = Path(roundedRect: CGRect(x: 0, y: 0, width: 6 + Double(piece % 3) * 2, height: 5 + Double(piece % 4) * 2), cornerRadius: 2)
                layer.fill(shape, with: .color(Color(hex: Self.colors[piece % Self.colors.count])))
            }
        }
        .accessibilityHidden(true)
    }
}
