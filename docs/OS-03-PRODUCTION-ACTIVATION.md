# OS-03 production activation and acceptance

The production web shell and the dedicated Neon database are independent of I8/HQ and Monday's archive. Do not use the Neon administrator connection string for Vercel.

## One-time Founder setup

Use the Neon SQL Editor for **Omnidite OS** (project lively-dawn-02519071, branch main, database omnidite_os). Verify `select current_database(), current_user;` before making any changes. The expected values are omnidite_os and os_founder_admin.

The SQL below is a template for a manual, owner-authorized setup. Replace placeholders locally. Do not send passwords, connection strings, or access tokens in chat or store them in Git. Use a password manager to generate a unique random database password.

```sql
-- Run only once. If the role exists, stop and inspect it rather than overwriting.
CREATE ROLE os_v1_runtime LOGIN PASSWORD '<REPLACE_WITH_UNIQUE_RANDOM_PASSWORD>';
GRANT os_v1_api TO os_v1_runtime;
GRANT CONNECT ON DATABASE omnidite_os TO os_v1_runtime;
SELECT rolname,rolsuper,rolcreaterole,rolcreatedb,rolbypassrls
FROM pg_roles WHERE rolname='os_v1_runtime';
SELECT has_table_privilege('os_v1_runtime','os_v1.items','SELECT') AS direct_read,
has_function_privilege('os_v1_runtime','os_v1.board_request_v2(text,uuid,uuid,uuid,text,jsonb)','EXECUTE') AS scoped_api;
```

Expect all four role privilege flags false, direct_read=false and scoped_api=true. Stop if those checks differ.

Generate a separate high-entropy Founder access token on your own device. Example Windows PowerShell:

```powershell
$bytes = New-Object byte[] 48
$rng = [System.Security.Cryptography.RandomNumberGenerator]::Create()
$rng.GetBytes($bytes)
$rng.Dispose()
$token = [Convert]::ToBase64String($bytes).TrimEnd('=').Replace('+','-').Replace('/','_')
$sha = [System.Security.Cryptography.SHA256]::Create()
$digest = ([BitConverter]::ToString($sha.ComputeHash([Text.Encoding]::UTF8.GetBytes($token)))).Replace('-','').ToLowerInvariant()
$sha.Dispose()
$token | Set-Clipboard
Write-Host "Save clipboard token in your password manager. Token digest:"
Write-Host $digest
```

Only the digest belongs in Neon. Insert it using the verified Founder membership:

```sql
INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at)
VALUES ('<REPLACE_WITH_DIGEST>','d7c27d03-5012-4106-9691-a47cc14961ff','founder',now()+interval '30 days');
```

In the existing Vercel project omnidite-os-preview, configure **Production only**:

- OS_V1_BOARD_DATABASE_URL (Sensitive): use the restricted role's Neon connection URI with sslmode=verify-full.
- OS_V1_BOARD_ENABLED: true.
- OS_V1_WORKSPACE_ID: d7c27d03-5012-4106-9691-a47cc14961ff
- OS_V1_DATASET_ID: 6a122ef3-df57-4161-9a82-ce54e6886506

Deploy the exact passing production build again, retaining protection. Visit https://os.omnidite.com, open Connected boards and enter your access token. IDs are prefilled when the scope is configured. The token remains in browser memory only; reconnect after reload. Do not put a token into the URL.

## Acceptance

Verify scoped login, workspace creation of a board, group and item, column edits, bulk updates, attachment download integrity, threaded update and dependency views. Reconnect and confirm persisted data. Confirm viewer cannot write and unauthorized requests are denied. Preserve local legacy data. Perform recovery on a separate target, never overwrite production. Do not import any Monday data under OS-03.

## Limitations

Active attachments are capped at 256 KiB per file and 10 MiB per active dataset. Large private archives require OS-04 storage planning. The timeline displays dependency names but does not perform automatic scheduling or critical-path calculations. Workspace and account provisioning remain administrator-only; there is no public self-registration. No paid services or archive exposure.
