BEGIN;
DO $$
DECLARE w uuid;d uuid;b uuid;c uuid;b2 uuid;c2 uuid;cfg jsonb;p jsonb;v jsonb;rid uuid;a text:=repeat('1',64);e text:=repeat('2',64);
BEGIN
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'Advanced view fixture') RETURNING id INTO w;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(w,'active') RETURNING id INTO d;
 INSERT INTO os_v1.memberships VALUES(w,'view-owner','owner'),(w,'view-reader','viewer');
 INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at) VALUES(a,w,'view-owner',now()+interval '1 day'),(e,w,'view-reader',now()+interval '1 day');
 INSERT INTO os_v1.boards(workspace_id,dataset_id,name,visibility) VALUES(w,d,'Visible','workspace') RETURNING id INTO b;
 INSERT INTO os_v1.boards(workspace_id,dataset_id,name,visibility) VALUES(w,d,'Private','private') RETURNING id INTO b2;
 INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind,position) VALUES(w,d,b,'Effort','number',0) RETURNING id INTO c;
 INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind,position) VALUES(w,d,b2,'Other','number',0) RETURNING id INTO c2;
 cfg:=jsonb_build_object('query','','filter','','sort','Position','hidden','[]'::jsonb,'advanced_join','all','advanced_rules',jsonb_build_array(jsonb_build_object('field',c,'kind','number','op','gte','value',0)),'advanced_sort',jsonb_build_array(jsonb_build_object('field','name','kind','text','direction','asc')));
 p:=jsonb_build_object('name','Compound fixture','kind','Table','settings',cfg);
 v:=os_v1.organization_request_v11(e,w,d,b,'save_view',p,false,w,d);rid:=(v->>'id')::uuid;
 v:=os_v1.board_request_v23(e,w,d,b,'read','{}');
 IF v->'saved_views'->0->'settings' IS DISTINCT FROM cfg THEN RAISE EXCEPTION 'personal settings mismatch';END IF;
 v:=os_v1.board_request_v23(a,w,d,b,'read','{}');IF jsonb_array_length(v->'saved_views')<>0 THEN RAISE EXCEPTION 'personal view leaked';END IF;
 BEGIN PERFORM os_v1.board_request_v23(e,w,d,b,'shared_view_save',p);RAISE EXCEPTION 'viewer shared view';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 PERFORM os_v1.board_request_v23(a,w,d,b,'shared_view_save',p);
 v:=os_v1.board_request_v23(e,w,d,b,'read','{}');IF v->'shared_views'->0->'settings' IS DISTINCT FROM cfg THEN RAISE EXCEPTION 'shared settings mismatch';END IF;
 BEGIN PERFORM os_v1.board_request_v23(e,w,d,b,'save_view',jsonb_set(p,'{settings,advanced_rules,0,field}',to_jsonb(c2::text)));RAISE EXCEPTION 'foreign field accepted';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 BEGIN PERFORM os_v1.board_request_v23(e,w,d,b,'save_view',jsonb_set(p,'{settings,advanced_rules,0,value}','"bad"'));RAISE EXCEPTION 'invalid number accepted';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 IF (SELECT count(*) FROM os_v1.saved_views WHERE workspace_id=w)<>1 THEN RAISE EXCEPTION 'failed save left record';END IF;
 PERFORM os_v1.board_request_v23(e,w,d,b,'save_view',jsonb_build_object('name','Old view','kind','Table','settings',cfg-ARRAY['advanced_rules','advanced_sort','advanced_join']));
END $$;
ROLLBACK;
