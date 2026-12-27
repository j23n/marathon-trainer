import SwiftUI
import TrainerCore
import UserNotifications

@main
struct MarathonTrainerApp: App {
    @State private var model: AppModel
    @Environment(\.scenePhase) private var phase
    private let taps: ReminderTaps

    init() {
        #if DEBUG
        let model = Demo.model() ?? AppModel(widgets: .forWidgets(), cloud: NSUbiquitousKeyValueStore.default)
        #else
        let model = AppModel(widgets: .forWidgets(), cloud: NSUbiquitousKeyValueStore.default)
        #endif
        _model = State(initialValue: model)
        taps = ReminderTaps(model)
        UNUserNotificationCenter.current().delegate = taps
        Notifications().register()
        // Has to run on every launch, because iOS also starts the app in the background for a new workout.
        model.start()
        #if DEBUG && targetEnvironment(simulator)
        if ProcessInfo.processInfo.arguments.contains("-sample-run") { Task { await model.addSampleRun() } }
        #endif
    }

    var body: some Scene {
        WindowGroup {
            Group {
                if model.trainer == nil { SetupView() } else { MainView() }
            }
            .environment(model)
            .tint(Theme.green)
            .onChange(of: phase, initial: true) {
                if phase == .active { Task { await model.refresh() } }
            }
            .onOpenURL { model.open($0) }
        }
    }
}

/// Passes taps on notifications on, and asks the next question when there is one.
private final class ReminderTaps: NSObject, UNUserNotificationCenterDelegate {
    private let model: AppModel
    init(_ model: AppModel) { self.model = model }

    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, willPresent _: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }

    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        guard let subject = Notifications.Subject(id: response.notification.request.identifier) else { return }
        let answer = Notifications.Answer(rawValue: response.actionIdentifier)
        guard answer != nil || response.actionIdentifier == UNNotificationDefaultActionIdentifier else { return }
        await respond(to: subject, answer)
    }

    private func respond(to subject: Notifications.Subject, _ answer: Notifications.Answer?) async {
        if let question = await model.respond(to: subject, answer) { await Notifications().send(question) }
    }
}

struct MainView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        TabView(selection: $model.tab) {
            Tab("Today", systemImage: "clock", value: AppModel.Tab.today) { TodayView() }
            Tab("Plan", systemImage: "mountain.2", value: AppModel.Tab.plan) { PlanView() }
            Tab("Progress", systemImage: "chart.line.uptrend.xyaxis", value: AppModel.Tab.progress) { ProgressPage() }
            Tab("Race day", systemImage: "flag.checkered", value: AppModel.Tab.race) { RaceView() }
        }
    }
}
