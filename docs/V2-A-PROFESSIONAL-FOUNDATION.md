# Omnidite OS V2-A — Professional application foundation
Founder authorized launch on 2026-12-11. Extends issue #5 and EPM-01–15; no competing branch or replacement backend. V2 is a product modernization designation, not an accepted release version.

| Milestone | Current evidence | Exit criteria |
|---|---|---|
| V2-01 | Initial EPM audit and code inventory recorded | Complete competitor capability-by-capability evidence, authenticated walkthrough, gaps mapped to existing implementation, explicit unknowns |
| V2-02 | Connected design tokens and density control committed | Both themes, consistent typography and spacing, contrast/focus review, responsive states, persisted appearance; acceptance screenshots |
| V2-03 | First visual shell pass committed | Full-screen desktop, resizable/collapsible navigation, coherent hierarchy, accessible global actions, no horizontal page overflow, mobile navigation |
| V2-04 | First board and workspace style pass committed | Reconcile sidebar hierarchy and contextual actions, compact toolbar, meaningful empty/loading/error states, view switching and editable settings, real data |
| V2-05 | Outstanding | Keyboard grid navigation, fast inline editing, column resizing/reordering, selection/bulk operations, paste validation and reversible changes with conflict protection |

Initial commits: 29714c9 (CSS design tokens and connected shell), d3bbf46 (browser-local compact/standard/comfortable control), f4236c8 (reload persistence test), edd174d (authenticated density token fixture). No schema or data mutation; existing API and access rules retained. Density is local to browser and applies to connected workspace presentation; not a shared preference or cross-device setting. Existing dashboard widgets are restyled, not a new dashboard builder.

## Release gates
Use exact head isolated foundation CI, including SQL and authenticated browser fixtures; preserve migration 033 release sequencing and verify production migrations before any promotion. Capture actual desktop 1440x900 and 1920x1080, mobile 390x844, light/dark screenshots with synthetic fixtures; assess density, readable content, overflow, menu discoverability, interaction and accessibility. Verify actual production alias and authenticated read-only smoke after approved release. No previews, paid services, real archive import or R2 expansion. No premature milestone closure.

## Next work
Finish V2-02/03 with meaningful navigation and responsive visual review; implement V2-04 contextual workspace and board controls; then V2-05 keyboard grid and safe editing. Keep issue #5 as canonical tracker and preserve existing Phase 1 implementation/acceptance evidence. Dashboard builder is V2-15–17, but shared design primitives must support it. PM before CRM and ERP.
