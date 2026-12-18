# Review guide for the first iPhone trial

This project is an independent implementation. The tests from the previous app, including the four Belmore classification assertions, remain separate and unresolved. No previous Xcode project, signed app, user defaults or provisioning settings are needed.

## Decisions to check

- iPhone portrait, iOS 17 deployment target, light theme. The product name is Beleef Field to distinguish it from the existing installation. The practice apartment is synthetic and has its own sample label.
- A property contains named floors. Only the operator adds them. Scanning is continuous between rooms on a single floor, with explicit Next room and Start next room actions. Changing floors starts a separate capture. Floor names and room types are operator decisions. A plan can be recorded without an inspection, and an inspection works without LiDAR.
- The floor source is Apple's processed RoomPlan observation. Apple can misidentify or omit surfaces. The app does not have independent access to true wall positions. There is no automatic corner completion, room invention, wall deletion or inferred glazing. The excluded and proposed states preserve the original coordinates. Some valid doors or windows may stay hidden until reviewed.
- A span is a pair of scan estimates through a manually placed room marker. It requires four intersecting finite walls, near-right angles (about half a degree), no competing room marker or intersecting fifth wall, a clearance of at least 10 cm at the marker, usable height and base checks, and medium or high scan confidence on each support. No gap filling is allowed. A scan warning disables these estimates. Supporting wall IDs appear on screen and in the schedule. An unlabelled open-plan area can still produce spans across multiple zones. Check the chosen walls against the site. No total floor area is published.
- Wall-end warnings use 10 cm and possible duplicate warnings use 4 cm. These are review thresholds, never accuracy guarantees. A freestanding end can be genuine. The 3D view is a floor-specific surface model with camera controls. Openings appear as markers, with no invented cutouts, wall thickness, roof or slabs.
- Room templates generate questions only. Matching is optional and performed on the latest 12 unassigned photos in that room. A proposed image label needs a score of at least 0.80. A different supported fixture group scoring 0.20 or higher suppresses it. Those are heuristic thresholds. A user must check the whole image and accept each match. Label OCR adds text to a note only after review. There is no service that judges defects or automatically tests appliances.
- Evidence flags only check the presence of a note or assigned photo. The operator must assess its sufficiency. Blank, NI, N/A, Yes and No stay separate. A wholly NI item is counted once. A partly NI item retains its other answers. A negative answer remains flagged even with evidence.
- Photos selected from video are individual images with their actual source time. There is no background upload or continuous full-house video recording. Movie review accepts up to 30 minutes or 512 MiB with a 90-second timeout. It samples at most 12 frames. Short defects can fall between frames.
- The app does not include lease-specific legal forms, signing, production sync, Apple account configuration, server analysis or deployment. The draft PDFs are for reviewing the workflow.

## Original issues

| # | Concern | Present scope and remaining work |
|---|---|---|
| 1 | Stairs and drift | Explicit floor starts and independent coordinate frames. Room joins, landing transitions and interruption recovery still need phone trials. |
| 2 | Alfresco | Manual room template and dimensions. No automatic pillars or open-sided boundary. |
| 3 | Void | No automatic detection or void drawing. No guessed area total. |
| 4 | Pool | Inspection checklist and user label only. No site or pool boundary drawing. |
| 5 | Glass or black walls | Proposed openings hidden until checked. Low-confidence walls remain flagged. Missed surfaces are not reconstructed. |
| 6 | Invented offices | No auto-enclosed rooms or predicted office layout. A room checklist or pin is independent of measured walls. |
| 7 | Destructive tidy | No cleanup stage. Manual exclusions can be restored. RoomPlan itself may still change or omit surfaces when joining. |
| 8 | Open-plan sizes | No semantic split. Shared pins suppress spans, use manual tape or laser labels. |
| 9 | Naming | Explicit names, room types and reversible label placement. No autonomous naming. |
| 10 | Room sorting | Room identity is selected by the agent. No automatic full-house video sorting. |
| 11 | Misplaced photos and ticks | Explicit destinations, item approval, photo moves, evidence checks. A photo does not answer a question. Needs field testing. |
| 12 | Cracks and patches | Detail photography, zoom and manual notes. No defect detector. |
| 13 | Pause, flicker, split walls | Stops after sustained loss. No automatic cross-interruption stitching. No validated pause/resume or flicker behaviour. |
| 14 | Tips and incorrect popup | Guidance during capture. Review a specific saved photo later. No live object quiz or floating plus over Skip. Verify small screens. |
| 15 | Heat | Vision matching happens during review. Thermal performance and long sessions untested. |
| 16 | Mini-map | No custom live mini-map. 2D, 3D and scan notes appear at review. |
| 17 | Triangle scan | Diagnostic converter accepts selected legacy pieces. The specific failed triangle case is not diagnosed. |
| 18 | iCloud | Local persistence only. No iCloud sync or entitlement changes. |

## Suggested test sequence

1. **Simulator**. Open Practice apartment. Check both room labels, zoom and 3D rotation. Inspect a proposed window, exclude it, restore it, then explicitly confirm presence. Export a plan before and after. Check that the unconfirmed window is absent from the first drawing. Verify that the observed dimensions have not changed.
2. **Report**. Create a new property with an Entrance and a Kitchen. Enter water 123.45 in Details, then close and reopen the app. Mark Front door and locks NI. Review count should drop by one and the NI count should rise by one. Verify headings do not collide and the export says NI for each applicable check. Add a scratch note to a different item and make sure an earlier answer survives.
3. **Media**. Import DeviceTests/Clip12.mp4 into simulator Photos. In a room, choose stills from a video. Verify six distinct portrait frames near seconds 1, 3, 5, 7, 9 and 11. Choose one. Reopen, move it to another room and verify it appears only once with the original time. Inspect a corrupt clip, cancellation, timeout and retry separately. A decoding failure must not imply that anything was unseen or uninspected.
4. **iPhone**. Use a small, known rectangular room first. Measure two wall spans independently with tape or laser and write them down before looking at the app. Scan twice from different starting points. Check the raw segments, estimated spans and placement of pins. Compare signed and absolute differences for the same endpoints. Count missing estimates separately. Repeat on a dark wall, glazing and a room with an open side.
5. **Two-storey trial**. Use the provided reference drawing as a layout checklist after confirming the property identity. Its printed address differs from the app screenshots. Expect two floors, living/dining/kitchen, garage, winter garden, two upstairs bedrooms, bathroom, ensuite, laundry, balcony and void. Check omissions separately from inventions. A missing manual label is different from a missing wall. Never compare the advertised built area including outdoor areas directly with net internal area. Use field measurements for dimensional assessment.
6. **Recovery**. Test an in-app still, a system screenshot, OS interruption, tracking loss, heat, poor light, repeated room joins and a deliberate failed save on a throwaway project. A reliable trial preserves the previous saved floor. Record the phone, OS, build, room, expected result, observed result and retained files. Do not expose private addresses, faces or keys in shared diagnostics.
7. **Usability**. Have a first-time operator try the flow without coaching. Record time, corrections, skipped checks, number of rescans, and mismatches between a photo and its intended item. Do not promote this candidate until field results support the intended use.
