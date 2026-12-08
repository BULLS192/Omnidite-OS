# Workspace & archive V1 — acceptance roadmap
Baseline: I8 deployed commit 2df4f97daa28f3b66c9d22515cdca01230a67937. Isolated branch, no production database writes. Preserve existing portfolio, HQ reader, APIs and desktop packaging. Domain: os.omnidite.com; external DNS and authenticated browser acceptance remain prerequisites.

## Release gates
| Gate | Required evidence |
|---|---|
| OS-00 | Baseline SHA and deployment retained; audit current API/auth/persistence, rollback and recovery procedure. |
| OS-01 | Verified DNS/TLS, authenticated desktop/mobile application shell, unauthenticated data access denied, legacy and HQ integrations regression-tested. |
| OS-02 | Normalized workspace/folder/board/group/column/item/subitem/update/attachment graph; original source IDs and raw metadata; isolation and relational integrity tests; additive migrations tested in disposable database only. |
| OS-03 | Editable boards, folders, groups, typed columns, items, subitems, filters, sorting, status/date/person values, updates, attachment access and permissions; no archive edits. |
| OS-04 | Inventory source exports and reconcile each source account; raw originals immutable; dry-run importer; verified file hashes, exception ledger, searchable read-only archive, selective restore, idempotency, independent recovery test. |
| OS-05–08 | Advanced board views/Gantt/Kanban/calendar; portfolio reporting; CRM; scoped HQ synchronization. |
| OS-09–14 | Documents, finance/ERP, workflow automation, HR/time, external integrations, final operational acceptance. |

## Archive data contract
The normalized version-1 format is an intermediate representation, NOT a claim of direct compatibility with any raw export. Collections: workspaces, folders, boards, groups, columns, items, updates, attachments. Each record has a stable string id; carry source system/account/type/original id separately and preserve raw payload and provenance. Group and column ids must be qualified by board; actual Monday subitem boards must be explicitly mapped and original source hierarchy retained. Record relationships are checked by archive-model.mjs. Import adapters must retain order, original authors/timestamps, visibility, board state, column configuration, typed and raw values, reply nesting, connected-board links, workdocs and view/automation metadata, including unsupported types. Unknown or missing relationships go to exceptions rather than being fabricated. Attachments distinguish available/missing/unverified; available requires verified SHA-256 and byte length. Validator checks metadata shape, not file contents. File checksum verification occurs in the ingestion pipeline.

## Storage and security
Keep immutable originals and separately generated manifests on private storage. Never commit backup content, personal records, tokens, or attachments into this public repository. Keep archived and active datasets separate; restored active records receive new internal identifiers and retain provenance. No automatic overwrite of existing active records. Deduplicate by source identity within the source account and by content hash for verified blobs; preserve all references. Imports must be transactional or resumable with explicit staged status and reconciliation. Enforce tenant and board authorization server-side, not UI visibility. Archive read-only by default; service-only ingestion; private object storage with authorized retrieval; no public buckets. Supabase project/storage selection and quotas must be checked before migration. Use synthetic fixtures until security gates pass.

## Intake and reconciliation
1. Inventory original account export and supplemental JSON/CSV/configuration/attachments, including active/archived/deleted and workdocs manifests.
2. Calculate file size and SHA-256 locally; retain source directory and capture timestamp. Preserve duplicates until their checksums and references are verified.
3. Map each source object, detect conflicts, record missing and unsupported fields. Never delete originals.
4. Dry-run representative simple, connected, nested, archived and CRM boards. Compare counts and source ids, including comments/replies and attachment states.
5. Import into isolated storage, reconcile counts, enforce access control, verify repeat imports and restore copies, and test independent recovery before production. Do not cancel Monday access based on an unverified import.

## Current evidence and limits
Archive graph validator and seven synthetic cases are implemented. No real Monday backups have been accessed in this branch; no production import or schema migration has run. The baseline README describes local-storage-era limitations and must be reconciled against the later integration implementation rather than treated as the live security configuration. Do not mark milestones complete solely from documents or build status.
