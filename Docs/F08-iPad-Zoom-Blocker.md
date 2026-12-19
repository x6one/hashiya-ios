# F08 iPad split/landscape pinch blocker — bounded engineering finding

## Exact last executed source and result

Source `ba05a7004753fba7d9a1c793d62ea7c238e515a6`. [Run50552118045](https://github.com/x6one/hashiya-ios/actions/runs/50552118045), job155983328789. Original summaries: iPhone4passed/4total/0skip; iPad2passed/4total/0skip. Native actual quiz/ink/ordinary-PDF-export/history regression and ORIGINAL `LaunchTests.testPageJumpAndTextEditor` pass BOTH. The two unchanged iPad UI failures are:

- `AnswerMaskUITests.testActualMaskRecalibratesAfterZoomSplitResizeAndRotationWithoutMovingToAnotherPage`, line250: real mask width never proves >baseline×1.05.
- `AnswerMaskUITests.testOrdinaryReaderReallyZoomsAfterTheSameSplitResizeAndRotationWithoutQuiz`, line284: original native word width never proves >baseline×1.05, WITHOUT quiz.

Both same actual UI cases pass iPhone. Conditions remain actual Notes split, divider resize, landscape, pinch(scale2,velocity1), source page1 retained; all assertions/timeouts unchanged. No skips, retries, mocks, programmatic scale substitute, hidden acceptance relaxation or release-gate claim.

## Production paths reviewed

`NativePDF.makeUIView` attaches app tap/hold/annotation-pan delegates to retained `ResizingPDFView`. `Coordinator.setDrawing` changes native markup and canvas interaction according to tool; `refreshAnswerMaskSurfaces` adds/removes actual mask children. `ResizingPDFView.layoutSubviews` refits only on real bounds-size changes, preserves reading anchor and adjusts native scroll offset. No explicit application min/max zoom limit was found in this path. The custom annotation pan's late `gestureRecognizerShouldBegin` guard suggested a recognition-ownership candidate; gating its enabled state before recognition did NOT fix either same iPad test. Its six production lines are fully reverted. This is NOT an accepted production fix.

## Saved visual evidence, independently of AX

Latest iPad ordinary-reader original recording: `1270A9AA-9368-455D-9FB9-726305DB7B00.mp4` inside artifact17335513537. Its manifest timestamps place the original pre-pinch capture at34.469s and synthesized pinch at37.414s relative to recording1797722652.143. Review-only decoded raw video frames at34s and44s are1488×2266. Within fixed raw ROI(x440..650,y1300..1800), actual black source word bounding box is EXACTLY `[554,1379,585,1725]`,3489pixels, both frames. Thus actual source display did not enlarge; this is not only stale AX. Frames are derived review aids, NOT new simulator screenshots or altered delivery originals. Original PNG/MP4/ZIP unchanged.

## Rejected hypotheses — do not replay

1. Native canvas pinch flag ownership: actual property checks passed, same iPad physical zoom failed. Fully reverted.
2. Mask surface simultaneous pinch recognition: same failure; ordinary reader contrast also failed. Fully reverted.
3. Tiny synthetic scale1.3: archived actual finger separation14.142→18.384pt. Scale2 makes separation14.142→28.284pt but same iPad tests STILL fail. No more arbitrary scale changes.
4. App annotation pan competing outside text mode: original text and ink/export/history neighbors pass, same two iPad failures persist. Fully reverted; no stacking patches.

## Established and unresolved

The blocker is shared by ordinary native PDF reader and quiz in this iPad split/landscape CI scenario; NOT proved mask-specific, storage loss, Undo corruption, wrong source page, or portrait screenshot defect. Native primary drawing/PDF bytes and export/Undo assertions pass. The archived tests lack actual native pinch-recognition state and scale before/after, so they cannot distinguish event recognition from native zoom bounds or a layout-driven scale reset. Source review and unchanged pixels narrow the boundary but do not establish which of these is the cause. No trustworthy production fix can be claimed from this evidence.

A next investigation must resolve that specific native recognition/scale boundary with a valid appeared-window regression or existing native visibility transport, not GPU counters, larger timeouts, repeated identical runs, more mask-only changes or an invented root cause. No owner manual test or Apple credential is required for the presently pending work.

## Evidence and release consequences

Artifact17335513537:110303545bytes, SHA256 `266814d29515d94278dae47662258af313a895739b2c8c0b17ac3b7bbc81e7b3`; original ZIP CRC/path verified, raw xcresult/video retained inside ZIP. Prior control run50549576123 SHA `a2ea54cd20d92da6a981a6c1ef25e5790e9420b4073593dc6eef41742cb7c521` also retained. Local artifacts `/workspace/shared/f08-{annotation-50552118045,native-gesture-50549576123}.zip`. Visual review JSON `/workspace/shared/f08-reader-architecture-review/visual-comparison.json`.

F01–F07 directed qualification preserved. F08 directed persistence/CRUD/hidden-source/export/large-font/reopen/ink-history checks preserved, iPad zoom acceptance remains OPEN. F09–F16 are NOT completed. Final all-original+new same-SHA gate, Office/iphoneos signed export and IPA NOT run or produced. No Apple/ASC/TestFlight/main/stable changes. Candidate revert returns App EXACTLY to a9b8b04; no identical macOS replay for this known-source restoration. A skipped redundant revert run is not test success.
