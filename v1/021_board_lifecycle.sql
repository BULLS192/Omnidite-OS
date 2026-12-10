-- Reversible lifecycle operations and private board duplication.
BEGIN;
CREATE TABLE os_v1.recycle_records(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,id uuid NOT NULL DEFAULT gen_random_uuid(),
 kind text NOT NULL CHECK(kind IN ('board','item')),record_id uuid NOT NULL,item_id uuid,previous_state text,
 archived_by text NOT NULL,archived_at timestamptz NOT NULL DEFAULT statement_timestamp(),restored_by text,restored_at timestamptz,
 PRIMARY KEY(workspace_id,dataset_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id) REFERENCES os_v1.boards(workspace_id,dataset_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,item_id) REFERENCES os_v1.items(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,archived_by) REFERENCES os_v1.memberships(workspace_id,principal_id),
 FOREIGN KEY(workspace_id,restored_by) REFERENCES os_v1.memberships(workspace_id,principal_id),
 CHECK((kind='board' AND record_id=board_id AND item_id IS NULL) OR (kind='item' AND item_id=record_id)),
 CHECK((restored_at IS NULL)=(restored_by IS NULL))
);
CREATE UNIQUE INDEX recycle_record_active ON os_v1.recycle_records(workspace_id,dataset_id,kind,record_id) WHERE restored_at IS NULL;
ALTER TABLE os_v1.recycle_records ENABLE ROW LEVEL SECURITY;
ALTER TABLE os_v1.recycle_records FORCE ROW LEVEL SECURITY;
REVOKE ALL ON os_v1.recycle_records FROM PUBLIC;
GRANT SELECT,INSERT,UPDATE ON os_v1.recycle_records TO os_v1_executor;
CREATE POLICY executor_active ON os_v1.recycle_records TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets x WHERE x.workspace_id=recycle_records.workspace_id AND x.id=recycle_records.dataset_id AND x.kind='active')) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets x WHERE x.workspace_id=recycle_records.workspace_id AND x.id=recycle_records.dataset_id AND x.kind='active'));
CREATE TRIGGER active_dataset_guard BEFORE INSERT OR UPDATE OR DELETE ON os_v1.recycle_records FOR EACH ROW EXECUTE FUNCTION os_v1.guard_dataset_rows();
CREATE FUNCTION os_v1.board_request_v14(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE ctx jsonb;snap jsonb;actor text;rid uuid;iid uuid;prior text;rec record;entry record;out_json jsonb;rows_json jsonb;after_time timestamptz;after_id uuid;new_board uuid;new_id uuid;new_name text;gmap jsonb:='{}';cmap jsonb:='{}';imap jsonb:='{}';cfg jsonb;copied int:=0;expected int;kind_text text;
BEGIN
 IF op NOT IN ('archive_board','soft_delete_board','soft_delete_item','recycle_list','recycle_restore','duplicate_board') THEN RETURN os_v1.board_request_v13(token_digest,w,d,b,op,p);END IF;
 IF p IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>8192 THEN RAISE EXCEPTION 'invalid payload' USING ERRCODE='22023';END IF;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 IF op<>'recycle_list' THEN
  PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d FOR UPDATE;
  ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 END IF;
 SELECT t.principal_id INTO actor FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op<>'soft_delete_item' AND ctx->>'role' IS DISTINCT FROM 'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op='recycle_list' THEN
  IF b IS NOT NULL THEN RAISE EXCEPTION 'invalid board' USING ERRCODE='22023';END IF;
  after_time:=(p->>'after_time')::timestamptz;after_id:=(p->>'after_id')::uuid;
  IF (after_time IS NULL)<>(after_id IS NULL) THEN RAISE EXCEPTION 'invalid cursor' USING ERRCODE='22023';END IF;
  WITH page AS (
   SELECT x.id,x.kind,x.board_id,x.item_id,x.archived_by,x.archived_at,br.name board_name,i.name item_name,
   CASE WHEN x.kind='board' THEN br.source_state='deleted'
        ELSE coalesce(br.source_state,'')<>'deleted' AND i.source_state='deleted' AND (i.parent_id IS NULL OR EXISTS(SELECT 1 FROM os_v1.items pa WHERE pa.workspace_id=w AND pa.dataset_id=d AND pa.board_id=x.board_id AND pa.id=i.parent_id AND coalesce(pa.source_state,'')<>'deleted')) END AS restorable
   FROM os_v1.recycle_records x JOIN os_v1.boards br ON (br.workspace_id,br.dataset_id,br.id)=(x.workspace_id,x.dataset_id,x.board_id)
   LEFT JOIN os_v1.items i ON (i.workspace_id,i.dataset_id,i.board_id,i.id)=(x.workspace_id,x.dataset_id,x.board_id,x.item_id)
   WHERE x.workspace_id=w AND x.dataset_id=d AND x.restored_at IS NULL
    AND (after_time IS NULL OR (x.archived_at,x.id)<(after_time,after_id))
   ORDER BY x.archived_at DESC,x.id DESC LIMIT 201
  )
  SELECT jsonb_build_object('entries',coalesce((SELECT jsonb_agg(to_jsonb(z) ORDER BY z.archived_at DESC,z.id DESC) FROM (SELECT * FROM page ORDER BY archived_at DESC,id DESC LIMIT 200) z),'[]'),'has_more',(SELECT count(*)>200 FROM page)) INTO out_json;
  RETURN out_json;
 END IF;
 IF op='recycle_restore' THEN
  IF b IS NOT NULL THEN RAISE EXCEPTION 'invalid board' USING ERRCODE='22023';END IF;
  rid:=(p->>'recycle_id')::uuid;
  SELECT x.* INTO rec FROM os_v1.recycle_records x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=rid AND x.restored_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'record unavailable' USING ERRCODE='22023';END IF;
  IF rec.kind='board' THEN
   UPDATE os_v1.boards x SET source_state=rec.previous_state WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=rec.board_id AND x.source_state='deleted';
  ELSE
   IF NOT EXISTS(SELECT 1 FROM os_v1.boards x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=rec.board_id AND coalesce(x.source_state,'')<>'deleted') THEN RAISE EXCEPTION 'restore board first' USING ERRCODE='22023';END IF;
   UPDATE os_v1.items x SET source_state=rec.previous_state WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=rec.board_id AND x.id=rec.item_id AND x.source_state='deleted'
    AND (x.parent_id IS NULL OR EXISTS(SELECT 1 FROM os_v1.items pa WHERE pa.workspace_id=w AND pa.dataset_id=d AND pa.board_id=rec.board_id AND pa.id=x.parent_id AND coalesce(pa.source_state,'')<>'deleted'));
  END IF;
  IF NOT FOUND THEN RAISE EXCEPTION 'restore parent first or record unavailable' USING ERRCODE='22023';END IF;
  UPDATE os_v1.recycle_records x SET restored_at=statement_timestamp(),restored_by=actor WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=rid;
  RETURN jsonb_build_object('board_id',rec.board_id,'item_id',rec.item_id);
 END IF;
 IF b IS NULL THEN RAISE EXCEPTION 'invalid board' USING ERRCODE='22023';END IF;
 snap:=os_v1.board_request(token_digest,w,d,b,'read','{}');
 IF snap->>'editable' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op='duplicate_board' THEN
  new_name:=btrim(coalesce(p->>'name',''));
  IF length(new_name) NOT BETWEEN 1 AND 180 OR new_name ~ '[[:cntrl:]]' THEN RAISE EXCEPTION 'invalid name' USING ERRCODE='22023';END IF;
  SELECT count(*) INTO expected FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND coalesce(x.source_state,'')<>'deleted';
  IF expected>200 OR jsonb_array_length(snap->'columns')>100 OR jsonb_array_length(snap->'groups')>100 OR jsonb_array_length(snap->'values')>10000 THEN RAISE EXCEPTION 'board exceeds copy limit' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.boards(workspace_id,dataset_id,folder_id,name,visibility,description)
   SELECT w,d,x.folder_id,new_name,'private',x.description FROM os_v1.boards x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=b RETURNING id INTO new_board;
  FOR entry IN SELECT x.* FROM os_v1.groups x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b ORDER BY x.position,x.id LOOP
   INSERT INTO os_v1.groups(workspace_id,dataset_id,board_id,name,position,color) VALUES(w,d,new_board,entry.name,entry.position,entry.color) RETURNING id INTO new_id;
   gmap:=gmap||jsonb_build_object(entry.id::text,new_id);
  END LOOP;
  FOR entry IN SELECT x.* FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b ORDER BY x.position,x.id LOOP
   INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,position,kind,config) VALUES(w,d,new_board,entry.name,entry.position,entry.kind,CASE WHEN entry.kind IN ('formula','mirror') THEN '{}'::jsonb ELSE entry.config END) RETURNING id INTO new_id;
   cmap:=cmap||jsonb_build_object(entry.id::text,new_id);
  END LOOP;
  FOR entry IN SELECT x.* FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.kind IN ('formula','mirror') LOOP
   cfg:=entry.config;
   IF entry.kind='formula' AND cmap ? (cfg->>'left') AND cmap ? (cfg->>'right') THEN cfg:=jsonb_build_object('left',cmap->(cfg->>'left'),'right',cmap->(cfg->>'right'),'operator',cfg->>'operator');
   ELSIF entry.kind='mirror' AND cmap ? (cfg->>'relation') THEN cfg:=jsonb_build_object('relation',cmap->(cfg->>'relation'),'target_name',cfg->>'target_name');
   ELSE CONTINUE;END IF;
   UPDATE os_v1.columns x SET config=cfg WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=new_board AND x.id=(cmap->>entry.id::text)::uuid;
  END LOOP;
  FOR entry IN WITH RECURSIVE tree AS (
   SELECT x.id,x.parent_id,x.group_id,x.name,x.position,0 depth FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.parent_id IS NULL AND coalesce(x.source_state,'')<>'deleted'
   UNION ALL SELECT x.id,x.parent_id,x.group_id,x.name,x.position,t.depth+1 FROM os_v1.items x JOIN tree t ON t.id=x.parent_id WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND coalesce(x.source_state,'')<>'deleted'
  ) SELECT * FROM tree ORDER BY depth,position,id LOOP
   INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,parent_id,name,position) VALUES(w,d,new_board,(gmap->>entry.group_id::text)::uuid,(imap->>entry.parent_id::text)::uuid,entry.name,entry.position) RETURNING id INTO new_id;
   imap:=imap||jsonb_build_object(entry.id::text,new_id);copied:=copied+1;
  END LOOP;
  IF copied<>expected THEN RAISE EXCEPTION 'incomplete hierarchy; copy cancelled' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.cell_values(workspace_id,dataset_id,board_id,item_id,column_id,typed_value)
   SELECT w,d,new_board,(imap->>x.item_id::text)::uuid,(cmap->>x.column_id::text)::uuid,x.typed_value FROM os_v1.cell_values x
   JOIN os_v1.columns c ON (c.workspace_id,c.dataset_id,c.board_id,c.id)=(x.workspace_id,x.dataset_id,x.board_id,x.column_id)
   WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND imap ? x.item_id::text AND c.kind NOT IN ('member','team','connect_board','mirror','formula','item_id');
  INSERT INTO os_v1.item_dependencies(workspace_id,dataset_id,board_id,item_id,predecessor_id)
   SELECT w,d,new_board,(imap->>x.item_id::text)::uuid,(imap->>x.predecessor_id::text)::uuid FROM os_v1.item_dependencies x
   WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND imap ? x.item_id::text AND imap ? x.predecessor_id::text;
  RETURN jsonb_build_object('id',new_board,'items',copied);
 END IF;
 IF op='soft_delete_item' THEN
  iid:=(p->>'item_id')::uuid;
  SELECT x.source_state INTO prior FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=iid AND coalesce(x.source_state,'')<>'deleted';
  IF NOT FOUND THEN RAISE EXCEPTION 'invalid item' USING ERRCODE='22023';END IF;
  out_json:=os_v1.board_request_v13(token_digest,w,d,b,op,p);
  INSERT INTO os_v1.recycle_records(workspace_id,dataset_id,board_id,kind,record_id,item_id,previous_state,archived_by) VALUES(w,d,b,'item',iid,iid,prior,actor);
 ELSE
  SELECT x.source_state INTO prior FROM os_v1.boards x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=b AND coalesce(x.source_state,'')<>'deleted';
  IF NOT FOUND THEN RAISE EXCEPTION 'invalid board' USING ERRCODE='22023';END IF;
  IF op='soft_delete_board' THEN out_json:=os_v1.board_request_v13(token_digest,w,d,b,op,p);
  ELSE UPDATE os_v1.boards x SET source_state='deleted' WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=b;out_json:=jsonb_build_object('id',b);END IF;
  INSERT INTO os_v1.recycle_records(workspace_id,dataset_id,board_id,kind,record_id,previous_state,archived_by) VALUES(w,d,b,'board',b,prior,actor);
 END IF;
 RETURN out_json;
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v14(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v14(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v14(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
CREATE FUNCTION os_v1.organization_request_v2(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb,cookie_mode boolean,configured_home uuid,configured_dataset uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE home_w uuid;home_d uuid;actor text;home_role text;tenant uuid;expiry timestamptz;scope_key text;target uuid;target_d uuid;target_name text;spaces jsonb;new_w uuid;new_d uuid;
BEGIN
 IF p IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>360000 THEN RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';END IF;
 SELECT t.workspace_id,t.principal_id,t.expires_at,m.role,x.tenant_id INTO home_w,actor,expiry,home_role,tenant
 FROM os_v1.access_tokens t JOIN os_v1.memberships m ON m.workspace_id=t.workspace_id AND m.principal_id=t.principal_id
 JOIN os_v1.workspaces x ON x.id=t.workspace_id
 WHERE t.digest=token_digest AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp()
 AND NOT EXISTS(SELECT 1 FROM os_v1.workspace_session_scopes s WHERE s.scope_digest=t.digest);
 IF NOT FOUND OR (configured_home IS NOT NULL AND configured_home<>home_w) THEN RAISE EXCEPTION 'sign-in required' USING ERRCODE='28000';END IF;
 IF configured_home IS NOT NULL AND configured_dataset IS NOT NULL THEN home_d:=configured_dataset;
 ELSIF w=home_w THEN home_d:=d;
 ELSE SELECT x.home_dataset_id INTO home_d FROM os_v1.organization_workspaces x WHERE x.home_workspace_id=home_w AND x.workspace_id=w AND x.dataset_id=d;
 END IF;
 IF home_d IS NULL OR os_v1.auth_request('check',token_digest,NULL,home_w,home_d,NULL,NULL,cookie_mode)->>'ok' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'sign-in required' USING ERRCODE='28000';END IF;
 IF op IN ('workspace_list','workspace_create','workspace_rename') THEN
  IF w<>home_w OR d<>home_d OR b IS NOT NULL OR octet_length(p::text)>4096 THEN RAISE EXCEPTION 'invalid organization request' USING ERRCODE='22023';END IF;
  IF op='workspace_list' THEN
   SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.home DESC,q.name,q.id),'[]') INTO spaces FROM (
    SELECT x.id,home_d dataset_id,x.name,home_role role,true home FROM os_v1.workspaces x WHERE x.id=home_w
    UNION ALL
    SELECT x.id,s.dataset_id,x.name,m.role,false home FROM os_v1.organization_workspaces s JOIN os_v1.workspaces x ON x.id=s.workspace_id
     JOIN os_v1.memberships m ON m.workspace_id=x.id AND m.principal_id=actor
     JOIN os_v1.datasets ds ON ds.workspace_id=x.id AND ds.id=s.dataset_id AND ds.kind='active'
     WHERE s.home_workspace_id=home_w AND s.home_dataset_id=home_d AND x.tenant_id=tenant
   ) q;
   RETURN jsonb_build_object('workspaces',spaces,'can_create',home_role='owner');
  END IF;
  PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=home_w AND x.id=home_d FOR UPDATE;
  SELECT m.role INTO home_role FROM os_v1.memberships m WHERE m.workspace_id=home_w AND m.principal_id=actor;
  IF home_role IS DISTINCT FROM 'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
  IF EXISTS(SELECT 1 FROM os_v1.organization_workspaces x WHERE x.workspace_id=home_w) THEN RAISE EXCEPTION 'nested organizations unsupported' USING ERRCODE='22023';END IF;
  target_name:=btrim(coalesce(p->>'name',''));
  IF length(target_name) NOT BETWEEN 1 AND 100 OR target_name ~ '[[:cntrl:]]' THEN RAISE EXCEPTION 'invalid workspace name' USING ERRCODE='22023';END IF;
  target:=CASE WHEN op='workspace_rename' THEN (p->>'workspace_id')::uuid ELSE NULL END;
  IF EXISTS(SELECT 1 FROM os_v1.workspaces x WHERE (x.id=home_w OR EXISTS(SELECT 1 FROM os_v1.organization_workspaces s WHERE s.home_workspace_id=home_w AND s.home_dataset_id=home_d AND s.workspace_id=x.id)) AND x.id IS DISTINCT FROM target AND lower(x.name)=lower(target_name)) THEN RAISE EXCEPTION 'workspace name already used' USING ERRCODE='22023';END IF;
  IF op='workspace_rename' THEN
   IF target IS NULL OR NOT (target=home_w OR EXISTS(SELECT 1 FROM os_v1.organization_workspaces s JOIN os_v1.memberships m ON m.workspace_id=s.workspace_id AND m.principal_id=actor AND m.role='owner' WHERE s.home_workspace_id=home_w AND s.home_dataset_id=home_d AND s.workspace_id=target)) THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
   UPDATE os_v1.workspaces x SET name=target_name WHERE x.id=target AND x.tenant_id=tenant;
   IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
   RETURN jsonb_build_object('id',target,'name',target_name);
  END IF;
  IF (SELECT count(*) FROM os_v1.organization_workspaces s WHERE s.home_workspace_id=home_w)>=20 THEN RAISE EXCEPTION 'workspace limit' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(tenant,target_name) RETURNING id INTO new_w;
  INSERT INTO os_v1.memberships(workspace_id,principal_id,role) VALUES(new_w,actor,'owner');
  INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(new_w,'active') RETURNING id INTO new_d;
  INSERT INTO os_v1.organization_workspaces(home_workspace_id,home_dataset_id,workspace_id,dataset_id,created_by) VALUES(home_w,home_d,new_w,new_d,actor);
  RETURN jsonb_build_object('id',new_w,'dataset_id',new_d,'name',target_name,'role','owner','home',false);
 END IF;
 IF w=home_w THEN
  IF d<>home_d THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
  RETURN os_v1.board_request_v14(token_digest,w,d,b,op,p);
 END IF;
 -- Root membership plus explicit linked-workspace membership must both exist.
 IF NOT EXISTS(SELECT 1 FROM os_v1.organization_workspaces s JOIN os_v1.workspaces x ON x.id=s.workspace_id
 JOIN os_v1.memberships m ON m.workspace_id=s.workspace_id AND m.principal_id=actor
 JOIN os_v1.datasets ds ON ds.workspace_id=s.workspace_id AND ds.id=s.dataset_id AND ds.kind='active'
 WHERE s.home_workspace_id=home_w AND s.home_dataset_id=home_d AND s.workspace_id=w AND s.dataset_id=d AND x.tenant_id=tenant) THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 SELECT s.scope_digest INTO scope_key FROM os_v1.workspace_session_scopes s WHERE s.home_digest=token_digest AND s.workspace_id=w;
 IF NOT FOUND THEN
  PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d FOR UPDATE;
  SELECT s.scope_digest INTO scope_key FROM os_v1.workspace_session_scopes s WHERE s.home_digest=token_digest AND s.workspace_id=w;
  IF NOT FOUND THEN
   -- Internal random digest never leaves the database and has no corresponding browser bearer.
   scope_key:=encode(public.gen_random_bytes(32),'hex');
   INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at) VALUES(scope_key,w,actor,expiry);
   INSERT INTO os_v1.workspace_session_scopes(home_digest,workspace_id,scope_digest) VALUES(token_digest,w,scope_key);
  END IF;
 END IF;
 RETURN os_v1.board_request_v14(scope_key,w,d,b,op,p);
END $$;

ALTER FUNCTION os_v1.organization_request_v2(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.organization_request_v2(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.organization_request_v2(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) TO os_v1_api;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
COMMIT;
