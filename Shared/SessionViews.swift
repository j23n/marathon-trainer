import SwiftUI
import TrainerCore

/// The picture for a kind of session. They're in Shared.xcassets/Badge.
struct BadgeView: View {
    let badge: Badge
    var size: CGFloat = 26
    var body: some View {
        Image("Badge/\(badge.rawValue)").resizable().frame(width: size, height: size).accessibilityHidden(true)
    }
}

extension Badge {
    /// The color behind the picture.
    var color: Color {
        switch self {
        case .intervals, .race: Color(hex: 0x00573F)
        case .hills: Color(hex: 0x0A7F5B)
        case .threshold: Color(hex: 0x00664A)
        case .goal: Color(hex: 0x00704F)
        case .easy: Color(hex: 0x3DA883)
        case .long: Color(hex: 0x1B8A66)
        case .strength: Color(hex: 0x4C55CC)
        case .core: Color(hex: 0x7A82EA)
        case .yoga: Color(hex: 0xC9611A)
        case .rest: Color(hex: 0x8A97A6)
        }
    }
}

/// Sessions below each other, each with its badge.
struct SessionLines: View {
    let lines: [Line]
    var size: CGFloat = 26
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(spacing: 8) {
                    BadgeView(badge: line.badge, size: size)
                    Text(line.text)
                }
            }
        }
    }
}

/// A ring with a piece for each session of a day. A piece turns solid once its session is done.
struct DayRing: View {
    let day: Day
    let trainer: Trainer

    var body: some View {
        let sessions = trainer.sessions(on: day)
        ZStack {
            if sessions.isEmpty { Circle().stroke(Color(hex: 0xDFE8E3), lineWidth: 5) }
            ForEach(Array(sessions.enumerated()), id: \.element.id) { index, session in
                let share = 1 / Double(sessions.count), gap = sessions.count > 1 ? 0.03 : 0
                Circle().trim(from: Double(index) * share + gap, to: Double(index + 1) * share - gap)
                    .stroke(trainer.isDone(session) ? session.activity.color : session.activity.paleColor, lineWidth: 5)
                    .rotationEffect(.degrees(-90))
            }
            Text("\(day.components.day ?? 0)").font(.subheadline.weight(.semibold)).monospacedDigit()
        }
        .frame(width: 35, height: 35)
    }
}
