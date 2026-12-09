-- Disposable superuser fixture setup; all data rolls back.
BEGIN;
DO $$
DECLARE w uuid; d uuid; a uuid; w2 uuid; d2 uuid; b uuid; b2 uuid; ab uuid; g uuid; i uuid; c uuid; x jsonb; hidden_group uuid;
BEGIN
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'API fixture') RETURNING id INTO w;
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'Other tenant') RETURNING id INTO w2;
 INSERT INTO os_v1.memberships VALUES(w,'owner-fixture','owner'),(w,'editor-fixture','editor'),(w,'viewer-fixture','viewer'),(w,'outsider-fixture','editor');
 INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at) VALUES
 (repeat('a',64),w,'owner-fixture',now()+interval '1 day'),(repeat('b',64),w,'editor-fixture',now()+interval '1 day'),(repeat('c',64),w,'viewer-fixture',now()+interval '1 day'),(repeat('d',64),w,'outsider-fixture',now()+interval '1 day'),(repeat('e',64),w,'owner-fixture',now()-interval '1 day');
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(w,'active') RETURNING id INTO d;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(w2,'active') RETURNING id INTO d2;
 INSERT INTO os_v1.datasets(workspace_id,kind,source_system,source_account,manifest_sha256) VALUES(w,'archive','Monday','fixture',repeat('a',64)) RETURNING id INTO a;
 INSERT INTO os_v1.boards(workspace_id,dataset_id,name) VALUES(w,a,'Private archived board') RETURNING id INTO ab;
 x:=os_v1.board_request(repeat('a',64),w,d,NULL,'create_board','{"name":"API board"}');b:=(x->>'id')::uuid;
 x:=os_v1.board_request(repeat('a',64),w,d,NULL,'create_board','{"name":"Second board"}');b2:=(x->>'id')::uuid;
 INSERT INTO os_v1.board_memberships VALUES(w,d,b,'editor-fixture','editor'),(w,d,b,'viewer-fixture','viewer');
 x:=os_v1.board_request(repeat('b',64),w,d,b,'list','{}');IF jsonb_array_length(x)<>1 THEN RAISE EXCEPTION 'board list isolation failed'; END IF;
 x:=os_v1.board_request(repeat('b',64),w,d,b,'create_group','{"name":"Fixture group"}');g:=(x->>'id')::uuid;
 x:=os_v1.board_request(repeat('b',64),w,d,b,'create_item',jsonb_build_object('name','API item','group_id',g));i:=(x->>'id')::uuid;
 x:=os_v1.board_request(repeat('b',64),w,d,b,'create_column','{"name":"Budget","kind":"number"}');c:=(x->>'id')::uuid;
 PERFORM os_v1.board_request(repeat('b',64),w,d,b,'set_cell',jsonb_build_object('item_id',i,'column_id',c,'value',42));
 PERFORM os_v1.board_request(repeat('b',64),w,d,b,'post_update',jsonb_build_object('item_id',i,'body','API fixture update'));
 INSERT INTO os_v1.groups(workspace_id,dataset_id,board_id,name) VALUES(w,d,b2,'Hidden group') RETURNING id INTO hidden_group;
 INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,name) VALUES(w,d,b2,hidden_group,'Hidden private task');
 x:=os_v1.board_request(repeat('c',64),w,d,NULL,'work_items','{}');
 IF jsonb_array_length(x->'items')<>1 OR x->'items'->0->>'id'<>i::text OR x->>'has_more'<>'false' THEN RAISE EXCEPTION 'workspace assignment isolation failed'; END IF;
 x:=os_v1.board_request(repeat('d',64),w,d,NULL,'work_items','{}');
 IF jsonb_array_length(x->'items')<>0 THEN RAISE EXCEPTION 'private assignment leaked'; END IF;
 x:=os_v1.board_request(repeat('a',64),w,d,NULL,'work_items','{}');
 IF jsonb_array_length(x->'items')<>2 THEN RAISE EXCEPTION 'owner assignment aggregation failed'; END IF;
 BEGIN PERFORM os_v1.board_request(repeat('a',64),w,a,NULL,'work_items','{}');RAISE EXCEPTION 'archive assignments exposed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 x:=os_v1.board_request(repeat('c',64),w,d,b,'read','{}');
 IF x->'editable'<>'false'::jsonb OR x->'values'->0->'typed_value'<>'42'::jsonb OR x->'updates'->0->>'source_author'<>'editor-fixture' THEN RAISE EXCEPTION 'persisted values/role failed'; END IF;
 BEGIN PERFORM os_v1.board_request(repeat('c',64),w,d,b,'rename_item',jsonb_build_object('item_id',i,'name','Forbidden'));RAISE EXCEPTION 'viewer edited';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM os_v1.board_request(repeat('d',64),w,d,b,'read','{}');RAISE EXCEPTION 'ungranted member read private board';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM os_v1.board_request(repeat('b',64),w,d,b2,'read','{}');RAISE EXCEPTION 'other board exposed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM os_v1.board_request(repeat('a',64),w2,d2,NULL,'list','{}');RAISE EXCEPTION 'other workspace exposed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM os_v1.board_request(repeat('a',64),w,a,ab,'read','{}');RAISE EXCEPTION 'archive exposed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM os_v1.board_request(repeat('e',64),w,d,b,'read','{}');RAISE EXCEPTION 'expired token accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM os_v1.board_request(repeat('b',64),w,d,b,'set_cell',jsonb_build_object('item_id',i,'column_id',c,'value','bad'));RAISE EXCEPTION 'bad value accepted';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 PERFORM os_v1.board_request(repeat('b',64),w,d,b,'soft_delete_item',jsonb_build_object('item_id',i));
 x:=os_v1.board_request(repeat('c',64),w,d,b,'read','{}');IF jsonb_array_length(x->'items')<>0 OR jsonb_array_length(x->'values')<>0 OR jsonb_array_length(x->'updates')<>0 THEN RAISE EXCEPTION 'deleted item leaked'; END IF;
 UPDATE os_v1.access_tokens SET revoked_at=now() WHERE digest=repeat('b',64);
 BEGIN PERFORM os_v1.board_request(repeat('b',64),w,d,b,'read','{}');RAISE EXCEPTION 'revoked token accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END $$;
SET LOCAL ROLE os_v1_api;
DO $$ BEGIN
 BEGIN PERFORM count(*) FROM os_v1.boards; RAISE EXCEPTION 'direct API table read allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM count(*) FROM os_v1.access_tokens; RAISE EXCEPTION 'direct API token read allowed'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM os_v1.board_request(repeat('0',64),gen_random_uuid(),gen_random_uuid(),NULL,'list','{}');RAISE EXCEPTION 'unknown token accepted';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END $$;
RESET ROLE;
ROLLBACK;
