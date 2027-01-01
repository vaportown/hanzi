# Working on Hanzi

## Start with the reading journey

Read `ra.journeys.json` in order. Use the pinned ra 0.4.1 runner and inspect the checkpoint images in the reported `.ra/walks` folder.

```sh
bash Scripts/ra.sh map
bash Scripts/ra.sh walk follow-the-rice
```

Use macOS, Xcode 26+, an installed iPhone Simulator runtime, Python 3 and Node 22.18+. The runner downloads a checksum-pinned ra archive on first use. On a machine without a foreground display, `xcrun simctl` boots a dedicated headless iPhone. The walk uses production views and a synthetic notebook. It mutes audio and skips sign-in. It verifies playback requests, their speed and when speech stops. It checks tapping the two parts of 饭, saving, practice, navigation, recovery from an unfamiliar sign, four-character expressions, shared strokes and listening before reading. Later screens compare 听得懂 and 看不懂 and follow the surname 张 to its bow. The walk tests the picture hint before pinyin, a dish that opens as a flashcard, the Cards session, the second 还 in 我还没还书, and a stamp earned after a wrong guess and a retry. Check that the first hint changes no marks, that the three successful matches survive reopening and that only the original rating changes the review schedule. Six more checkpoints peek at new connections without adding any marks. Compare the three kinds of stairs, the gestures on the doors, the two receipts and the map and globe on the arrival signs. The hosted gesture test taps both playback speeds with sound muted and checks that asking for help keeps the answer hidden. The sign exercise switches between a menu clipping and type, retries a different line, compares the surnames in 张老师 and 章老师, listens for two readings of 还, plays 闸机 and 炸鸡 in order, then checks the notebook after browsing all six printed pictures. Verify the original lettering is visible and that the selected boxes line up. Check the speaker changes with each choice, including a direct correction and Show me after a miss. The hosted tests also compare the VoiceOver labels of picture and typed choices. An opt-in `HANZI_CHECK_PHOTO=1 bash Scripts/ra.sh walk follow-the-rice` also runs Apple Vision on a generated menu, its individual cropped lines and all six pictures. That requires the simulator’s Chinese recognition assets. The standard walk supplies deterministic bounds without downloading language packs.

For flashcards, follow the same `bash Scripts/ra.sh walk follow-the-rice` replay through checkpoints 04–05d and 48–49. Use the same dedicated headless phone or the hosted CI runner. 蛋炒饭 should open with no pinyin or meaning and stay unread until it is tapped. The first card is 米 on a blank face; In a word shows 米饭 without recording anything. The answer shows mǐ, the parts, an example and related words. Good schedules 米 for reading and leaves the date for 饭 unchanged. In 48–49 a character that settled in reading weeks earlier becomes a writing card: the prompt hides 木, the sketch has four strokes and the comparison suggests Good with nothing missing. The hosted suite flips a card, draws one real stroke on the practice grid and rates it. Writing scores and suggestions come from `Core/Handwriting.swift`; keep `Tests/CardTests.swift` passing when tuning them.

Replay with `HANZI_LARGE_TEXT=1 bash Scripts/ra.sh walk follow-the-rice` to check the accessibility layout. Look at screens 01, 06, 08, 19 and 32. The controls should read in full. The place title should sit above 我还没还书, leaving the second 还 visible. In the 说 stamp, make sure 我以前会说中文 is complete even on a compact phone. By default the runner deletes its test phone. If you supply a dedicated booted Hanzi simulator via `HANZI_WALK_DEVICE`, the larger setting persists on that simulator.

Keep the desktop undisturbed. Never launch Simulator.app for agent tests. Run XCUITest on the dedicated hosted CI runner via `Scripts/controls.py`. It also tests real gestures, offline recovery and persistence across launches. Keep network and device waits bounded. Set `NotificationTimeoutSeconds` on non-daemon background commands. Change the journey when changing a key flow.

For the reading journey, inspect checkpoints 50–71 as well. Tap the second 还, save it from 还书, and follow the saved card back to that exact position. Try the listening comparison and the water strokes of 清. Confirm that help and comparisons leave the original card ungraded. An excerpt stays local only after confirmation. Test the day 7 prompt with the synthetic notebook and check the saved outcome after reopening. On a compact phone with large text, inspect the new clue after each step in 05b–05c.

For the Taiwan and phrasebook flows, compare 72–108 at both text sizes. At 92a–92e switch between Basics and All terms, reveal 你好, open its sentence, and return to the same ungraded term. Check that playback starts on request and stops when the example closes. At 99–99c compare the clinic shortcut, the pharmacy label, the two metro replies, and the short wedding practice. The clinic link must leave private history closed. At 106–108 compare 软件工程师 with 軟體工程師.

## Verification

- Use XcodeGen 2.46+ to run `bash Scripts/generate.sh` after changing target membership, assets or project settings. Check in the generated project and keep its Swift package pins aligned.
- Run `bash Scripts/preflight.sh` before pushing and `swift test --disable-automatic-resolution -j 4` after scheduler or core changes. For library changes use `python3 Scripts/test.py origin/main` to include the offline upgrade check against the published edition. Source `Scripts/env.sh` when the default developer directory only contains Command Line Tools.
- For the optional practice pictures, run `xcrun swift Design/practice.swift Docs/Practice` on macOS with PingFang SC and Songti SC. Read the two PDF pages, compare each image with the transcript in `Docs/Practice/README.md` and run the Swift tests. The reader only uses these pictures when the user chooses one. Keep all fixture text fictional.
- Keep raw drafts, prompts, downloaded sources, signing material, local profiles and build directories outside the repository. See [library editing](Docs/Library.md) before changing the edition.
- Use model review for language, clue fit and accessibility. Compare neighboring meanings and check negation and position. Use an independently reviewed pull request for main. Confirm the CI pull request run targets the pushed head. Wait for every gate and verify the remote main commit after a squash merge.

## TestFlight

Use Xcode 27 or later with the iOS 27 SDK or later for distribution. Run `source Scripts/env.sh` and `python3 Scripts/ios_sdk.py` to check the selected tools. Hanzi supports iOS 17 and later.

Hanzi is a native iPhone and iPad app, deployed with bundle identifier `town.vapor.hanzi`. Notebook sync uses the iCloud Documents container `iCloud.town.vapor.hanzi`; automatic signing on the release machine must be allowed to add it to the App ID. A signing team is supplied only on an authorized release machine. The local display name is Hanzi. The App Store Connect record is Hanzi by Vapor.

1. Bump `CURRENT_PROJECT_VERSION` in `project.yml` for a new upload, regenerate, test and commit.
2. From a clean checkout, use `python3 Scripts/distribute.py --team "$APPLE_TEAM_ID" --output "$HOME/Builds/Hanzi-6"` with a fresh private output directory. This exports a signed IPA locally from an immutable Git snapshot. The script checks the app identity, entitlements, privacy manifest, icon and every bundled data file.
3. Include `--upload` on an authorized TestFlight run. The script performs the same checks before sending the archive. Keep Xcode signed into the appropriate team. Do not commit account data or copy signing credentials into build scripts.
4. Verify processing and tester group assignment in App Store Connect. Check new builds in airplane mode. External distribution can require TestFlight App Review and separate contact information. This procedure does not submit to the public App Store.
