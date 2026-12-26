import SwiftUI
import TrainerCore

/// Sets how often to do strength, core and yoga. The days are picked by the plan.
struct MixEditor: View {
    let plan: TrainingPlan
    @Binding var mix: Mix

    var body: some View {
        VStack(spacing: 0) {
            row("Strength", .strength, \.strength, "20 to 45 min")
            Divider()
            row("Core", .core, \.core, "15 min")
            Divider()
            row("Yoga and mobility", .yoga, \.yoga, "15 to 25 min")
        }
        .card(padding: 14)
        HStack(spacing: 12) {
            MascotFace()
            Text(plan.advice(mix)).font(.subheadline)
        }
        .note()
        .accessibilityElement(children: .combine)
    }

    private func row(_ name: String, _ role: Role, _ key: WritableKeyPath<Mix, Int>, _ length: String) -> some View {
        let count = mix[keyPath: key], limit = Mix.limits[keyPath: key]
        let days = plan.days(of: role, in: mix)
        let detail = count == 0 ? "Not in your plan" : count == 7 ? "Every day" : days.map { Day.names[$0] }.joined(separator: ", ") + (count > 3 ? "" : ", " + length)
        func change(_ by: Int) { withAnimation { mix[keyPath: key] = min(limit, max(0, count + by)) } }
        return HStack(spacing: 10) {
            Capsule().fill(role.activity.color).frame(width: 9, height: 40)
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(.body.weight(.semibold))
                Text(detail).font(.footnote).foregroundStyle(Theme.faint)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            RoundButton(symbol: "minus", enabled: count > 0) { change(-1) }
            Text("\(count)").font(.title2.weight(.semibold)).monospacedDigit().frame(width: 26).contentTransition(.numericText())
            RoundButton(symbol: "plus", enabled: count < limit) { change(1) }
        }
        .padding(.vertical, 10)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name)
        .accessibilityValue("\(count) a week. \(detail)")
        .accessibilityAdjustableAction { change($0 == .increment ? 1 : -1) }
    }
}

struct TypicalWeek: View {
    let plan: TrainingPlan
    let mix: Mix
    var body: some View {
        let slots = plan.slots(mix)
        VStack(alignment: .leading, spacing: 10) {
            Text("Your typical week").font(.footnote).foregroundStyle(Theme.faint)
            HStack(alignment: .top, spacing: 4) {
                ForEach(0 ..< 7, id: \.self) { day in
                    VStack(spacing: 4) {
                        Text(Day.names[day]).font(.caption).foregroundStyle(Theme.faint)
                        ForEach(slots[day], id: \.self) { role in
                            Text(role.short).font(.caption.weight(.semibold)).minimumScaleFactor(0.7).lineLimit(1)
                                .foregroundStyle(.white)
                                .frame(maxWidth: .infinity, minHeight: 26)
                                .background(role.activity.strongColor, in: .rect(cornerRadius: 7))
                        }
                    }
                    .frame(maxWidth: .infinity)
                    // Seven days have to fit side by side.
                    .dynamicTypeSize(...DynamicTypeSize.xLarge)
                    .accessibilityElement(children: .combine)
                }
            }
        }
        .card(padding: 14)
        .animation(.snappy, value: mix)
    }
}

/// Changes the mix of a running plan.
struct MixSheet: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    let trainer: Trainer
    @State private var mix: Mix

    init(trainer: Trainer) {
        self.trainer = trainer
        _mix = State(initialValue: trainer.settings.latestMix)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Title("Strength, core and yoga")
                    Text("Choose how often you want each one. I find the days that keep your legs fresh for key runs.").font(.subheadline).foregroundStyle(Theme.soft)
                    MixEditor(plan: trainer.plan, mix: $mix)
                    TypicalWeek(plan: trainer.plan, mix: mix)
                    if trainer.stage != .waiting {
                        Text("A change starts today. Earlier days stay as they were.").font(.footnote).foregroundStyle(Theme.faint)
                    }
                }
                .padding(20)
            }
            .background(Theme.page)
            .foregroundStyle(Theme.ink)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", systemImage: "xmark") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", systemImage: "checkmark") {
                        if mix != trainer.settings.latestMix { model.setMix(mix) }
                        dismiss()
                    }
                }
            }
        }
    }
}
