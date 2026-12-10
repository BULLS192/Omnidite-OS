BEGIN;
DO $$
DECLARE w uuid;d uuid;child uuid;child_d uuid;foreign_w uuid;foreign_d uuid;first_board uuid;child_board uuid;owner_token text:=repeat('a',64);viewer_token text:=repeat('b',64);r jsonb;
BEGIN
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'Home fixture') RETURNING id INTO w;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(w,'active') RETURNING id INTO d;
 INSERT INTO os_v1.memberships VALUES(w,'org-owner','owner'),(w,'org-viewer','viewer');
 INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at) VALUES(owner_token,w,'org-owner',now()+interval '1 day'),(viewer_token,w,'org-viewer',now()+interval '1 day');
 first_board:=(os_v1.organization_request(owner_token,w,d,NULL,'create_board','{"name":"Home board"}',false,w,d)->>'id')::uuid;
 r:=os_v1.organization_request(owner_token,w,d,NULL,'workspace_create','{"name":"Client fixture"}',false,w,d);child:=(r->>'id')::uuid;child_d:=(r->>'dataset_id')::uuid;
 IF jsonb_array_length(os_v1.organization_request(owner_token,w,d,NULL,'workspace_list','{}',false,w,d)->'workspaces')<>2 THEN RAISE EXCEPTION 'child workspace missing';END IF;
 IF jsonb_array_length(os_v1.organization_request(viewer_token,w,d,NULL,'workspace_list','{}',false,w,d)->'workspaces')<>1 THEN RAISE EXCEPTION 'child workspace leaked';END IF;
 BEGIN PERFORM os_v1.organization_request(viewer_token,w,d,NULL,'workspace_create','{"name":"Unauthorized"}',false,w,d);RAISE EXCEPTION 'viewer created workspace';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM os_v1.organization_request(viewer_token,child,child_d,NULL,'list','{}',false,w,d);RAISE EXCEPTION 'viewer entered private workspace';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 r:=os_v1.organization_request(owner_token,child,child_d,NULL,'list','{}',false,w,d);
 IF jsonb_array_length(r)<>0 THEN RAISE EXCEPTION 'home boards leaked into child';END IF;
 child_board:=(os_v1.organization_request(owner_token,child,child_d,NULL,'create_board','{"name":"Child board"}',false,w,d)->>'id')::uuid;
 IF jsonb_array_length(os_v1.organization_request(owner_token,w,d,NULL,'list','{}',false,w,d))<>1 THEN RAISE EXCEPTION 'child board leaked into home';END IF;
 BEGIN PERFORM os_v1.organization_request(owner_token,child,child_d,first_board,'read','{}',false,w,d);RAISE EXCEPTION 'cross workspace board read';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM os_v1.organization_request(owner_token,w,d,NULL,'workspace_rename',jsonb_build_object('workspace_id',child,'name','Renamed client'),false,w,d);
 IF os_v1.organization_request(owner_token,child,child_d,NULL,'context','{}',false,w,d)->'workspace'->>'name'<>'Renamed client' THEN RAISE EXCEPTION 'rename not applied';END IF;
 IF (SELECT count(*) FROM os_v1.workspace_session_scopes s WHERE s.home_digest=owner_token AND s.workspace_id=child)<>1 THEN RAISE EXCEPTION 'scope not reused';END IF;
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'Foreign fixture') RETURNING id INTO foreign_w;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(foreign_w,'active') RETURNING id INTO foreign_d;
 INSERT INTO os_v1.memberships VALUES(foreign_w,'org-owner','owner');
 BEGIN PERFORM os_v1.organization_request(owner_token,foreign_w,foreign_d,NULL,'list','{}',false,w,d);RAISE EXCEPTION 'unlinked tenant access';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 UPDATE os_v1.access_tokens SET revoked_at=now() WHERE digest=owner_token;
 BEGIN PERFORM os_v1.organization_request(owner_token,child,child_d,NULL,'list','{}',false,w,d);RAISE EXCEPTION 'revoked root still accesses child';EXCEPTION WHEN SQLSTATE '28000' THEN NULL;END;
END $$;
SET LOCAL ROLE os_v1_api;
DO $$ BEGIN
 BEGIN PERFORM count(*) FROM os_v1.workspace_session_scopes;RAISE EXCEPTION 'runtime reads internal scopes';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM count(*) FROM os_v1.organization_workspaces;RAISE EXCEPTION 'runtime reads organization catalog';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END $$;
RESET ROLE;
ROLLBACK;
