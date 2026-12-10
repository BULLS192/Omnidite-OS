BEGIN;
DO $$
DECLARE w uuid;d uuid;b uuid;b2 uuid;g uuid;i uuid;c uuid;rid uuid;q jsonb;a text:=repeat('c',64);e text:=repeat('d',64);v text:=repeat('e',64);
BEGIN
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'Baseline fixture') RETURNING id INTO w;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(w,'active') RETURNING id INTO d;
 INSERT INTO os_v1.memberships VALUES(w,'baseline-owner','owner'),(w,'baseline-editor','editor'),(w,'baseline-viewer','viewer');
 INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at) VALUES(a,w,'baseline-owner',now()+interval '1 day'),(e,w,'baseline-editor',now()+interval '1 day'),(v,w,'baseline-viewer',now()+interval '1 day');
 INSERT INTO os_v1.boards(workspace_id,dataset_id,name,visibility) VALUES(w,d,'Plan','workspace') RETURNING id INTO b;
 INSERT INTO os_v1.boards(workspace_id,dataset_id,name,visibility) VALUES(w,d,'Other private','private') RETURNING id INTO b2;
 INSERT INTO os_v1.groups(workspace_id,dataset_id,board_id,name) VALUES(w,d,b,'Tasks') RETURNING id INTO g;
 INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,name) VALUES(w,d,b,g,'Delivery') RETURNING id INTO i;
 INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind,position) VALUES(w,d,b,'Due date','date',0) RETURNING id INTO c;
 PERFORM os_v1.board_request_v19(e,w,d,b,'set_cell',jsonb_build_object('item_id',i,'column_id',c,'value','2026-12-15'));
 BEGIN PERFORM os_v1.board_request_v20(e,w,d,b,'baseline_capture','{"name":"Invalid","reason":"Editor"}');RAISE EXCEPTION 'editor captured baseline';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 q:=os_v1.organization_request_v8(a,w,d,b,'baseline_capture','{"name":"Initial plan","reason":"Fixture"}',false,w,d);rid:=(q->>'id')::uuid;
 PERFORM os_v1.board_request_v19(e,w,d,b,'set_cell',jsonb_build_object('item_id',i,'column_id',c,'value','2026-12-20'));
 q:=os_v1.board_request_v20(v,w,d,b,'baseline_read',jsonb_build_object('id',rid));
 IF q->'rows'->0->'range'->>'end' IS DISTINCT FROM '2026-12-15' OR q->>'captured_by' IS DISTINCT FROM 'baseline-owner' THEN RAISE EXCEPTION 'baseline changed';END IF;
 q:=os_v1.board_request_v20(v,w,d,b,'baseline_list','{}');
 IF jsonb_array_length(q)<>1 OR q->0->>'item_count' IS DISTINCT FROM '1' OR q->0 ? 'rows' THEN RAISE EXCEPTION 'baseline list incorrect';END IF;
 BEGIN PERFORM os_v1.board_request_v20(v,w,d,b2,'baseline_read',jsonb_build_object('id',rid));RAISE EXCEPTION 'private baseline accessed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM os_v1.board_request_v20(a,w,d,b2,'baseline_read',jsonb_build_object('id',rid));RAISE EXCEPTION 'wrong board accessed';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
END $$;
SET LOCAL ROLE os_v1_api;
DO $$ BEGIN BEGIN PERFORM count(*) FROM os_v1.schedule_baselines;RAISE EXCEPTION 'direct baseline access';EXCEPTION WHEN insufficient_privilege THEN NULL;END;END $$;
RESET ROLE;
ROLLBACK;
