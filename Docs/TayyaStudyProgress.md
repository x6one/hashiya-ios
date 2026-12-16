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
