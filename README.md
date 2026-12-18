# Beleef Field · iPhone prototype 0.1

A new, independent native SwiftUI source project for surveying homes one floor at a time. **First build candidate.** It has not been compiled with Xcode, run on iOS or calibrated against a measured property here. Do not use its output as a verified measurement, completed statutory tenancy form or signed inspection.

## Open on Mac

1. Extract the ZIP into a new folder outside any existing project. Open **Beleef.xcodeproj**. The accompanying Package.swift is for the core tests only.
2. Use full Xcode 16 or newer with an iOS 17 or later SDK and an installed iPhone simulator. Select the **Beleef** scheme and an iPhone simulator. Press ⌘R. Use **Practice apartment** to explore the synthetic drawing, turn the 3D model, review an item, and preview the two draft PDFs. Hardware capture is deliberately unavailable in the simulator.
3. Press ⌘U for the hosted tests. Run an unsigned generic device build as well, since most RoomPlan code is compiled only for device. No third-party packages, accounts for analysis or API keys are needed.
4. For a real phone, use a spare LiDAR-capable iPhone running iOS 17 or later. In the *new project only*, select the app target and your local development team and choose a unique, unused bundle identifier you control. The included identifier is a placeholder, `com.example.BeleefFresh`. Give the test target a corresponding unique identifier if needed. Never use your current TestFlight or production identifier for this trial. Select the phone, run locally and allow camera access when prompted. No distribution action is needed.
5. App display name is **Beleef Field**. It has its own local files. Do not remove your existing app. Nothing in this project migrates or writes to the previous app or repository.

### Optional command line

Run from this extracted directory. The first script checks the source package and C rules. The Mac script compiles the separate Swift package tests, runs an unsigned device build, then runs the hosted simulator suite if a UDID is provided. It writes to a temporary build directory and prints its path. It does not install a build on a physical phone, push code or publish anything.

```sh
bash Checks/run_local.sh
xcrun simctl list devices available
bash Checks/mac_verify.sh "PASTE-IPHONE-SIMULATOR-UDID-HERE"
```

For separate commands, use the following. An unsigned build alone does not run tests.

```sh
swift test
xcodebuild -project Beleef.xcodeproj -scheme Beleef -configuration Debug \
  -destination 'generic/platform=iOS' CODE_SIGNING_ALLOWED=NO build
xcodebuild -project Beleef.xcodeproj -scheme Beleef -configuration Debug \
  -destination 'platform=iOS Simulator,id=REPLACE-WITH-SIMULATOR-UDID' test
```

## First walkthrough

1. Tap **New property**. Type an address or private nickname. Choose only known floors. Add the ground-floor rooms you will inspect. Selecting a room type adds questions, never findings. Add upstairs rooms on their own floor. Tap a type twice to add two. Hold a floor name to rename it or remove an unused empty level.
2. Select the floor and tap **Scan**. Stay on that floor. Choose the actual room, use **Pin here** while inside it and take a photo with the in-app camera button. Optional auto-photo makes one attempt per selected room after the phone settles. Room selection controls the photo destination. Changing the selection for an open space does not invent a wall. Clear selection when unsure.
3. For a separate enclosed room, tap **Next room**, keep the shared doorway in view and tap **Start next room**. Select the new room. At the end, tap **Finish floor** and **Save floor draft**. Stop before stairs. Choose the next floor explicitly and start again. Do not rely on the phone to recognise a floor change. Wait for tracking or stop if the alignment is uncertain.
4. Review the plan. Tap walls for metric segments. The segment list lets you review or exclude a surface without deleting its measurements. Proposed openings, windows and doors are withheld from the drawing until confirmed. A confirmation records presence only. **Place name** adds or moves a room marker. Inspect the source wall references for eligible spans. Switch to **3D model** to orbit or zoom. A rescan replaces only the selected floor after saving. Earlier drawings remain accessible.
5. Open **Inspection**. For each room, inspect the actual photos and attach them to the right items. **Find photo matches** offers local suggestions when available. A suggestion needs explicit approval and never answers a condition question. **Choose stills from a video** takes a bounded selection of frames for that room. Select the useful frames manually. Inspectors can also use the system camera or Photos. The room menu offers **Move a photo** for reassignment and **Room details** for a new name and optional tape or laser dimensions.
6. Record Clean, Undamaged and, where relevant, Working. Use NI for not inspected and N/A for not applicable. A Yes or No requires an item photo or nonblank note to leave review. Only answer Working after a real test. An attached image cannot prove that a device works. In **Details**, enter inspector, property notes and the manually read start-of-tenancy water number.
7. Preview each PDF. Check every page and supporting image. PDFs are marked **DRAFT**. If the property is still blank the report says so. Share explicitly through the system sheet only if you choose.

## What stays local

The app stores project JSON, oriented JPEG evidence and original RoomPlan results under Application Support/BeleefFresh/v1 using per-project UUID folders. A saved floor includes pre-merge CapturedRoom JSON, which is processed RoomPlan data, not the camera stream, raw depth or AR world map. Automatic and manual walkthrough stills save individually. Unfinished room geometry remains in memory until the floor draft is saved and can be lost if the process terminates. A failed save leaves the review screen for retry. Other failed writes show a retry banner. Avoid closing until it clears.

No app server, analytics SDK, cloud-sync implementation or credentials are included. Normal OS backup policies and Photos provider settings still apply. Gallery imports are re-encoded and can lose detail. Detaching a photo leaves its local file until the project folder is deleted. Long-press a property on the home screen to delete that project after confirming. Temporary PDF previews are separate files in the app's temporary folder. User-shared copies may persist. Geometry, photographs, addresses and notes may identify a property. Use non-sensitive test data first.

## Review material

- [Test record](Docs/TestRecord.md) distinguishes the runnable checks from unrun iOS work.
- [Scope and field checks](Docs/FieldGuide.md) explains the 18 reported problems and what remains open.
- [Legacy replay](Docs/Replay.md) describes the optional computer-side converter. No private scans, property images, reports or production code are bundled.
- The silent 12-second video in DeviceTests is a synthetic decoder fixture, unrelated to property condition. You can drag it onto an iPhone simulator for a manual Photos check.
