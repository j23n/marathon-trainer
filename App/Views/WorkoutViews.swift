import SwiftUI
import TrainerCore

/// The numbers of the workout that ticked a session off, three next to each other.
struct WorkoutFigures: View {
    @Environment(\.dynamicTypeSize) private var size
    let figures: [Figure]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            LazyVGrid(columns: Array(repeating: GridItem(spacing: 8, alignment: .leading), count: size.isAccessibilitySize ? 2 : 3), alignment: .leading, spacing: 12) {
                ForEach(figures) { figure in
                    VStack(alignment: .leading, spacing: 0) {
                        Text(figure.value).font(.headline).monospacedDigit()
                        Text(figure.name).font(.caption).foregroundStyle(Theme.faint)
                    }
                    .lineLimit(1)
                    .minimumScaleFactor(0.7)
                    .accessibilityElement(children: .combine)
                }
            }
            .padding(.horizontal, 14).padding(.vertical, 12)
            .background(Color(hex: 0xF0F6F3), in: .rect(cornerRadius: 14))
            Text("From Apple Health").font(.caption).foregroundStyle(Theme.faint)
        }
    }
}
