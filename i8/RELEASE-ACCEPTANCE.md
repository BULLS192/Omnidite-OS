# Omnidite OS — I8 release boundary

This release candidate incorporates the verified I1–I7 source without changing the existing local-storage portfolio or CRM records. The canonical OS portfolio/execution service is separately authenticated and uses explicit scoped grants. The ordinary OS Core browser application is still local-only, not a secure hosted multi-user application. Do not store confidential client or financial information in the public prototype.

## Founder-controlled rollout

- Export and verify the actual OS Core and legacy portfolio backups on the device that owns the records. Do not overwrite or automatically upload the whole browser store.
- Choose the canonical workspace and explicitly select safe portfolio/milestone/task projections. Stable identifiers and revision checks govern publication; never infer mappings from titles.
- Provision a separately authorized database/role boundary and a TLS-protected OS service before granting HQ any access. Apply i2/001_portfolio.sql, i3/002_publication.sql and i4/003_execution.sql in order to the reviewed OS database. Do not rerun migrations blindly.
- Separate read credentials from publication credentials. Disable publication by default; approve the exact preview before publishing. No automatic task dispatch or writeback from HQ.
- OS business activity exports are counts only. Imported HQ infrastructure observations are historical and session-only. Neither proves live business activity or service uptime.
- After a backup/recovery rehearsal and actual Founder sign-in, verify selected records, a known project mapping and a known mission/task linkage; run a supervised local workforce assignment and review its real output in HQ.

Rollback: disable integration flags, revoke integration grants, retain immutable history, restore the prior application deployment if needed. No destructive schema rollback on populated databases. Restore to a separate environment before any recovery cutover.

This document authorizes nothing. Production, credentials, canonical business data and physical-device acceptance remain separate gates. No paid inference or new paid hosting is required for the isolated engineering tests.
