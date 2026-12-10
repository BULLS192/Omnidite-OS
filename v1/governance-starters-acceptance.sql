BEGIN;
DO $$
DECLARE w uuid;d uuid;otherw uuid;otherd uuid;b uuid; q jsonb; k text; a text:=repeat('8',64);v text:=repeat('9',64);
BEGIN
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'Governance fixture') RETURNING id INTO w;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(w,'active') RETURNING id INTO d;
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'Other fixture') RETURNING id INTO otherw;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(otherw,'active') RETURNING id INTO otherd;
 INSERT INTO os_v1.memberships VALUES(w,'governance-owner','owner'),(w,'governance-viewer','viewer');
 INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at) VALUES(a,w,'governance-owner',now()+interval '1 day'),(v,w,'governance-viewer',now()+interval '1 day');
 FOREACH k IN ARRAY ARRAY['risk','decision','milestone','goal','budget'] LOOP
  q:=os_v1.organization_request_v3(a,w,d,NULL,'governance_board_create',jsonb_build_object('name','Fixture '||k,'kind',k),false,w,d);b:=(q->>'id')::uuid;
  IF NOT EXISTS(SELECT 1 FROM os_v1.boards x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=b AND x.visibility='private') THEN RAISE EXCEPTION 'not private';END IF;
  q:=os_v1.board_request_v15(a,w,d,b,'read','{}');
  IF jsonb_array_length(q->'columns')<>11 OR jsonb_array_length(q->'items')<>0 OR jsonb_array_length(q->'groups')<>1 THEN RAISE EXCEPTION 'invalid starter layout';END IF;
  IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(q->'columns') x WHERE x->>'name'='Assigned member' AND x->>'kind'='member') THEN RAISE EXCEPTION 'missing identity column';END IF;
  BEGIN PERFORM os_v1.board_request_v15(v,w,d,b,'read','{}');RAISE EXCEPTION 'private starter exposed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 END LOOP;
 BEGIN PERFORM os_v1.organization_request_v3(v,w,d,NULL,'governance_board_create','{"name":"Forbidden","kind":"risk"}',false,w,d);RAISE EXCEPTION 'viewer created';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM os_v1.organization_request_v3(a,otherw,otherd,NULL,'governance_board_create','{"name":"Forbidden","kind":"risk"}',false,w,d);RAISE EXCEPTION 'cross tenant created';EXCEPTION WHEN insufficient_privilege OR invalid_authorization_specification THEN NULL;END;
 BEGIN PERFORM os_v1.board_request_v15(a,w,d,NULL,'governance_board_create','{"name":"Fixture risk","kind":"risk"}');RAISE EXCEPTION 'duplicate created';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 BEGIN PERFORM os_v1.board_request_v15(a,w,d,NULL,'governance_board_create','{"name":"Invalid","kind":"unknown"}');RAISE EXCEPTION 'invalid kind created';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 IF (SELECT count(*) FROM os_v1.boards x WHERE x.workspace_id=w AND x.dataset_id=d)<>5 THEN RAISE EXCEPTION 'unexpected boards';END IF;
END $$;
ROLLBACK;
