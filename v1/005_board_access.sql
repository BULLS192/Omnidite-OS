-- OS-03 isolated board API. Additive to 004. No public API/schema exposure.
BEGIN;
CREATE ROLE os_v1_executor NOLOGIN;
CREATE ROLE os_v1_api NOLOGIN;
CREATE TABLE os_v1.access_tokens(
 digest text PRIMARY KEY CHECK(digest ~ '^[0-9a-f]{64}$'),
 workspace_id uuid NOT NULL, principal_id text NOT NULL, expires_at timestamptz NOT NULL, revoked_at timestamptz,
 FOREIGN KEY(workspace_id,principal_id) REFERENCES os_v1.memberships(workspace_id,principal_id)
);
ALTER TABLE os_v1.access_tokens ENABLE ROW LEVEL SECURITY;
ALTER TABLE os_v1.access_tokens FORCE ROW LEVEL SECURITY;
REVOKE ALL ON os_v1.access_tokens FROM PUBLIC;
GRANT USAGE ON SCHEMA os_v1 TO os_v1_executor,os_v1_api;
GRANT SELECT ON os_v1.access_tokens,os_v1.workspaces,os_v1.memberships,os_v1.board_memberships TO os_v1_executor;
GRANT SELECT,UPDATE ON os_v1.datasets TO os_v1_executor;
CREATE POLICY executor_tokens ON os_v1.access_tokens FOR SELECT TO os_v1_executor USING(true);
CREATE POLICY executor_workspaces ON os_v1.workspaces FOR SELECT TO os_v1_executor USING(true);
CREATE POLICY executor_members ON os_v1.memberships FOR SELECT TO os_v1_executor USING(true);
CREATE POLICY executor_board_members ON os_v1.board_memberships FOR SELECT TO os_v1_executor USING(true);
CREATE POLICY executor_active ON os_v1.datasets TO os_v1_executor USING(kind='active') WITH CHECK(kind='active');
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['folders','boards','groups','columns','items','cell_values','updates','attachments'] LOOP
  EXECUTE format('GRANT SELECT,INSERT,UPDATE ON os_v1.%I TO os_v1_executor',t);
  EXECUTE format('CREATE POLICY executor_active ON os_v1.%I TO os_v1_executor USING (EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=%I.workspace_id AND d.id=%I.dataset_id AND d.kind=''active'')) WITH CHECK (EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=%I.workspace_id AND d.id=%I.dataset_id AND d.kind=''active''))',t,t,t,t,t);
 END LOOP;
END $$;
-- A single transaction authenticates a scoped token and checks membership for every operation.
-- No user-supplied SQL or unrestricted table access.
CREATE FUNCTION os_v1.board_request(token_digest text, w uuid, d uuid, b uuid, op text, p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor text; wr text; br text; vis text; id uuid; item uuid; col uuid; kind text; value jsonb; result jsonb; editable boolean;
BEGIN
 IF p IS NULL OR jsonb_typeof(p)<>'object' OR octet_length(p::text)>32768 THEN RAISE EXCEPTION 'invalid payload' USING ERRCODE='22023'; END IF;
 SELECT t.principal_id,m.role INTO actor,wr FROM os_v1.access_tokens t JOIN os_v1.memberships m ON m.workspace_id=t.workspace_id AND m.principal_id=t.principal_id
 WHERE t.digest=token_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
 IF NOT EXISTS(SELECT 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d AND x.kind='active') THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
 -- serialize all writes for the dataset, including permission checks before changes
 IF op NOT IN ('list','read','context','work_items') THEN PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d FOR UPDATE; END IF;
 IF op='context' THEN
  RETURN jsonb_build_object('workspace',(SELECT jsonb_build_object('id',x.id,'name',x.name) FROM os_v1.workspaces x WHERE x.id=w),'role',wr,'folders',CASE WHEN wr='owner' THEN (SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'name',x.name,'parent_id',x.parent_id) ORDER BY x.position,x.id),'[]') FROM os_v1.folders x WHERE x.workspace_id=w AND x.dataset_id=d) ELSE '[]'::jsonb END);
 END IF;
 IF op IN ('create_folder','rename_folder') THEN
  IF wr<>'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
  IF length(btrim(coalesce(p->>'name',''))) NOT BETWEEN 1 AND 180 THEN RAISE EXCEPTION 'invalid name' USING ERRCODE='22023'; END IF;
  IF op='create_folder' THEN
   INSERT INTO os_v1.folders(workspace_id,dataset_id,parent_id,name) VALUES(w,d,(p->>'parent_id')::uuid,btrim(p->>'name')) RETURNING os_v1.folders.id INTO id;
  ELSE
   UPDATE os_v1.folders x SET name=btrim(p->>'name') WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=(p->>'folder_id')::uuid RETURNING x.id INTO id;
   IF NOT FOUND THEN RAISE EXCEPTION 'invalid folder' USING ERRCODE='22023'; END IF;
  END IF;
  RETURN jsonb_build_object('id',id);
 END IF;
 IF op='work_items' THEN
  -- Read only bounded pages across boards visible to the authenticated principal.
  -- Canonical fields are projected, never raw source records or private attachment keys.
  WITH permitted AS (
   SELECT x.id,x.name FROM os_v1.boards x
   WHERE x.workspace_id=w AND x.dataset_id=d AND coalesce(x.source_state,'')<>'deleted'
    AND (wr='owner' OR x.visibility='workspace' OR EXISTS(SELECT 1 FROM os_v1.board_memberships z WHERE z.workspace_id=w AND z.dataset_id=d AND z.board_id=x.id AND z.principal_id=actor))
  ), page AS (
   SELECT i.id,i.board_id,i.name,i.parent_id,pb.name AS board_name
   FROM os_v1.items i JOIN permitted pb ON pb.id=i.board_id
   WHERE i.workspace_id=w AND i.dataset_id=d AND coalesce(i.source_state,'')<>'deleted'
    AND ((p->>'after_board') IS NULL OR (i.board_id,i.id)>((p->>'after_board')::uuid,(p->>'after_item')::uuid))
   ORDER BY i.board_id,i.id LIMIT 201
  ), projected AS (
   SELECT q.*,fields.owner,fields.status,fields.due_date
   FROM page q LEFT JOIN LATERAL (
    SELECT
     (array_agg(cv.typed_value #>> '{}' ORDER BY (lower(c.name)='owner') DESC,c.position,c.id) FILTER (WHERE c.kind='person'))[1] AS owner,
     (array_agg(cv.typed_value #>> '{}' ORDER BY (lower(c.name)='status') DESC,c.position,c.id) FILTER (WHERE c.kind='status'))[1] AS status,
     (array_agg(cv.typed_value #>> '{}' ORDER BY c.position,c.id) FILTER (WHERE c.kind='date' AND lower(c.name)='due date'))[1] AS due_date
    FROM os_v1.columns c LEFT JOIN os_v1.cell_values cv ON cv.workspace_id=c.workspace_id AND cv.dataset_id=c.dataset_id AND cv.board_id=c.board_id AND cv.column_id=c.id AND cv.item_id=q.id
    WHERE c.workspace_id=w AND c.dataset_id=d AND c.board_id=q.board_id
   ) fields ON true
  )
  SELECT jsonb_build_object('items',coalesce((SELECT jsonb_agg(to_jsonb(z) ORDER BY z.board_id,z.id) FROM (SELECT * FROM projected ORDER BY board_id,id LIMIT 200) z),'[]'),
   'has_more',(SELECT count(*)>200 FROM page)) INTO result;
  RETURN result;
 END IF;
 IF op='list' THEN
  SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'name',x.name,'folder_id',x.folder_id,'visibility',x.visibility) ORDER BY x.position,x.id),'[]') INTO result
  FROM os_v1.boards x WHERE x.workspace_id=w AND x.dataset_id=d AND coalesce(x.source_state,'')<>'deleted' AND (wr='owner' OR x.visibility='workspace' OR EXISTS(SELECT 1 FROM os_v1.board_memberships z WHERE z.workspace_id=w AND z.dataset_id=d AND z.board_id=x.id AND z.principal_id=actor));
  RETURN result;
 END IF;
 IF op='create_board' THEN
  IF wr<>'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
  IF length(btrim(coalesce(p->>'name',''))) NOT BETWEEN 1 AND 180 THEN RAISE EXCEPTION 'invalid name' USING ERRCODE='22023'; END IF;
  INSERT INTO os_v1.boards(workspace_id,dataset_id,folder_id,name,visibility) VALUES(w,d,(p->>'folder_id')::uuid,btrim(p->>'name'),'private') RETURNING os_v1.boards.id INTO id;
  INSERT INTO os_v1.groups(workspace_id,dataset_id,board_id,name) VALUES(w,d,id,'Tasks');
  INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind,position) VALUES(w,d,id,'Owner','person',0),(w,d,id,'Status','status',1),(w,d,id,'Priority','text',2),(w,d,id,'Start date','date',3),(w,d,id,'Due date','date',4);
  RETURN jsonb_build_object('id',id);
 END IF;
 SELECT x.visibility INTO vis FROM os_v1.boards x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=b AND coalesce(x.source_state,'')<>'deleted';
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
 SELECT z.role INTO br FROM os_v1.board_memberships z WHERE z.workspace_id=w AND z.dataset_id=d AND z.board_id=b AND z.principal_id=actor;
 IF wr<>'owner' AND vis<>'workspace' AND br IS NULL THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
 editable:=wr='owner' OR (wr='editor' AND (br IN ('owner','editor') OR (br IS NULL AND vis='workspace')));
 IF op='read' THEN
  RETURN jsonb_build_object('board',(SELECT to_jsonb(x)-'raw' FROM os_v1.boards x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=b),
   'groups',(SELECT coalesce(jsonb_agg(to_jsonb(x)-'raw' ORDER BY x.position,x.id),'[]') FROM os_v1.groups x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b),
   'columns',(SELECT coalesce(jsonb_agg(to_jsonb(x)-'raw' ORDER BY x.position,x.id),'[]') FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b),
   'items',(SELECT coalesce(jsonb_agg(to_jsonb(x)-'raw' ORDER BY x.position,x.id),'[]') FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND coalesce(x.source_state,'')<>'deleted'),
   'values',(SELECT coalesce(jsonb_agg(to_jsonb(x)-'raw_value'),'[]') FROM os_v1.cell_values x JOIN os_v1.items i ON i.workspace_id=x.workspace_id AND i.dataset_id=x.dataset_id AND i.board_id=x.board_id AND i.id=x.item_id WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND coalesce(i.source_state,'')<>'deleted'),
   'updates',(SELECT coalesce(jsonb_agg(to_jsonb(x)-'raw'),'[]') FROM os_v1.updates x JOIN os_v1.items i ON i.workspace_id=x.workspace_id AND i.dataset_id=x.dataset_id AND i.board_id=x.board_id AND i.id=x.item_id WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND coalesce(i.source_state,'')<>'deleted'),
   'attachments',(SELECT coalesce(jsonb_agg(to_jsonb(x)-'raw'-'private_object_key'),'[]') FROM os_v1.attachments x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND (x.item_id IS NULL OR EXISTS(SELECT 1 FROM os_v1.items i WHERE i.workspace_id=w AND i.dataset_id=d AND i.board_id=b AND i.id=x.item_id AND coalesce(i.source_state,'')<>'deleted'))),
   'editable',editable);
 END IF;
 IF editable IS DISTINCT FROM true THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
 IF op IN ('rename_board','create_group','rename_group','create_column','rename_column','create_item','rename_item') AND length(btrim(coalesce(p->>'name',''))) NOT BETWEEN 1 AND 180 THEN RAISE EXCEPTION 'invalid name' USING ERRCODE='22023'; END IF;
 CASE op
 WHEN 'rename_board' THEN UPDATE os_v1.boards x SET name=btrim(p->>'name') WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=b;id:=b;
 WHEN 'move_board' THEN
  IF wr<>'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
  UPDATE os_v1.boards x SET folder_id=(p->>'folder_id')::uuid WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=b;id:=b;
 WHEN 'soft_delete_board' THEN
  IF wr<>'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
  IF EXISTS(SELECT 1 FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND coalesce(x.source_state,'')<>'deleted') THEN RAISE EXCEPTION 'board has active items' USING ERRCODE='22023'; END IF;
  UPDATE os_v1.boards x SET source_state='deleted' WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=b;id:=b;
 WHEN 'rename_group' THEN
  UPDATE os_v1.groups x SET name=btrim(p->>'name') WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=(p->>'group_id')::uuid RETURNING x.id INTO id;
  IF NOT FOUND THEN RAISE EXCEPTION 'invalid group' USING ERRCODE='22023'; END IF;
 WHEN 'rename_column' THEN
  UPDATE os_v1.columns x SET name=btrim(p->>'name') WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=(p->>'column_id')::uuid RETURNING x.id INTO id;
  IF NOT FOUND THEN RAISE EXCEPTION 'invalid column' USING ERRCODE='22023'; END IF;
 WHEN 'create_group' THEN INSERT INTO os_v1.groups(workspace_id,dataset_id,board_id,name) VALUES(w,d,b,btrim(p->>'name')) RETURNING os_v1.groups.id INTO id;
 WHEN 'create_column' THEN
  IF coalesce(p->>'kind','') NOT IN ('text','number','date','checkbox','status','person','link') THEN RAISE EXCEPTION 'invalid type' USING ERRCODE='22023'; END IF;
  INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind) VALUES(w,d,b,btrim(p->>'name'),p->>'kind') RETURNING os_v1.columns.id INTO id;
 WHEN 'create_item' THEN
  IF p->>'parent_id' IS NOT NULL AND NOT EXISTS(SELECT 1 FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=(p->>'parent_id')::uuid AND coalesce(x.source_state,'')<>'deleted') THEN RAISE EXCEPTION 'invalid parent' USING ERRCODE='22023'; END IF;
  INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,parent_id,name) VALUES(w,d,b,(p->>'group_id')::uuid,(p->>'parent_id')::uuid,btrim(p->>'name')) RETURNING os_v1.items.id INTO id;
 WHEN 'rename_item','move_item','set_cell','post_update','soft_delete_item' THEN
  item:=(p->>'item_id')::uuid;
  IF NOT EXISTS(SELECT 1 FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=item AND coalesce(x.source_state,'')<>'deleted') THEN RAISE EXCEPTION 'invalid item' USING ERRCODE='22023'; END IF;
  IF op='rename_item' THEN UPDATE os_v1.items x SET name=btrim(p->>'name') WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=item;id:=item;
  ELSIF op='move_item' THEN
   IF EXISTS(SELECT 1 FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND ((x.id=item AND x.parent_id IS NOT NULL) OR x.parent_id=item)) THEN RAISE EXCEPTION 'move requires item without hierarchy' USING ERRCODE='22023'; END IF;
   UPDATE os_v1.items x SET group_id=(p->>'group_id')::uuid WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=item;id:=item;
  ELSIF op='soft_delete_item' THEN
   IF EXISTS(SELECT 1 FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.parent_id=item AND coalesce(x.source_state,'')<>'deleted') THEN RAISE EXCEPTION 'item has active subitems' USING ERRCODE='22023'; END IF;
   UPDATE os_v1.items x SET source_state='deleted' WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=item;id:=item;
  ELSIF op='post_update' THEN
   IF length(btrim(coalesce(p->>'body',''))) NOT BETWEEN 1 AND 10000 THEN RAISE EXCEPTION 'invalid update' USING ERRCODE='22023'; END IF;
   INSERT INTO os_v1.updates(workspace_id,dataset_id,board_id,item_id,parent_id,body,source_author,source_created_at) VALUES(w,d,b,item,(p->>'parent_id')::uuid,p->>'body',actor,statement_timestamp()) RETURNING os_v1.updates.id INTO id;
  ELSE
   col:=(p->>'column_id')::uuid;value:=p->'value';
   SELECT x.kind INTO kind FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=col;
   IF NOT FOUND OR value IS NULL THEN RAISE EXCEPTION 'invalid column' USING ERRCODE='22023'; END IF;
   IF value<>'null'::jsonb THEN
    IF kind='number' AND jsonb_typeof(value)<>'number' OR kind='checkbox' AND jsonb_typeof(value)<>'boolean' OR kind IN ('text','date','status','person','link') AND (jsonb_typeof(value)<>'string' OR length(value#>>'{}')>4000) OR kind NOT IN ('text','number','date','checkbox','status','person','link') THEN RAISE EXCEPTION 'invalid typed value' USING ERRCODE='22023'; END IF;
    IF kind='date' AND (value#>>'{}')<>'' THEN IF (value#>>'{}')!~'^\d{4}-\d{2}-\d{2}$' THEN RAISE EXCEPTION 'invalid date' USING ERRCODE='22023'; END IF;PERFORM (value#>>'{}')::date;END IF;
    IF kind='link' AND (value#>>'{}')<>'' AND (value#>>'{}')!~'^https?://[^[:space:]]+$' THEN RAISE EXCEPTION 'invalid link' USING ERRCODE='22023'; END IF;
    IF kind='status' AND (value#>>'{}') NOT IN ('','Not started','Working on it','Stuck','Done') THEN RAISE EXCEPTION 'invalid status' USING ERRCODE='22023'; END IF;
   END IF;
   INSERT INTO os_v1.cell_values(workspace_id,dataset_id,board_id,item_id,column_id,typed_value) VALUES(w,d,b,item,col,value)
   ON CONFLICT(workspace_id,dataset_id,board_id,item_id,column_id) DO UPDATE SET typed_value=excluded.typed_value;
   id:=item;
  END IF;
 ELSE RAISE EXCEPTION 'unknown operation' USING ERRCODE='22023';
 END CASE;
 RETURN jsonb_build_object('id',id);
END $$;
ALTER FUNCTION os_v1.board_request(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
COMMIT;
