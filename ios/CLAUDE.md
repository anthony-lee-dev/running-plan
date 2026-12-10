# ios

SwiftUI app, iOS 17 minimum (WorkoutKit), built with Xcode on the Mac. Layout:

- `RunningPlan/App/` entry point, `AppTab` (Next, Plan, Progress, Goal) and `RootView`.
- `RunningPlan/Theme/` colour tokens (`Palette`, from `docs/design-notes.md`) and `Metrics`.
- `RunningPlan/Features/` one folder per screen.
- Screens set `accessibilityIdentifier("screen.<name>")` so UI tests can find them.
- Fonts (Bricolage Grotesque, Inter) are bundled in `RunningPlan/Resources/Fonts` (SIL OFL 1.1, licence texts beside them) and
  used through `Font.inter(_:_:)`, `Font.bricolage(_:)` and `.scaledSymbol(_:_:)` in `Theme/Typography.swift`, which scale with Dynamic Type.
  The Interview and Preview screens use them; the other screens still use `.font(.system(size:))` and need the same change (see `docs/preview.md`).

## Feature notes (read only the ones you need)

Decisions and traps for each feature live in `ios/docs/`, one file per feature, so a task reads only what it
touches. Before you change a folder, read its note; a change to shared code (networking, navigation, app state)
means reading the notes of the screens that use it. When a task teaches something worth keeping, add it to that
feature's note. This file is only for what every iOS task needs.

| You are changing | Read |
|---|---|
| `Features/Preview`, `Features/Interview` | `ios/docs/preview.md` |
| `Features/Account`, auth middleware, Keychain | `ios/docs/sign-in.md` |
| `Features/Plan` | `ios/docs/plan.md` |
| `Features/Session` | `ios/docs/session-editor.md` |
| `Features/Goal` | `ios/docs/goal-settings.md` |
| `Features/Watch` | `ios/docs/watch.md` |
| `Features/Inbox`, HealthKit import | `ios/docs/inbox-runs.md` |
| `Features/RunDetails` | `ios/docs/run-details.md` |
| `Features/CheckIn` | `ios/docs/check-in.md` |
| `Features/Progress` | `ios/docs/progress.md` |
| `Features/Review` | `ios/docs/review.md` |

## Decisions for the bootstrap task

- Generate the Xcode project with XcodeGen from `ios/project.yml` (`brew install xcodegen`, then `xcodegen` in `ios/`).
  The `.xcodeproj` is gitignored, so parallel worktrees never conflict on `project.pbxproj`. It lists every file
  by name, so a pull that adds or removes iOS files leaves it stale ("cannot find ... in scope" in Xcode). The hooks
  in `scripts/githooks/` regenerate it after a pull, rebase or branch switch that needs it; turn them on once per
  clone with `git config core.hooksPath scripts/githooks`. No hook runs on `git reset --hard` or `git stash pop`;
  after those, run `xcodegen generate` in `ios/` by hand.
- App target `RunningPlan`, unit test target `RunningPlanTests` (Swift Testing), UI test target `RunningPlanUITests`.
- API client generated from `../spec/openapi.yaml` with Apple's swift-openapi-generator, run by
  `bash scripts/generate-api-client.sh` into `ios/APIClient/Sources/APIClient/Generated` (committed; local package
  `ios/APIClient`). Not the build plugin: `xcodebuild` cannot trust a plugin without a skip-validation flag.
  After a spec change, regenerate and commit; `verify.sh ios` fails when the output is stale.
- Look and feel from `../designs/dark/DK-*.dc.html` and `../docs/design-notes.md`: Bricolage Grotesque for
  headings, Inter for body, the dark palette there, 44 pt minimum touch targets.

## UI tests against a local API (task 3.9)

- UI tests that need the API run against the in-memory UI-test server (`api/test/ui-server`, on a free port per run),
  never the deployed one: they set `API_BASE_URL` in `launchEnvironment` and pass `-preview.draft ""` so a draft saved
  by an earlier run is not reused. `scripts/verify.sh ios` starts the server on a free port, passes `LOCAL_API_URL` to the test runner
  (`TEST_RUNNER_LOCAL_API_URL`), and fails if no UI test generated a plan on it. To run one from Xcode, start the server
  (`npm run ui-test-server -w api`, port 8790) and add `LOCAL_API_URL=http://127.0.0.1:8790` to the scheme's test environment;
  without it the test skips. Sign-in codes come from `GET /__test/codes/latest?email=` on that server.
- Plain `http://127.0.0.1` works in the simulator without an App Transport Security exception.

## Unit tests

- Keep each `#expect` simple: build an expected array in a typed `let` first. An inline literal joined with `+` and
  `Array(repeating:)` compiled on the Mac but hit "unable to type-check this expression in reasonable time" on CI.

## Snapshot tests

- A screen's snapshot test hosts the real view in a `UIHostingController` (not `ImageRenderer`, which leaves out
  ScrollView) and compares it with `designs/dark/png/DK-*.png` on a coarse colour grid (see
  `InterviewSnapshotTests`). Each simulator frames the window
  differently (CI's iPhone 17 Pro failed an absolute threshold calibrated on the Mac), so compare relatively: the
  right render must score lower than a wrong selection and than a different screen. That catches layout, colour
  and selection regressions, not typography. Filter one Swift Testing test with
  `-only-testing:RunningPlanTests/Suite/test()` (the parentheses are needed).

## Bundle ID

- Release ID: `ca.anthonylee.runningplan` (from the human's domain anthonylee.ca). **Never register it with the
  free Personal Team**: an ID a Personal Team registers can stay blocked for the paid team later.
- `project.yml` sets `PRODUCT_BUNDLE_IDENTIFIER: ca.anthonylee.runningplan$(BUNDLE_ID_SUFFIX)`, and a committed
  `ios/Signing.xcconfig` sets `BUNDLE_ID_SUFFIX = .dev`. So free-team builds are `ca.anthonylee.runningplan.dev`.
  When the paid account exists, a separate release configuration sets the suffix to empty.
- Extensions and groups derive from it: `<bundle id>.watchkitapp`, `<bundle id>.widgets`, `group.<bundle id>`.

## Signing (free Personal Team, no paid account yet)

- Simulator builds need no signing. For the iPhone, the human's team ID goes in `ios/Local.xcconfig`
  (gitignored, `DEVELOPMENT_TEAM = <team id>`), included from `project.yml`, so regenerating the project keeps it.
- Free-team installs expire after 7 days; re-run from Xcode to renew. Up to 3 apps per device.
- Do not add capabilities that need the paid program: Sign in with Apple, App Attest, Push, iCloud. HealthKit
  (needed for import and WorkoutKit) should work on a free team. Task 4.2 added the HealthKit entitlement
  (`RunningPlan.entitlements`, generated from `project.yml`) and the Health usage strings; the simulator build accepts
  them. Only a device can show that a free team's provisioning profile accepts the entitlement and that the scheduler syncs.

## Commands

- `bash scripts/verify.sh ios` (from repo root) regenerates the project, then builds and runs tests on a simulator.
  The `ios` check on GitHub runs the same script on a macOS runner with the newest Xcode it has, which may differ
  from the Mac's Xcode 27.1; keep the deployment target at iOS 17 so both build.
  It picks the first iPhone on the newest installed iOS runtime (older runtimes may not match the
  installed Xcode). Override with `IOS_SIM_DEST='platform=iOS Simulator,id=<udid>'`.
- Workers run the quick mode instead: `IOS_TEST_SCOPE=quick IOS_UI_TESTS="GoalUITests InboxUITests" bash scripts/verify.sh ios`
  does the same spec check, project generation and build, runs all of `RunningPlanTests` and only the UI test classes
  named (none if `IOS_UI_TESTS` is unset), and skips the "UI tests reached the local API" check. CI runs the full
  suite; the Stop hook runs the quick mode with no UI classes (the full suite doesn't fit its time limit). Name the UI test classes of the screens you changed.
- Without `IOS_SIM_DEST`, `verify.sh` locks the simulator it picks (`$TMPDIR/running-plan-sim-<udid>.lock`, holding
  the run's pid) so two runs never share one; when it is held, the run uses a clone named `RunningPlan verify <n>`,
  created on first need. Runs started by an older `verify.sh` don't take the lock.
- The required `ios` check always reports, but builds only when something the iOS build or UI tests use changed: `ios/`
  (not Markdown), `spec/`, `designs/dark/png` (the snapshot tests read it), `api/src`, `api/test/ui-server`, `api/migrations`, the API and root package files,
  `scripts/verify.sh`, `scripts/generate-api-client.sh`, `scripts/ci` or the workflow (the list is in `ios-ci.yml`, pinned by `scripts/test/ios-ci-paths.test.sh`). Keep it in step
  with what `api/test/ui-server` imports. It builds once (`IOS_PHASE=build`, `build-for-testing`, products passed as an artifact) and runs the suite as three parallel shards from that build (`IOS_PHASE=test`, `IOS_SHARD=<i>/<n>`, see
  `ios_shard_filters` in `verify.sh`): the unit tests and each UI test class are dealt out by the times in
  `IOS_SHARD_WEIGHTS`, so re-measure those (each shard's log lists its slowest tests) when a class is added or the
  shards drift apart. One test running over 5 minutes is failed by name (`IOS_TEST_ALLOWANCE`), and a shard past its limit is restarted once.
  Before its tests each shard starts the built app once (`IOS_WARM_UP`; the first launch on a fresh simulator is what timed out), and a
  test that fails only with "Timed out while launching application via Xcode" is run once more (`IOS_LAUNCH_RETRIES`, `launch_timeout_failures`
  in `verify.sh`, pinned by `scripts/test/ios-launch-retry.test.sh`); any other failure, including a hang inside a test, is never retried.
  The UI-test API logs two lines per request (its arrival, then its answer with status and ms); CI sets `IOS_API_LOG` and uploads it with
  the result bundle (artifact `ios-failure-<n>`) when a shard fails: read it to tell a server stall from an app one (#171).
  It caches the API client generator build and DerivedData; a cache miss only makes it slower.
- CI waits for the runner to settle before the UI tests (issue #171). A simulator booted for the first time starts
  hundreds of its own services (widgets, wallpaper posters, `lsd`, `diagnosticd`, `apsd`): on the runners (3 cores,
  some 5) the 1-minute load goes from 10 to 430-560 within four minutes and needs about eight more to fall under 100.
  Tests started in that storm ran 2 to 3 times slower and some outran their waits (a Save tap that did nothing,
  "Loading your plan" for 30 s, `kAXErrorIPCTimeout`); those were the shard failures, not the app or the API.
  `IOS_SETTLE_MAX=480` and `IOS_SETTLE_LOAD=150` (`wait_for_runner_to_settle` in `verify.sh`, off unless set) hold the
  tests until the 1-minute load is under 150 and no longer above the 5-minute one, or 8 minutes have passed; the log
  says which and how long it took (up to the 8 minutes; shards run in parallel). Failing shards ran their tests at
  loads of 190 and over; a shard that started them at 70 had its slowest test at 44 s, not 136 s. Don't answer a
  slow-runner failure with longer waits in the tests: read the shard's "Runner load during the job" step first
  (`scripts/ci/runner-load.sh`, one line every 20 s, also in the failure artifact).
- A shard that never started (issue #202): a job cancelled exactly 15 minutes after it began, with no steps and no log
  (`gh run view <id> --json jobs` shows `steps: []`), usually the shard that began the second `build` finished. It is a
  hosted runner that never came online, not a test failure. `.github/workflows/ios-ci-retry.yml` (decision in
  `scripts/ci/rerun-decision.sh`) re-runs the failed jobs of such a run, at most twice; a shard with steps that failed,
  a failed build or a cancelled run is never retried. If it still fails after that, `gh run rerun <run> --failed` by hand.

## Manual gates (agents list these in the PR body, the human ticks them)

- Send-to-watch with WorkoutKit on a real Apple Watch.
- HealthKit import on a real iPhone.
- Sign in with Apple and App Attest, once the paid Apple Developer account exists (backlog "Later").
