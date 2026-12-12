# Omnidite OS V2-A/B — Professional application foundation and work management
Founder authorized V2-A/B completion on 2026-12-11. Extends issue #5 and EPM-01–15; no competing branch or replacement backend. V2 is a modernization designation, not a completed release version.

## Acceptance register
| Milestone | Current evidence | Remaining exit criteria |
|---|---|---|
| V2-01 | Initial EPM audit and code inventory | Complete competitor capability evidence, authenticated walkthrough, gap mapping |
| V2-02 | Design tokens, themes and browser-local density control | Review synthetic desktop/mobile screenshots, contrast, typography, and consistency |
| V2-03 | Connected full-screen shell, keyboard/pointer sidebar resize, collapse and persistence | Visual review and responsive acceptance across routes |
| V2-04 | Workspace/board style and controls; contextual navigation, quick-create and board discovery deployed | Review real-data layout, all route states and controls |
| V2-05 | Arrow grid navigation, inline edits, guarded column minimum width, multi-row typed field editing, TSV copy, guarded rectangular paste; session-local paste undo/redo passed CI | Drag reorder, broader paste types/format support and reversible ordinary edits; complete keyboard audit |
| V2-06 | Existing supported native column catalog searchable | Audit remaining column types, rendering, editing, validation and compatibility |
| V2-07 | Existing configuration, relationships and guarded presentation | Comprehensive configuration and relationship edge-case acceptance |
| V2-08 | Existing configurable views and shared views | Verify all required view types, independent filters/sort/group settings and persistence |
| V2-09 | Existing task detail, documents, updates; inline reply form | Full task detail/collaboration/document workflows and access tests |
| V2-10 | Existing search, filters, templates, My Work; board discovery candidate | Complete global discovery and personal-work/template acceptance |

## Verified production increments
- 27f15d8acbf2f536daa863d606e23138be4e2b7e: CI [48782383215](https://github.com/BULLS192/Omnidite-OS/actions/runs/48782383215) passed. Production dpl_3SkggUpqZFq4CpYkTuYRfZ7CCVLD READY, os.omnidite.com alias verified. Includes drawer/Disconnect correction, sidebar and column resize, grid keys, searchable catalog, inline replies. Migration 033 applied on dedicated OS database; verified restrictive membership policy, forced RLS, API execute grant and no direct API read or executor update/delete on suspension table. No business-record or membership changes.
- 2b0eafc44e8f2125a88f29a81ddd7e531d542243: CI [48783407704](https://github.com/BULLS192/Omnidite-OS/actions/runs/48783407704) passed. Production dpl_wnYimMNMnxeDUNrkANYB8tj426Tn READY and exact alias verified. Adds atomic same-field typed bulk edit/clear across selected rows and spreadsheet-safe TSV copy. This is not rectangular spreadsheet paste or undo. No additional migration.
- Candidate: project navigation prioritized, workspace board filter, contextual folder/board actions, quick item creation, authenticated synthetic visual captures. Exact CI and deployment evidence required before release.

## Release gates
Use exact head isolated foundation CI, including SQL and authenticated browser fixtures. Capture desktop 1440x900 and 1920x1080, mobile 390x844, light/dark screenshots from disposable fixtures only. Review actual screenshots; artifact generation alone does not constitute visual acceptance. Verify production alias and authenticated read-only smoke after release. No previews, paid services, actual archive import or R2 expansion. No premature milestone closure.

## Continuation
Issue #5 remains canonical. Continue V2-01–10 before Phase C. Sidebar width and density are browser-local. Column resizing controls minimum width, not absolute width. Bulk edits are restricted to supported writable types and selected filtered items. Global cross-workspace discovery is not implied by workspace board search. Preserve existing Phase 1 evidence and HQ integration; PM before CRM and ERP. Full A/B acceptance remains open.

## December 12 execution package
- Navigation/quick-create candidate ba153563af0e796c50b97d46405bfe4b2b9f9648: exact CI 48784545052 passed; production dpl_DDAhD28fa1E2eU1AxqgjXGAxAo26 READY, alias os.omnidite.com verified.
- Guarded multi-cell patch candidate: explicit plain TSV preview, 100-cell cap, one displayed group, six existing writable scalar types, blank clears, expected-value validation under dataset lock and atomic existing typed writes. Migration 034, isolated SQL and browser acceptance required before release. No undo/redo yet; quoted TSV and other field types are excluded. Full A/B acceptance remains open.

## December 12 — blocked release resolved
- Exact migration 034 functions verified against tested source (matching bodies, security definer, fixed empty search path). Existing founder administrative role can SET ROLE to function owner but does not inherit owner privileges. In a bounded transaction under existing executor role, grant API execution and revoke PUBLIC execution on board_request_v25 and organization_request_v15; assert both ACLs before commit and verify separately afterward. Same source-matched correction performed on board_request_v24 (031) and organization_request_v14 (033). No business-record changes, no role creation, no schema CREATE grant retained. Broader read-only inventory found 38 of 42 os_v1 security-definer functions still with PUBLIC EXECUTE ACLs; this is not proof of external unauthenticated access (schema usage and internal checks also matter). Audit each older function against its actual migration grants and callers, reconcile only reviewed ACL drift, preserve least privilege, no blanket revocation.
- Guarded spreadsheet paste: 000c3ee46f36f86a14cf330eb037b015abf7ad88, exact CI 48929507839 passed, production dpl_6AJModGf4pYxEdAJB14M3U84Xpqm READY; os.omnidite.com alias verified before subsequent release. Six field types, 100 cells, one displayed group; no quoted/multiline TSV. 
- Paste undo/redo: 6115aa89d7cfbfb407995fe09abf017d26dc9f3a, exact CI 48966148619 passed including browser, SQL and independent recovery. Up to ten committed paste operations in memory for current board/session; every inverse/redo uses guarded atomic patch and rejects stale expected values. Not global undo, not persisted across reload or workspace/board switch; ordinary edits are not captured. Production deployment dpl_7yRd432MX8ehgAmJNkWkf1VT9nR1 initiated, verify READY and alias before marking released. No additional schema migration.
- Next: drag reorder with atomic ordered-list validation, complete native column and independent view configuration, and genuine A/B visual and operational acceptance. Do not claim entire A5 complete from bounded paste history alone.
