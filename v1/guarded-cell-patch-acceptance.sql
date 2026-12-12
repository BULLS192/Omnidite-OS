BEGIN;
DO $$
DECLARE w uuid;d uuid;b uuid;g uuid;i uuid;j uuid;c uuid;n uuid; p jsonb;q jsonb; a text:=repeat('e',64);v text:=repeat('f',64);
BEGIN
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'Patch fixture') RETURNING id INTO w;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(w,'active') RETURNING id INTO d;
 INSERT INTO os_v1.memberships VALUES(w,'patch-owner','owner'),(w,'patch-viewer','viewer');
 INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at) VALUES(a,w,'patch-owner',now()+interval '1 day'),(v,w,'patch-viewer',now()+interval '1 day');
 INSERT INTO os_v1.boards(workspace_id,dataset_id,name,visibility) VALUES(w,d,'Patch board','workspace') RETURNING id INTO b;
 INSERT INTO os_v1.groups(workspace_id,dataset_id,board_id,name) VALUES(w,d,b,'Tasks') RETURNING id INTO g;
 INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,name) VALUES(w,d,b,g,'First') RETURNING id INTO i;
 INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,name) VALUES(w,d,b,g,'Second') RETURNING id INTO j;
 INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind) VALUES(w,d,b,'Text','text') RETURNING id INTO c;
 INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind) VALUES(w,d,b,'Number','number') RETURNING id INTO n;
 p:=jsonb_build_object('cells',jsonb_build_array(jsonb_build_object('item_id',i,'column_id',c,'expected',NULL,'value','Alpha'),jsonb_build_object('item_id',j,'column_id',n,'expected',NULL,'value',42)));
 BEGIN PERFORM os_v1.organization_request_v15(v,w,d,b,'patch_cells',p,false,w,d);RAISE EXCEPTION 'viewer patched'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 q:=os_v1.organization_request_v15(a,w,d,b,'patch_cells',p,false,w,d);
 IF q->>'updated' IS DISTINCT FROM '2' THEN RAISE EXCEPTION 'patch count'; END IF;
 BEGIN PERFORM os_v1.board_request_v25(a,w,d,b,'patch_cells',p);RAISE EXCEPTION 'stale patch accepted';EXCEPTION WHEN serialization_failure THEN NULL;END;
 p:=jsonb_build_object('cells',jsonb_build_array(jsonb_build_object('item_id',i,'column_id',c,'expected','Alpha','value','Changed'),jsonb_build_object('item_id',j,'column_id',n,'expected',42,'value','not a number')));
 BEGIN PERFORM os_v1.board_request_v25(a,w,d,b,'patch_cells',p);RAISE EXCEPTION 'invalid patch accepted';EXCEPTION WHEN invalid_parameter_value OR check_violation THEN NULL;END;
 IF (SELECT typed_value FROM os_v1.cell_values WHERE workspace_id=w AND dataset_id=d AND board_id=b AND item_id=i AND column_id=c) IS DISTINCT FROM '"Alpha"'::jsonb THEN RAISE EXCEPTION 'partial patch'; END IF;
 p:=jsonb_build_object('cells',jsonb_build_array(jsonb_build_object('item_id',i,'column_id',c,'expected','Alpha','value','Beta'),jsonb_build_object('item_id',i,'column_id',c,'expected','Alpha','value','Gamma')));
 BEGIN PERFORM os_v1.board_request_v25(a,w,d,b,'patch_cells',p);RAISE EXCEPTION 'duplicate accepted';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 p:=jsonb_build_object('cells',jsonb_build_array(jsonb_build_object('item_id',gen_random_uuid(),'column_id',c,'expected',NULL,'value','bad')));
 BEGIN PERFORM os_v1.board_request_v25(a,w,d,b,'patch_cells',p);RAISE EXCEPTION 'foreign item accepted';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
END $$;
ROLLBACK;
