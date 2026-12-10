-- Owner-scoped cross-project dependency planning and atomic reviewed forward shifts.
BEGIN;
CREATE TABLE os_v1.cross_project_dependencies(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,item_id uuid NOT NULL,
 predecessor_board_id uuid NOT NULL,predecessor_id uuid NOT NULL,
 PRIMARY KEY(workspace_id,dataset_id,board_id,item_id,predecessor_board_id,predecessor_id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,item_id) REFERENCES os_v1.items(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,predecessor_board_id,predecessor_id) REFERENCES os_v1.items(workspace_id,dataset_id,board_id,id),
 CHECK(board_id<>predecessor_board_id)
);
ALTER TABLE os_v1.cross_project_dependencies ENABLE ROW LEVEL SECURITY;
ALTER TABLE os_v1.cross_project_dependencies FORCE ROW LEVEL SECURITY;
REVOKE ALL ON os_v1.cross_project_dependencies FROM PUBLIC;
GRANT SELECT,INSERT,DELETE ON os_v1.cross_project_dependencies TO os_v1_executor;
CREATE POLICY executor_active ON os_v1.cross_project_dependencies TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=cross_project_dependencies.workspace_id AND d.id=cross_project_dependencies.dataset_id AND d.kind='active')) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=cross_project_dependencies.workspace_id AND d.id=cross_project_dependencies.dataset_id AND d.kind='active'));
CREATE TRIGGER active_dataset_guard BEFORE INSERT OR UPDATE OR DELETE ON os_v1.cross_project_dependencies FOR EACH ROW EXECUTE FUNCTION os_v1.guard_dataset_rows();
CREATE FUNCTION os_v1.workspace_edges(w uuid,d uuid)
RETURNS TABLE(board_id uuid,item_id uuid,predecessor_board_id uuid,predecessor_id uuid) LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT x.board_id,x.item_id,x.board_id,x.predecessor_id FROM os_v1.item_dependencies x WHERE x.workspace_id=w AND x.dataset_id=d
 UNION ALL
 SELECT x.board_id,x.item_id,x.predecessor_board_id,x.predecessor_id FROM os_v1.cross_project_dependencies x WHERE x.workspace_id=w AND x.dataset_id=d
$$;
CREATE FUNCTION os_v1.guard_workspace_dependency() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
DECLARE pb uuid;cycle_found boolean;
BEGIN
 PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=NEW.workspace_id AND x.id=NEW.dataset_id FOR UPDATE;
 IF TG_TABLE_NAME='item_dependencies' THEN pb:=NEW.board_id;ELSE pb:=NEW.predecessor_board_id;END IF;
 WITH RECURSIVE walk(b,i) AS (
  SELECT pb,NEW.predecessor_id
  UNION
  SELECT x.predecessor_board_id,x.predecessor_id FROM os_v1.workspace_edges(NEW.workspace_id,NEW.dataset_id) x JOIN walk q ON (x.board_id,x.item_id)=(q.b,q.i)
 ) SELECT EXISTS(SELECT 1 FROM walk q WHERE (q.b,q.i)=(NEW.board_id,NEW.item_id)) INTO cycle_found;
 IF cycle_found THEN RAISE EXCEPTION 'workspace dependency cycle' USING ERRCODE='22023';END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER workspace_cycle_guard BEFORE INSERT ON os_v1.item_dependencies FOR EACH ROW EXECUTE FUNCTION os_v1.guard_workspace_dependency();
CREATE TRIGGER workspace_cycle_guard BEFORE INSERT ON os_v1.cross_project_dependencies FOR EACH ROW EXECUTE FUNCTION os_v1.guard_workspace_dependency();
CREATE TRIGGER gated_cross_dependency_guard BEFORE INSERT OR DELETE ON os_v1.cross_project_dependencies FOR EACH ROW EXECUTE FUNCTION os_v1.guard_gated_relation();
CREATE FUNCTION os_v1.workspace_schedule_preview(token_digest text,w uuid,d uuid)
RETURNS jsonb LANGUAGE plpgsql SET search_path='' AS $$
DECLARE data jsonb;edges jsonb;nodes jsonb:='{}';ranges jsonb:='{}';changes jsonb:='[]';issues jsonb:='[]';r jsonb;edge jsonb;k text;pk text;n jsonb;pr jsonb;cur jsonb;finish date;old_start date;old_end date;new_start date;new_end date;shift int;pass int;moved boolean;graph_hash text;
BEGIN
 data:=os_v1.board_request_v18(token_digest,w,d,NULL,'resource_plan_read','{}');
 IF data->>'has_more'='true' OR jsonb_array_length(data->'tasks')>500 THEN RETURN jsonb_build_object('ok',false,'reason','Scheduling limited to 500 active workspace tasks');END IF;
 SELECT coalesce(jsonb_agg(to_jsonb(x) ORDER BY x.board_id,x.item_id,x.predecessor_board_id,x.predecessor_id),'[]') INTO edges FROM os_v1.workspace_edges(w,d) x;
 IF jsonb_array_length(edges)>2000 THEN RETURN jsonb_build_object('ok',false,'reason','Scheduling limited to 2000 dependency edges');END IF;
 FOR r IN SELECT value FROM jsonb_array_elements(data->'tasks') LOOP
  k:=(r->>'board_id')||':'||(r->>'id');nodes:=jsonb_set(nodes,ARRAY[k],r,true);
  IF jsonb_typeof(r->'timeline')='object' AND r->'timeline'->>'start'~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' AND r->'timeline'->>'end'~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$' AND r->'timeline'->>'start'<=r->'timeline'->>'end' THEN
   ranges:=jsonb_set(ranges,ARRAY[k],r->'timeline',true);
  END IF;
 END LOOP;
 graph_hash:=encode(sha256(convert_to(jsonb_build_object('tasks',data->'tasks','edges',edges)::text,'UTF8')),'hex');
 FOR edge IN SELECT value FROM jsonb_array_elements(edges) LOOP
  k:=(edge->>'board_id')||':'||(edge->>'item_id');pk:=(edge->>'predecessor_board_id')||':'||(edge->>'predecessor_id');
  IF NOT (nodes ? k AND nodes ? pk) THEN issues:=issues||jsonb_build_array(jsonb_build_object('edge',edge,'reason','Inactive dependency endpoint'));
  ELSIF NOT (ranges ? k AND ranges ? pk) THEN issues:=issues||jsonb_build_array(jsonb_build_object('edge',edge,'reason','Both endpoints need saved planned Timeline dates'));END IF;
 END LOOP;
 IF jsonb_array_length(issues)>0 THEN RETURN jsonb_build_object('ok',false,'reason','Resolve dependency exceptions before applying','issues',issues,'tasks',data->'tasks','edges',edges);END IF;
 FOR pass IN 1..(jsonb_array_length(data->'tasks')+1) LOOP
  moved:=false;
  FOR edge IN SELECT value FROM jsonb_array_elements(edges) LOOP
   k:=(edge->>'board_id')||':'||(edge->>'item_id');pk:=(edge->>'predecessor_board_id')||':'||(edge->>'predecessor_id');
   cur:=ranges->k;pr:=ranges->pk;old_start:=(cur->>'start')::date;old_end:=(cur->>'end')::date;finish:=(pr->>'end')::date;
   IF old_start<=finish THEN
    IF nodes->k->>'status'='Done' THEN RETURN jsonb_build_object('ok',false,'reason','Completed task would require a shift','tasks',data->'tasks','edges',edges);END IF;
    shift:=finish-old_start+1;new_start:=old_start+shift;new_end:=old_end+shift;
    IF new_end>(nodes->k->'timeline'->>'end')::date+3660 OR new_end>date '9999-12-31' THEN RETURN jsonb_build_object('ok',false,'reason','Shift exceeds safe date bound','tasks',data->'tasks','edges',edges);END IF;
    ranges:=jsonb_set(ranges,ARRAY[k],jsonb_build_object('start',to_char(new_start,'YYYY-MM-DD'),'end',to_char(new_end,'YYYY-MM-DD')),true);moved:=true;
   END IF;
  END LOOP;
  EXIT WHEN NOT moved;
 END LOOP;
 IF moved THEN RETURN jsonb_build_object('ok',false,'reason','Dependency graph did not converge','tasks',data->'tasks','edges',edges);END IF;
 FOR k,n IN SELECT key,value FROM jsonb_each(nodes) ORDER BY key LOOP
  IF ranges ? k AND ranges->k IS DISTINCT FROM n->'timeline' THEN changes:=changes||jsonb_build_array(jsonb_build_object('board_id',n->>'board_id','item_id',n->>'id','name',n->>'name','board_name',n->>'board_name','before',n->'timeline','after',ranges->k));END IF;
 END LOOP;
 IF jsonb_array_length(changes)>100 THEN RETURN jsonb_build_object('ok',false,'reason','More than 100 shifts; reduce scope','tasks',data->'tasks','edges',edges);END IF;
 RETURN jsonb_build_object('ok',true,'fingerprint',graph_hash,'tasks',data->'tasks','edges',edges,'changes',changes);
END $$;
CREATE FUNCTION os_v1.board_request_v21(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE ctx jsonb;plan jsonb;edge jsonb;target uuid;tid uuid;pb uuid;pid uuid;cid uuid;
BEGIN
 IF op NOT IN ('dependency_plan','cross_dependency_add','cross_dependency_remove','dependency_apply') THEN RETURN os_v1.board_request_v20(token_digest,w,d,b,op,p);END IF;
 IF b IS NOT NULL OR p IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>12000 THEN RAISE EXCEPTION 'invalid dependency request' USING ERRCODE='22023';END IF;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 IF ctx->>'role' IS DISTINCT FROM 'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op='dependency_plan' THEN RETURN os_v1.workspace_schedule_preview(token_digest,w,d);END IF;
 PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d AND x.kind='active' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 IF ctx->>'role' IS DISTINCT FROM 'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op='dependency_apply' THEN
  plan:=os_v1.workspace_schedule_preview(token_digest,w,d);
  IF plan->>'ok' IS DISTINCT FROM 'true' OR p->>'fingerprint' IS DISTINCT FROM plan->>'fingerprint' THEN RAISE EXCEPTION 'stale or invalid schedule preview' USING ERRCODE='22023';END IF;
  FOR edge IN SELECT value FROM jsonb_array_elements(plan->'changes') LOOP
   target:=(edge->>'board_id')::uuid;tid:=(edge->>'item_id')::uuid;
   SELECT c.id INTO cid FROM os_v1.columns c WHERE c.workspace_id=w AND c.dataset_id=d AND c.board_id=target AND c.kind='timeline' AND lower(c.name) NOT LIKE '%baseline%' ORDER BY (lower(c.name) IN ('planned timeline','timeline')) DESC,c.position,c.id LIMIT 1;
   IF NOT FOUND THEN RAISE EXCEPTION 'schedule column unavailable' USING ERRCODE='22023';END IF;
   PERFORM os_v1.board_request_v20(token_digest,w,d,target,'set_cell',jsonb_build_object('item_id',tid,'column_id',cid,'value',edge->'after'));
  END LOOP;
  RETURN jsonb_build_object('updated',jsonb_array_length(plan->'changes'));
 END IF;
 target:=(p->>'board_id')::uuid;tid:=(p->>'item_id')::uuid;pb:=(p->>'predecessor_board_id')::uuid;pid:=(p->>'predecessor_id')::uuid;
 IF target IS NULL OR pb IS NULL OR target=pb OR tid IS NULL OR pid IS NULL THEN RAISE EXCEPTION 'select different project boards' USING ERRCODE='22023';END IF;
 IF op='cross_dependency_remove' THEN
  DELETE FROM os_v1.cross_project_dependencies x WHERE (x.workspace_id,x.dataset_id,x.board_id,x.item_id,x.predecessor_board_id,x.predecessor_id)=(w,d,target,tid,pb,pid);
 ELSE
  IF (SELECT count(*) FROM os_v1.cross_project_dependencies x WHERE x.workspace_id=w AND x.dataset_id=d)>=2000 THEN RAISE EXCEPTION 'dependency limit' USING ERRCODE='22023';END IF;
  IF EXISTS(SELECT 1 FROM (VALUES(target,tid),(pb,pid)) z(bid,iid) WHERE NOT EXISTS(SELECT 1 FROM os_v1.items i JOIN os_v1.boards br ON (br.workspace_id,br.dataset_id,br.id)=(i.workspace_id,i.dataset_id,i.board_id) WHERE i.workspace_id=w AND i.dataset_id=d AND (i.board_id,i.id)=(z.bid,z.iid) AND coalesce(i.source_state,'')<>'deleted' AND coalesce(br.source_state,'')<>'deleted')) THEN RAISE EXCEPTION 'inactive endpoint' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.cross_project_dependencies VALUES(w,d,target,tid,pb,pid) ON CONFLICT DO NOTHING;
 END IF;
 RETURN jsonb_build_object('ok',true);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.workspace_edges(uuid,uuid) OWNER TO os_v1_executor;
ALTER FUNCTION os_v1.guard_workspace_dependency() OWNER TO os_v1_executor;
ALTER FUNCTION os_v1.workspace_schedule_preview(text,uuid,uuid) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.workspace_edges(uuid,uuid),os_v1.guard_workspace_dependency(),os_v1.workspace_schedule_preview(text,uuid,uuid) FROM PUBLIC;
ALTER FUNCTION os_v1.board_request_v21(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v21(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v21(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
CREATE FUNCTION os_v1.organization_request_v9(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb,cookie_mode boolean,configured_home uuid,configured_dataset uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE scope_key text;home_w uuid;
BEGIN
 IF op NOT IN ('dependency_plan','cross_dependency_add','cross_dependency_remove','dependency_apply') THEN RETURN os_v1.organization_request_v8(token_digest,w,d,b,op,p,cookie_mode,configured_home,configured_dataset);END IF;
 PERFORM os_v1.organization_request_v8(token_digest,w,d,NULL,'context','{}',cookie_mode,configured_home,configured_dataset);
 SELECT t.workspace_id INTO home_w FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF home_w=w THEN scope_key:=token_digest;ELSE
  SELECT s.scope_digest INTO scope_key FROM os_v1.workspace_session_scopes s WHERE s.home_digest=token_digest AND s.workspace_id=w;
  IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 END IF;
 RETURN os_v1.board_request_v21(scope_key,w,d,b,op,p);
END $$;
ALTER FUNCTION os_v1.organization_request_v9(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.organization_request_v9(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.organization_request_v9(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) TO os_v1_api;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
COMMIT;
