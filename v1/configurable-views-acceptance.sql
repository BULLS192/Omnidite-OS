-- Synthetic configuration and personal-view acceptance. No production fixtures.
BEGIN;
DO $$
DECLARE w uuid;d uuid;b uuid;g uuid;i uuid;cid uuid;sid uuid;vid uuid;a text:=repeat('a',64);v text:=repeat('b',64);r jsonb;cfg jsonb;labels jsonb;
BEGIN
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'Views fixture') RETURNING id INTO w;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(w,'active') RETURNING id INTO d;
 INSERT INTO os_v1.memberships VALUES(w,'views-owner','owner'),(w,'views-viewer','viewer');
 INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at) VALUES(a,w,'views-owner',now()+interval '1 day'),(v,w,'views-viewer',now()+interval '1 day');
 INSERT INTO os_v1.boards(workspace_id,dataset_id,name,visibility) VALUES(w,d,'Fixture','workspace') RETURNING id INTO b;
 INSERT INTO os_v1.groups(workspace_id,dataset_id,board_id,name) VALUES(w,d,b,'Tasks') RETURNING id INTO g;
 INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,name) VALUES(w,d,b,g,'Task') RETURNING id INTO i;
 INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind) VALUES(w,d,b,'Status','status') RETURNING id INTO sid;
 r:=os_v1.board_request_v6(a,w,d,b,'create_column','{"name":"Department","kind":"dropdown"}');cid:=(r->>'id')::uuid;
 labels:='[{"name":"Engineering","color":"#123456"},{"name":"Sales","color":"#abcdef"}]';
 PERFORM os_v1.board_request_v6(a,w,d,b,'configure_labels',jsonb_build_object('column_id',cid,'labels',labels));
 PERFORM os_v1.board_request_v6(a,w,d,b,'set_cell',jsonb_build_object('item_id',i,'column_id',cid,'value','Engineering'));
 BEGIN PERFORM os_v1.board_request_v6(a,w,d,b,'configure_labels',jsonb_build_object('column_id',cid,'labels','[{"name":"Sales","color":"#abcdef"}]'::jsonb));RAISE EXCEPTION 'used label removed';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 BEGIN PERFORM os_v1.board_request_v6(a,w,d,b,'set_cell',jsonb_build_object('item_id',i,'column_id',cid,'value','Unlisted'));RAISE EXCEPTION 'invalid dropdown accepted';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 BEGIN PERFORM os_v1.board_request_v6(v,w,d,b,'configure_labels',jsonb_build_object('column_id',cid,'labels',labels));RAISE EXCEPTION 'viewer configured labels';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 labels:='[{"name":"Not started","color":"#64748b"},{"name":"Working on it","color":"#f59e0b"},{"name":"Stuck","color":"#dc2626"},{"name":"Done","color":"#16a34a"},{"name":"Review","color":"#2563eb"}]';
 PERFORM os_v1.board_request_v6(a,w,d,b,'configure_labels',jsonb_build_object('column_id',sid,'labels',labels));
 PERFORM os_v1.board_request_v6(a,w,d,b,'bulk_set_cell',jsonb_build_object('item_ids',jsonb_build_array(i),'column_id',sid,'value','Review'));
 IF NOT EXISTS(SELECT 1 FROM os_v1.cell_values x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.item_id=i AND x.column_id=sid AND x.typed_value='"Review"'::jsonb) THEN RAISE EXCEPTION 'custom status not persisted';END IF;
 cfg:=jsonb_build_object('query','Task','filter','Review','sort','Name','hidden',jsonb_build_array(cid));
 r:=os_v1.board_request_v6(v,w,d,b,'save_view',jsonb_build_object('name','My review','kind','Table','settings',cfg));vid:=(r->>'id')::uuid;
 r:=os_v1.board_request_v6(v,w,d,b,'read','{}');IF r->'saved_views'->0->>'id'<>vid::text OR r->'saved_views'->0->'settings'<>cfg THEN RAISE EXCEPTION 'view persistence failed';END IF;
 r:=os_v1.board_request_v6(a,w,d,b,'read','{}');IF jsonb_array_length(r->'saved_views')<>0 THEN RAISE EXCEPTION 'personal views leaked';END IF;
 BEGIN PERFORM os_v1.board_request_v6(a,w,d,b,'archive_view',jsonb_build_object('view_id',vid));RAISE EXCEPTION 'other principal changed view';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 PERFORM os_v1.board_request_v6(v,w,d,b,'archive_view',jsonb_build_object('view_id',vid));
 IF jsonb_array_length(os_v1.board_request_v6(v,w,d,b,'read','{}')->'saved_views')<>0 THEN RAISE EXCEPTION 'archive view failed';END IF;
END $$;
SET LOCAL ROLE os_v1_api;
DO $$ BEGIN BEGIN PERFORM count(*) FROM os_v1.saved_views;RAISE EXCEPTION 'direct view access';EXCEPTION WHEN insufficient_privilege THEN NULL;END;END $$;
RESET ROLE;
ROLLBACK;
