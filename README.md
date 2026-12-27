# Marathon Trainer

A personal trainer for a half marathon or marathon, for iPhone. It plans the runs, strength, core and yoga up to race day, adjusts to how you feel and how much you really run, reads finished workouts from Apple Health, sends runs to Apple's Workout app on the Watch, and reminds you each day.

The name, and Tempo the hare, are working titles.

## Build

After a fresh clone, and after every pull:

```bash
git pull
xcodegen
open MarathonTrainer.xcodeproj
```

Then pick an iPhone next to the `MarathonTrainer` scheme, and run.

Once per Mac, install Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`), and put your Apple Developer team in your shell's profile: `export J23N_TEAM=ABCDE12345`. `xcodegen` writes it into `Signing.xcconfig`, which git ignores, when that file is missing. Don't pick a team in Xcode, because the next `xcodegen` replaces it.

`make` is for tests and development. `make help` lists its commands, most of which come from [apple-ci](https://github.com/j23n/apple-ci).

## Where things are

- `TrainerCore`: the training logic, without any screens. The plan is computed from the settings and the log, never stored. Tests are in `TrainerCore/Tests`.
- `TrainerCore/Sources/TrainerCore/Moves.swift`: doing a later session today, and what that does to the rest of the week.
- `App/AppModel.swift`: every change goes through here. It saves, then updates reminders and the Watch.
- `App/Services`: Apple Health, the Watch, reminders and the file on disk.
- `App/Views`: the screens.
- `App/Mascot.swift`: how to swap the animal and its name.
- `AppTests`: the app's own tests.
- `Config/Project.xcconfig`: the bundle ID and the app's name.

## Look at any day

Debug builds take launch arguments. They use a made-up plan and touch no Health, Watch or reminders.

- `-demo 57`: day 58 of a plan. Add `-plan`, `-progress` or `-race` to open that tab. Add `-ran 60` to have run only 60% of each planned distance.
- `-demo -1`: the day before a plan starts, to bring its first sessions forward.
- `-setup`: the empty app.

In the simulator only, `-sample-run` puts a finished run, sleep and resting pulse into Health, to see a run tick itself off.
