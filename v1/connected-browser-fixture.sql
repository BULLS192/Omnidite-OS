-- NEVER run outside disposable CI PostgreSQL.
BEGIN;
CREATE ROLE os_v1_fixture_login LOGIN PASSWORD 'fixture-browser-only' IN ROLE os_v1_api;
INSERT INTO os_v1.workspaces(id,tenant_id,name) VALUES('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000004','Connected acceptance fixture');
INSERT INTO os_v1.datasets(workspace_id,id,kind) VALUES('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002','active');
INSERT INTO os_v1.memberships VALUES('00000000-0000-4000-8000-000000000001','fixture-owner','owner'),('00000000-0000-4000-8000-000000000001','fixture-viewer','viewer');
INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at) VALUES
 (encode(sha256(convert_to(repeat('x',43),'UTF8')),'hex'),'00000000-0000-4000-8000-000000000001','fixture-owner',now()+interval '1 day'),
 (encode(sha256(convert_to(repeat('y',43),'UTF8')),'hex'),'00000000-0000-4000-8000-000000000001','fixture-viewer',now()+interval '1 day');
INSERT INTO os_v1.boards(workspace_id,dataset_id,id,name,visibility) VALUES('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000003','Fixture board','workspace');
INSERT INTO os_v1.groups(workspace_id,dataset_id,board_id,name) VALUES('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000003','Tasks');
INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind) VALUES('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000003','Status','status');
INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind,position) VALUES
('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000003','Due date','date',1),
('00000000-0000-4000-8000-000000000001','00000000-0000-4000-8000-000000000002','00000000-0000-4000-8000-000000000003','Owner','person',2);
COMMIT;
