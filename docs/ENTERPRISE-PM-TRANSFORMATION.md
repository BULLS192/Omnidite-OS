# Enterprise PM transformation — competitive baseline and acceptance gates
Date: 2026-12-11 (Singapore). Extends Founder roadmap issue #5; does not replace OS-03/04 or authorize concurrent incompatible changes. Phase 1 PM/program acceptance remains before CRM/ERP. Evidence snapshot: production READY 654d455e65d1a45b1da20a9099124adee8df3b5c (migration 032 per existing release ledger); branch head observed 5eedcca6af3d8f0960afd410529978ba3e6db6e7, migration 033 candidate. Deployment readiness is not feature acceptance.

## Competitive evidence register
Public official documentation, not paid subscription testing or screenshot-based visual acceptance. Confirm exact plan/rollout separately. Independent Omnidite design, no copying proprietary assets.
| Reference | Documented pattern | OS target | Official reference |
|---|---|---|---|
| Monday.com | Board types, column library, cross-board dashboard filters and column matching | Fast inline editing; configurable typed fields and live reports | https://support.monday.com/hc/en-us/articles/115005310285-Available-column-types-on-monday-com ; https://support.monday.com/hc/en-us/articles/26233702292114-Configure-your-Dashboard |
| ClickUp | Editable dashboard cards and resizing; custom-field automation conditions | Grid builder, safe typed automation predicates | https://help.clickup.com/hc/en-us/articles/34275916892951-Move-and-resize-cards-on-Dashboards ; https://help.clickup.com/hc/en-us/articles/35446142759575-Use-Custom-Fields-in-Automations |
| Asana | Portfolio progress, dashboards and workload | Cross-project health, role-specific reports | https://help.asana.com/s/article/portfolio-management ; https://help.asana.com/s/article/portfolio-progress-and-reporting |
| Smartsheet | Dashboard editing and critical/driving paths | Reporting and schedule diagnostics | https://help.smartsheet.com/articles/518547-create-and-edit-dashboard ; https://help.smartsheet.com/articles/1979152-tracking-a-project-s-critical-path |
| Microsoft Project | Four dependency types, lag/lead, critical path | Explicit calendar-aware schedule engine | https://support.microsoft.com/en-us/project/change-a-task-link ; https://support.microsoft.com/en-us/project/how-project-schedules-tasks-behind-the-scenes |
| Airtable | Configurable interface layouts over records | No-code field and dashboard configuration | https://support.airtable.com/articles/8078126534-getting-started-with-airtable-interface-designer |
| Linear | Consistent headers, view display controls and favorites | Dense, consistent shell and keyboard navigation | https://linear.app/changelog/2026-03-12-ui-refresh ; https://linear.app/docs/display-options |
| Wrike | Workload against capacity and configurable reporting | Resource forecast and role-based reports | https://help.wrike.com/hc/en-us/articles/360010835433-Workload-Charts-in-Wrike |
| Jira | Multi-team plans and dependency visibility (Premium/Enterprise) | Cross-project plan and dependency map | https://support.atlassian.com/jira-software-cloud/docs/what-is-advanced-roadmaps |
| Notion | Per-view configuration, nested filters | Independent saved views | https://www.notion.com/help/views-filters-and-sorts |
| Trello | Board/timeline views and automation execution logs | Easy view changes and diagnosable rules | https://support.atlassian.com/trello/docs/create-and-manage-automations |
| Teamwork | Project hierarchy, portfolios, custom dashboards | Client project delivery and workload | https://support.teamwork.com/projects/guides/getting-started-as-a-standard-user |
| OpenProject | Manual/automatic schedule modes and work packages | Explainable scheduling and project structure | https://www.openproject.org/docs/user-guide/gantt-chart/scheduling/ |
| Adobe Workfront | Multi-project resource budgeting | Portfolio resource planning | https://experienceleague.adobe.com/en/docs/workfront/using/manage-resources/resource-planning-in-adobe-workfront/get-started-resource-planner |
| Basecamp / Microsoft Planner | Further direct evidence review pending | Collaboration and simple task onboarding | Not scored yet |

## Current OS gap matrix
Partial = code or documented existing implementation, not equivalent to premium feature parity. Verified prior CI evidence is tracked in WORK-MANAGEMENT-COMPATIBILITY.md; verify exact head and deployment separately.
| ID | Capability | Baseline | Next acceptance |
|---|---|---|---|
| EPM-01 P0 | Shell, layout, typography | Grouped navigation, themes, sidebar, wider details; Founder visual review open | Authenticated 1440x900 and 1920x1080 plus mobile and dark screenshots; no overflow except intentional grid scrolling; keyboard focus, consistent toolbar and spacing |
| EPM-02 P0 | Grid editing | Typed editing, board/group/item lifecycle, configurable width metadata | Resize/reorder/pin, keyboard navigation, rectangular copy/paste, transactional bulk edit, undo with conflict guards; reload persists |
| EPM-03 P0 | Columns | Native types and relationships exist; completeness not established | One test per documented native type, option/format edits, null semantics, validation, sorting, export, permission checks |
| EPM-04 P0 | Views | Saved compound conditions and sorts; up to five conditions/two sorts | Nested AND/OR, independent view settings, multiple named instances, drag and card config, permission and reload tests |
| EPM-05 P0 | Dashboard | Migration 031 seven ordered widgets, 1–20 authorized boards, fixed Done/Stuck semantics | Global board filtering first; typed metric definitions; configurable chart dimensions; persisted widget IDs/positions/sizes; drill-down and permission tests; no fake metrics |
| EPM-06 P0 | Scheduling | 028 reviewed atomic forward shift, FS links, cycles rejected; baseline history 027 | Four relationship types, lead/lag, calendars, date constraints, manual/auto modes, dry-run and stale rejection; no silent shifts to completed work |
| EPM-07 P0 | Automation | Status-to-update and date recipes; date run manual | Durable authorized scheduler, rule triggers/conditions/actions, immutable execution IDs, duplicate/loop prevention, retries, audit; no paid service |
| EPM-08 P1 | Portfolio/resource | Owner-only programs, weekly review and availability forecasts with bounded coverage | Role-safe sharing, canonical OS/HQ mapping, complete or explicitly bounded rollups, per-person capacity exceptions |
| EPM-09 P1 | Collaboration | Workdocs, updates, assignments inbox and approval gates | Mentions, threads, notification preferences, attachments under existing limits, history and independent approval tests |
| EPM-10 P0 | Security/admin | Scoped API, RLS, persisted login, explicit linked grants; suspension candidate | Exact migration 033 CI + production, negative auth, session expiry/revocation, no implicit private-board access |
| EPM-11 P1 | Search/templates | Existing workspace search and templates | Cross-workspace authorized search, reusable editable templates, no data leaks |
| EPM-12 P0 | Performance | No representative benchmark verified in this audit | Measure actual p50/p95 board load and editing feedback with 1k/10k synthetic records; report limitations |
| EPM-13 P1 | Migration | Private archive schema and reference restore exist; real import on hold | Inventory fidelity, counts/hash reconciliation and separate restore rehearsal; no private backup publication |
| EPM-14 P0 | Ecosystem | Existing I8 and scoped reader retained; canonical program reconciliation open | Verify OS is record owner, HQ uses versioned read/command contracts; no duplicate masters |
| EPM-15 P0 | Release quality | Isolated CI and connected-browser fixtures present | Exact head tests, approved additive migrations, production-only deployment, live authenticated acceptance and rollback evidence |

## Implementation sequencing
Reconcile with issue #5 and in-flight release work. Finish existing candidate and acceptance before overlapping code edits. Prioritize EPM-01/02/05 as user-facing quality, EPM-06/07 for scheduling and workflow correctness, and EPM-10/12/14/15 as mandatory gates. Other PM gaps follow before CRM or ERP. Existing R2 expansion and historical import hold remain intact until Founder releases them. No new paid services, cloud AI charges, private backup disclosure, or destructive operations.

## Dashboard acceptance contract
- Use actual authorized board aggregates; respect intersection of source permissions; display data freshness and missing values.
- Begin with board-scoped filters across every widget; preserve original totals on reset and never mutate shared configuration for a personal filter.
- Add durable versioned widget configs with unique IDs, types, data source bindings, safe filter/aggregation grammar, positions/sizes and revision guards. Migrate legacy ordered strings losslessly. Keep old API compatibility.
- Owner layout edit; viewer read and personal filtering only. Reject foreign source IDs, stale revisions, malformed config, and source permission loss.
- Verify filtered count, zero rows, duplicate names, inaccessible boards, stale update, reload, both themes, keyboard alternative to drag/resize, mobile layout. No arbitrary formula execution.
- Chart templates must be editable and tied to real data; no fabricated trends or hardcoded statistics.

## Scorecard
Use Founder weights: core 15, board 12, UX 15, dashboard 12, configuration 12, scheduling 8, automation 8, portfolio 5, collaboration 3, performance 5, security 3, migration 2. Score 0–10 only with evidence; target >=9 overall and >=8.5 core. Current numeric baseline is intentionally unscored pending authenticated walkthrough and complete parity matrix. No premium-account hands-on audit, visual benchmark, performance measurement, database changes or new production deployment is claimed here.
