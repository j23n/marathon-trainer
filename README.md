# Eddie

A personal trainer for a half marathon or marathon, for iPhone. It plans the runs up to race day, with days for strength, core and yoga. You train by heart rate zones, and it estimates your finish time from your runs. It adjusts to how you feel, how much you really run and how fast. It reads finished workouts with their effort, calories and elevation from Apple Health, sends runs to Apple's Workout app on the Watch, reminds you each day, and has widgets for the Home and Lock Screen.

Eddie is the name of both the app and its trainer, a hare. The Xcode project and its targets are called `MarathonTrainer`. The bundle ID stays `com.j23n.marathontrainer`, because a new one would make a new app, without the plans and backups people already have.

## Build

After a fresh clone, and after every pull:

```bash
git pull
xcodegen
open MarathonTrainer.xcodeproj
```

Then pick an iPhone next to the `MarathonTrainer` scheme, and run.

Once per Mac, install Xcode 27 or later and [XcodeGen](https://github.com/yonaskolb/XcodeGen) (`brew install xcodegen`), and put your Apple Developer team in your shell's profile: `export J23N_TEAM=ABCDE12345`. `xcodegen` writes it into `Signing.xcconfig`, which git ignores, when that file is missing. Don't pick a team in Xcode, because the next `xcodegen` replaces it.

`make` is for tests and development. `make help` lists its commands, most of which come from [apple-ci](https://github.com/j23n/apple-ci).

## Where things are

- `TrainerCore`: the training logic, without any screens. The plan is computed from the settings and the log, never stored. Tests are in `TrainerCore/Tests`.
- `TrainerCore/Sources/TrainerCore/RunWalk.swift`: the first weeks of the run-walk plan, until its runs have no walk breaks left.
- `TrainerCore/Sources/TrainerCore/Moves.swift`: doing a later session today, or a missed one late, and what that does to the rest of the week.
- `TrainerCore/Sources/TrainerCore/HeartZones.swift`: the heart rate zones, and what someone's runs say about their pace in each.
- `TrainerCore/Sources/TrainerCore/TargetPace.swift`: how the target pace moves every Monday, and a beginner's first estimate.
- `App/AppModel.swift`: every change goes through here. It saves, then updates reminders and the Watch.
- `App/Services`: Apple Health, the Watch, notifications and the backup in iCloud.
- `App/Views`: the screens.
- `Widgets`: the widgets, an extension of their own.
- `Shared`: what the app and the widgets both use: the file on disk, colors, session badges and the mascot. `Shared/Mascot.swift` says how to swap the animal and its name.
- `AppTests`: the app's own tests.
- `Config/Project.xcconfig`: the bundle ID and the app's name.

## Heart rate zones

Every run is planned by Apple's five heart rate zones, which the Watch knows too. Only the race has a pace.

| Run | Goes by |
| --- | --- |
| Easy and long runs | Zone 2 |
| Steady runs, and the quick finish of a long run | Zone 3 for a marathon, zone 4 for a half |
| Threshold repeats of 2 km | Zone 4 |
| Hills, 1 km repeats and the run-walk plan's race-effort repeats | Effort, because they are over before the heart rate catches up |
| Warm-up and cool-down | By feel, no higher than zone 2 |
| The race | Pace |

- **Where the zones come from:** Apple Health, with `preferredWorkoutZoneConfiguration`. It returns the zones Apple worked out, or the person's own. This needs iOS 27 and a build from Xcode 27. Without it, the app says "Zone 2" without the heart rates, the Watch still guides by zone, and the target pace moves by the runs' speed and effort only.
- **What the runs show:** the app cuts each recorded run into parts of three minutes and keeps those with an even heart rate. The first five minutes and everything after 65 minutes don't count, because the heart rate lags at first and drifts later. The parts of the last six weeks give the pace in each zone, and the fitness that fits them best.
- **What it can't know:** when the zones in Apple Health don't fit the person, the finish estimate is off too.

## The target pace

People set how fast they run easily now and the pace they want to race at. The training starts from the target, or from a realistic pace when the target is too fast for today. From then on the target moves by itself, once a week on Monday:

- **Slower by 2%** after two runs in a row that felt much harder than planned.
- **Toward what the heart rates show,** once half an hour of even running in zones 2 to 4 has come together: by 5% a week at most when it's faster, and by 2% when it's slower.
- **Faster** after a recorded run that was quicker than expected, by 5% a week at most, or by 2% after three runs in a row that felt easier.
- **Not after a week that hurt,** with an ache, pain or much tiredness, unless the runs felt too hard.
- **Not at all** when the person keeps the old target in the weekly review.

The range around the finish estimate narrows in a straight line and is gone on race day. Beginners train by the same zones, and get their first estimate from their runs after two weeks.

## Doing a missed session late

What was left open can still be done through the day of the next planned run. After that day it's no longer offered. Nor is it in the last six days before the race or on a day with pain.

- **In the app:** Today lists it with "Do today". Nothing else moves, and when today has a run too, the app advises doing only one.
- **On the Watch:** a missed run stays in the Workout app for as long, under the day it was planned for. Started there, it counts for the day it was done, without opening the iPhone.
- **Any other recording:** one that fits no session of its own day counts as the missed session of the same kind, while that is still offered. This is how strength, core and yoga are done late from the Watch.

## The widgets

After every change the app leaves a copy of the plan in an app group, and the widgets read it. It stays on the iPhone. Unsigned builds have no app group, so their widgets only ask to open the app.

## The backup in iCloud

Every change also goes to the person's iCloud, through Apple's key-value store. After the app was deleted and installed again, the first page offers to bring the plan back. It can take a moment to arrive.

- **What's in it:** the settings and the log. The name, check-ins, heart rate zones and everything read from Apple Health are left out, because Apple doesn't allow personal health information in iCloud ([App Review Guideline 5.1.3](https://developer.apple.com/app-store/review/guidelines/#health-and-health-research)). `Backup.swift` in `TrainerCore` does this.
- **What it isn't:** a way to use two iPhones at once. The last one to save wins.
- **To try it,** run the app from Xcode on an iPhone that is signed in to iCloud. Unsigned builds can't reach iCloud.

## Look at any day

Debug builds take launch arguments. They use a made-up plan and touch no Health, Watch or reminders.

- `-demo 57`: day 58 of a plan. Add `-plan`, `-progress` or `-race` to open that tab. Add `-ran 60` to have run only 60% of each planned distance, and `-done` to have finished that day's sessions too, or `-missed` to have left the day before open.
- `-demo -1`: the day before a plan starts, to bring its first sessions forward.
- `-demo 119 -finished`: the page after the race.
- `-beginner`: with `-demo`, a plan without a target. `-settings` opens the settings.
- `-setup`: the empty app. Add `-backup` for a plan waiting in iCloud, and `-step 2` to start at the third page.

- `-demo 58 -run`: the page of that day's run. `-done -review` opens the page after it.
- `-end`: with `-settings` or `-setup`, the end of the page.

`make screenshots` takes pictures of the main ones, and CI keeps them with each run on the Mac.

In the simulator only, `-sample-run` puts a finished run with calories and elevation, sleep and resting pulse into Health, to see a run tick itself off.
