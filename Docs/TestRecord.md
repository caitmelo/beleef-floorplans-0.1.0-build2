# Beleef Field 0.1 · verification record

## Executed in the Linux workspace

| Check | Result | Boundary |
|---|---|---|
| C11 FieldRules and native test executables | Passed. Strict warning flags, separately exercised with undefined behaviour checks. | Compiled C source shared by the app. The Swift bridge was not invoked. |
| Evidence logic | 500 combinations of Clean, Undamaged, Working, applicability and evidence, plus invalid input, passed. | Checks state logic only. Cannot prove an inspection happened. |
| Geometry | 3,600 rotated, reordered and translated rectangle cases passed. Also tested two practice-room spans, duplicate supports, missing walls, gaps, competing markers, crossing walls, T joins and invalid data. | Synthetic coordinates, not a LiDAR accuracy trial. |
| Offline replay | Nine Python unit tests passed. Three supplied packages yielded seven independent geometry parts and 213 observations. | Geometry extraction, no legacy app code, inspection photos or automatic room classifications. |
| Supplied observations through C | All 213 passed the C data bounds. All 155 wall inputs remained unchanged after endpoint and duplicate diagnostics. | No verified site measurements. An isolated endpoint can be intentional. |
| PDF source geometry | Passed. Five headings fit separate padded columns under the proxy width calculation. A synthetic PDF checker exercise accepted non-overlapping heading rows, NI and 123.45 and rejected selected incorrect cases. | No actual iPhone PDF was generated here. Run the PDFKit tests and inspect the pages visually. |
| Video fixture | FFmpeg decoded six distinct portrait frames from the bundled 12-second synthetic rotated H.264 clip. | Not Photos, AVFoundation or the user's screen recording. |
| Xcode package | Project syntax parsed with a local Python parser. Scheme, target references, app and test memberships, camera usage text, RGB icon, test movie and Swift delimiter checks passed. | Static checks cannot verify compilation or app behaviour. |

See `LocalChecks.txt` for recorded command output. To repeat without the private fixtures use `bash Checks/run_local.sh`. To include them pass all three original .beleefscan paths after the script name. The legacy reader uses only the Python standard library.

## Written, not run

- 25 Swift package test methods for inspection state, manual data, geometry, floor history, replay, photo ownership, label conflicts and clip timing.
- Seven additional iOS integration test methods for cold loading, write failure, geometry PDF, checklist PDF geometry and values, missing or conflicting evidence, decoding and invalid video. The Xcode scheme includes both sets for 32 total.
- Run `bash Checks/mac_verify.sh "SIMULATOR-UDID"` on macOS, then run the physical phone checklist in FieldGuide.md.
- To check an actual exported report, with optional pdfplumber installed, use `python3 Checks/check_pdf.py "/path/to/condition.pdf" --expect-water 123.45 --expect-ni "Front door and locks"`. Confirm the values were manually entered for that test.

## Unavailable here

No Swift compiler, Xcode, Apple iOS SDK, signed device, Apple simulator, Vision, PDFKit, AVFoundation or RoomPlan runtime was available. There is no iOS build/test result, device accuracy claim, TestFlight upload or provisioning change. Prior tests on a different app or build do not count toward this record.
