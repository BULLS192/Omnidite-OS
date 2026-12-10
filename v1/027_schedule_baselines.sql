-- Immutable board schedule baselines, captured server-side from saved plan cells.
BEGIN;
CREATE TABLE os_v1.schedule_baselines(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,id uuid NOT NULL DEFAULT gen_random_uuid(),
 name text NOT NULL CHECK(length(btrim(name)) BETWEEN 1 AND 120),reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 2000),
 captured_by text NOT NULL,captured_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 rows jsonb NOT NULL CHECK(jsonb_typeof(rows)='array' AND jsonb_array_length(rows)<=1000),
 PRIMARY KEY(workspace_id,dataset_id,board_id,id),FOREIGN KEY(workspace_id,dataset_id,board_id) REFERENCES os_v1.boards(workspace_id,dataset_id,id)
);
ALTER TABLE os_v1.schedule_baselines ENABLE ROW LEVEL SECURITY;
ALTER TABLE os_v1.schedule_baselines FORCE ROW LEVEL SECURITY;
REVOKE ALL ON os_v1.schedule_baselines FROM PUBLIC;
GRANT SELECT,INSERT ON os_v1.schedule_baselines TO os_v1_executor;
CREATE POLICY executor_active ON os_v1.schedule_baselines TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=schedule_baselines.workspace_id AND d.id=schedule_baselines.dataset_id AND d.kind='active')) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=schedule_baselines.workspace_id AND d.id=schedule_baselines.dataset_id AND d.kind='active'));
CREATE TRIGGER active_dataset_guard BEFORE INSERT OR UPDATE OR DELETE ON os_v1.schedule_baselines FOR EACH ROW EXECUTE FUNCTION os_v1.guard_dataset_rows();
CREATE FUNCTION os_v1.board_request_v20(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE snap jsonb;ctx jsonb;actor text;baseline_id uuid;title text;why text;rows_data jsonb;out_json jsonb;timeline_id uuid;due_id uuid;start_id uuid;
BEGIN
 IF op NOT IN ('baseline_list','baseline_read','baseline_capture') THEN RETURN os_v1.board_request_v19(token_digest,w,d,b,op,p);END IF;
 IF b IS NULL OR p IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>12000 THEN RAISE EXCEPTION 'invalid baseline request' USING ERRCODE='22023';END IF;
 IF op='baseline_capture' THEN
  PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d AND x.kind='active' FOR UPDATE;
 END IF;
 snap:=os_v1.board_request(token_digest,w,d,b,'read','{}');
 IF op='baseline_list' THEN
  SELECT coalesce(jsonb_agg(jsonb_build_object('id',x.id,'name',x.name,'reason',x.reason,'captured_at',x.captured_at,'captured_by',x.captured_by,'item_count',jsonb_array_length(x.rows)) ORDER BY x.captured_at DESC,x.id),'[]') INTO out_json FROM os_v1.schedule_baselines x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b;
  RETURN out_json;
 END IF;
 IF op='baseline_read' THEN
  SELECT to_jsonb(x)-'workspace_id'-'dataset_id'-'board_id' INTO out_json FROM os_v1.schedule_baselines x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=(p->>'id')::uuid;
  IF NOT FOUND THEN RAISE EXCEPTION 'baseline unavailable' USING ERRCODE='22023';END IF;RETURN out_json;
 END IF;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 IF ctx->>'role' IS DISTINCT FROM 'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 SELECT t.principal_id INTO actor FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 title:=btrim(coalesce(p->>'name',''));why:=btrim(coalesce(p->>'reason',''));
 IF length(title) NOT BETWEEN 1 AND 120 OR length(why) NOT BETWEEN 1 AND 2000 OR title~'[[:cntrl:]]' OR EXISTS(SELECT 1 FROM jsonb_object_keys(p) k WHERE k NOT IN ('name','reason')) THEN RAISE EXCEPTION 'invalid baseline name or reason' USING ERRCODE='22023';END IF;
 IF jsonb_array_length(snap->'items')>1000 OR (SELECT count(*) FROM os_v1.schedule_baselines x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b)>=20 THEN RAISE EXCEPTION 'baseline limit (1000 items, 20 versions)' USING ERRCODE='22023';END IF;
 SELECT c.id INTO timeline_id FROM os_v1.columns c WHERE c.workspace_id=w AND c.dataset_id=d AND c.board_id=b AND c.kind='timeline' AND lower(c.name) NOT LIKE '%baseline%' ORDER BY (lower(c.name) IN ('planned timeline','timeline')) DESC,c.position,c.id LIMIT 1;
 SELECT c.id INTO due_id FROM os_v1.columns c WHERE c.workspace_id=w AND c.dataset_id=d AND c.board_id=b AND c.kind='date' ORDER BY (lower(c.name)='due date') DESC,c.position,c.id LIMIT 1;
 SELECT c.id INTO start_id FROM os_v1.columns c WHERE c.workspace_id=w AND c.dataset_id=d AND c.board_id=b AND c.kind='date' AND lower(c.name)='start date' ORDER BY c.position,c.id LIMIT 1;
 IF timeline_id IS NULL AND due_id IS NULL THEN RAISE EXCEPTION 'no schedule columns' USING ERRCODE='22023';END IF;
 WITH source AS (
  SELECT i.id,i.name,t.typed_value AS tl,f.typed_value#>>'{}' AS due,s.typed_value#>>'{}' AS start_date
  FROM os_v1.items i
  LEFT JOIN os_v1.cell_values t ON (t.workspace_id,t.dataset_id,t.board_id,t.item_id,t.column_id)=(w,d,b,i.id,timeline_id)
  LEFT JOIN os_v1.cell_values f ON (f.workspace_id,f.dataset_id,f.board_id,f.item_id,f.column_id)=(w,d,b,i.id,due_id)
  LEFT JOIN os_v1.cell_values s ON (s.workspace_id,s.dataset_id,s.board_id,s.item_id,s.column_id)=(w,d,b,i.id,start_id)
  WHERE i.workspace_id=w AND i.dataset_id=d AND i.board_id=b AND coalesce(i.source_state,'')<>'deleted'
 )
 SELECT coalesce(jsonb_agg(jsonb_build_object('id',q.id,'name',q.name,'range',CASE WHEN jsonb_typeof(q.tl)='object' AND q.tl->>'start'~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' AND q.tl->>'end'~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' AND q.tl->>'start'<=q.tl->>'end' THEN jsonb_build_object('start',q.tl->>'start','end',q.tl->>'end') WHEN q.due~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' THEN jsonb_build_object('start',CASE WHEN q.start_date~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' AND q.start_date<=q.due THEN q.start_date ELSE q.due END,'end',q.due) ELSE NULL END) ORDER BY q.id),'[]') INTO rows_data FROM source q;
 IF jsonb_array_length(rows_data)=0 OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(rows_data) x WHERE jsonb_typeof(x->'range')='object') THEN RAISE EXCEPTION 'no dated items to capture' USING ERRCODE='22023';END IF;
 INSERT INTO os_v1.schedule_baselines(workspace_id,dataset_id,board_id,name,reason,captured_by,rows) VALUES(w,d,b,title,why,actor,rows_data) RETURNING id INTO baseline_id;
 RETURN jsonb_build_object('id',baseline_id);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v20(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v20(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v20(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
CREATE FUNCTION os_v1.organization_request_v8(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb,cookie_mode boolean,configured_home uuid,configured_dataset uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE scope_key text;home_w uuid;
BEGIN
 IF op NOT IN ('baseline_list','baseline_read','baseline_capture') THEN RETURN os_v1.organization_request_v7(token_digest,w,d,b,op,p,cookie_mode,configured_home,configured_dataset);END IF;
 PERFORM os_v1.organization_request_v7(token_digest,w,d,NULL,'context','{}',cookie_mode,configured_home,configured_dataset);
 SELECT t.workspace_id INTO home_w FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF home_w=w THEN scope_key:=token_digest;ELSE
  SELECT s.scope_digest INTO scope_key FROM os_v1.workspace_session_scopes s WHERE s.home_digest=token_digest AND s.workspace_id=w;
  IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 END IF;
 RETURN os_v1.board_request_v20(scope_key,w,d,b,op,p);
END $$;
ALTER FUNCTION os_v1.organization_request_v8(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.organization_request_v8(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.organization_request_v8(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) TO os_v1_api;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
COMMIT;
