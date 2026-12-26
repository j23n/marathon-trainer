@.apple-ci/claude/j23n.md
@.apple-ci/claude/apps.md

# Marathon Trainer

A personal trainer for a half marathon or marathon, for iPhone only. SwiftUI, no third-party dependencies. The README's "Where things are" maps the code, and "Look at any day" lists the launch arguments for checking a screen.

- **The plan is computed, never stored.** `TrainerCore` works it out from `PlanSettings` and `TrainingLog`. Only those two are saved, so a change to them must still read older files.
- **Never change a `Role`'s raw value.** It is part of each session's ID, which the log refers to.
- **Every change goes through `AppModel`,** which saves it and then updates the reminders and the Watch.
- **There is no Watch app.** Runs go to Apple's Workout app through WorkoutKit, and only runs do.
- `TrainerCore` uses no Apple-only framework, so `make test` runs on Linux. HealthKit, WorkoutKit and the screens need a Mac.
- `make build` is unsigned and so has no HealthKit entitlement. To try Apple Health in the simulator, run the app from Xcode.
- Tests make an `AppModel` with `isConnected: false`, a folder and a clock of their own, so they never touch Health, the Watch, reminders or a real plan.
- The app's name and Tempo the hare are working titles. The name is in `Config/Project.xcconfig` and the hare in `App/Mascot.swift`. Don't write either anywhere else in the app.
