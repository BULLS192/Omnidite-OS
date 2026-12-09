-- Isolated board refinement checks. No production fixtures.
BEGIN;
DO $$
DECLARE w uuid;d uuid;b uuid;g uuid;g2 uuid;i uuid;child uuid;col uuid;copy_id uuid;a text:=repeat('d',64);v text:=repeat('e',64);r jsonb;
BEGIN
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'Refinement fixture') RETURNING id INTO w;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(w,'active') RETURNING id INTO d;
 INSERT INTO os_v1.memberships VALUES(w,'refine-owner','owner'),(w,'refine-viewer','viewer');
 INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at) VALUES(a,w,'refine-owner',now()+interval '1 day'),(v,w,'refine-viewer',now()+interval '1 day');
 INSERT INTO os_v1.boards(workspace_id,dataset_id,name,visibility) VALUES(w,d,'Fixture','workspace') RETURNING id INTO b;
 INSERT INTO os_v1.groups(workspace_id,dataset_id,board_id,name) VALUES(w,d,b,'First') RETURNING id INTO g;
 INSERT INTO os_v1.groups(workspace_id,dataset_id,board_id,name) VALUES(w,d,b,'Second') RETURNING id INTO g2;
 INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,name) VALUES(w,d,b,g,'Leaf') RETURNING id INTO i;
 PERFORM os_v1.board_request_v5(a,w,d,b,'board_settings','{"name":"Refined","description":"Board description","visibility":"workspace"}');
 PERFORM os_v1.board_request_v5(a,w,d,b,'group_color',jsonb_build_object('group_id',g,'color','#2376ac'));
 PERFORM os_v1.board_request_v5(a,w,d,b,'reorder_groups',jsonb_build_object('group_ids',jsonb_build_array(g2,g)));
 r:=os_v1.board_request_v5(a,w,d,b,'read','{}');
 IF r->'board'->>'description'<>'Board description' OR r->'groups'->0->>'id'<>g2::text OR r->'groups'->1->>'color'<>'#2376ac' THEN RAISE EXCEPTION 'settings/reorder failed';END IF;
 BEGIN PERFORM os_v1.board_request_v5(a,w,d,b,'reorder_groups',jsonb_build_object('group_ids',jsonb_build_array(g,g)));RAISE EXCEPTION 'duplicate group accepted';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 BEGIN PERFORM os_v1.board_request_v5(v,w,d,b,'board_settings','{"name":"bad","visibility":"private"}');RAISE EXCEPTION 'viewer settings';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 r:=os_v1.board_request_v5(a,w,d,b,'create_column','{"name":"Rating","kind":"rating"}');col:=(r->>'id')::uuid;
 PERFORM os_v1.board_request_v5(a,w,d,b,'set_cell',jsonb_build_object('item_id',i,'column_id',col,'value',4));
 BEGIN PERFORM os_v1.board_request_v5(a,w,d,b,'set_cell',jsonb_build_object('item_id',i,'column_id',col,'value',7));RAISE EXCEPTION 'invalid rating accepted';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 r:=os_v1.board_request_v5(a,w,d,b,'duplicate_items',jsonb_build_object('item_ids',jsonb_build_array(i)));copy_id:=(r->'ids'->>0)::uuid;
 IF NOT EXISTS(SELECT 1 FROM os_v1.cell_values x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.item_id=copy_id AND x.column_id=col AND x.typed_value='4'::jsonb) THEN RAISE EXCEPTION 'duplicate values missing';END IF;
 INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,parent_id,name) VALUES(w,d,b,g,i,'Child') RETURNING id INTO child;
 BEGIN PERFORM os_v1.board_request_v5(a,w,d,b,'duplicate_items',jsonb_build_object('item_ids',jsonb_build_array(copy_id,i)));RAISE EXCEPTION 'nonleaf copy accepted';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 IF (SELECT count(*) FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b)<>3 THEN RAISE EXCEPTION 'batch was not atomic';END IF;
 BEGIN PERFORM os_v1.board_request_v5(v,w,d,b,'duplicate_items',jsonb_build_object('item_ids',jsonb_build_array(copy_id)));RAISE EXCEPTION 'viewer duplicated';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END $$;
ROLLBACK;
