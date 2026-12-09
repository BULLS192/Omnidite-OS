BEGIN;
DO $$
DECLARE w uuid;d uuid;bid uuid;existing uuid;owner_digest text:=repeat('c',64);viewer_digest text:=repeat('d',64);payload jsonb;res jsonb;
BEGIN
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'Restore fixture') RETURNING id INTO w;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(w,'active') RETURNING id INTO d;
 INSERT INTO os_v1.memberships VALUES(w,'restore-owner','owner'),(w,'restore-viewer','viewer');
 INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at) VALUES(owner_digest,w,'restore-owner',now()+interval '1 day'),(viewer_digest,w,'restore-viewer',now()+interval '1 day');
 INSERT INTO os_v1.boards(workspace_id,dataset_id,name,visibility) VALUES(w,d,'Existing fixture','private') RETURNING id INTO existing;
 payload:='{"confirmation":"private_reference_copy","source_board_id":"123","name":"Local fixture","groups":[{"id":"g","name":"Group"}],"columns":[{"id":"st","name":"Status"}],"items":[{"id":"1","name":"Parent","group":"g","parent":null,"cells":{"st":"Done"}},{"id":"2","name":"Child","group":"g","parent":"1","cells":{"st":"Working"}}]}';
 BEGIN PERFORM os_v1.board_request_v8(viewer_digest,w,d,NULL,'restore_reference',payload);RAISE EXCEPTION 'viewer restored';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 res:=os_v1.board_request_v8(owner_digest,w,d,NULL,'restore_reference',payload);bid:=(res->>'id')::uuid;
 IF res->>'items'<>'2' OR res->>'cells'<>'2' OR NOT EXISTS(SELECT 1 FROM os_v1.boards x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=bid AND x.visibility='private') THEN RAISE EXCEPTION 'restore count or privacy failed';END IF;
 IF NOT EXISTS(SELECT 1 FROM os_v1.items x JOIN os_v1.items y ON (y.workspace_id,y.dataset_id,y.board_id,y.id)=(x.workspace_id,x.dataset_id,x.board_id,x.parent_id) WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=bid AND x.name='Child' AND y.name='Parent') THEN RAISE EXCEPTION 'restore hierarchy failed';END IF;
 res:=os_v1.board_request_v8(owner_digest,w,d,NULL,'restore_reference',payload);
 IF res->>'id'<>bid::text OR res->>'reused'<>'true' THEN RAISE EXCEPTION 'restore replay failed';END IF;
 BEGIN PERFORM os_v1.board_request_v8(owner_digest,w,d,NULL,'restore_reference',jsonb_set(payload,'{items,1,parent}','"invalid"'));RAISE EXCEPTION 'invalid restore accepted';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 IF (SELECT count(*) FROM os_v1.boards x WHERE x.workspace_id=w AND x.dataset_id=d)<>2 OR NOT EXISTS(SELECT 1 FROM os_v1.boards x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=existing AND x.name='Existing fixture') THEN RAISE EXCEPTION 'restore atomicity or original board failed';END IF;
 IF jsonb_array_length(os_v1.board_request_v8(viewer_digest,w,d,NULL,'list','{}'))<>0 THEN RAISE EXCEPTION 'restored private board leaked';END IF;
END $$;
ROLLBACK;
