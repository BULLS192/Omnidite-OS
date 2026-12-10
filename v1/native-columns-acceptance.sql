BEGIN;
DO $$
DECLARE w uuid;d uuid;b uuid;g uuid;i uuid;j uuid;cid uuid;other uuid;actor_token text:=repeat('a',64);viewer_token text:=repeat('b',64);x record;r jsonb;copy_id uuid;
BEGIN
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'Native columns fixture') RETURNING id INTO w;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(w,'active') RETURNING id INTO d;
 INSERT INTO os_v1.memberships VALUES(w,'native-owner','owner'),(w,'native-viewer','viewer');
 INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at) VALUES(actor_token,w,'native-owner',now()+interval '1 day'),(viewer_token,w,'native-viewer',now()+interval '1 day');
 INSERT INTO os_v1.boards(workspace_id,dataset_id,name,visibility) VALUES(w,d,'Native fixture','workspace') RETURNING id INTO b;
 INSERT INTO os_v1.boards(workspace_id,dataset_id,name,visibility) VALUES(w,d,'Other fixture','private') RETURNING id INTO other;
 INSERT INTO os_v1.groups(workspace_id,dataset_id,board_id,name) VALUES(w,d,b,'Tasks') RETURNING id INTO g;
 INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,name) VALUES(w,d,b,g,'First') RETURNING id INTO i;
 INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,name) VALUES(w,d,b,g,'Second') RETURNING id INTO j;
 FOR x IN SELECT * FROM (VALUES
 ('priority','"Urgent"'::jsonb,'"Critical"'::jsonb),
 ('tags','["alpha","beta"]'::jsonb,'["alpha","alpha"]'::jsonb),
 ('multi_dropdown','["Design","Build"]'::jsonb,'["Missing"]'::jsonb),
 ('progress','75'::jsonb,'101'::jsonb),
 ('week','"2026-W53"'::jsonb,'"2025-W53"'::jsonb),
 ('location','"Singapore"'::jsonb,to_jsonb(repeat('x',501))),
 ('world_clock','"Asia/Singapore"'::jsonb,'"Invalid/Zone"'::jsonb),
 ('time_minutes','90'::jsonb,'-1'::jsonb)
 ) AS cases(kind,good,bad) LOOP
  cid:=(os_v1.board_request_v13(actor_token,w,d,b,'create_column',jsonb_build_object('name',x.kind,'kind',x.kind))->>'id')::uuid;
  IF x.kind='multi_dropdown' THEN
   PERFORM os_v1.board_request_v13(actor_token,w,d,b,'configure_labels',jsonb_build_object('column_id',cid,'labels','[{"name":"Design","color":"#123456"},{"name":"Build","color":"#654321"}]'::jsonb));
  END IF;
  PERFORM os_v1.board_request_v13(actor_token,w,d,b,'bulk_set_cell',jsonb_build_object('item_ids',jsonb_build_array(i,j),'column_id',cid,'value',x.good));
  IF (SELECT count(*) FROM os_v1.cell_values z WHERE z.workspace_id=w AND z.dataset_id=d AND z.board_id=b AND z.column_id=cid AND z.typed_value=x.good)<>2 THEN RAISE EXCEPTION 'value not persisted: %',x.kind;END IF;
  BEGIN PERFORM os_v1.board_request_v13(actor_token,w,d,b,'set_cell',jsonb_build_object('item_id',i,'column_id',cid,'value',x.bad));RAISE EXCEPTION 'bad value accepted: %',x.kind;EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
  BEGIN PERFORM os_v1.board_request_v13(viewer_token,w,d,b,'set_cell',jsonb_build_object('item_id',i,'column_id',cid,'value',x.good));RAISE EXCEPTION 'viewer edited: %',x.kind;EXCEPTION WHEN insufficient_privilege THEN NULL;END;
  IF x.kind='multi_dropdown' THEN
   BEGIN PERFORM os_v1.board_request_v13(actor_token,w,d,b,'configure_labels',jsonb_build_object('column_id',cid,'labels','[{"name":"Design","color":"#123456"}]'::jsonb));RAISE EXCEPTION 'used label removed';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
  END IF;
 END LOOP;
 cid:=(os_v1.board_request_v13(actor_token,w,d,b,'create_column','{"name":"ID","kind":"item_id"}')->>'id')::uuid;
 r:=os_v1.board_request_v13(viewer_token,w,d,b,'read','{}');
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r->'computed') z WHERE z->>'item_id'=i::text AND z->>'column_id'=cid::text AND z->>'typed_value'=i::text) THEN RAISE EXCEPTION 'derived identity missing';END IF;
 BEGIN PERFORM os_v1.board_request_v13(actor_token,w,d,b,'set_cell',jsonb_build_object('item_id',i,'column_id',cid,'value','fake'));RAISE EXCEPTION 'item ID writable';EXCEPTION WHEN invalid_parameter_value THEN NULL;END;
 r:=os_v1.board_request_v13(actor_token,w,d,b,'duplicate_items',jsonb_build_object('item_ids',jsonb_build_array(i)));copy_id:=(r->'ids'->>0)::uuid;
 r:=os_v1.board_request_v13(actor_token,w,d,b,'read','{}');
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(r->'computed') z WHERE z->>'item_id'=copy_id::text AND z->>'column_id'=cid::text AND z->>'typed_value'=copy_id::text) THEN RAISE EXCEPTION 'copy identity incorrect';END IF;
 BEGIN PERFORM os_v1.board_request_v13(viewer_token,w,d,other,'read','{}');RAISE EXCEPTION 'private board exposed';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END $$;
ROLLBACK;
