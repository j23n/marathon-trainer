@.apple-ci/claude/j23n.md
@.apple-ci/claude/apps.md

# Eddie

A personal trainer for a half marathon or marathon, for iPhone only. SwiftUI, no third-party dependencies. The README's "Where things are" maps the code, and "Look at any day" lists the launch arguments for checking a screen.

- **The plan is computed, never stored.** `TrainerCore` works it out from `PlanSettings` and `TrainingLog`. Only those two are saved, so a change to them must still read older files.
- **No health information in iCloud.** `Backup` takes it out of the copy that goes there, because Apple doesn't allow it. A new field in `PlanSettings` or `TrainingLog` that says how someone's body is doing has to be taken out there too.
- **Never change a `Role`'s raw value.** It is part of each session's ID, which the log refers to.
- **Every change goes through `AppModel`,** which saves it and then updates the reminders and the Watch.
- **Never save anything to Apple Health.** The app only reads. The simulator's sample run in debug builds is the one exception.
- **Training goes by heart rate zone, only the race by pace.** The plan names zones and never depends on the person's heart rates, which only `TrainingLog.zones` holds. Repeats too short for the heart rate go by effort.
- **The target pace is computed too.** `TargetTracker` works it out from the log, so a change to the log needs a new `Trainer`.
- **The widgets read a copy** of the plan's file from the app group, and `AppModel` refreshes it after every change. What both need goes in `Shared`.
- **There is no Watch app.** Runs go to Apple's Workout app through WorkoutKit, and only runs do.
- `TrainerCore` uses no Apple-only framework, so `make test` runs on Linux. HealthKit, WorkoutKit and the screens need a Mac.
- `make build` is unsigned and so has no HealthKit, iCloud or app group entitlement. To try Apple Health or the widgets in the simulator, run the app from Xcode.
- Tests make an `AppModel` with `isConnected: false`, a folder and a clock of their own, so they never touch Health, the Watch, reminders or a real plan. iCloud is off unless a test passes a `MemoryCloud`.
- The app and its trainer, a hare, are both called Eddie. The app's name is in `Config/Project.xcconfig` and the hare's in `Shared/Mascot.swift`. Don't write either anywhere else in the app. The Xcode project and its targets are called `MarathonTrainer`. Never change the bundle ID to match the name.
