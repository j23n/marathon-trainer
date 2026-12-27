import SwiftUI
import TrainerCore

/// Offers a plan that was found in iCloud, such as after the app was deleted and installed again.
struct BackupCard: View {
    @Environment(AppModel.self) private var model
    let backup: Backup

    var body: some View {
        let sessions = backup.log.completions.count, isFirst = model.trainer == nil
        VStack(alignment: .leading, spacing: 14) {
            VStack(alignment: .leading, spacing: 4) {
                Text(isFirst ? "Found your plan in iCloud" : "Found another plan in iCloud").font(.headline)
                    .accessibilityAddTraits(.isHeader)
                Text("\(backup.settings.distance.name) on \(backup.settings.raceDay.text(.long)), \(sessions) \(sessions == 1 ? "session" : "sessions") done. Last saved on \(Day(backup.saved).text(.long)).")
                    .font(.subheadline)
            }
            Button("Restore this plan") { withAnimation { model.restore(backup) } }.buttonStyle(.main)
            if !isFirst { Button("Keep the plan I have") { withAnimation { model.declineBackup() } }.buttonStyle(.side) }
            Text((isFirst ? "Setting up a new plan" : "Keeping your plan") + " will overwrite what’s saved in iCloud.").font(.footnote).foregroundStyle(Theme.faint)
        }
        .card()
    }
}
