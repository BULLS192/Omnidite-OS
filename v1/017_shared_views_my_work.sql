-- Board-shared view configurations, and identity-aware workspace work lists.
BEGIN;
CREATE TABLE os_v1.shared_views(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,id uuid NOT NULL DEFAULT gen_random_uuid(),
 name text NOT NULL CHECK(length(btrim(name)) BETWEEN 1 AND 100),
 kind text NOT NULL CHECK(kind IN ('Table','Kanban','Timeline','Calendar','Cards','Chart','Gantt','Workload','Pivot')),
 settings jsonb NOT NULL,archived_at timestamptz,
 PRIMARY KEY(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id) REFERENCES os_v1.boards(workspace_id,dataset_id,id)
);
ALTER TABLE os_v1.shared_views ENABLE ROW LEVEL SECURITY;
ALTER TABLE os_v1.shared_views FORCE ROW LEVEL SECURITY;
REVOKE ALL ON os_v1.shared_views FROM PUBLIC;
GRANT SELECT,INSERT,UPDATE ON os_v1.shared_views TO os_v1_executor;
CREATE POLICY executor_active ON os_v1.shared_views TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=shared_views.workspace_id AND d.id=shared_views.dataset_id AND d.kind='active')) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=shared_views.workspace_id AND d.id=shared_views.dataset_id AND d.kind='active'));
CREATE TRIGGER active_dataset_guard BEFORE INSERT OR UPDATE OR DELETE ON os_v1.shared_views FOR EACH ROW EXECUTE FUNCTION os_v1.guard_dataset_rows();
CREATE FUNCTION os_v1.board_request_v12(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE snap jsonb;ctx jsonb;actor text;vid uuid;cfg jsonb;name_text text;mode_text text;result jsonb;
BEGIN
 IF op NOT IN ('read','work_items','shared_view_save','shared_view_archive') THEN RETURN os_v1.board_request_v11(token_digest,w,d,b,op,p);END IF;
 IF p IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>32768 THEN RAISE EXCEPTION 'invalid payload' USING ERRCODE='22023';END IF;
 IF op='work_items' THEN
  snap:=os_v1.board_request_v11(token_digest,w,d,b,op,p);
  SELECT t.principal_id INTO actor FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
  IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
  -- The original page already intersects board access. Add only the caller's assignment flag.
  SELECT coalesce(jsonb_agg(j.value||jsonb_build_object('assigned_to_me',EXISTS(
    SELECT 1 FROM os_v1.cell_values cv JOIN os_v1.columns c ON (c.workspace_id,c.dataset_id,c.board_id,c.id)=(cv.workspace_id,cv.dataset_id,cv.board_id,cv.column_id)
    WHERE cv.workspace_id=w AND cv.dataset_id=d AND cv.board_id::text=j.value->>'board_id' AND cv.item_id::text=j.value->>'id'
    AND ((c.kind='member' AND cv.typed_value#>>'{}'=actor) OR (c.kind='team' AND EXISTS(
      SELECT 1 FROM os_v1.team_members tm JOIN os_v1.teams t ON (t.workspace_id,t.id)=(tm.workspace_id,tm.team_id)
      WHERE tm.workspace_id=w AND tm.principal_id=actor AND t.id::text=cv.typed_value#>>'{}' AND t.archived_at IS NULL)))))
    ORDER BY j.ordinality),'[]') INTO result FROM jsonb_array_elements(snap->'items') WITH ORDINALITY j(value,ordinality);
  RETURN jsonb_set(snap,'{items}',result);
 END IF;
 IF b IS NULL THEN RAISE EXCEPTION 'invalid board' USING ERRCODE='22023';END IF;
 snap:=os_v1.board_request_v11(token_digest,w,d,b,'read','{}');
 IF op='read' THEN
  RETURN snap||jsonb_build_object('shared_views',coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.id,'name',x.name,'kind',x.kind,'settings',x.settings) ORDER BY x.name,x.id) FROM os_v1.shared_views x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.archived_at IS NULL),'[]'));
 END IF;
 PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d FOR UPDATE;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 IF ctx->>'role' IS DISTINCT FROM 'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 PERFORM os_v1.board_request(token_digest,w,d,b,'read','{}');
 vid:=(p->>'view_id')::uuid;
 IF op='shared_view_archive' THEN
  UPDATE os_v1.shared_views x SET archived_at=statement_timestamp() WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=vid AND x.archived_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'invalid shared view' USING ERRCODE='22023';END IF;
  RETURN jsonb_build_object('id',vid);
 END IF;
 name_text:=btrim(coalesce(p->>'name',''));mode_text:=p->>'kind';cfg:=p->'settings';
 IF length(name_text) NOT BETWEEN 1 AND 100 OR mode_text IS NULL OR mode_text NOT IN ('Table','Kanban','Timeline','Calendar','Cards','Chart','Gantt','Workload','Pivot') OR jsonb_typeof(cfg) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid shared view' USING ERRCODE='22023';END IF;
 IF EXISTS(SELECT 1 FROM jsonb_object_keys(cfg) k WHERE k NOT IN ('query','filter','sort','hidden','pivot_group','pivot_numeric','capacity_start','capacity_end','capacity_per_day')) OR jsonb_typeof(cfg->'query') IS DISTINCT FROM 'string' OR length(cfg->>'query')>120 OR jsonb_typeof(cfg->'filter') IS DISTINCT FROM 'string' OR length(cfg->>'filter')>80 OR coalesce(cfg->>'sort','') NOT IN ('Position','Name','Due date') OR jsonb_typeof(cfg->'hidden') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid shared settings' USING ERRCODE='22023';END IF;
 IF jsonb_array_length(cfg->'hidden')>100 OR EXISTS(SELECT 1 FROM jsonb_array_elements_text(cfg->'hidden') z WHERE NOT EXISTS(SELECT 1 FROM os_v1.columns c WHERE c.workspace_id=w AND c.dataset_id=d AND c.board_id=b AND c.id::text=z.value)) THEN RAISE EXCEPTION 'invalid hidden columns' USING ERRCODE='22023';END IF;
 IF cfg ? 'pivot_group' AND (mode_text<>'Pivot' OR jsonb_typeof(cfg->'pivot_group') IS DISTINCT FROM 'string' OR (cfg->>'pivot_group' NOT IN ('status','assignee','group') AND NOT EXISTS(SELECT 1 FROM os_v1.columns c WHERE c.workspace_id=w AND c.dataset_id=d AND c.board_id=b AND c.kind='dropdown' AND 'column:'||c.id::text=cfg->>'pivot_group'))) THEN RAISE EXCEPTION 'invalid pivot dimension' USING ERRCODE='22023';END IF;
 IF cfg ? 'pivot_numeric' AND (mode_text<>'Pivot' OR jsonb_typeof(cfg->'pivot_numeric') IS DISTINCT FROM 'string' OR (cfg->>'pivot_numeric'<>'' AND NOT EXISTS(SELECT 1 FROM os_v1.columns c WHERE c.workspace_id=w AND c.dataset_id=d AND c.board_id=b AND c.kind IN ('number','formula','rating') AND c.id::text=cfg->>'pivot_numeric'))) THEN RAISE EXCEPTION 'invalid pivot measure' USING ERRCODE='22023';END IF;
 IF cfg ?| ARRAY['capacity_start','capacity_end','capacity_per_day'] THEN
  IF mode_text<>'Workload' OR coalesce(cfg->>'capacity_start','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' OR coalesce(cfg->>'capacity_end','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' OR jsonb_typeof(cfg->'capacity_per_day') IS DISTINCT FROM 'number' OR coalesce(cfg->>'capacity_per_day','') !~ '^[0-9]{1,2}$' THEN RAISE EXCEPTION 'invalid capacity settings' USING ERRCODE='22023';END IF;
  IF (cfg->>'capacity_end')::date-(cfg->>'capacity_start')::date NOT BETWEEN 0 AND 365 OR (cfg->>'capacity_per_day')::int NOT BETWEEN 1 AND 20 THEN RAISE EXCEPTION 'invalid capacity range' USING ERRCODE='22023';END IF;
 END IF;
 IF vid IS NULL THEN
  IF (SELECT count(*) FROM os_v1.shared_views x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b)>=50 THEN RAISE EXCEPTION 'shared view limit' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.shared_views(workspace_id,dataset_id,board_id,name,kind,settings) VALUES(w,d,b,name_text,mode_text,cfg) RETURNING id INTO vid;
 ELSE
  UPDATE os_v1.shared_views x SET name=name_text,kind=mode_text,settings=cfg WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=vid AND x.archived_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'invalid shared view' USING ERRCODE='22023';END IF;
 END IF;
 RETURN jsonb_build_object('id',vid);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v12(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v12(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v12(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
COMMIT;
