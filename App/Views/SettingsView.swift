import SwiftUI
import TrainerCore

struct ReminderEditor: View {
    @Binding var settings: ReminderSettings
    let preview: Reminder

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What you will see on \(preview.day.text(.weekday))").font(.footnote).foregroundStyle(Theme.onDeep)
            HStack(spacing: 12) {
                MascotFace(size: 40)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(alignment: .firstTextBaseline) {
                        Text(preview.title).font(.subheadline.weight(.semibold))
                        Spacer(minLength: 4)
                        Text(time).font(.footnote).foregroundStyle(Theme.faint)
                    }
                    Text(preview.body).font(.subheadline)
                }
            }
            .padding(12)
            .background(.white, in: .rect(cornerRadius: 18))
        }
        .padding(14)
        .background(Theme.deep, in: .rect(cornerRadius: 20))
        .accessibilityElement(children: .combine)
        VStack(spacing: 12) {
            Toggle(isOn: $settings.daily) {
                VStack(alignment: .leading, spacing: 2) {
                    Text("Every morning").font(.body.weight(.semibold))
                    Text("What is on today, rest days included").font(.footnote).foregroundStyle(Theme.faint)
                }
            }
            .tint(Theme.green)
            if settings.daily {
                Divider()
                StepRow(title: "Time", value: time, isCard: false, canLower: settings.morning > 300, canRaise: settings.morning < 720) {
                    settings.morning = min(720, max(300, settings.morning + $0 * 15))
                }
            }
        }
        .card(padding: 14)
        SwitchRow(title: "Evening nudge", detail: "Only if something is still open at 19:30", isOn: $settings.evening)
    }

    private var time: String { String(format: "%02d:%02d", settings.morning / 60, settings.morning % 60) }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var replans = false
    @State private var newPace: PaceChoice?
    @State private var isBusy = false
    @State private var hadNoPrompt = false

    var body: some View {
        if let trainer = model.trainer {
            NavigationStack {
                ScrollView {
                    VStack(alignment: .leading, spacing: 16) {
                        header("Reminders")
                        if model.remindersDeclined {
                            Text("Reminders are off, because notifications are turned off for this app.").font(.subheadline)
                            Button("Turn them on in Settings") {
                                if let url = URL(string: UIApplication.openNotificationSettingsURLString) { openURL(url) }
                            }
                            .buttonStyle(.side)
                        }
                        ReminderEditor(settings: Binding { trainer.settings.reminders } set: { new in model.update { $0.reminders = new } },
                                       preview: trainer.morning(max(trainer.today, trainer.plan.start)))
                        header("Apple Watch and Health")
                        watch(trainer)
                        health(trainer)
                        header("Zones and target")
                        paces(trainer)
                        header("You")
                        FieldRow(title: "Your name") {
                            TextField("First name", text: Binding { trainer.settings.name } set: { new in model.update { $0.name = String(new.prefix(24)) } }).multilineTextAlignment(.trailing)
                        }
                        Choice(title: "Units", options: [(.km, "Kilometers"), (.mi, "Miles")], selection: Binding { trainer.settings.unit } set: { new in model.update { $0.unit = new } })
                        header("Plan")
                        Button("Set up a new plan") { replans = true }.buttonStyle(.side)
                        small("Your current plan stays until you finish the setup. A copy of your plan is kept in your iCloud.")
                    }
                    .padding(20)
                }
                #if DEBUG
                .defaultScrollAnchor(Demo.showsEnd ? .bottom : nil)
                #endif
                .background(Theme.page)
                .foregroundStyle(Theme.ink)
                .navigationTitle("Settings")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") { dismiss() } } }
                .fullScreenCover(isPresented: $replans) { SetupView(replacing: trainer) }
            }
        }
    }

    private func header(_ text: String) -> some View { Text(text).font(.title3.weight(.semibold)).padding(.top, 8).accessibilityAddTraits(.isHeader) }

    private func small(_ text: String) -> some View { Text(text).font(.footnote).foregroundStyle(Theme.faint) }

    @ViewBuilder private func watch(_ trainer: Trainer) -> some View {
        SwitchRow(title: "Send runs to my Watch", detail: "The coming week’s runs go to Apple’s Workout app by themselves",
                  isOn: Binding { trainer.settings.sendRunsToWatch } set: { on in Task { await model.setSendsRuns(on) } })
            .disabled(!WatchRuns.isSupported)
        if !WatchRuns.isSupported {
            small("This needs an iPhone with a paired Apple Watch.")
        } else if model.watchAccess == .declined {
            small("Access is off. Turn it on in Settings, under Privacy & Security, Workouts.")
        }
    }

    @ViewBuilder private func health(_ trainer: Trainer) -> some View {
        if model.hasAnsweredHealth {
            small("You choose what this app may read in the Health app, under your profile, Apps. It never saves anything there.")
        } else {
            Button {
                isBusy = true
                Task {
                    hadNoPrompt = await model.connectHealth() == .noPrompt
                    isBusy = false
                }
            } label: {
                BusyLabel(title: hadNoPrompt ? "Try again" : "Connect Apple Health", isBusy: isBusy)
            }
            .buttonStyle(.side).disabled(isBusy || !Health.isAvailable)
            small("Finished sessions then tick themselves off, and Today shows your sleep and resting pulse.")
        }
    }

    @ViewBuilder private func paces(_ trainer: Trainer) -> some View {
        let distance = trainer.settings.distance
        let current = trainer.paceChoice, shown = newPace ?? current
        PaceEditor(format: trainer.format, distance: distance, choice: Binding { shown } set: { newPace = $0 == current ? nil : $0 })
        if let new = newPace {
            if !new.isBeginner { TargetNote(choice: new, distance: distance) }
            Button(new.isBeginner ? "Work it out from my runs" : "Use this target from today") {
                withAnimation {
                    model.setPace(new)
                    newPace = nil
                }
            }
            .buttonStyle(.main)
        }
        ZoneCard(format: trainer.format, lines: newPace == nil ? trainer.zoneLines : ZoneLine.all(for: distance, zones: trainer.log.zones, pace: shown.pace(for: distance)))
    }
}
