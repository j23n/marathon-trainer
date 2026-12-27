import SwiftUI
import TrainerCore

/// The trainer's face. To swap the animal, replace the pictures in Shared.xcassets/Mascot, one for each
/// `Mood` plus `face`, and change these three lines. Nothing else in the app names it.
enum Mascot {
    static let name = "Tempo"
    static let animal = "hare"
    static let greeting = "Hi, I’m \(name), your trainer."

    static func description(_ mood: Mood) -> String {
        let state = switch mood {
        case .ready: "ready to go"
        case .wave: "waving"
        case .run: "running"
        case .tired: "looking tired"
        case .ache: "with a plaster on one leg"
        case .rest: "resting"
        case .yoga: "sitting calmly"
        case .lift: "lifting a barbell"
        case .cheer: "cheering"
        case .medal: "with a medal"
        }
        return "\(name) the \(animal), \(state)"
    }
}

/// The mascot standing still, for widgets and pictures.
struct MascotImage: View {
    let mood: Mood
    var width: CGFloat = 150

    var body: some View {
        Image("Mascot/\(mood.rawValue)")
            .resizable()
            .scaledToFit()
            .frame(width: width)
            .accessibilityLabel(Mascot.description(mood))
    }
}

struct MascotView: View {
    let mood: Mood
    var width: CGFloat = 150
    @Environment(\.accessibilityReduceMotion) private var still

    private var jumps: Bool { mood == .run || mood == .cheer }

    var body: some View {
        MascotImage(mood: mood, width: width)
            .phaseAnimator(still ? [0.0] : [0.0, 1.0]) { view, phase in
                view.offset(y: jumps ? -5 * phase : 0)
                    .scaleEffect(y: jumps ? 1 : 1 + 0.012 * phase, anchor: .bottom)
            } animation: { _ in .easeInOut(duration: jumps ? 0.7 : 2.2) }
    }
}

struct MascotFace: View {
    var size: CGFloat = 44
    var body: some View {
        Image("Mascot/face")
            .resizable()
            .scaledToFill()
            .frame(width: size, height: size, alignment: .top)
            .background(Theme.mint)
            .clipShape(.rect(cornerRadius: size * 0.26))
            .accessibilityHidden(true)
    }
}
