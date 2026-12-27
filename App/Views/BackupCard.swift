import SwiftUI
import TrainerCore

/// Offers a plan that was found in iCloud, such as after the app was deleted and installed again.
struct BackupCard: View {
    @Environment(AppModel.self) private var model
    let backup: Backup
    @State private var injury = Injury.none

    var body: some View {
        let sessions = backup.log.completions.count
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(model.trainer == nil ? "Found your plan in iCloud" : "Found another plan in iCloud").font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text("\(backup.settings.distance.name) on \(backup.settings.raceDay.text(.long)), \(sessions) \(sessions == 1 ? "session" : "sessions") done. Last saved on \(Day(backup.saved).text(.long)).")
                    .font(.subheadline)
            }
            Choice(title: "Any injury in the last year?", options: Injury.allCases.map { ($0, $0.name) }, selection: $injury)
            Text("Your name, injuries, check-ins and health data are never saved in iCloud. Runs come back from Apple Health.")
                .font(.footnote).foregroundStyle(Theme.faint)
            Button("Restore this plan") { withAnimation { model.restore(backup, injury: injury) } }.buttonStyle(.main)
            if model.trainer == nil {
                Text("Or set up a new plan below. It takes this one’s place in iCloud.").font(.footnote).foregroundStyle(Theme.faint)
            } else {
                Button("Keep the plan I have") { withAnimation { model.declineBackup() } }.buttonStyle(.side)
                Text("The plan you keep takes the other one’s place in iCloud.").font(.footnote).foregroundStyle(Theme.faint)
            }
        }
        .card()
    }
}
