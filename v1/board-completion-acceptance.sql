-- Disposable acceptance only; no production records.
BEGIN;
DO $$
DECLARE w uuid; d uuid; b uuid; b2 uuid; g uuid; i uuid; j uuid; c uuid; aid uuid; r jsonb;
BEGIN
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'completion fixture') RETURNING id INTO w;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(w,'active') RETURNING id INTO d;
 INSERT INTO os_v1.memberships VALUES(w,'completion-owner','owner'),(w,'completion-viewer','viewer');
 INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at) VALUES(repeat('a',64),w,'completion-owner',now()+interval '1 day'),(repeat('b',64),w,'completion-viewer',now()+interval '1 day');
 INSERT INTO os_v1.boards(workspace_id,dataset_id,name,visibility) VALUES(w,d,'Fixture board','workspace') RETURNING id INTO b;
 INSERT INTO os_v1.boards(workspace_id,dataset_id,name,visibility) VALUES(w,d,'Private board','private') RETURNING id INTO b2;
 INSERT INTO os_v1.groups(workspace_id,dataset_id,board_id,name) VALUES(w,d,b,'Tasks') RETURNING id INTO g;
 INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,name) VALUES(w,d,b,g,'First') RETURNING id INTO i;
 INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,name) VALUES(w,d,b,g,'Second') RETURNING id INTO j;
 INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind) VALUES(w,d,b,'Status','status') RETURNING id INTO c;
 r:=os_v1.board_request_v2(repeat('a',64),w,d,b,'bulk_set_cell',jsonb_build_object('item_ids',jsonb_build_array(i,j),'column_id',c,'value','Done'));
 IF r->>'updated'<>'2' THEN RAISE EXCEPTION 'bulk count'; END IF;
 BEGIN
  PERFORM os_v1.board_request_v2(repeat('a',64),w,d,b,'bulk_set_cell',jsonb_build_object('item_ids',jsonb_build_array(i,gen_random_uuid()),'column_id',c,'value','Stuck'));
  RAISE EXCEPTION 'invalid bulk accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 IF (SELECT count(*) FROM os_v1.cell_values WHERE workspace_id=w AND dataset_id=d AND board_id=b AND typed_value='"Done"'::jsonb)<>2 THEN RAISE EXCEPTION 'non-atomic bulk'; END IF;
 PERFORM os_v1.board_request_v2(repeat('a',64),w,d,b,'add_dependency',jsonb_build_object('item_id',j,'predecessor_id',i));
 BEGIN
  PERFORM os_v1.board_request_v2(repeat('a',64),w,d,b,'add_dependency',jsonb_build_object('item_id',i,'predecessor_id',j));
  RAISE EXCEPTION 'cycle accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 r:=os_v1.board_request_v2(repeat('a',64),w,d,b,'upload_attachment',jsonb_build_object('item_id',i,'filename','fixture.txt','base64','aGVsbG8='));
 aid:=(r->>'id')::uuid;
 r:=os_v1.board_request_v2(repeat('b',64),w,d,b,'download_attachment',jsonb_build_object('attachment_id',aid));
 IF r->>'base64'<>'aGVsbG8=' OR r->>'sha256'<>encode(sha256(convert_to('hello','UTF8')),'hex') THEN RAISE EXCEPTION 'attachment integrity failed';END IF;
 r:=os_v1.board_request_v2(repeat('b',64),w,d,b,'read','{}');
 IF jsonb_array_length(r->'dependencies')<>1 OR r::text LIKE '%aGVsbG8=%' OR r::text LIKE '%private_object_key%' THEN RAISE EXCEPTION 'snapshot leakage';END IF;
 BEGIN PERFORM os_v1.board_request_v2(repeat('b',64),w,d,b2,'download_attachment',jsonb_build_object('attachment_id',aid));RAISE EXCEPTION 'private file exposed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM os_v1.board_request_v2(repeat('b',64),w,d,b,'upload_attachment',jsonb_build_object('item_id',i,'filename','fixture.txt','base64','aGVsbG8='));RAISE EXCEPTION 'viewer upload';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM os_v1.board_request_v2(repeat('a',64),w,d,b,'upload_attachment',jsonb_build_object('item_id',i,'filename','../fixture.txt','base64','aGVsbG8='));RAISE EXCEPTION 'unsafe filename';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 PERFORM os_v1.board_request_v2(repeat('a',64),w,d,b,'set_column_position',jsonb_build_object('column_id',c,'position',10));
 IF (SELECT position FROM os_v1.columns WHERE workspace_id=w AND dataset_id=d AND board_id=b AND id=c)<>10 THEN RAISE EXCEPTION 'position not saved';END IF;
 PERFORM os_v1.board_request_v2(repeat('a',64),w,d,b,'remove_dependency',jsonb_build_object('item_id',j,'predecessor_id',i));
 IF EXISTS(SELECT 1 FROM os_v1.item_dependencies WHERE workspace_id=w AND dataset_id=d AND board_id=b) THEN RAISE EXCEPTION 'dependency not removed';END IF;
END $$;
SET LOCAL ROLE os_v1_api;
DO $$ BEGIN
 BEGIN PERFORM count(*) FROM os_v1.attachment_blobs;RAISE EXCEPTION 'direct blob access';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM count(*) FROM os_v1.item_dependencies;RAISE EXCEPTION 'direct dependencies access';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END $$;
RESET ROLE;
ROLLBACK;
