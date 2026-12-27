import SwiftUI
import TrainerCore

/// The mascot on its way to the finish. The further it gets, the faster the estimate, and the bar around it is the range.
struct FinishScene: View {
    let estimate: EstimatePoint
    /// The estimate the plan started with.
    var start: Double?
    var height: CGFloat = 112
    var mascotWidth: CGFloat = 58

    var body: some View {
        GeometryReader { area in
            let width = area.size.width, ground = height - 24
            // Slow is on the left. The room at both ends keeps the bar on the track.
            let slowest = max(estimate.high, start ?? 0) + 420, fastest = estimate.low - 600
            let x = { (seconds: Double) in 14 + (slowest - seconds) / (slowest - fastest) * (width - 44) }
            ZStack(alignment: .topLeading) {
                Path { path in
                    path.move(to: CGPoint(x: 0, y: height * 0.62))
                    path.addCurve(to: CGPoint(x: width * 0.55, y: height * 0.5), control1: CGPoint(x: width * 0.18, y: height * 0.3), control2: CGPoint(x: width * 0.35, y: height * 0.75))
                    path.addCurve(to: CGPoint(x: width, y: height * 0.45), control1: CGPoint(x: width * 0.75, y: height * 0.25), control2: CGPoint(x: width * 0.88, y: height * 0.25))
                    path.addLine(to: CGPoint(x: width, y: height))
                    path.addLine(to: CGPoint(x: 0, y: height))
                }
                .fill(Color(hex: 0xB9E6D4))
                Rectangle().fill(Color(hex: 0x8FD3BA)).frame(height: 30).offset(y: ground - 6)
                line(from: 8, to: width - 10, y: ground).stroke(.white, style: .init(lineWidth: 3, lineCap: .round, dash: [2, 7]))
                line(from: x(estimate.high), to: x(estimate.low), y: ground).stroke(Theme.green.opacity(0.38), style: .init(lineWidth: 9, lineCap: .round))
                if let start, start - estimate.middle > 300 {
                    Circle().fill(.white).stroke(Activity.run.color, lineWidth: 2.5).frame(width: 10, height: 10).position(x: x(start), y: ground)
                    Text("Start").font(.system(size: 11)).foregroundStyle(Color(hex: 0x24332D)).position(x: x(start), y: ground + 14)
                }
                Circle().fill(Theme.green).stroke(.white, lineWidth: 2.5).frame(width: 13, height: 13).position(x: x(estimate.middle), y: ground)
                flag.position(x: width - 22, y: ground - 20)
                MascotImage(mood: .run, width: mascotWidth)
                    .position(x: x(estimate.middle), y: ground - 5 - mascotWidth * 0.585)
            }
        }
        .frame(height: height)
        .clipped()
        .accessibilityHidden(true)
    }

    private func line(from: Double, to: Double, y: Double) -> Path {
        Path { path in
            path.move(to: CGPoint(x: from, y: y))
            path.addLine(to: CGPoint(x: to, y: y))
        }
    }

    /// 16 points wide with its pole on the left.
    private var flag: some View {
        ZStack(alignment: .topLeading) {
            Capsule().fill(Theme.ink).frame(width: 2.5, height: 40)
            ForEach(0 ..< 9, id: \.self) { square in
                Rectangle().fill(square.isMultiple(of: 2) ? Theme.ink : .white).frame(width: 4.5, height: 4.5)
                    .offset(x: 2.5 + Double(square % 3) * 4.5, y: Double(square / 3) * 4.5)
            }
        }
        .frame(width: 16, height: 40, alignment: .topLeading)
    }
}
