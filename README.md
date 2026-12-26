# Marathon Trainer

A personal trainer for a half marathon or marathon, for iPhone. It plans the runs, strength, core and yoga up to race day, adjusts to how you feel, reads finished workouts from Apple Health, sends runs to Apple's Workout app on the Watch, and reminds you each day.

The name, and Tempo the hare, are working titles.

## Run it

You need Xcode 26 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`). The Xcode project is generated and not in git.

```bash
xcodegen && open MarathonTrainer.xcodeproj
```

To run it on your iPhone, put your team in `App/Config/Local.xcconfig`, which git ignores, then run `xcodegen` again:

```
DEVELOPMENT_TEAM = YOURTEAMID
```

`make test` checks the training logic, and `make build` builds for the simulator.

## Where things are

- `TrainerCore`: the training logic, without any screens. The plan is computed from the settings and the log, never stored. Tests are in `TrainerCore/Tests`.
- `App/AppModel.swift`: every change goes through here. It saves, then updates reminders and the Watch.
- `App/Services`: Apple Health, the Watch, reminders and the file on disk.
- `App/Views`: the screens.
- `App/Mascot.swift`: how to swap the animal and its name.

## Look at any day

Debug builds take launch arguments. They use a made-up plan and touch no Health, Watch or reminders.

- `-demo 57`: day 58 of a plan. Add `-plan`, `-progress` or `-race` to open that tab.
- `-setup`: the empty app.

In the simulator only, `-sample-run` puts a finished run, sleep and resting pulse into Health, to see a run tick itself off.
