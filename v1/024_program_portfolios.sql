-- Owner-controlled workspace portfolios and programs, referencing existing project boards.
BEGIN;
CREATE TABLE os_v1.portfolios(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,id uuid NOT NULL DEFAULT gen_random_uuid(),name text NOT NULL CHECK(length(btrim(name)) BETWEEN 1 AND 120),
 revision int NOT NULL DEFAULT 1 CHECK(revision>0),archived_at timestamptz,
 PRIMARY KEY(workspace_id,dataset_id,id),FOREIGN KEY(workspace_id,dataset_id) REFERENCES os_v1.datasets(workspace_id,id)
);
CREATE TABLE os_v1.programs(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,id uuid NOT NULL DEFAULT gen_random_uuid(),portfolio_id uuid NOT NULL,
 name text NOT NULL CHECK(length(btrim(name)) BETWEEN 1 AND 120),objective text NOT NULL CHECK(length(objective)<=2000),
 priority text NOT NULL CHECK(priority IN ('P0','P1','P2','P3')),revision int NOT NULL DEFAULT 1 CHECK(revision>0),archived_at timestamptz,
 PRIMARY KEY(workspace_id,dataset_id,id),FOREIGN KEY(workspace_id,dataset_id,portfolio_id) REFERENCES os_v1.portfolios(workspace_id,dataset_id,id)
);
CREATE TABLE os_v1.program_projects(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,program_id uuid NOT NULL,board_id uuid NOT NULL,
 PRIMARY KEY(workspace_id,dataset_id,board_id),
 FOREIGN KEY(workspace_id,dataset_id,program_id) REFERENCES os_v1.programs(workspace_id,dataset_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id) REFERENCES os_v1.boards(workspace_id,dataset_id,id)
);
CREATE TABLE os_v1.program_reviews(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,program_id uuid NOT NULL,id uuid NOT NULL DEFAULT gen_random_uuid(),
 week_ending date NOT NULL CHECK(extract(isodow FROM week_ending)=7),health text NOT NULL CHECK(health IN ('on_track','at_risk','off_track','not_assessed')),
 summary text NOT NULL CHECK(length(btrim(summary)) BETWEEN 1 AND 3000),slippage text NOT NULL CHECK(length(btrim(slippage)) BETWEEN 1 AND 3000),
 commitments text NOT NULL CHECK(length(btrim(commitments)) BETWEEN 1 AND 3000),recorded_by text NOT NULL,recorded_at timestamptz NOT NULL DEFAULT statement_timestamp(),
 PRIMARY KEY(workspace_id,dataset_id,program_id,id),FOREIGN KEY(workspace_id,dataset_id,program_id) REFERENCES os_v1.programs(workspace_id,dataset_id,id)
);
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['portfolios','programs','program_projects','program_reviews'] LOOP
 EXECUTE format('ALTER TABLE os_v1.%I ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE os_v1.%I FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('REVOKE ALL ON os_v1.%I FROM PUBLIC',t);
 EXECUTE format('GRANT SELECT,INSERT ON os_v1.%I TO os_v1_executor',t);
 EXECUTE format('CREATE POLICY executor_active ON os_v1.%I TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=%I.workspace_id AND d.id=%I.dataset_id AND d.kind=''active'')) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=%I.workspace_id AND d.id=%I.dataset_id AND d.kind=''active''))',t,t,t,t,t);
 EXECUTE format('CREATE TRIGGER active_dataset_guard BEFORE INSERT OR UPDATE OR DELETE ON os_v1.%I FOR EACH ROW EXECUTE FUNCTION os_v1.guard_dataset_rows()',t);
 END LOOP;
END $$;
GRANT UPDATE ON os_v1.portfolios,os_v1.programs TO os_v1_executor;
GRANT DELETE ON os_v1.program_projects TO os_v1_executor;
CREATE FUNCTION os_v1.board_request_v17(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE ctx jsonb;allowed jsonb;actor text;pid uuid;pf uuid;title text;objective_text text;priority_text text;ids jsonb;out_json jsonb;rev int;week_date date;health_text text;
BEGIN
 IF op NOT IN ('program_list','portfolio_save','portfolio_archive','program_save','program_archive','program_review_add') THEN RETURN os_v1.board_request_v16(token_digest,w,d,b,op,p);END IF;
 IF b IS NOT NULL OR p IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>24000 THEN RAISE EXCEPTION 'invalid program request' USING ERRCODE='22023';END IF;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 IF ctx->>'role' IS DISTINCT FROM 'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op<>'program_list' THEN
  PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d AND x.kind='active' FOR UPDATE;
  IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
  ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
  IF ctx->>'role' IS DISTINCT FROM 'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 END IF;
 SELECT t.principal_id INTO actor FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 allowed:=os_v1.board_request(token_digest,w,d,NULL,'list','{}');
 IF op='program_list' THEN
  WITH project_stats AS (
   SELECT j.program_id,j.board_id,br.name,(coalesce(br.source_state,'')='deleted') AS archived,
    count(i.id)::int total,count(i.id) FILTER(WHERE cv.typed_value='"Done"'::jsonb)::int done,count(i.id) FILTER(WHERE cv.typed_value='"Stuck"'::jsonb)::int blocked
   FROM os_v1.program_projects j JOIN os_v1.boards br ON (br.workspace_id,br.dataset_id,br.id)=(j.workspace_id,j.dataset_id,j.board_id)
   LEFT JOIN os_v1.items i ON (i.workspace_id,i.dataset_id,i.board_id)=(j.workspace_id,j.dataset_id,j.board_id) AND coalesce(i.source_state,'')<>'deleted' AND coalesce(br.source_state,'')<>'deleted'
   LEFT JOIN LATERAL (SELECT c.id FROM os_v1.columns c WHERE c.workspace_id=w AND c.dataset_id=d AND c.board_id=br.id AND c.kind='status' ORDER BY (lower(c.name)='status') DESC,c.position,c.id LIMIT 1) c ON true
   LEFT JOIN os_v1.cell_values cv ON (cv.workspace_id,cv.dataset_id,cv.board_id,cv.item_id,cv.column_id)=(w,d,br.id,i.id,c.id)
   WHERE j.workspace_id=w AND j.dataset_id=d GROUP BY j.program_id,j.board_id,br.name,br.source_state
  ), program_data AS (
   SELECT x.id,x.portfolio_id,x.name,x.objective,x.priority,x.revision,
    coalesce((SELECT jsonb_agg(to_jsonb(s) ORDER BY s.name,s.board_id) FROM project_stats s WHERE s.program_id=x.id),'[]') projects,
    coalesce((SELECT sum(s.total) FROM project_stats s WHERE s.program_id=x.id),0) total,
    coalesce((SELECT sum(s.done) FROM project_stats s WHERE s.program_id=x.id),0) done,
    coalesce((SELECT sum(s.blocked) FROM project_stats s WHERE s.program_id=x.id),0) blocked,
    coalesce((SELECT jsonb_agg(to_jsonb(z) ORDER BY z.week_ending DESC,z.recorded_at DESC,z.id) FROM (SELECT r.id,r.week_ending,r.health,r.summary,r.slippage,r.commitments,r.recorded_by,r.recorded_at FROM os_v1.program_reviews r WHERE r.workspace_id=w AND r.dataset_id=d AND r.program_id=x.id ORDER BY r.week_ending DESC,r.recorded_at DESC,r.id LIMIT 26) z),'[]') reviews
   FROM os_v1.programs x WHERE x.workspace_id=w AND x.dataset_id=d AND x.archived_at IS NULL
  )
  SELECT jsonb_build_object('portfolios',coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.id,'name',x.name,'revision',x.revision) ORDER BY x.name,x.id) FROM os_v1.portfolios x WHERE x.workspace_id=w AND x.dataset_id=d AND x.archived_at IS NULL),'[]'),'programs',coalesce((SELECT jsonb_agg(to_jsonb(x) ORDER BY x.priority,x.name,x.id) FROM program_data x),'[]'),'available_boards',allowed) INTO out_json;
  RETURN out_json;
 END IF;
 IF op='portfolio_save' THEN
  title:=btrim(coalesce(p->>'name',''));pf:=(p->>'id')::uuid;
  IF length(title) NOT BETWEEN 1 AND 120 OR title~'[[:cntrl:]]' THEN RAISE EXCEPTION 'invalid name' USING ERRCODE='22023';END IF;
  IF EXISTS(SELECT 1 FROM os_v1.portfolios x WHERE x.workspace_id=w AND x.dataset_id=d AND x.archived_at IS NULL AND lower(x.name)=lower(title) AND x.id IS DISTINCT FROM pf) THEN RAISE EXCEPTION 'duplicate portfolio' USING ERRCODE='22023';END IF;
  IF pf IS NULL THEN
   IF (SELECT count(*) FROM os_v1.portfolios x WHERE x.workspace_id=w AND x.dataset_id=d)>=50 THEN RAISE EXCEPTION 'portfolio limit' USING ERRCODE='22023';END IF;
   INSERT INTO os_v1.portfolios(workspace_id,dataset_id,name) VALUES(w,d,title) RETURNING id,revision INTO pf,rev;
  ELSE
   UPDATE os_v1.portfolios x SET name=title,revision=x.revision+1 WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=pf AND x.archived_at IS NULL AND x.revision=(p->>'revision')::int RETURNING x.revision INTO rev;
   IF NOT FOUND THEN RAISE EXCEPTION 'stale portfolio' USING ERRCODE='22023';END IF;
  END IF;
  RETURN jsonb_build_object('id',pf,'revision',rev);
 END IF;
 IF op='portfolio_archive' THEN
  pf:=(p->>'id')::uuid;
  IF EXISTS(SELECT 1 FROM os_v1.programs x WHERE x.workspace_id=w AND x.dataset_id=d AND x.portfolio_id=pf AND x.archived_at IS NULL) THEN RAISE EXCEPTION 'archive or move programs first' USING ERRCODE='22023';END IF;
  UPDATE os_v1.portfolios x SET archived_at=statement_timestamp(),revision=x.revision+1 WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=pf AND x.archived_at IS NULL AND x.revision=(p->>'revision')::int;
  IF NOT FOUND THEN RAISE EXCEPTION 'stale portfolio' USING ERRCODE='22023';END IF;
  RETURN jsonb_build_object('id',pf);
 END IF;
 pid:=(p->>'id')::uuid;
 IF op='program_save' THEN
  pf:=(p->>'portfolio_id')::uuid;title:=btrim(coalesce(p->>'name',''));objective_text:=coalesce(p->>'objective','');priority_text:=p->>'priority';ids:=p->'board_ids';
  IF NOT EXISTS(SELECT 1 FROM os_v1.portfolios x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=pf AND x.archived_at IS NULL) OR length(title) NOT BETWEEN 1 AND 120 OR title~'[[:cntrl:]]' OR length(objective_text)>2000 OR priority_text IS NULL OR priority_text NOT IN ('P0','P1','P2','P3') OR jsonb_typeof(ids) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid program' USING ERRCODE='22023';END IF;
  IF jsonb_array_length(ids)>50 OR jsonb_array_length(ids)<>(SELECT count(DISTINCT z.value) FROM jsonb_array_elements_text(ids) z) OR EXISTS(SELECT 1 FROM jsonb_array_elements_text(ids) z WHERE NOT EXISTS(SELECT 1 FROM jsonb_array_elements(allowed) a WHERE a->>'id'=z.value)) THEN RAISE EXCEPTION 'invalid project boards' USING ERRCODE='22023';END IF;
  IF EXISTS(SELECT 1 FROM os_v1.program_projects j WHERE j.workspace_id=w AND j.dataset_id=d AND j.program_id IS DISTINCT FROM pid AND j.board_id::text IN (SELECT jsonb_array_elements_text(ids))) THEN RAISE EXCEPTION 'project already assigned' USING ERRCODE='22023';END IF;
  IF EXISTS(SELECT 1 FROM os_v1.programs x WHERE x.workspace_id=w AND x.dataset_id=d AND x.portfolio_id=pf AND x.archived_at IS NULL AND lower(x.name)=lower(title) AND x.id IS DISTINCT FROM pid) THEN RAISE EXCEPTION 'duplicate program' USING ERRCODE='22023';END IF;
  IF pid IS NULL THEN
   IF (SELECT count(*) FROM os_v1.programs x WHERE x.workspace_id=w AND x.dataset_id=d)>=100 THEN RAISE EXCEPTION 'program limit' USING ERRCODE='22023';END IF;
   INSERT INTO os_v1.programs(workspace_id,dataset_id,portfolio_id,name,objective,priority) VALUES(w,d,pf,title,objective_text,priority_text) RETURNING id,revision INTO pid,rev;
  ELSE
   UPDATE os_v1.programs x SET portfolio_id=pf,name=title,objective=objective_text,priority=priority_text,revision=x.revision+1 WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=pid AND x.archived_at IS NULL AND x.revision=(p->>'revision')::int RETURNING x.revision INTO rev;
   IF NOT FOUND THEN RAISE EXCEPTION 'stale program' USING ERRCODE='22023';END IF;
  END IF;
  DELETE FROM os_v1.program_projects j WHERE j.workspace_id=w AND j.dataset_id=d AND j.program_id=pid AND j.board_id::text NOT IN(SELECT jsonb_array_elements_text(ids));
  INSERT INTO os_v1.program_projects(workspace_id,dataset_id,program_id,board_id) SELECT w,d,pid,z.value::uuid FROM jsonb_array_elements_text(ids) z ON CONFLICT DO NOTHING;
  RETURN jsonb_build_object('id',pid,'revision',rev);
 END IF;
 IF op='program_archive' THEN
  UPDATE os_v1.programs x SET archived_at=statement_timestamp(),revision=x.revision+1 WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=pid AND x.archived_at IS NULL AND x.revision=(p->>'revision')::int;
  IF NOT FOUND THEN RAISE EXCEPTION 'stale program' USING ERRCODE='22023';END IF;
  DELETE FROM os_v1.program_projects j WHERE j.workspace_id=w AND j.dataset_id=d AND j.program_id=pid;
  RETURN jsonb_build_object('id',pid);
 END IF;
 IF NOT EXISTS(SELECT 1 FROM os_v1.programs x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=pid AND x.archived_at IS NULL) THEN RAISE EXCEPTION 'program unavailable' USING ERRCODE='22023';END IF;
 week_date:=(p->>'week_ending')::date;health_text:=p->>'health';
 IF week_date IS NULL OR extract(isodow FROM week_date)<>7 OR health_text IS NULL OR health_text NOT IN ('on_track','at_risk','off_track','not_assessed')
 OR length(btrim(coalesce(p->>'summary',''))) NOT BETWEEN 1 AND 3000 OR length(btrim(coalesce(p->>'slippage',''))) NOT BETWEEN 1 AND 3000 OR length(btrim(coalesce(p->>'commitments',''))) NOT BETWEEN 1 AND 3000 THEN RAISE EXCEPTION 'invalid weekly review' USING ERRCODE='22023';END IF;
 IF (SELECT count(*) FROM os_v1.program_reviews x WHERE x.workspace_id=w AND x.dataset_id=d AND x.program_id=pid)>=520 THEN RAISE EXCEPTION 'review limit' USING ERRCODE='22023';END IF;
 INSERT INTO os_v1.program_reviews(workspace_id,dataset_id,program_id,week_ending,health,summary,slippage,commitments,recorded_by)
 VALUES(w,d,pid,week_date,health_text,btrim(p->>'summary'),btrim(p->>'slippage'),btrim(p->>'commitments'),actor) RETURNING id INTO pf;
 RETURN jsonb_build_object('id',pf);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v17(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v17(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v17(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
CREATE FUNCTION os_v1.organization_request_v5(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb,cookie_mode boolean,configured_home uuid,configured_dataset uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE scope_key text;home_w uuid;
BEGIN
 IF op NOT IN ('program_list','portfolio_save','portfolio_archive','program_save','program_archive','program_review_add') THEN RETURN os_v1.organization_request_v4(token_digest,w,d,b,op,p,cookie_mode,configured_home,configured_dataset);END IF;
 PERFORM os_v1.organization_request_v4(token_digest,w,d,NULL,'context','{}',cookie_mode,configured_home,configured_dataset);
 SELECT t.workspace_id INTO home_w FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF home_w=w THEN scope_key:=token_digest;ELSE
  SELECT s.scope_digest INTO scope_key FROM os_v1.workspace_session_scopes s WHERE s.home_digest=token_digest AND s.workspace_id=w;
  IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 END IF;
 RETURN os_v1.board_request_v17(scope_key,w,d,b,op,p);
END $$;
ALTER FUNCTION os_v1.organization_request_v5(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.organization_request_v5(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.organization_request_v5(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) TO os_v1_api;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
COMMIT;
