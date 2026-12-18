# Tayya study tools — implementation plan

Execution uses writing-plans and executing-plans. Spec: Docs/TayyaStudySpec.txt.

Goal: implement F01–F16 on production, preserving files. Architecture: extend existing store and editor owners with versioned additive sidecars and pure policy functions. Stack: SwiftUI/UIKit/PDFKit/PencilKit/AVFoundation, iOS 17.

Constraints: bundle com.ahmadalawi.hashiya; download-only signed IPA; no Apple upload; no stable-branch changes; no new dependencies.

Review focus: corrupt sidecars never replaced as empty; pending page identity append; deleted/recovered anchors; stale page callbacks; independent Undo across notes/PDF.

Base: 5f4f81bf7575cc2ab4407c45f1507a55ddac3ef4. Older work/tayya-study-update is an ancestor. Base full gate 43454736708 success and signed gate 43554584789 success verified through GitHub run metadata. Historical outputs are not qualification of new changes.

No checkout or uncommitted repository edits existed on this session machine. Isolated clone /workspace/tayya-study on feature/tayya-study-tools. No AGENTS.md present in repository. Swift/Xcode unavailable locally. macOS native tests remain mandatory.

| ID | Initial state from code | Existing source | Expected change boundary | Evidence required |
|---|---|---|---|---|
| F01 | Absent | AudioPageIdentityStore; PDFWorkspace.jump | PageFolds.swift, PageFoldsScreen.swift, PDFWorkspace.swift, LibraryScreen.swift | PageFoldTests + real UI |
| F02 | Partial | InkBrush.eraser; PrecisionInkController | PrecisionInkController, DocumentChrome, MarginNotebook | Selective eraser + Undo |
| F03 | Partial | PrecisionInkTools line geometry | PrecisionInkTools, PrecisionInkController | Geometry positive/negative fixtures |
| F04 | Partial | InkSelection; InkStrokeEditing | InkSelection, InkStrokeEditing | Transforms + persistence |
| F05 | Absent | Native highlighter and PDFKit | TextHighlightStore, PDFWorkspace | Two-column/RTL bounds |
| F06 | Partial | PenPresets; focus; DocumentChrome | PenPresets, DocumentChrome | Preset compatibility + transient pointer |
| F07 | Absent | LibrarySearch OCR is text-only | HighlightSummary, F05 data | Extraction/export/cache |
| F08 | Absent | PDF overlay infrastructure | StudyMasks, PDFWorkspace | Read-only reveal/persistence |
| F09 | Partial | Flashcard.known | Flashcards, ReviewSchedule | Clock/calendar + legacy decoding |
| F10 | Partial | LibrarySearch.find | LibrarySearch, SearchIndex | Arabic ranges/invalidation |
| F11 | Partial | LibraryStore sections, lastOpenedNotebook | LibraryScreen, LibraryOrganization | Hierarchy/restore |
| F12 | Partial | AudioLinks time + strokeCount | LectureEvents, PageAudio, ink/text commit owners | Replay equivalence + unchanged original |
| F13 | Partial | MarginPages multi-page + text/ink | MarginPages, MarginPane, attachments | Old notes + paginated export |
| F14 | Absent | One DocumentScreen owner per route | WorkspaceSessions, LibraryScreen | Independent history/save |
| F15 | Partial | LibraryBackup staging + validation | DocumentHistory, LibraryBackup | Interrupted save/restore |
| F16 | Unverified prerequisite | No checked entitlements yet | Conditional only after F15 | Conflict simulation; actual entitlement verification |

## Task 1 — F01 and compatibility guard

Interfaces: PageFoldStore(folder: URL) shares AudioPageIdentityStore identities. PageFold stores stable pageID and optional category. Read/write throws; resolve with current identities, never fallback to another page. Sidecar lives inside existing backed-up and page-edit-transactional audio/linked folder. PDFWorkspace exposes persisted list and category update without recreating PDFView. Library screen opens a filtered fold browser.

- [ ] Tests first: idempotent set, optional category, insertion identity, deleted source retained, corrupt bytes untouched, delete/undo/backups.
- [ ] Implement store and production connections.
- [ ] Run local diff/tool checks.
- [ ] Run PageFoldTests plus compatibility/page removal suites on iPhone and iPad, then actual UI scenario.
- [ ] Commit completed behavior with results.

## Tasks 2–16

Execute each spec identifier in order. Before each task expand only that task with exact interfaces/tests after inspecting its current source. This rolling detail prevents invented signatures. Each task follows tests-first, minimal production code, focused verification, compatibility checks, commit and ledger. Unexpanded tasks are unstarted, never complete.

## Final gates

- [ ] All acceptance rows, visual matrix, performance comparison.
- [ ] Fresh whole-branch review.
- [ ] One fixed-SHA original + added full test gate on both devices and Maestro, actual exports.
- [ ] Office iphoneos, production signed archive/export without any uploader or Apple API requirement.
- [ ] Verified downloadable IPA, SHA256, archive and bilingual release notes.

## First implementation evidence

- Wrote PageFoldTests before production changes. RED not executed locally because Swift/Xcode are absent; no RED claim. New native tests will run with the actual app on macOS.
- Added idempotent categorized folds using existing stable audio page identity. The page edit transaction and backup already cover that folder, so neither resource schema nor original file paths changed. Browser is filtered and revalidates page identity on opening.
- Ruling: user explicitly authorized continuous execution and a fresh isolated feature branch, so no additional skill plan/worktree approval pause. Used a separate clone because no checkout existed. Detailed plans for later tasks will be expanded from actual code before editing; F02–F16 remain open.
- Ruling: preserve iOS 17/Swift 5 project settings despite generic swiftui-pro defaults for new apps.
- Workflow audit: new push only feature/tayya-study-tools and only native test+artifact steps, read-only token, no secrets or uploader. Other checked-out workflows do not match this branch. Default-branch Office cache workflow_run listens ONLY to an unrelated artwork name and pinned old store SHA, not this workflow. No publication event is triggered. Existing release controller stays untouched.
- Local Tools Python suite passed 54/54. git diff --check passed. Original native baseline is reused, not re-executed. Current F01 not yet qualified.

- Remote Git CLI cannot write (403 iahmadxxx). Official connected GitHub x6one successfully created equivalent tree bda3ed732cfba40f315294ebac9c4f4858c02d31 and commit c8a0c0009996c5dd0e90fbbea0a977537834e060. Local original commit preserved on checkpoint/tayya-study-local-import; active branch now tracks official remote.
- Targeted native run 49909044446 acquired both macOS runners, now executing F01 plus original compatibility/page deletion contracts. No full rerun. URL https://github.com/x6one/hashiya-ios/actions/runs/49909044446
- Review found fold decode was incorrectly inside the old text-load error boundary, which would block unrelated text edits. Added testDamagedFoldIndexDoesNotDisableUnrelatedDocumentEditing before correcting that boundary. It is a new specific contract, not yet run.

### Next F02 interface review (not implemented)

Original InkBrush.eraser is PKEraserTool(.vector), not a selective or bitmap eraser. PrecisionInkController already owns explicit edit Undo, exclusive direct/native gesture policies and durable didCommit callbacks. Plan to add InkEraserPolicy (all, ink, highlight) and temporary return as independent persisted tool preferences, with default preserving existing native eraser. A selective contact must filter by PKInk.InkType.marker, never by color, commit once per ended gesture, and keep original drawing on cancellation. Add tests on both LassoCanvas and MarginCanvas for overlap, cancellation, history and old saved drawings. Keep F02 pending until F01 native evidence is read; do not claim temporary eraser/partial eraser exists in base.

- Run 49909044446 failed compilation on both devices before executing any native test. Confirmed errors: PDFWorkspace.swift new catch blocks at source lines 98 and 107 assigned to the implicit immutable catch error instead of self.error. Corrected to self.error; no timeout or assertion changed. Preserve original log /workspace/shared/study-run-49909044446-failed.log. F01 remains unverified, zero native test success claimed. Next run includes the new corrupt-fold isolation contract, full library route UI, and changed-file formatting checks.

- Next native run 49909975175 uses e3c9e6d6c626f1889b4f2b6c547a71d192495f2d; fixed compiler shadowing and strengthened F01 error isolation and library navigation. Waiting without duplicate native dispatch. Read-only planning and tests-first file SelectiveEraserTests started locally for F02; no F02 production changes yet.

- Confirmed iPad run 49909975175 job 153820215141: 5 PageFoldTests + 7 PageRemovalTests + 5 StudioDataCompatibilityTests PASS (17/17). UI failed at PageFoldUITests.swift:17 because the new native toolbar Menu exposed 36pt height rather than 44. Actual layout failure, not permission/timing. Small production fix moves the same action into the existing measured page navigation controls (both horizontal and adaptive branches) with plain style. No new row or PDF overlay added and 44pt assertion preserved. iPhone result still pending. Next run should select only the UI case because storage code is unchanged since the successful iPad 17-case result.

- Final e3c9e6d evidence: BOTH devices passed all 17 storage/page removal/compatibility cases. BOTH failed only the new UI minimum-height contract (actual 36pt). No data loss found in these cases. Source a707de556fb8662c7e893606e774405160cae433 changes placement/styles and selects only PageFoldUITests; run 49912308080 queued. It is not a repeat of passed data tests. Local source matches remote, no application data/version/signing changes.
- GitHub official job logs successfully supplied results when CLI artifact redirect returned HTTP403. Saved concise unmodified native result lines in /workspace/shared/study-run-49909975175-{ipad,phone}-summary.txt. Original xcresults retained by GitHub workflow artifacts.

### F02 implementation started while external F01 runner is queued

Ruling: F01 has completed production changes and both-device data gates, but its UI acceptance is awaiting macOS capacity. Proceed with independent F02 tests/production preparation without declaring F01 done or dispatching duplicate F01 tests. All F02 changes remain local until a focused batch is selected.

- Tests written first for selective type-vs-color behavior, canceled gesture retaining exact data, one Undo/Redo per erase on both real canvas types, exact prior tool restoration, and durable production PDF coordinator save/export. Native RED not executed locally (no Swift/Xcode); no fabricated RED claim.
- F02 keeps old InkBrush raw values and eraser AX ID. Adds ink-only/highlight-only whole-stroke erasers, an explicit native bitmap eraser, and an opt-in UserDefaults temporary preference. Selective gesture uses the original PrecisionInkController commit path and independent native UndoManagers. No storage format changed. Notes and document owners restore their own previous type/color/width only if eraser still selected.
- Core APIs: InkSelectiveErasing.removing(in:along:target:radius:); PrecisionInkController.begin/update/finishSelectiveErase; PDFWorkspace.finishErasing(temporary:); MarginEditorState.finishErasing(temporary:).
- F02 status: local unverified. F03–F16 remain unstarted.

- F02 local Tools suite 54/54 and diff whitespace checks passed. Prepared five native eraser contracts and one UI contract plus original precision controller/persistence and independent Undo regression suites. F01 fixed-layout run 49912308080 still active; no repeat of its successful data gates. New F02 batch is a separate feature, not a rerun of identical code.

### F01 saved-evidence route failure after successful 44pt repair

- a707de5 iPad job 153828793192: 44pt, idempotent primary tap, category selection, unchanged current page, library browser and real row navigation all passed. Final route failed PageFoldUITests.swift:47 (expected page 2, got 1). This is a new real defect, not the previous height defect.
- Downloaded artifact 17053955145 ONCE to /workspace/shared/fold-ipad-original.zip, exact 107237004 bytes, SHA256 8e4bcc1e30976618532a164129ce20ff3e2e0b690cd382a43e1c0b8564c35b4b. Original screenshot shows pre-route PDF page2 selected and folded. Final saved video frame confirms the routed PDF is actually page1 and the fold icon is unselected, so it is not only a stale text field. Evidence under /workspace/shared/fold-ipad-evidence. No new diagnostic tool or run was created to read it.
- Production trace: DocumentScreen.onAppear jumps before a sheet's first native viewport layout; ResizingPDFView.navigate converted coordinates for a zero-sized viewport, while early readingPage/pageChanged can replace the explicit source route with page1. Added testColdPageRouteIsRetainedUntilTheNativeViewportHasSize before fixing this boundary.
- Fix: retain explicit destination only while bounds are zero, serve it as the startup reading page, consume it once after real layout, and initialize the text field from the current owner on appear. No repeated timer, sleep, or navigation in general updateUIView. Original viewport tests are now included because this is a production navigation change. Native verification pending.
- Also the saved sheet showed LTR ordering with Arabic text: PageFoldsScreen now observes and applies the existing localization direction/locale explicitly, as the original root does.

### F02 first native qualification — confirmed eraser ownership defect

- Run 49915014534, source bb5eeba0203b5546834af4c18902d0cc5aa944db: 25/26 unit cases passed per device (21 original precision/persistence/Undo cases plus 4 new eraser cases). One new case failed twice, once per actual canvas class: SelectiveEraserTests.swift:105 expected native drawingGestureRecognizer disabled after selective configure, actual enabled. UI passed creation of pen+marker and selection of marker-only eraser, then failed exact remaining stroke count after contact.
- Root traced in PrecisionInkController.apply: it disabled drawingGestureRecognizer before assigning PKEraserTool; PencilKit's tool setter re-enabled its native gesture, invalidating the exclusive selective policy. Minimal fix moves that same final policy assignment after native tool/ruler configuration. Existing failing assertion, gesture, timeouts and counts remain unchanged. This is hypothesis 1 for this specific eraser fault, independently of F01 issues.
- Retain original logs via official GitHub MCP; no new instrumentation. Pure selection/type checks, actual production file persistence/export, restoration of previous style, and all original nearby Undo tests already passed. Requalify affected shared interaction policies and cold navigation on the corrected source.
- Source 15a6c5c was queued before the previous F02 logs finished. CLI cancel returned HTTP403 (integration account cannot cancel). Set the feature test workflow's standard cancel-in-progress=true so the new corrected push supersedes known-bad old sources using GitHub's normal concurrency, while retaining the completed failing run. No Apple workflow, credential, stable source or assertion changed. This avoids allowing the known failed eraser code to consume another completed macOS batch.

## Directed qualification milestone — F01/F02 core passed

Source 38ad01374fd4234be7a4de8c3d32a4330673c4ca, run https://github.com/x6one/hashiya-ios/actions/runs/49919274815. BOTH devices: 29/29 XCTest + 2/2 real XCUITest, zero failures. Includes cold-route viewport regression (3 total viewport cases), 15 original precision controller cases, 2 original persistence cases, 5 new selective eraser cases and 4 original Undo isolation cases. Both PageFoldUITests and SelectiveEraserUITests passed with original assertions unchanged. Confirmed eraser policy RED at bb5eeba → GREEN at 38ad013, and page-fold cold routing UI RED at a707de5 → GREEN at 38ad013. The 17/17 original fold/storage/compatibility gates on both devices at e3c9e6d remain evidence for unchanged data helpers. Final release must still requalify all original+new tests on one frozen SHA.

F01 core: passed directed gates. F02 core: passed directed gates. Final full accessibility/visual matrix and performance acceptance remain open, so no release/IPA success claimed. No tests run against physical microphone or Apple Pencil, no Apple upload. Next F03.

Source15a6c5c run49916734719 was canceled as obsolete by corrected workflow concurrency. It has no qualification claim; original logs/artifacts remain. The corrected current run executed all selected cases. Saved immutable native summary excerpts under /workspace/shared/study-run-49919274815-{phone,ipad}-summary.txt.

## Task 3 — F03 interfaces and first tests

- InkShapeRecognition.detect([CGPoint]) returns an optional fitted circle/ellipse/square/rectangle; fittedStroke preserves the native ink/transform/date and refuses erased masks. Conservative closure/size/fit gates and explicit confirmation protect ordinary handwriting.
- Tests written first for both drawing directions, rotated shapes, rejection of open writing/dots/invalid input, preservation of style/transform and masked-stroke refusal. Core implementation is local and has not run natively yet.
- Next: opt-in shape pause observer through documented UIGestureRecognizer APIs, default off, with a short stationary hold as intentional UX. Preview may draw only on a transient layer. Confirmation edits only a fully committed matching last stroke through existing replaceDrawing/Undo/save. Continuing input cancels the proposal. No automatic replacement of Arabic writing.
- Keep F03 native gesture checks separate from claiming physical Apple Pencil validation. F01/F02 already qualified targeted run49919274815 and must not be repeated absent a shared-input regression reason.

- F03 production plumbing prepared with opt-in default off, documented passive touch observation, one stationary-pause preview and explicit toolbar confirmation. The transient shape layer is attached only when assist is enabled; unchanged normal drawing keeps its original native layer tree. No drawing assignment occurs while the gesture is active.
- Native tests now cover recognition/direction/rotation, conservative rejection, style/mask safety, confirmation/Undo on both canvas types, stale/resumed input rejection, preference persistence and reactive propagation into a mounted production PDF owner. UI verifies the real opt-in control and that an open held native stroke is kept with working Undo. Positive circle-pause input is exercised via native controller callbacks in unit tests; no claim of physical Apple Pencil or a real automated circular finger path.
- Native build/verification pending. Next focused workflow includes original ink gesture/persistence/Undo, selective eraser UI and original PDF/Notes line+ruler UI because the shared gesture delegate changed; it does not repeat library/data gates or full release tests.

### F03 first native result and focused root cause

Run49925594990 source d3291a6a3526109a01b7710396ce39c668bca621, iPad job153875457507: 32/33 unit cases pass, one rotated-shape case failed three assertions (square classified circle; both returned dimensions122.474 instead of100). Original 26 nearby unit cases and all four new shape controller/persistence/confirmation/reactivity cases passed. UI3/4 passed, including original PDF/Notes ruler/history and selective erase; new shape opt-in case failed reading the native menu toggle's empty value as a text string.

Math root: equal covariance eigenvalues make a square's PCA axis arbitrary; an axis15° from its edges gives a122.474pt box for a100pt square, which passed the ellipse-first fit. Fix strictly fits the existing minimum-area four-edge rectangle before ellipse classification, keeping every numeric acceptance bound and test assertion unchanged. No threshold loosening.

Native UI failure is under evidence review. The mounted production preference-reactivity unit test proves preference propagation into the retained native recognizer; native menu selection semantics must be checked in saved UI evidence before adapting that UI test. No new diagnostic run.

Environment reconnected during F03; verified running same environment revision973 and preserved checkout, uncommitted F04 test draft, and all saved evidence. No checkout or test restart.

- Both-device final F03 failure evidence agrees (32/33 native, 3/4 UI). Saved original iPad artifact17059871155 once, verified SHA256895ca8ae5da8925265b8613f2fafef8d0bb9eebed66f637ad5870f3847e77df3. Native menu is system-presented and absent from the app-only movie frames; original events/log prove the toggle received the tap and reappeared as Button with empty value. Change UI assertion to the documented native selected/checkmark property, preserving the requirement that enabling really changes state. This semantic hypothesis still requires native validation; no claim of success yet. Mounted production preference propagation already passed.
- Next corrected-source run selects only InkShapeTests, InkShapeControllerTests and InkShapeUITests (7 native + 1 UI per device). Previously passed adjacent input/persistence/history cases are not repeated because their code did not change. Untracked SelectedGroupTests is a preserved F04 draft excluded from this F03 commit.

### F04 next task brief — tests-only preparation while F03 gate runs

Existing production selection already moves/scales/recolors/changes width. Two concrete gaps: no rotate action and paste appends identical coordinates without selecting new strokes. Planned minimal interfaces: PrecisionInkController.perform rotate-left/right15degrees around shared selected bounds; pasteDrawing(PKDrawing) uses existing16pt spacing, one original replaceDrawing commit and selects only appended indices. Reuse helper in both Notes controller and document Coordinator, retaining document-wide clipboard. No new drawing engine, persistence schema or undo manager. Add two native menu actions with existing localization.

Six tests are drafted before production changes: shared-center rotation+one Undo, offset paste/new selection, style/unselected pressure preservation, masked/transformed ink preservation with exact Undo, actual document coordinator persistence/export, and mounted actual split with source PDF90degree rotation and independent Notes/document history and stable viewport. One native UI control/screenshot case drafted outside source. First run existing-API tests on one device to establish missing behavior RED; then implement and qualify both devices with original adjacent input/persistence/Undo suites. F04 remains unimplemented until F03 directed gate is read.

- Corrected source d699674a9105dd995a05e1ffc498e0f98c027c00 run50091522541 iPad job154438679945: seven native shape cases and one actual UI case PASS, zero failures. Read original job log, not only job status. Rotated24-shape fixture case RED→GREEN; native Toggle isSelected assertion PASS and actual opt-in drawing+Undo completed. iPhone still waiting for hosted macOS capacity, so no both-device qualification claim. No repeat dispatch. Summary saved /workspace/shared/study-run-50091522541-ipad-summary.txt.

- Infrastructure result: iPhone job154438679411 was canceled by GitHub after15m with steps=[]; it did not build or execute any test, and original log endpoint returns404 BlobNotFound. This is not an app failure. Run50091522541 overall red despite iPad8/8. Official actions/runner-images and GitHub standard-hosted-runner documentation confirms macos-15 is nowARM64 and macos-15-intel is the standard4CPU Intel label (public repo free), distinct from paid-large. Ruling: next phone-only job uses macos-15-intel to avoid the documented ARM capacity queue. No rerun of passed iPad.
- Phone recovery batch first verifies unchanged F03 seven native+one UI, then runs new SelectedGroupTests baseline separately against unchanged production F04. Expected baseline missing rotation and offset/selection assertions to fail; preserve separate xcresult and per-step outcome rather than calling that red overall gate a release failure. Added tests use only existing APIs. No production F04 implementation yet.

- Ref publication blocker: GitHub x6one create_tree/create_commit succeed, but update_ref of feature/tayya-study-tools returns Action failed / UNKNOWN, including a controlled commit with no workflow diff. Remote staysd699674; unprotected branch, active rules=[]; created3d58a800 contains intended tests+Intel workflow, created4d270dc7 contains tests+docs only and [skip ci], neither ref advanced. No unsafe CLI fallback or secret extraction.
- Ruling: use one isolated recovery branch tayya-study-tools-recovery, from the exact existing production feature source plus saved F04 tests/config, to try the official create_branch route independently of the failing update route. Change only the feature workflow push match to this branch; all other checked triggers exclude it, read-only token/no secrets/no Apple chain. This is a continuity repair, not a restart or new production source. If creation fails too, retain all local/dangling commits and report the concrete connection blocker.

## F03 core directed qualification passed; F04 native RED observed

Run50095776006 source266264399aebe9a949c6a853968a8667e46d5ffb phone job154454018583: seven native F03 cases and actual open-handwriting/Undo UI PASS (8/8). App tree4a16448e5b5cc30cf4e847530bf3cc7bee4c2b50 exactly matches iPad8/8 sourced699674 run50091522541. F03 core passes both; final visual/performance/full same-SHA gate still open. No physical Pencil/circular touch claim. Saved original native result excerpts /workspace/shared/study-run-50095776006-summary.txt.

Same job's separate F04 baseline executed six tests, all failed with21 assertion failures. Confirmed missing rotate actions (returnedfalse; endpoints20,60 unchanged) and paste0pt offset/empty selection on both actual canvas types and document Coordinator. Tests also compared reserialized subset PKDrawings by bytes; even the no-op rotation and pre-existing recolor/width path showed equal-length/different-byte envelopes. Ruling: newly constructed subset/decoded-drawing comparisons must check every public stroke field, not its new archive envelope: ordered stroke count/type/color/randomSeed/transform/mask elements/creationDate and every point location/size/time/opacity/pressure/azimuth/altitude. Keep strict direct file-save and in-place Undo byte comparisons. No count, geometry tolerance, timeout or Undo requirement weakened. Added a native archive round-trip semantic case and varied pressure/opacity fixtures. randomSeed is public since iOS16, verified in official Apple declaration.

F04 implementation after observed native RED: add only15degree shared-center rotation and one pasteDrawing helper with existing16pt token, one original commit/Undo and selection of appended strokes. Both document-wide clipboard and Notes clipboard reuse helper. Existing storage/history/input owners retained. Actual UI test exercises native selection menu/copy/offset paste/history and visible ink screenshot with stable viewport. Native GREEN pending.

CI economics: Intel job finished28m20s; original log proves Homebrew no longer supplies Intel bottles, explaining expensive source-tool setup. Next uses one standard macos-15 ARM host for both devices sequentially sharing DerivedData, instead of two competing ARM matrix slots or unsupported Intel tooling. Separate commands/results/summaries for phone and pad; pad still runs if phone fails.35min job limit and all native assertions unchanged. No F03 UI repeat or library/full gate; selected F04 seven native plus21 original precision/persistence/Undo cases and one new UI per device. Only existing workflow updated, no secrets/uploader/publication chain.

### F04 first implementation evidence and one focused correction

Run50143270421 c07d849 phone25/29, pad26/29; zero skipped on each native summary. All21 original precision/persistence/independent-Undo cases pass both. New rotation including masked/transformed pressure-preserving strokes and mounted rotated-PDF split/Notes history cases pass both. Pad real copy/paste/rotation/Undo/Redo/visible-ink UI passes. Three new comparison cases failed only on native archive representation: UIColor alpha Float32 representation versus its original CGFloat, and decoded rotation coefficients0.9659258127212524 vs original Double0.9659258262890683. Correct the test to compare all RGBA components at native Float32 precision and to compare the production reopen against independently decoded saved bytes. Strict direct saved bytes, in-memory history bytes, ordered points/masks/style/transform checks remain. Do not modify production save/codec for native quantization.

Actual phone UI fault differs: paste never occurred (inkTool remains1 instead of2). Original video shows12-row menu clipped afterCopy on iPhoneSE375x667. Synthesized event provesCopy touched160,587.5 butPaste160,629.5 falls below visible menu (around606) onto the underlying bottom dock. AX row frame is inside the window but outside its real menu viewport, so original helper's existing window-only check cannot prove it visible. Rotation and copy succeeded; Pad same UI and unit clipboard/paste paths passed. Minimal production UX correction nests the existing move/scale/endpoint controls under their existing heading, leaving rotation/copy/paste directly visible in a five-row main menu. Existing leaf AX IDs/labels unchanged, no test wait/count/assertion changed. Do not add new instrumentation or blame clipboard lifecycle without evidence.

Artifact17159605192 downloaded once to /workspace/shared/f04-native-50143270421.zip;138976051bytes; SHA2565f849d525ad3fcd5cfebe4dd70a4012ddeaf39ec2e9327129daada8560af21e6 and ZIP CRC verified. Native summaries/original shots/video/events are under /workspace/shared/f04-native-evidence. Frame extracts are diagnosis only; original images/movie retained. Native result excerpts /workspace/shared/study-run-50143270421-summary.txt.

Local development capability: official Swift6.0.3 archive verified with Swift signing key and GPG exit0; extracted user-locally, no app dependency/system package change. Foundation CGRect/Codable/XCTest smoke passed with -swift-version5. /workspace/tools/TOOLS.md indexes exact compiler/license and /workspace/tools/swift-setup/verification.json retains archive SHA/signature evidence. For subsequent pure Foundation policy tests this avoids unnecessary macOS RED-only cold builds; UIKit/PDFKit/PencilKit and real iOS gates remain onmacOS. No Xcode onLinux.

### F05 independent policy preparation during F04 corrected-source verification

Ruling: prepare only independent value-only geometry in separate untracked files while the corrected F04 source is running; do not change shared editor/gesture/storage or push F05 until F04 qualifies. This preserves the exact running F04 source and feature order at integration. Scope is not completed F05 or an iOS test result.

Tests first: actual App/TextFollowingHighlight.swift stub and Tests/TextFollowingHighlightTests.swift copied byte-exact into local Foundation-only Hashiya namespace test target (not iOS app); source SHA attestations retained. Empty-policy RED:7 XCTest cases,12 assertion failures. Implemented bounded word-box intersection and row/gap policy →7/7 GREEN. Added narrow-column/native-line-ID and missing-line-confidence cases before correcting the policy:9 cases with4 assertion failures RED, then9/9 GREEN with unchanged assertions. Native line identity is required to merge words; without it keep separate word fragments. Preserves Arabic reading order and separates two rows/columns, rejects invalid/tiny paths and no-text matches. Logs /workspace/shared/f05-*-red.log and *-green.log plus exact source attestations. No UI/storage connection or feature qualification claim; F04 still first open native gate.

## F04 core directed qualification passed

Source533b40f18616e4252c59a04a4d7052b7108ca95a run https://github.com/x6one/hashiya-ios/actions/runs/50148207644 job154638467680: BOTH devices7/7 SelectedGroupTests and1/1 actual native UI pass. Original log read; excerpts /workspace/shared/study-run-50148207644-summary.txt. Phone clipboard UI RED atc07d849 → GREEN with identical gesture/count/history/frame/pixel assertions after compact menu fix. This corrected run executes8 selected cases/device; reuse21 original adjacent cases/device passed atc07d849 for unchanged owners, do not claim they ran again. Final full matrix/all-test same-SHA release gate still open. No Apple upload, no newIPA. NextF05 native integration; local9-case Foundation policy already RED→GREEN with attested exact-source copies.

### F05 policy/cache local milestone — not integrated yet

App/TextHighlightCache.swift and6 tests added before implementation. Stub RED:6 cache cases fail with14 assertions/errors (2 missing-file errors because stub writer wrote nothing); existing9 policy cases pass. Implemented version1 strict index validation, stable pageUUID keys, drawing+source digest requirements, atomic writes, no corrupt-index overwrite, duplicate page/stroke detection, geometry/range validation and stale-result rejection. Then15/15 local XCTest GREEN. Added an avoided-middle-word regression (route detours below that word), observed RED3 assertions before requiring consecutive source ranges for merged words; now16/16 GREEN. No arbitrary tolerance or wait changed. Exact source copy hashes in /workspace/shared/f05-cache-{red,green}-source.json and f05-skipped-word-{red,green}-source.json; corresponding actual XCTest logs retained. These are Foundation-only tests, not iOS build/feature qualification.

F04 qualified artifact17159044679 downloaded once: /workspace/shared/f04-qualified-50148207644.zip,141515205bytes, SHA256d6eba1783a8c62165c9dc86a0b6a810f86cf59cf2a4c973d97dd1125a9f21692 and CRC verified. Native summaries confirm8 passed,0 failed,0 skipped EACH. Viewed both original PNGs (phone83C3CCB0-1FB1-45FA-BC85-28F56358C688, padFB991F8D-E763-4DC5-97C3-1F135D0DF4A3) under /workspace/shared/f04-qualified: both real rotated lines and offset copies visible after actual UI history. No crop/rotation/mockup used.

F05 native interface plan: PDFTextHighlighter selects real native words with PDFPage.selectionForWord/range APIs, samples only the current path and caches bounded current-page words. Treat untrusted line grouping as separate word fragments; no rectangle across columns. Convert through actual PDFView/overlay APIs for crop/rotation/zoom, fit native marker strokes clipped to each source word and export only the original PKDrawing renderer. A new explicit follow-text mode extends the existing direct PrecisionInkController gesture/one-commit path; native free mode stays available. Capture coalesced actual touch samples for curved no-text fallback; no separate canvas/render/storage engine and no fake replay timing claims. Source links use the tested derived cache inside existing backed-up audioFolder with stable AudioPageIdentityStore page IDs and two fingerprints; never trust a mismatched stroke index. Add native fixture/coordinate/one-Undo/source persistence/export/corrupt-cache/backup tests first, then wire provider. No new iOS dependency or Apple action.

### F05 native integration prepared — native execution pending

Native PDFKit word sampling, bounded page/word cache and clipped native PKDrawing markers are wired into the original direct-gesture controller. Coalesced real contacts retain curved freehand fallback; fitting commits once through original Undo/save/writing marker. Explicit document-only text-following mode, automatic native glyph height (no ineffective width button); original free mode and Notes tools retained. No PDF annotation duplication. Source cache uses existing backed-up linked audio folder, stable page UUID and hashes of actual saved drawing bytes plus native source geometry/text; corrupt cache preserves raw drawing and existing file, with error. Source links are derived: never trust mismatched drawing fingerprints after edits/history.

Native tests written before wiring: actual English/two-column/Arabic/mixed text and image-only fixtures; mounted overlay crop/four-rotation conversion; both owners curved fallback/Undo; production fitted markers/source-save/reopen/export/dedup/history; corrupt cache fallback; preceding-page deletion/undo/real backup. UI uses the real tool/gesture on clear paper to prove fallback, exact count/history/visible marker/frame/page, not a claim of native word matching or physical Pencil. New8 native unit +1UI pending. Already observed16 Foundation RED→GREEN cases unchanged. Syntax-only parse of10 changed/new native Swift files exit0 and git diff --check exit0; these are not SDK typechecking.

Next isolated native gate selects57 unit +1UI cases per device (new24 + original33 precision/persistence/Undo/page-removal/compatibility), one ARM runner sequentially sharing build. Workflow YAML parsed and exactly two device commands verified. No full gate repeat, secrets, Apple API, or publication. F05 remains open until real native results and original visual evidence are read.

### F06 independent preparation while first F05 native gate runs

Ruling: keep the remote F05 source frozen while preparing independent F06 files locally; do not push F06 or declare F05 qualified before reading native results. Foundation toolbar preferences tests observed5 cases/8 failures against stub, then5/5 GREEN (combined21/21 including unchanged F05 pure tests). Strict versioned preference refuses missing/duplicate core tools, corrupt/future/non-Data values, preserves prior bytes. Trail policy3 cases/5 failures RED then3/3 GREEN: bounded128 finite monotonic samples,0.6s expiry, explicit exit/reset. Local logs/attestations /workspace/shared/f06-{toolbar,laser}-{red,green}*. Initial toolbar attempt failed on sandbox read-only default clang cache before tests; corrected existing workspace module-cache environment, not source or test assertions.

Five native pen-group tests written before implementation (not executable onLinux): old three presets/default legacy bytes, independent subject copies/selection/relaunch, rename/delete, invalid names/unknown ID, corrupt/future preference refusal. Prepared additive group key and settings sheet; original pen key/raw values/three slots and direct menu leaf IDs retained. Explicit real laser UIView has no store, Undo, drawing or recording reference and consumes contacts only while enabled; Swift syntax parse only, no native/physical-Pencil claim. These F06 files remain local/uncommitted and not yet integrated into the document owner.

F05 source541db08de5188d72cbc8e20c795b3beaca97bd06 run50160612567 initially queued with0 steps; after6min actual checkout/generation/changed-Swift checks/device selection pass and phone native test step starts. Watching at180s, no duplicate dispatch or frequent API polling.

F06 local integration extended (not pushed while F05 runs): toolbar layout keeps exactly two structural child identities (document and chrome), moves their placement without a conditional duplicate PDF host, and reserves real non-overlapping bounds. Geometry policy2 cases/14 assertions RED then2/2 GREEN; logs/attestations f06-editor-layout-{red,green}*. Ruling: do not rely on ScrollView safe-area interpretation for the existing explicit GeometryReader/PDF frames; a small two-child SwiftUI Layout uses tested rectangles. Ruling: left-handed preference mirrors core tool order while keeping Arabic/English text direction unchanged; both preference and group controls explain behavior. The existing five IDs/actions, contextual tools, focus restore and old direct six-row favorite menu are retained. Study settings/laser are a nested top-level secondary menu, avoiding more native menu rows. Auto-hide reuses the visible existing Focus restore. Laser overlays only the retained study surface, not navigation/dock. No renderer/history/store/recording dependency in laser.

Three new UI contracts are written before native qualification: actual laser on an existing stroke preserves counts and true Undo/Redo; subject selection survives real relaunch and defaults remain accessible; top/bottom/handedness preserve same PDF size/page/live Undo and reading auto-hide has a visible restore. Original favorite-menu touch/relaunch and Notes line/ruler/Undo cases remain selected. Next F06 prepared gate27 unit+6UI/device, one host sequential, plus actual saved highlight PDF/PNG attachments from an existing production test for visual export review. No promise of native GREEN before execution. Original F05 phone step completed success by18min, pad executing; complete original summary/log inspection still pending. Official live job-log download404 BlobNotFound while in progress; do not classify this as test/permission failure or retry downloads until job completes.

## F05 core directed qualification passed

Source541db08de5188d72cbc8e20c795b3beaca97bd06 https://github.com/x6one/hashiya-ios/actions/runs/50160612567 job154682218443 completed success,20m55s actual runner time. Original job log read:57/57 unit and1/1 real UI EACH device. Native summary JSON confirms58 total,58 passed,0 failed,0 skipped each (iPhoneSE3/iPadminiA17Pro, iOS26.2 arm64). All8 native PDF fixtures,10 word policies,6 cache cases and33 original precision/persistence/Undo/page-removal/compatibility contracts pass both. No native RED claim for SDK wiring; pure policy/cache observed RED→GREEN previously.

Artifact17168081207 downloaded ONCE,160641916bytes; SHA256e8ff129073266140d10e8faaec7c9f4a57a6763e3c91d1bedf8af3c59993761b, ZIP CRC and paths verified. /workspace/shared/f05-qualified-50160612567.zip and extracted f05-qualified. Both original PNGs viewed: phone62BAF9D2-5EA1-4B6A-A84C-3B5C892341C9 and pad62C6FEF6-8E77-48CE-9760-CAB5DC95D5F1. Actual green marker on clear paper is visible; these prove genuine no-text fallback, not a word-match screenshot or physical Pencil. Real fitted export Before/After PNG+PDF attachments were added to the existing production save/export test for the next source to complete visual word/export review without rerunning all58. Full later visual/performance/frozen release gates remain open.

Environment reconnected during artifact transfer: original complete ZIP already present/CRC valid; no second download. All uncommitted F06 files survived. Native raw summary excerpt /workspace/shared/study-run-50160612567-summary.txt.

F06 precommit verification:10/10 selected Foundation tests pass exit0 after exact source attestation; log /workspace/shared/f06-precommit-foundation.log, hashes f06-precommit-source.json. Syntax-only parse of14 changed/new native Swift files exit0, git diff --check exit0, workflow YAML exactly2 test commands. Structural original-method comparison confirms195/195 retained,267 current methods,0 missing; this is NOT an executed267-case result. Prepared native27unit+6UI/device gate only, not full release. F06 native functionality remains unqualified until that run. F07–F16 unstarted. No Apple/ASC/TestFlight, no IPA, no version/build/bundle change.
