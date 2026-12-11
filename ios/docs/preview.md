# Preview and the unsaved draft

Part of the iOS guide (`ios/CLAUDE.md` has the index). Read this before changing `Features/Preview`, `Features/Interview`.

## Preview (DK-Preview, task 3.3)

- `Features/Preview/`: `PlanPreview` works out everything the screen shows from the API's `PlanDraft`; `PreviewViewModel`
  loads a draft saved less than 24 hours ago for the same answers, else calls `PlanGenerating` (the generated client's
  `generatePlan`, with a random per-install `X-Device-Id` used only for rate limiting); `PreviewDraftStore` keeps the
  draft in UserDefaults for 24 hours; `OnboardingFlow` goes interview, then preview, and "Change an answer" returns to
  the interview prefilled. The API base URL is the deployed Worker (`APIConfiguration.deployedURL`) unless the `API_BASE_URL`
  environment variable or the `apiBaseURL` user default names another (for example `http://localhost:8787` in the
  simulator; always include the scheme: a value without one falls back to the deployed API); a real iPhone cannot
  reach `localhost` on the Mac. The app target links the runtime packages itself (see `project.yml`).
- Save (task 3.4): `SaveFlowModel` signs in with an emailed code when needed (`SignInView` sheet), then `APIPlanSaver`
  creates the plan from the stored draft. The draft keeps client-assigned plan and session ids (`PlanIDs`), so a
  repeated save replays instead of duplicating; a saved draft is cleared, and a draft over 24 hours old is refused.
  Stored tokens the server rejects lead back to sign-in without an error. The preview's close button keeps the draft.
- Build every client with `APIConfiguration.client(...)`: the server's timestamps carry milliseconds, which the
  OpenAPI runtime's default date format rejects (a save then fails after the server stored the plan).
- SwiftUI: an `.accessibilityIdentifier` on a container is copied to every child unless the container is marked
  `.accessibilityElement(children: .contain)` first; and read observable state in `body`, not only inside a
  `Binding(get:)` closure, or the view does not redraw when it changes.

- Start date (issue #97): the preview has a "Starts on" date picker (`preview.startDate`), today by default, any earlier
  day, or a later one up to 12 months ahead (`PreviewViewModel.latestStart`; the engine and API accept a future `today`,
  no spec change). A plan that has not started shows through `PlanSchedule.Position.notStarted`: Next shows "Starts <day>"
  and the first session, Plan opens on week 1, the watch window and inbox have no "today" session or missed ones. The chosen date goes to `plans/generate` as `today` (the engine builds from it), `PreviewViewModel.startDate`
  is nil for "today", and `SavedPreview.startDate` (optional) keeps it so a saved draft is reused only for the same date.
  A goal date can still move the start (engine alignment); the preview then says so. The interview itself is unchanged.
- UI tests and the start date picker (issue #171): the picker starts on the bottom edge of the screen (about 10 pt
  showing on an iPhone 17 Pro). `isHittable` is already true there, but a tap lands in the home indicator's strip and is
  sometimes dropped, so the calendar never opens. `PreviewUITests.openStartDateCalendar` scrolls until the picker's
  frame is at least 100 pt clear of the bottom and asserts it; use it (or the same frame check) for anything tapped near
  the bottom edge, not `isHittable`.
- Inbox picker (issue #98): "Match to a session" lists every open session of a fitting type in the plan, nearest the
  run's day first (no 7-day window), and says why when there is none. Deleting a plan returns its runs to the inbox
  (server `unlink`), and the inbox refreshes when the plan id changes.

## Fonts and Dynamic Type (issue #79)

- Bricolage Grotesque and Inter are bundled as variable fonts (`RunningPlan/Resources/Fonts`, SIL Open Font License 1.1,
  from google/fonts; the licence texts sit beside the files). The generated Info.plist cannot hold a `UIAppFonts` array,
  so `Typography.registered` registers them with `CTFontManager` the first time `Font.inter` / `Font.bricolage` is used
  (also in unit tests: the host app's bundle is `Bundle.main`).
- iOS lists a variable font's named instances as faces (`Inter-Regular_SemiBold`, `BricolageGrotesque-96ptExtraBold_Bold`),
  so pick a weight by face name through `Typography.inter(weight:)`, not with `.weight()`.
- Use `.font(.inter(size, weight))`, `.font(.bricolage(size))` for headings and big labels, and `.scaledSymbol(size, weight)`
  for SF Symbols; never `.system(size:)`. The design size picks the text style it scales with (`Typography.textStyle`).
- Layouts must not assume a width: use `minHeight`/`minWidth`, and at `dynamicTypeSize.isAccessibilitySize` stack
  (OptionCard, weekday grid at 2 columns, `Self.pair` rows in Preview, `FlowLayout` for the phase legend).
- Clip tests (`TypographyTests`): SwiftUI's accessibility tree is empty in a unit test, and a squeezed `Text` wraps rather than
  reports a smaller frame, so test clipping by measuring. `idealWidth` (the view in `.fixedSize()`, proposed 100 000 pt) must fit
  the 350 pt a card gets at large sizes (`NumberInput`), and a stacked header must be as tall as its stacked reference.
  `NumberInput` (empty state) and `InterviewHeader` switch to a vertical `AnyLayout` at accessibility sizes.
- Only Interview and Preview are converted; other screens still use fixed sizes.
