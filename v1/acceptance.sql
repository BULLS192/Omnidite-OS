-- Run as disposable Postgres superuser only, after 004_workspace_archive.sql.
-- Test fixtures are rolled back. No real data or network.
BEGIN;
DO $$
DECLARE w uuid; w2 uuid; d uuid; d2 uuid; a uuid; f uuid; child uuid; b uuid; g uuid; i uuid; c uuid; u uuid; b2 uuid; g2 uuid;
BEGIN
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'Fixture 1') RETURNING id INTO w;
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'Fixture 2') RETURNING id INTO w2;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(w,'active') RETURNING id INTO d;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(w2,'active') RETURNING id INTO d2;
 INSERT INTO os_v1.datasets(workspace_id,kind,source_system,source_account,manifest_sha256) VALUES(w,'archive','Monday','synthetic',repeat('a',64)) RETURNING id INTO a;
 INSERT INTO os_v1.folders(workspace_id,dataset_id,name) VALUES(w,d,'Parent') RETURNING id INTO f;
 INSERT INTO os_v1.folders(workspace_id,dataset_id,name,parent_id) VALUES(w,d,'Child',f) RETURNING id INTO child;
 BEGIN
  UPDATE os_v1.folders SET parent_id=child WHERE id=f;
  RAISE EXCEPTION 'cycle was allowed';
 EXCEPTION WHEN check_violation THEN NULL; END;
 BEGIN
  INSERT INTO os_v1.boards(workspace_id,dataset_id,name,folder_id) VALUES(w2,d2,'Cross workspace',f);
  RAISE EXCEPTION 'cross-workspace folder was allowed';
 EXCEPTION WHEN foreign_key_violation THEN NULL; END;
 INSERT INTO os_v1.boards(workspace_id,dataset_id,name,folder_id) VALUES(w,d,'Board',f) RETURNING id INTO b;
 INSERT INTO os_v1.groups(workspace_id,dataset_id,board_id,name) VALUES(w,d,b,'Group') RETURNING id INTO g;
 INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,name) VALUES(w,d,b,g,'Item') RETURNING id INTO i;
 INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,name,parent_id) VALUES(w,d,b,g,'Subitem',i);
 INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind) VALUES(w,d,b,'Status','status') RETURNING id INTO c;
 INSERT INTO os_v1.cell_values(workspace_id,dataset_id,board_id,item_id,column_id,typed_value) VALUES(w,d,b,i,c,'"Planned"');
 INSERT INTO os_v1.updates(workspace_id,dataset_id,board_id,item_id,body) VALUES(w,d,b,i,'Fixture update') RETURNING id INTO u;
 INSERT INTO os_v1.attachments(workspace_id,dataset_id,board_id,item_id,update_id,filename,state) VALUES(w,d,b,i,u,'missing.txt','missing');
 BEGIN
  INSERT INTO os_v1.attachments(workspace_id,dataset_id,board_id,filename,state) VALUES(w,d,b,'invalid.txt','available');
  RAISE EXCEPTION 'unverified available attachment was allowed';
 EXCEPTION WHEN check_violation THEN NULL; END;
 INSERT INTO os_v1.boards(workspace_id,dataset_id,name) VALUES(w,d,'Other board') RETURNING id INTO b2;
 INSERT INTO os_v1.groups(workspace_id,dataset_id,board_id,name) VALUES(w,d,b2,'Other group') RETURNING id INTO g2;
 BEGIN
  INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,name) VALUES(w,d,b,g2,'Wrong group');
  RAISE EXCEPTION 'cross-board group was allowed';
 EXCEPTION WHEN foreign_key_violation THEN NULL; END;
 INSERT INTO os_v1.boards(workspace_id,dataset_id,name) VALUES(w,a,'Archived board');
 UPDATE os_v1.datasets SET state='verified' WHERE id=a;
 UPDATE os_v1.datasets SET state='sealed' WHERE id=a;
 BEGIN
  UPDATE os_v1.boards SET name='Tampered' WHERE dataset_id=a;
  RAISE EXCEPTION 'sealed archive was modified';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  UPDATE os_v1.datasets SET state='staged' WHERE id=a;
  RAISE EXCEPTION 'sealed archive was reopened';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 IF EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON c.relnamespace=n.oid WHERE n.nspname='os_v1' AND c.relkind='r' AND NOT (c.relrowsecurity AND c.relforcerowsecurity)) THEN RAISE EXCEPTION 'RLS not forced'; END IF;
END $$;
CREATE ROLE os_v1_fixture_untrusted NOLOGIN;
SET LOCAL ROLE os_v1_fixture_untrusted;
DO $$ BEGIN
 BEGIN
  PERFORM count(*) FROM os_v1.boards;
  RAISE EXCEPTION 'unauthorized reader succeeded';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
ROLLBACK;
