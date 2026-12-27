import SwiftUI
import TrainerCore

extension Color {
    init(hex: UInt32) {
        self.init(red: Double(hex >> 16 & 255) / 255, green: Double(hex >> 8 & 255) / 255, blue: Double(hex & 255) / 255)
    }
}

enum Theme {
    static let green = Color(hex: 0x007D5B)
    static let ink = Color(hex: 0x14211D)
    static let soft = Color(hex: 0x43504B)
    static let faint = Color(hex: 0x55635E)
    static let page = Color(hex: 0xF2F7F4)
    static let line = Color(hex: 0xE4E9E6)
    static let mint = Color(hex: 0xCDEEDF)
    static let note = Color(hex: 0xDDF3E9)
    static let deep = LinearGradient(colors: [Color(hex: 0x004F3A), Color(hex: 0x00825F)], startPoint: .topLeading, endPoint: .bottomTrailing)
    static let onDeep = Color(hex: 0xD3EFE4)
    static let onSky = Color(hex: 0x35453F)
    static let orange = Color(hex: 0xFFEBDC)

    /// The color of effort, from 0 to 1.
    static func heat(_ level: Double) -> Color {
        switch level {
        case ...0.25: Color(hex: 0xD5EDE3)
        case ..<0.5: Color(hex: 0x8FD3BA)
        case ..<0.66: Color(hex: 0x3DB68D)
        case ..<0.82: Color(hex: 0x0A9A6E)
        default: Color(hex: 0x00664A)
        }
    }
}

/// One color for each kind of training, everywhere.
extension Activity {
    var color: Color {
        switch self {
        case .run: Color(hex: 0x0A9A6E)
        case .strength, .core: Color(hex: 0x5A63E0)
        case .yoga: Color(hex: 0xE0701F)
        }
    }
    /// For white text on it.
    var strongColor: Color {
        switch self {
        case .run: Theme.green
        case .strength, .core: Color(hex: 0x4C55CC)
        case .yoga: Color(hex: 0xA8500F)
        }
    }
    var paleColor: Color {
        switch self {
        case .run: Color(hex: 0xA5DCC6)
        case .strength, .core: Color(hex: 0xBCC1F6)
        case .yoga: Color(hex: 0xF7C09C)
        }
    }
}

extension WeekReview.Group {
    var color: Color {
        switch self {
        case .run: Activity.run.color
        case .strength: Activity.strength.color
        case .yoga: Activity.yoga.color
        }
    }
}

// MARK: Building blocks

extension View {
    func card(padding: CGFloat = 16) -> some View {
        self.padding(padding)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(.white, in: .rect(cornerRadius: 20))
            .shadow(color: Color(hex: 0x0B3B2C).opacity(0.07), radius: 10, y: 5)
    }

    func note() -> some View {
        self.padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.note, in: .rect(cornerRadius: 20))
    }
}

struct MainButton: ButtonStyle {
    var color = Theme.green
    @Environment(\.isEnabled) private var isEnabled
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.body.weight(.semibold))
            .foregroundStyle(.white)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 52)
            .padding(.horizontal, 12)
            .background(color, in: .rect(cornerRadius: 16))
            .opacity(!isEnabled ? 0.45 : configuration.isPressed ? 0.8 : 1)
    }
}

struct SideButton: ButtonStyle {
    var isOn = false
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(Theme.ink)
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity, minHeight: 48)
            .padding(.horizontal, 10)
            .background(isOn ? Color(hex: 0xE3EFEB) : .white, in: .rect(cornerRadius: 16))
            .overlay { RoundedRectangle(cornerRadius: 16).strokeBorder(isOn ? Theme.green : Color(hex: 0xBFC9C5), lineWidth: 1.5) }
            .opacity(configuration.isPressed ? 0.7 : 1)
    }
}

/// A button's text, with a spinner before it while the button's work goes on.
struct BusyLabel: View {
    let title: String
    let isBusy: Bool
    var body: some View {
        HStack(spacing: 10) {
            if isBusy { ProgressView() }
            Text(title)
        }
    }
}

extension ButtonStyle where Self == MainButton { static var main: MainButton { .init() } }
extension ButtonStyle where Self == SideButton { static var side: SideButton { .init() } }

/// A number with a minus and a plus.
struct StepRow: View {
    let title: String
    let value: String
    /// Off when the row is part of a card with other things.
    var isCard = true
    var canLower = true
    var canRaise = true
    let step: (Int) -> Void

    var body: some View {
        HStack(spacing: 8) {
            VStack(alignment: .leading, spacing: 1) {
                Text(title).font(.body.weight(.semibold))
                Text(value).font(.body).foregroundStyle(Theme.soft).monospacedDigit().contentTransition(.numericText())
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            RoundButton(symbol: "minus", enabled: canLower) { step(-1) }
            RoundButton(symbol: "plus", enabled: canRaise) { step(1) }
        }
        .modifier(OptionalCard(isOn: isCard))
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(title)
        .accessibilityValue(value)
        .accessibilityAdjustableAction { direction in
            if direction == .increment, canRaise { step(1) } else if direction == .decrement, canLower { step(-1) }
        }
    }
}

private struct OptionalCard: ViewModifier {
    let isOn: Bool
    func body(content: Content) -> some View { if isOn { content.card(padding: 14) } else { content } }
}

struct RoundButton: View {
    let symbol: String
    var enabled = true
    let action: () -> Void
    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.body.weight(.semibold))
                .foregroundStyle(Theme.ink)
                .frame(width: 48, height: 48)
                .background(Color(hex: 0xECF0EE), in: .rect(cornerRadius: 14))
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .opacity(enabled ? 1 : 0.35)
        .accessibilityLabel(symbol == "minus" ? "Less" : "More")
    }
}

/// A labeled choice between a few short options.
struct Choice<Value: Hashable>: View {
    var title: String?
    let options: [(Value, String)]
    @Binding var selection: Value

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            if let title { Text(title).font(.subheadline.weight(.semibold)) }
            Picker(title ?? "", selection: $selection) {
                ForEach(options, id: \.0) { Text($0.1).tag($0.0) }
            }
            .pickerStyle(.segmented)
            .controlSize(.large)
        }
    }
}

/// A name on the left and what goes with it on the right.
struct FieldRow<Content: View>: View {
    let title: String
    @ViewBuilder let content: Content
    var body: some View {
        LabeledContent { content } label: { Text(title).font(.body.weight(.semibold)).foregroundStyle(Theme.ink) }
            .frame(minHeight: 32)
            .card(padding: 14)
    }
}

struct SwitchRow: View {
    let title: String
    let detail: String
    @Binding var isOn: Bool
    var body: some View {
        Toggle(isOn: $isOn) {
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(Theme.faint)
            }
        }
        .tint(Theme.green)
        .card(padding: 14)
    }
}

/// A title and a text on the left, the mascot on the right, and hills behind them.
struct SkyHeader: View {
    enum Sky { case mint, dusk, warm }
    var sky = Sky.mint
    let mood: Mood
    let small: String
    let title: String
    let text: String

    private var colors: (top: UInt32, bottom: UInt32, far: UInt32, near: UInt32) {
        switch sky {
        case .mint: (0xC4ECDD, 0xEDF8F2, 0xA5DCC6, 0x6FC6A5)
        case .dusk: (0xCDD0F8, 0xEEEFFD, 0xB9BEF3, 0x969DE8)
        case .warm: (0xFFDCC2, 0xFFF3E8, 0xFBC7A2, 0xF0A878)
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(small).font(.footnote).foregroundStyle(Color(hex: 0x35453F))
            Text(title).font(.title.weight(.semibold)).fixedSize(horizontal: false, vertical: true)
                .accessibilityAddTraits(.isHeader)
            Text(text).font(.subheadline).foregroundStyle(Color(hex: 0x24332D)).fixedSize(horizontal: false, vertical: true)
        }
        .padding(.leading, 20)
        .padding(.trailing, 168)
        .padding(.top, 14)
        .padding(.bottom, 60)
        .frame(maxWidth: .infinity, minHeight: 206, alignment: .topLeading)
        .background(alignment: .bottomTrailing) {
            ZStack(alignment: .bottomTrailing) {
                Hills(far: true).fill(Color(hex: colors.far)).frame(height: 90)
                Hills(far: false).fill(Color(hex: colors.near)).frame(height: 56)
                MascotView(mood: mood, width: 150).padding(.trailing, 14).padding(.bottom, 12)
            }
            .frame(maxWidth: .infinity)
        }
        .background(alignment: .bottom) {
            // Reaches up behind the status bar.
            LinearGradient(colors: [Color(hex: colors.top), Color(hex: colors.bottom)], startPoint: .top, endPoint: .bottom)
                .padding(.top, -600)
        }
    }
}

nonisolated struct Hills: Shape {
    let far: Bool
    func path(in rect: CGRect) -> Path {
        func at(_ x: Double, _ y: Double) -> CGPoint { CGPoint(x: rect.width * x, y: rect.height * y) }
        return Path { path in
            path.move(to: at(0, far ? 0.55 : 0.6))
            if far {
                path.addCurve(to: at(0.55, 0.35), control1: at(0.18, 0.1), control2: at(0.35, 0.75))
                path.addCurve(to: at(1, 0.3), control1: at(0.72, 0), control2: at(0.88, 0.05))
            } else {
                path.addCurve(to: at(0.5, 0.45), control1: at(0.2, 0.95), control2: at(0.32, 0.6))
                path.addCurve(to: at(1, 0.25), control1: at(0.7, 0.25), control2: at(0.85, 0.02))
            }
            path.addLine(to: at(1, 1))
            path.addLine(to: at(0, 1))
            path.closeSubpath()
        }
    }
}

/// The shape of a run: how hard each stretch is.
struct EffortShape: View {
    let stretches: [Stretch]
    var height: CGFloat = 64

    private var bars: [Stretch] {
        // Few long stretches read better as many bars.
        guard stretches.count < 5 else { return stretches }
        let total = stretches.reduce(0) { $0 + $1.length }
        return stretches.flatMap { stretch in
            [Stretch](repeating: stretch, count: max(1, Int((stretch.length / total * 22).rounded())))
        }
    }

    var body: some View {
        HStack(alignment: .bottom, spacing: 3) {
            ForEach(Array(bars.enumerated()), id: \.offset) { _, bar in
                RoundedRectangle(cornerRadius: 4)
                    .fill(Theme.heat(bar.level))
                    .frame(maxWidth: .infinity)
                    .frame(height: height * bar.level)
            }
        }
        // An even run needs no empty room above its bars.
        .frame(height: height * (stretches.map(\.level).max() ?? 1), alignment: .bottom)
        .accessibilityElement()
        .accessibilityLabel("Planned effort through the run")
    }
}
