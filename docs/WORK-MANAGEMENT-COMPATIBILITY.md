# Omnidite OS — Work Management compatibility programme
Baseline: production 272359f, accepted OS-03 core board engine, Founder token login and one live private board. Audit dated 2026-12-09. This is a product backlog, not a claim of full parity. Independent UI and implementation; preserve existing OS/HQ contracts. R2, attachment expansion and historical imports paused by Founder. No paid AI/services or marketplace purchases.

## Evidence and scope
Reference: monday AI work platform (work management), including documented Pro/Enterprise controls as design references; CRM/service/dev and third-party marketplace/AI products separately scoped, not assumed available on the current subscription. Public help center and release/plan differences; exact account menu/rollout and integrations still need direct read-only inspection. Sources:
- [Workspace navigation](https://support.monday.com/hc/en-us/articles/360010785460-Getting-started-with-workspaces)
- [Workspace settings](https://support.monday.com/hc/en-us/articles/28869384701586-Workspace-settings-and-customization)
- [Board basics](https://support.monday.com/hc/en-us/articles/115005317249-The-basics-of-a-board)
- [Column types](https://support.monday.com/hc/en-us/articles/115005310285-Available-column-types-on-monday-com)
- [Column controls](https://support.monday.com/hc/en-us/articles/115005466609-The-basics-of-columns)
- [Views](https://support.monday.com/hc/en-us/articles/360001267945-The-board-views)
- [Profile](https://support.monday.com/hc/en-us/articles/360000278879-How-to-customize-your-profile)
- [Teams](https://support.monday.com/hc/en-us/articles/115005884405-All-about-teams)
- [Account administration](https://support.monday.com/hc/en-us/articles/115005321509-The-Administration-section-on-monday-com)
- [Permission hierarchy](https://support.monday.com/hc/en-us/articles/360019222479-Permissions-on-monday-com)
- [Account permissions](https://support.monday.com/hc/en-us/articles/360003457320-Account-permissions)
- [Dashboards](https://support.monday.com/hc/en-us/articles/360002187819-The-Dashboards)
- [My Work](https://support.monday.com/hc/en-us/articles/360019300579-My-Work)
- [Search](https://support.monday.com/hc/en-us/articles/115005334069-Search-Everything)
- [Archive and restore](https://support.monday.com/hc/en-us/articles/115005314609-How-to-archive-and-restore-data)
- [Plan differences](https://support.monday.com/hc/en-us/articles/115005320209-Available-plan-types-on-monday-AI-work-platform)

Legend: Core = working basic equivalent; Partial = limited implementation, not parity; Gap = not implemented; Hold = deliberately deferred. Each row needs independent UX, data, API, authorization, keyboard/mobile, migration and regression acceptance; no placeholder button labelled operational.

## OS-03.1: shell, navigation and organization
| Reference capability | Baseline | Acceptance backlog |
|---|---|---|
| Account home, recents, favorites, quick switch | Gap | Recent/favorite resources per authenticated principal, home/dashboard settings, global search, accessible shortcuts |
| Main workspace, workspace picker, browse/pin/search | Partial | Real membership-aware multi-workspace directory, open/closed, default workspace, sorting/filtering |
| Folder/subfolder, rename/move/duplicate/reorder | Partial | Unified real sidebar, bounded hierarchy, drag/drop plus keyboard alternative, folder privacy inherited correctly |
| Board/doc/dashboard/form/workflow assets | Partial | Unified typed assets, create from blank/template, icons, description, overlay/deep link, independent permissions |
| Workspace landing, members/owners, content management | Gap | Overview, join/request/invite, asset counts, role-aware cleanup |
| Theme, accessibility and responsive behavior | Gap | Light/dark/system, readable cells, keyboard focus, consistent menus and contrast |
| Local pilot and legacy business modules | Partial | Explicit separate local sandbox and existing business links, never silently mix data |

## OS-03.2: board mechanics
| Reference capability | Baseline | Acceptance backlog |
|---|---|---|
| Main/private/shareable boards | Partial | Board visibility chooser, explicit membership and guest policy, no access escalation |
| Board name, description, type, owner, subscription, notifications | Partial | Editable metadata, ownership transfer, subscribers and mute settings |
| Board menu | Partial | Duplicate structure/items/updates separately, move, archive/restore, recycle bin, export, import, save template, activity, permissions |
| Groups | Partial | Create/rename/color/collapse/reorder/move/duplicate, totals, archive/restore with children |
| Items | Partial | Inline add/rename/edit, selection, drag, multi-row actions, duplicate/move/archive/restore, item detail |
| Subitems and multiple levels | Partial | Expand/collapse, separate configured subitem columns, hierarchy moves, rollups, independent validation |
| Column actions | Partial | Searchable center, edit config, descriptions, width, pin, hide, reorder, duplicate, convert type with validation, sort, summary, templates, restrict edit/view |
| Filters and grouping | Partial | Quick filters, person/status/date, AND/OR predicates, sort stack, group-by, saved view-specific options, no security from filters |
| Updates/activity | Partial | Rich text safely rendered, mentions, replies, reactions, pin/edit, activity history, item audit; file bytes hold |
| Batch edits | Partial | Atomic set values/move/duplicate/archive; undo and explicit conflict handling |
| Import/export | Hold | Local validated exports and mapping later; do not ingest historical data now |

## Column center inventory
Each type has storage schema, typed validation, editor/display, blank semantics, sorting/filtering, copy/export and permission criteria. Existing types have limited config. Keep unknown source type raw on later import; never silently convert.
| Column | Baseline | Design |
|---|---|---|
| Item name | Core | Required primary text, keyboard editing, item link |
| Status | Partial | Configurable ordered labels/colors, empty and completed states |
| People | Partial | Stable member/team IDs, single/multi, search and avatars; not free text |
| Workdoc | Gap | Typed private doc reference, doc permissions |
| Numbers | Partial | precision, unit, currency, aggregate and validation |
| Timeline | Partial | Start/end range, milestone, date math; existing separate date fields |
| Date | Partial | Date/time and timezone-aware behavior |
| Text and long text | Partial | Plain and multiline variants, safe display |
| Connect boards | Gap | Scoped item relation, cardinality, cross-board and workspace policy |
| Mirror | Gap | Read-only derived values, ACL intersection and missing target handling |
| Checkbox | Core | Boolean with null/unchecked semantics |
| Link | Partial | Valid http(s), label, safe navigation |
| World clock | Gap | IANA zone and localized display |
| Item ID | Gap | Stable computed identity, display format |
| Phone | Gap | Locale validation, optional country code |
| Location | Gap | Address/coordinates, map view; no paid geocoding by default |
| Files | Hold | R2 later; bounded existing attachments unchanged |
| Tags | Gap | Workspace tag catalog and multi-select |
| Vote | Gap | Per-user votes and aggregation |
| Rating | Gap | bounded integer scale |
| Creation log | Gap | immutable server creator/time |
| Last updated | Gap | server audit metadata |
| Auto-number | Gap | stable numbering with defined reordering behavior |
| Progress tracking | Gap | derived completion from configured statuses |
| Button | Gap | approved bounded action, no arbitrary execution |
| Dropdown | Gap | ordered single/multi labels |
| Week | Gap | ISO or configured week range |
| Formula | Gap | sandboxed expression grammar, no eval, dependency/cycle guards |
| Country | Gap | ISO country codes |
| Color picker | Gap | validated color |
| Time tracking | Gap | timer/manual sessions, ownership and aggregation |
| Hour | Gap | validated local time |
| Email | Gap | validated address, mailto; sending requires separate authority |
| Dependencies | Partial | typed relation and cycle guard; scheduling later |
| Date + Status | Gap | composite display/config of existing fields |
| Timeline + Status | Gap | composite display/config |
| Timeline + Numeric | Gap | composite display/config |
| Managed columns/templates | Gap | versioned schema reuse and safe upgrades |
| AI translate, summarize, label, prompt, sentiment, extract file/info, doc generation, improve/write, summarize updates, prioritize, assign people | Hold | explicitly opt-in local HQ capability later; no cloud AI credits |
| Marketplace columns | Hold | third-party inventory and independent integration approval |

## OS-03.3: views and reporting (storage integration held)
| View | Baseline | Acceptance backlog |
|---|---|---|
| Main Table | Partial | Full grid, configurable columns, groups, totals, virtualization |
| Additional Table | Gap | Persist independent config |
| Blank | Gap | Blank view composition |
| Kanban | Partial | group/status column choice, card fields, swimlanes, drag |
| Timeline | Partial | range mapping, scale, group/colors, milestones |
| Gantt | Gap | schedule bars, dependency lines, critical path, zoom and safe rescheduling |
| Files gallery | Hold | R2 integration later |
| Map | Gap | location grouping, coordinates and privacy |
| Workload | Gap | assigned identity, capacity/schedules/effort |
| Chart | Gap | chart config and aggregation |
| Calendar | Partial | monthly/day/week, date/range mapping, timezone |
| Form | Gap | field mapping, validation, private intake, spam prevention |
| Cards | Gap | configurable card grid |
| Pivot | Gap | group/aggregate, subtotal, filter |
| Dashboard board view | Gap | saved widget layout, same source authorization |
| Doc view | Gap | secure embedded workdoc |
| View options | Gap | add/rename/duplicate/delete, pin/default/order/lock, per-view settings, hide main table (not access control) |
| My Work | Partial | cross-board assigned tasks based on real identity, grouping and filters |
| Dashboard widgets | Gap | number, chart, battery/progress, table, timeline, Gantt, calendar, workload, time tracking, text, list and further widget-by-widget audit |
| App marketplace views | Hold | no fake app support |

## OS-03.4: people, teams, profile and admin
| Feature | Baseline | Acceptance backlog |
|---|---|---|
| Profile and avatar | Gap | user-owned display name, title, initials/photo, theme, timezone, language/region, workweek, notifications |
| User directory | Gap | existing member roster, search, active/invited/suspended state, admin role changes with last-owner guard |
| Teams | Gap | named teams, descriptions, image, team membership/owner, subteams, team assignment and mentions; metadata does not grant board access |
| Administration | Gap | general settings, directory, departments, ownership, permissions, work schedules, customization and security |
| Account/Workspace/Board/Column/Dashboard/Doc permission layers | Partial | enforce intersection server-side, role matrix, restricted read/edit, audit denied access |
| Authentication | Partial | current scoped token works; future normal login, expiry, revocation, sessions, invited users, account recovery, MFA/OIDC where supported |
| Security / audit | Partial | tamper-resistant events, no credential logging, session controls, domain policy; no unsupported compliance claims |
| Account export, retention, archive/recycle bin | Hold/Gap | authorized recovery and retention, no hard deletes without policy |
| Notifications/inbox | Gap | activity feed, assignment/mention notifications, preferences, read state |
| Work schedules and departments | Gap | real membership, timezone, holidays/time off, workload mapping |
| Billing/marketplace/AI | Hold | not replicate commercial licensing or claim enterprise certification |

## OS-03.5 release gates
Each slice has source references, demonstrable API and UI acceptance, database isolation, viewer/editor/owner negative tests, keyboard/mobile, production rollback and preserved existing records. Theme/profile, navigation, teams, columns and views are separate gates. No full Monday replacement declaration until tested agreed scope. Do not activate R2 or import backups until Founder revisits storage.


## Incremental implementation checkpoint — 2026-12-09

This is an implementation checkpoint, not a replacement for the baseline inventory above or a full compatibility acceptance certificate.

- Previously released: persistent Founder password sign-in and secure sessions, templates, identity-backed member/team assignments, workdocs, authenticated internal forms, assignment inbox, status-change-to-update rules and shared board count dashboards.
- Candidate release: visible account setup labels and optional password visibility; dependency-only critical-path analysis and float; configurable weekday-based capacity estimates; Pivot view with status/group/assignee/dropdown grouping and numeric sums/averages.
- Planning assumptions: calendar-day inclusive CPM durations, finish-to-start edges, all tasks eligible at relative day zero; no automated schedule mutation. Missing dates or endpoints yield an explicitly partial analysis. Capacity is a task-day estimate, not actual staff working hours, holidays or availability. Pivot operates on filtered accessible board data and is not yet a persistent shared configuration.
- Still open: full organization/invitation and recovery flows, user-specific work calendars, advanced shared view/widget configurations, broader automation recipes and scheduling, remaining native column and board interaction semantics, and real archive reconciliation and fidelity.
- Storage remains paused. No actual historical data is imported, no infrastructure changes are required for this candidate, and deployment is gated by acceptance tests.

## Phase 1 program-planning increment — 2026-12-10
- Founder-approved umbrella tracker: [Issue #5](https://github.com/BULLS192/Omnidite-OS/issues/5). Finish project and program management before CRM and ERP. OS is the sole authoritative business record owner; HQ will consume scoped OS interfaces.
- Gantt baseline comparison: select a separate persisted Date or Timeline column, compare visible items' planned finish with baseline, count late/early/unchanged/missing items and report largest slippage. Positive variance is later; strict ISO dates, calendar-day arithmetic, no source mutations. Selection is session-only. This does not yet constitute immutable baseline history, approval workflow or automatic rescheduling.
- Still open: complete work-management parity and production acceptance; canonical program/portfolio model and rollups; real resource calendars/effort; risk/decision and approval workflows; advanced automation/reporting; OS-to-HQ read contract reconciliation. Archive storage/import remains held. Run isolated CI and authenticated browser acceptance before release.

## Phase 1 workspace overview increment — 2026-12-10
- Baseline variance commit 2f5a813c85dc55e84225c788646fe2f89db734be passed isolated foundation CI [48501930253](https://github.com/BULLS192/Omnidite-OS/actions/runs/48501930253). Production deployment/Founder browser acceptance are not established by CI.
- Workspace work overview adds a direct connected-sidebar entry, read-only board-level rollup, exact Done/Stuck status counts, overdue/due-today/undated triage, personal assignment and search filters, item links and pagination. Board grouping uses stable IDs; counts deduplicate loaded items. Only authorized workspace work_items are used, no new grants or database changes. Report date UTC; custom statuses have no inferred completion semantics. Partial pagination and non-transactional reporting are explicitly disclosed. This is not yet a canonical program/portfolio model, cross-workspace snapshot or a financial dashboard.
- Added calculation tests and connected-browser regression steps. Exact new commit CI and production acceptance remain required. No CRM, ERP, historical imports or storage changes.

## Phase 1 governance starter increment — 2026-12-10
- Workspace overview commit 5c07473c7a6e076c4b9b94b964cccad0a3ab06f1 passed [isolated CI 48506965109](https://github.com/BULLS192/Omnidite-OS/actions/runs/48506965109).
- Migration 022 and versioned routing add atomic owner-only private starter boards for risk registers, decision logs, milestone/exit criteria, objectives/key results and budget planning, using existing board ACLs, typed cells and identity assignments. No sample data, new grants or separate record database. Duplicate names and unsupported types rejected; cross-workspace authorization uses original organization router. Templates UI invokes the new operation only after confirmation. Budget entries are planning data, not accounting postings; no automated risk scoring, enforced approval workflow, immutable baseline history or program aggregation yet.
- New SQL acceptance checks all five layouts, no data seeded, role/tenant denial, duplicate/invalid kinds and retained private access. Exact new CI and reviewed additive migration/deployment required. No production migration has been applied by this increment.

## Phase 1 approval workflow increment — 2026-12-10
- Prior governance release 7d86ba847a971dd83f2c9ad80c965ce99fd98b93: isolated CI 48509966361 passed; migration 022 applied; production deployment dpl_ErBv3NJXe4poAbR13jPojPAV33Ft READY and exact domain verified. Founder refreshed and opened Templates; authenticated interface showed all five starters and workspace overview. Actual production board creation was not performed.
- Migration 023 adds append-only item approval requests and final decisions with forced RLS, scoped board access, one pending request per item, explicit reasons, immutable final history, no self-approval, owner-only approval/rejection and requester withdrawal. Existing item detail UI loads history explicitly; no external calls or changes to item status. Tests cover role denial, self-review, duplicate/replay and private board access plus connected-browser request/withdrawal.
- This is an approval workflow, not yet a mandatory milestone completion gate or frozen approval snapshot. Single-owner workspaces need an independently authorized second owner to approve an owner's request; no additional owners or real requests are created by the agent. Exact CI and production migration/deployment/acceptance are outstanding for this increment.

- Approval candidate CI 48514616428: SQL migration/acceptance and static/mobile smoke passed; connected-browser test stopped at Workdocs Revision 2 before approval UI assertions. Fixed save/reopen by persisted document ID, disabled in-flight submit and asserted successful HTTP response, exact revision increment, reopened content and status settlement. No acceptance checks removed; exact new CI required. Production remains on accepted migration 022.

## Phase 1 program and portfolio increment — 2026-12-10
- Approval + Workdocs correction fb5395299b4e39a020761c8d9315e3306f2979ee passed CI 48515357790, migration 023 applied, production deployment dpl_HcmnnaqZR8PW8kLESkYMSAtQw64w READY and exact domain verified. Authenticated browser visibility on the new release still to verify.
- Migration 024 introduces workspace-owner portfolio/program hierarchy, exclusive existing project-board associations, optimistic revisions, live task rollups, P0–P3 priority/objective and append-only Sunday reviews with health, slippage and commitments. No duplicate task records or production seed. Archive detaches associations without deleting board or review records. Legacy I2/I4 projections remain untouched; canonical reconciliation and HQ read contract remain open. Owner-only program access pending sharing design; rollups are unweighted task counts, not verified milestone completion or cross-workspace totals. Latest 26 reviews visible; older records retained. Exact CI and production acceptance required.

## Phase 1 resource calendar increment — 2026-12-10
- Program and portfolio candidate e18b7cfb4e74fe70f33189c351f6527bc9c841b9 passed CI 48521996421; migration 024 applied with forced RLS and no direct API table grants. Production deployment dpl_9pGH51HbphwBH7UJ4Hgk8SGYX8NU initiated; exact domain and live authenticated UI still require verification.
- Migration 025 adds owner-only per-member weekly available minutes, date overrides, revision guards, and a scoped workspace demand projection. Forecast uses explicit identity assignment, planned dates and Estimated effort (time_minutes), evenly distributes integer minutes over available working dates, detects daily overload, and identifies missing calendar/date/effort exceptions. No inferred employee capacity, automatic scheduling or logged time substitution. Bounded coverage is displayed (1,000 tasks and 250 member labels), no cross-workspace aggregation. Added SQL and unit acceptance tests; connected-browser resource-specific acceptance and production verification are outstanding.

## Phase 1 governance analytics increment — 2026-12-10
- Resource candidate 820d75d042e186d4509587dde9c51634d49ee51c passed CI 48522798275, migration 025 applied, production domain confirmed READY on dpl_5ZX1gbJNKRLEAhYMDRqkvSZV4dMf. New browser regression explicitly exercises calendar persistence and holiday capacity.
- Governance insights adds risk matrix scoring (1–5 × 1–5, high >=15, medium 8–14), increasing-target OKR measurement and budget variances by currency from exact typed starter columns. Missing/invalid values remain unknown, mixed currencies are never summed, and no accounting or automatic escalation is implied. Unit tests included; exact CI and deployment pending. Mandatory completion gates, persistent baseline history, cross-project scheduling and further automation remain open.

## Phase 1 mandatory completion gate increment — 2026-12-10
- Governance analytics eed72b53f8655f399d9bc9fdfedd43cf1440bc96 passed isolated CI 48523443100, including calendar-specific connected browser persistence and holiday forecast. Production deployment dpl_GNogWv7MMszXYU1oYDkZRPVUiqWm initiated.
- Migration 026 introduces opt-in audited item completion gates, snapshots of non-status typed evidence/title/dependencies/attachments on new requests, fresh independent approval requirement for the bound Status column’s Done transition, rejection of stale approval, and protection against completed item edits until reopened. Trigger enforcement covers older routers and bulk updates. Owner can explicitly waive with recorded reason; pre-migration requests cannot satisfy newly enabled gate. Existing boards are unchanged until owner chooses a gate; no automatic gate seeding. Board-wide schema edits and external evidence contents are not frozen; no multi-stage delegated reviewers yet. SQL acceptance included. Exact CI, migration, deployment and production verification required.

## Phase 1 saved baseline history — 2026-12-10
- Governance analytics and approval gate CI passed (48523443100 and 48524151343). Migration 026 applied; exact production alias verified READY dpl_7raf9NXvwAGSQEUTns2WRE3LFwHH. Founder refreshed and confirmed Programs and portfolios and Resource planning visible; read-only browser inspection independently confirmed the authenticated sidebar on preceding production release. Actual gate creation in production not exercised.
- Migration 027 adds immutable server-captured board schedule versions, owner-only capture, scoped board-reader access, timestamp/actor/reason, saved-plan comparisons, new/removed item reporting and per-item finish variance. Existing date-column comparison retained. No task edits or seeded data. Limits: 20 versions, 1000 items per board; not approval workflow for a baseline, resource leveling or cross-board scheduling. SQL acceptance checks immutable dates after subsequent plan edits, access denial and scope. Exact CI, migration and deployment required.

## Phase 1 UI/UX increment — 2026-12-10
- Baseline history 2e896d194e74aaf0403fe5261cff496d3e035f71 passed CI 48532859733; migration 027 applied with forced RLS and immutable executor privileges, production deployment dpl_5qbX69iLRdfvuRpQCiKLjE5urnPv requested.
- UI benchmark against Monday, Asana, ClickUp, Jira and Smartsheet official help sources documented in docs/PHASE-1-USABILITY-REVIEW.md. Grouped authenticated navigation, direct personal work, home shortcuts, legacy local-reference collapse, board breadcrumbs, larger labels/cells, theme-aware focus and wider detail panel with sticky close and Escape. No data schema changes in UI increment. Exact CI and live visual review needed. Remaining functional Phase 1 gaps still open.

## Cross-project dependency and rescheduling increment — 2026-12-10
- UI candidate 88d07bdd01e8fbf53762f11c8000e954ac3aee04 passed CI 48542623463; production deployment dpl_ArgzDdjhjJCsY7TAW7XKj31ki9cF initiated.
- Migration 028 adds owner-scoped cross-board finish-to-start links, mixed same-board/cross-board cycle prevention, bounded workspace schedule preview and explicit atomic application with stale fingerprint rejection using existing authorized set_cell route. Forward shifts preserve Timeline duration and block completed conflicting tasks, missing/inactive endpoints and oversized plans. No background scheduling or resource leveling, no new records seeded. Requires explicit planned Timeline values; not yet arbitrary constraint/lag scheduling. SQL acceptance verifies cross-project cascade, cycle rejection, stale preview and role denial. Exact CI, migration, deployment and live review outstanding.

## Date automation increment — 2026-12-10
- Cross-project dependency/rescheduling candidate 9f6509e1bfc97471959d720fc93e8aa49c7f0491 passed full CI 48556334699; migration 028 applied, forced RLS verified and production deployment dpl_75S5HC1AGyQSauvZnGz5yEVqxs5H initiated.
- Migration 029 adds owner-configured overdue/upcoming date recipes, explicit status exclusion, bounded authorized manual execution using server UTC date, idempotency per recipe/item/due date, enable/disable/archive and append-only execution history. No background scheduler, external messages or arbitrary actions. SQL regression covers duplicate prevention, excluded completion, disabled recipe, authorization and history. Exact CI and deployment pending. Further workflow triggers/actions, full date/time scheduling, broad Monday parity and UI review remain open.

## Phase 1 compound filtering and sorting — 2026-12-11
- Date automation candidate 05ffc6e0ece49859d65638f8c0b98143f5e6d00e passed CI 48557326044; migration 029 applied transactionally, forced RLS and append-only execution history permissions verified. Production alias READY on dpl_DzxsEoZXqtXdhGeAkJwxdWCXQ1EE. Date execution is manual; no unattended trigger or external delivery is implied.
- Connected board advanced filters add up to five AND/OR typed conditions (text, numeric, date, stable member/team identity and empty checks), two prioritized sorts, clear/reset, and deterministic fallback. Missing values do not match comparisons; missing sort values remain last. Existing quick filters and search are retained. Advanced criteria are explicitly session-only, not persisted in personal/shared views; not access restrictions. Unit and connected-browser regressions added. Exact CI, deployment and visual review pending.

## Persistent advanced view configuration — 2026-12-11
- Compound filters candidate 654ab752fcca71aac0bd5d46d8121ff65330ddc6 passed all CI 48722658617, including browser regression and recovery. Production deployment dpl_DhzDtFNwpSspC5zqV3mFoY38ToE3 requested.
- Migration 030 adds backward-compatible advanced condition and sort persistence to personal/shared views, retaining legacy save authorization and validation in the same transaction. Typed field validation, board scoping, bounded expressions and invalid-write rollback included. Existing views without advanced keys still work. UI reopens saved compound settings; fixtures verify viewer personal-only access, shared owner-only saves, foreign column rejection and browser restore. Exact CI, migration and deployment pending.

## Column presentation and customizable dashboard widgets — 2026-12-11
- Persistent view commit 353a62e50f1a14ef462fd0871111431b41e4b2a5 passed CI 48724563225, migration 030 applied, exact domain READY dpl_CZ4kphtoSUogNnMTmTcAi5ud1MPS.
- Migration 031 adds owner-only column description, bounded minimum width and alignment; existing type config and values are retained, stale metadata writes rejected. Shared dashboard layout supports seven selectable ordered widget types (total, done, stuck, completion, remaining, board breakdown, progress by board) with optimistic revisions and existing intersection-of-board-read-access enforcement. Old dashboards retain their existing layout. Advanced filtered matches expand collapsed groups/subitems and show matching counts. SQL and connected-browser fixtures added; exact CI, migration, production release and visual review required. This is bounded widget composition, not unrestricted widget marketplace, column-level permissioning or full Monday parity.

## Linked-workspace member grants — 2026-12-11
- Column and dashboard candidate dd360045b1554b963d448f7fc52ca5bb5237da65 passed CI 48739268636; migration 031 applied; exact production domain READY dpl_2SF2iX897LHDcgVvG6oQoA7JP5My.
- Migration 032 introduces audited explicit grants for existing home members into linked workspaces, requiring ownership of both home and target workspace. No new login credentials, no owner changes, no home-viewer elevation to editor, no private-board grant, no cross-tenant scope. Duplicate grants rejected; current role administration retained. Existing grant suspension/revocation and broader permission models remain open. SQL and browser fixtures test access, isolation, audit and role rejection; exact CI/deployment pending.

## Linked-workspace access suspension — 2026-12-11
- Linked grants 654d455e65d1a45b1da20a9099124adee8df3b5c passed CI 48740018368, migration 032 applied, production READY dpl_Cs5B7ooNvD2Jm6fzpmoh9vWbbxmb.
- Migration 033 adds audited suspend/resume of linked non-owner members, preserving memberships and historical foreign keys. Restrictive membership SELECT policy denies access through old routers and internal scopes, hides suspended membership from active directories, and restores prior role only when home role permits. Owner roles remain protected. Changes apply to subsequent authorization checks; in-flight transactions are not canceled. Browser and SQL fixtures exercise both transitions and old-router rejection. Exact CI, migration and deployment pending. This is linked-workspace suspension, not universal home-account revocation or arbitrary column ACLs.
