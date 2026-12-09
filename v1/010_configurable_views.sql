-- OS-03.2B/03.3A: configurable status and dropdown, personal saved views.
BEGIN;
CREATE TABLE os_v1.saved_views(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,principal_id text NOT NULL,id uuid NOT NULL DEFAULT gen_random_uuid(),
 name text NOT NULL CHECK(length(btrim(name)) BETWEEN 1 AND 100),kind text NOT NULL CHECK(kind IN ('Table','Kanban','Timeline','Calendar','Cards','Chart')),
 settings jsonb NOT NULL,archived_at timestamptz,
 PRIMARY KEY(workspace_id,dataset_id,board_id,principal_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id) REFERENCES os_v1.boards(workspace_id,dataset_id,id),
 FOREIGN KEY(workspace_id,principal_id) REFERENCES os_v1.memberships(workspace_id,principal_id)
);
ALTER TABLE os_v1.saved_views ENABLE ROW LEVEL SECURITY;
ALTER TABLE os_v1.saved_views FORCE ROW LEVEL SECURITY;
REVOKE ALL ON os_v1.saved_views FROM PUBLIC;
GRANT SELECT,INSERT,UPDATE ON os_v1.saved_views TO os_v1_executor;
CREATE POLICY executor_views ON os_v1.saved_views TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=saved_views.workspace_id AND d.id=saved_views.dataset_id AND d.kind='active')) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=saved_views.workspace_id AND d.id=saved_views.dataset_id AND d.kind='active'));
CREATE FUNCTION os_v1.board_request_v6(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE snap jsonb;actor text;cid uuid;iid uuid;vid uuid;ctype text;name_text text;mode_text text;cfg jsonb;labels jsonb;entry jsonb;val jsonb;str text;ids jsonb;out jsonb;
BEGIN
 IF op NOT IN ('read','create_column','set_cell','bulk_set_cell','configure_labels','save_view','archive_view') THEN RETURN os_v1.board_request_v5(token_digest,w,d,b,op,p);END IF;
 IF b IS NULL OR p IS NULL OR jsonb_typeof(p)<>'object' OR octet_length(p::text)>32768 THEN RAISE EXCEPTION 'invalid payload' USING ERRCODE='22023';END IF;
 IF op='create_column' AND p->>'kind' IS DISTINCT FROM 'dropdown' THEN RETURN os_v1.board_request_v5(token_digest,w,d,b,op,p);END IF;
 snap:=os_v1.board_request_v5(token_digest,w,d,b,'read','{}');
 SELECT t.principal_id INTO actor FROM os_v1.access_tokens t JOIN os_v1.memberships m ON m.workspace_id=t.workspace_id AND m.principal_id=t.principal_id WHERE t.digest=token_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op='read' THEN
  RETURN snap||jsonb_build_object('saved_views',coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.id,'name',x.name,'kind',x.kind,'settings',x.settings) ORDER BY x.name,x.id) FROM os_v1.saved_views x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.principal_id=actor AND x.archived_at IS NULL),'[]'));
 END IF;
 PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d FOR UPDATE;
 snap:=os_v1.board_request_v5(token_digest,w,d,b,'read','{}');
 -- Personal views may be saved by viewers; no board data or shared configuration changes.
 IF op='save_view' THEN
  name_text:=btrim(coalesce(p->>'name',''));mode_text:=p->>'kind';cfg:=p->'settings';vid:=(p->>'view_id')::uuid;
  IF length(name_text) NOT BETWEEN 1 AND 100 OR mode_text IS NULL OR mode_text NOT IN ('Table','Kanban','Timeline','Calendar','Cards','Chart') OR jsonb_typeof(cfg) IS DISTINCT FROM 'object' OR EXISTS(SELECT 1 FROM jsonb_object_keys(cfg) k WHERE k NOT IN ('query','filter','sort','hidden')) THEN RAISE EXCEPTION 'invalid view' USING ERRCODE='22023';END IF;
  IF jsonb_typeof(cfg->'query') IS DISTINCT FROM 'string' OR length(cfg->>'query')>120 OR jsonb_typeof(cfg->'filter') IS DISTINCT FROM 'string' OR length(cfg->>'filter')>80 OR coalesce(cfg->>'sort','') NOT IN ('Position','Name','Due date') OR jsonb_typeof(cfg->'hidden') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid view settings' USING ERRCODE='22023';END IF;
  IF jsonb_array_length(cfg->'hidden')>100 OR EXISTS(SELECT 1 FROM jsonb_array_elements_text(cfg->'hidden') j WHERE NOT EXISTS(SELECT 1 FROM os_v1.columns c WHERE c.workspace_id=w AND c.dataset_id=d AND c.board_id=b AND c.id::text=j.value)) THEN RAISE EXCEPTION 'invalid hidden columns' USING ERRCODE='22023';END IF;
  IF vid IS NULL THEN
   IF (SELECT count(*) FROM os_v1.saved_views x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.principal_id=actor)>=50 THEN RAISE EXCEPTION 'saved view limit' USING ERRCODE='22023';END IF;
   INSERT INTO os_v1.saved_views(workspace_id,dataset_id,board_id,principal_id,name,kind,settings) VALUES(w,d,b,actor,name_text,mode_text,cfg) RETURNING id INTO vid;
  ELSE
   UPDATE os_v1.saved_views x SET name=name_text,kind=mode_text,settings=cfg WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.principal_id=actor AND x.id=vid AND x.archived_at IS NULL;
   IF NOT FOUND THEN RAISE EXCEPTION 'invalid view' USING ERRCODE='22023';END IF;
  END IF;
  RETURN jsonb_build_object('id',vid);
 END IF;
 IF op='archive_view' THEN
  vid:=(p->>'view_id')::uuid;
  UPDATE os_v1.saved_views x SET archived_at=statement_timestamp() WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.principal_id=actor AND x.id=vid AND x.archived_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'invalid view' USING ERRCODE='22023';END IF;RETURN jsonb_build_object('id',vid);
 END IF;
 IF snap->>'editable' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op='create_column' THEN
  name_text:=btrim(coalesce(p->>'name',''));
  IF length(name_text) NOT BETWEEN 1 AND 180 THEN RAISE EXCEPTION 'invalid name' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind,position,config)
   VALUES(w,d,b,name_text,'dropdown',(SELECT coalesce(max(x.position),-1)+1 FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b),'{"labels":[{"name":"Option 1","color":"#64748b"},{"name":"Option 2","color":"#2563eb"}]}') RETURNING id INTO cid;
  RETURN jsonb_build_object('id',cid);
 END IF;
 cid:=(p->>'column_id')::uuid;
 SELECT x.kind,x.config INTO ctype,cfg FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=cid;
 IF NOT FOUND THEN RAISE EXCEPTION 'invalid column' USING ERRCODE='22023';END IF;
 IF op='configure_labels' THEN
  labels:=p->'labels';
  IF ctype NOT IN ('status','dropdown') OR jsonb_typeof(labels) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid labels' USING ERRCODE='22023';END IF;
  IF jsonb_array_length(labels) NOT BETWEEN 1 AND 40 THEN RAISE EXCEPTION 'label limit' USING ERRCODE='22023';END IF;
  FOR entry IN SELECT * FROM jsonb_array_elements(labels) LOOP
   IF jsonb_typeof(entry)<>'object' OR jsonb_typeof(entry->'name') IS DISTINCT FROM 'string' OR length(btrim(entry->>'name')) NOT BETWEEN 1 AND 80 OR entry->>'name'<>btrim(entry->>'name') OR entry->>'name' ~ '[[:cntrl:]]' OR coalesce(entry->>'color','') !~ '^#[0-9a-fA-F]{6}$' OR EXISTS(SELECT 1 FROM jsonb_object_keys(entry) k WHERE k NOT IN ('name','color')) THEN RAISE EXCEPTION 'invalid label' USING ERRCODE='22023';END IF;
  END LOOP;
  IF (SELECT count(DISTINCT j.value->>'name') FROM jsonb_array_elements(labels) j)<>jsonb_array_length(labels) THEN RAISE EXCEPTION 'duplicate labels' USING ERRCODE='22023';END IF;
  -- Keep canonical status names for legacy reporting and existing clients.
  IF ctype='status' AND EXISTS(SELECT 1 FROM unnest(ARRAY['Not started','Working on it','Stuck','Done']) q(name) WHERE NOT EXISTS(SELECT 1 FROM jsonb_array_elements(labels) j WHERE j.value->>'name'=q.name)) THEN RAISE EXCEPTION 'canonical labels required' USING ERRCODE='22023';END IF;
  IF EXISTS(SELECT 1 FROM os_v1.cell_values x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.column_id=cid AND x.typed_value IS NOT NULL AND x.typed_value<>'null'::jsonb AND x.typed_value#>>'{}'<>'' AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(labels) j WHERE j.value->>'name'=x.typed_value#>>'{}')) THEN RAISE EXCEPTION 'label in use' USING ERRCODE='22023';END IF;
  UPDATE os_v1.columns x SET config=x.config||jsonb_build_object('labels',labels) WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=cid;
  RETURN jsonb_build_object('id',cid);
 END IF;
 IF ctype NOT IN ('status','dropdown') THEN RETURN os_v1.board_request_v5(token_digest,w,d,b,op,p);END IF;
 labels:=cfg->'labels';
 IF labels IS NULL AND ctype='status' THEN labels:='[{"name":"Not started"},{"name":"Working on it"},{"name":"Stuck"},{"name":"Done"}]';END IF;
 val:=p->'value';
 IF val IS NULL OR (val<>'null'::jsonb AND (jsonb_typeof(val)<>'string' OR (val#>>'{}'<>'' AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(labels) j WHERE j.value->>'name'=val#>>'{}')))) THEN RAISE EXCEPTION 'invalid label value' USING ERRCODE='22023';END IF;
 IF op='bulk_set_cell' THEN ids:=p->'item_ids';ELSE ids:=jsonb_build_array(p->>'item_id');END IF;
 IF jsonb_typeof(ids) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid selection' USING ERRCODE='22023';END IF;
 IF jsonb_array_length(ids) NOT BETWEEN 1 AND 100 OR (SELECT count(DISTINCT j.value) FROM jsonb_array_elements_text(ids) j)<>jsonb_array_length(ids) THEN RAISE EXCEPTION 'invalid selection' USING ERRCODE='22023';END IF;
 FOR entry IN SELECT * FROM jsonb_array_elements(ids) LOOP
  iid:=(entry#>>'{}')::uuid;
  IF NOT EXISTS(SELECT 1 FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=iid AND coalesce(x.source_state,'')<>'deleted') THEN RAISE EXCEPTION 'invalid item' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.cell_values(workspace_id,dataset_id,board_id,item_id,column_id,typed_value) VALUES(w,d,b,iid,cid,val)
  ON CONFLICT(workspace_id,dataset_id,board_id,item_id,column_id) DO UPDATE SET typed_value=excluded.typed_value;
 END LOOP;
 RETURN jsonb_build_object('id',iid,'updated',jsonb_array_length(ids));
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v6(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v6(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v6(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
COMMIT;
