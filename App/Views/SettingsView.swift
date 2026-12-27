import SwiftUI
import TrainerCore

struct ReminderEditor: View {
    @Binding var settings: ReminderSettings
    let preview: Reminder

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("What you will see on \(preview.day.text(.weekday))").font(.footnote).foregroundStyle(Theme.onDeep)
            HStack(alignment: .top, spacing: 12) {
                MascotFace(size: 40)
                VStack(alignment: .leading, spacing: 3) {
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
        Choice(title: "How much should a reminder say?", options: [(false, "Just the plan"), (true, "With the reason")], selection: $settings.withReason)
        SwitchRow(title: "Every day", detail: "What is on today, rest days included", isOn: $settings.daily)
        if settings.daily {
            StepRow(title: "Morning reminder", value: time, canLower: settings.morning > 300, canRaise: settings.morning < 720) {
                settings.morning = min(720, max(300, settings.morning + $0 * 15))
            }
        }
        SwitchRow(title: "Evening nudge", detail: "Only if something is still open at 19:30", isOn: $settings.evening)
        SwitchRow(title: "Night before a long run", detail: "Food and charging your Watch", isOn: $settings.beforeLongRun)
    }

    private var time: String { String(format: "%02d:%02d", settings.morning / 60, settings.morning % 60) }
}

/// What to do when iOS didn't show its page for Apple Health.
struct NoHealthPrompt: View {
    var body: some View {
        Text("Your iPhone didn’t show the page where you allow access. Try again. If it stays away, open the Settings app, then Privacy & Security, Health, choose this app and turn on what it may read.")
            .font(.subheadline)
            .note()
    }
}

struct SettingsView: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @Environment(\.openURL) private var openURL
    @State private var replans = false
    @State private var newEffort: Effort?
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
                        header("Paces")
                        paces(trainer)
                        header("You")
                        LabeledContent {
                            TextField("First name", text: Binding { trainer.settings.name } set: { new in model.update { $0.name = String(new.prefix(24)) } }).multilineTextAlignment(.trailing)
                        } label: { Text("Your name").font(.subheadline.weight(.semibold)) }
                            .frame(minHeight: 32).card(padding: 14)
                        Choice(title: "Units", options: [(.km, "Kilometers"), (.mi, "Miles")], selection: binding(\.unit, trainer))
                        Choice(title: "Strength kit", options: [(.home, "Home"), (.gym, "Gym")], selection: binding(\.kit, trainer))
                        header("Plan")
                        Text("A copy of your plan and finished sessions is kept in your iCloud, so you can bring it back if you delete the app. Your name, injuries, check-ins and health data aren’t in it.").font(.footnote).foregroundStyle(Theme.faint)
                        Button("Set up a new plan") { replans = true }.buttonStyle(.side)
                        Text("For another race, date, plan or long-run day. It starts a new plan and a new history. Your current plan stays until you finish the setup.").font(.footnote).foregroundStyle(Theme.faint)
                    }
                    .padding(20)
                }
                .background(Theme.page)
                .foregroundStyle(Theme.ink)
                .navigationTitle("Settings")
                .navigationBarTitleDisplayMode(.inline)
                .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done", systemImage: "checkmark") { dismiss() } } }
                .fullScreenCover(isPresented: $replans) { SetupView(replacing: trainer.settings) }
            }
        }
    }

    private func header(_ text: String) -> some View { Text(text).font(.title3.weight(.semibold)).padding(.top, 8).accessibilityAddTraits(.isHeader) }

    private func binding<Value>(_ key: WritableKeyPath<PlanSettings, Value>, _ trainer: Trainer) -> Binding<Value> {
        Binding { trainer.settings[keyPath: key] } set: { new in model.update { $0[keyPath: key] = new } }
    }

    @ViewBuilder private func watch(_ trainer: Trainer) -> some View {
        SwitchRow(title: "Send runs to my Watch", detail: "The coming week’s runs go to Apple’s Workout app by themselves",
                  isOn: Binding { trainer.settings.sendRunsToWatch } set: { on in Task { await model.setSendsRuns(on) } })
            .disabled(!WatchRuns.isSupported)
        if !WatchRuns.isSupported {
            Text("This needs an iPhone with a paired Apple Watch.").font(.footnote).foregroundStyle(Theme.faint)
        } else if model.watchAccess == .declined {
            Text("Access is off. Turn it on in Settings, under Privacy & Security, Workouts.").font(.footnote).foregroundStyle(Theme.faint)
        }
    }

    @ViewBuilder private func health(_ trainer: Trainer) -> some View {
        if model.hasAnsweredHealth {
            SwitchRow(title: "Save sessions to Apple Health", detail: "Strength, core and yoga you finish here, at their planned length", isOn: Binding { trainer.settings.saveToHealth && model.canSaveToHealth } set: { on in model.update { $0.saveToHealth = on } })
                .disabled(!model.canSaveToHealth)
            if !model.canSaveToHealth {
                Text("Saving is off, because this app may not save workouts. To allow it, open the Settings app, then Privacy & Security, Health, and choose this app.").font(.footnote).foregroundStyle(Theme.faint)
            }
            Text("You choose what this app may read in the Health app, under your profile, Apps.").font(.footnote).foregroundStyle(Theme.faint)
        } else {
            Button {
                isBusy = true
                Task {
                    hadNoPrompt = await model.connectHealth() == .noPrompt
                    isBusy = false
                }
            } label: {
                BusyLabel(title: "Connect Apple Health", isBusy: isBusy)
            }
            .buttonStyle(.side).disabled(isBusy || !Health.isAvailable)
            if hadNoPrompt { NoHealthPrompt() }
            Text("Finished runs then tick themselves off, and Today shows your sleep and resting pulse.").font(.footnote).foregroundStyle(Theme.faint)
        }
    }

    @ViewBuilder private func paces(_ trainer: Trainer) -> some View {
        let day = max(trainer.today, trainer.plan.start), current = trainer.settings.effort(on: day), shown = newEffort ?? current
        PaceCard(plan: trainer.plan, pace: Pace(shown, for: trainer.settings.distance))
        EffortEditor(effort: Binding { shown } set: { newEffort = $0 })
        if let new = newEffort, new != current {
            Button("Use this time from today") {
                model.update { $0.setEffort(new, from: day) }
                newEffort = nil
            }
            .buttonStyle(.main)
        }
    }
}
