# Phase 1 usability benchmark and implementation review
Date: 10 December 2026. Scope: authenticated work management at os.omnidite.com. Evidence: read-only browser DOM/text inspection and repository CSS/JS review, not a competitor subscription trial or a pixel-level screenshot audit.
 
| Reference application | Useful documented interaction | OS improvement |
|---|---|---|
| Monday.com | Workspace and folder navigation; My Work; board views and item pop-up | Group workspace navigation, direct My Work and clear board context. |
| Asana | Home, My Tasks, Inbox, project/portfolio navigation and project overview | Home shortcuts, planning group, visible personal work and inbox. |
| ClickUp | Global navigation, hierarchy and right-side task layouts | Separate daily work, planning and configuration; wider details drawer, keyboard dismissal. |
| Jira | For-you navigation, starred/recent work, search, view-specific lists and timelines | Active navigation state, direct search, consistent board breadcrumbs. |
| Smartsheet | Grid and Gantt, hierarchy and data-oriented views | Readable table fonts, retained sticky name column, scrollable view tabs. |

Observed OS issues: connected and local-only views competed in the sidebar; personal work was reached through a board or workspace overview; long flat navigation obscured frequently used actions; small labels and cells; narrow details drawer. Current authenticated session had Programs and portfolios and Resource planning available. The redesign is incremental and preserves all existing data, permissions and local tools.

Implemented: connected navigation groups MY WORK / PLANNING / SETTINGS / PROJECT BOARDS; direct personal work using authenticated workspace work-items endpoint and existing identity filter (not global cross-workspace); home shortcuts and accessible board listing; explicitly collapsed local reference; theme-aware focus, larger type, board breadcrumbs, detail drawer with sticky close and Escape; no local-only mobile shortcuts while authenticated (sidebar toggle remains). Existing view modes and saved views retained.

Acceptance checklist: authenticated desktop and mobile, both themes, open home and direct My Work, verify item filter and active state, keyboard search and Escape, select workspace and board, create/edit on synthetic fixtures, confirm saved views, permissions and unchanged local-data access. Manual Founder visual review outstanding. Do not describe full competitor feature parity or Phase 1 completion without evidence.

Official references:
- https://support.monday.com/hc/en-us/articles/360019300579-My-Work
- https://support.monday.com/hc/en-us/articles/360001267945-The-board-views
- https://help.asana.com/s/article/navigating-asana?language=en_US
- https://help.clickup.com/hc/en-us/articles/32050886697495-What-is-Global-Navigation
- https://help.clickup.com/hc/en-us/articles/29665520762647-Task-layouts
- https://support.atlassian.com/jira-software-cloud/docs/what-is-the-new-navigation-in-jira/
- https://help.smartsheet.com/articles/765715-grid-gantt-calendar-and-card-views
