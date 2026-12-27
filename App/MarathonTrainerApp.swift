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
        let model = Demo.model() ?? AppModel(cloud: NSUbiquitousKeyValueStore.default)
        #else
        let model = AppModel(cloud: NSUbiquitousKeyValueStore.default)
        #endif
        _model = State(initialValue: model)
        taps = ReminderTaps(model)
        UNUserNotificationCenter.current().delegate = taps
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
        }
    }
}

/// Opens the right day when someone taps a reminder.
private final class ReminderTaps: NSObject, UNUserNotificationCenterDelegate {
    private let model: AppModel
    init(_ model: AppModel) { self.model = model }

    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, willPresent _: UNNotification) async -> UNNotificationPresentationOptions { [.banner, .sound] }

    nonisolated func userNotificationCenter(_: UNUserNotificationCenter, didReceive response: UNNotificationResponse) async {
        // An id is a kind and a day, such as "before-20815". That kind is about the day after.
        let parts = response.notification.request.identifier.split(separator: "-")
        guard parts.count == 2, let number = Int(parts[1]) else { return }
        let day = Day(number: parts[0] == "before" ? number + 1 : number)
        await open(day)
    }

    private func open(_ day: Day) {
        model.tab = .today
        model.shownDay = day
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
