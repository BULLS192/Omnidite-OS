-- OS-03.5: bounded transactional automations and shared board summaries.
BEGIN;
CREATE TABLE os_v1.automation_rules(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,id uuid NOT NULL DEFAULT gen_random_uuid(),
 name text NOT NULL CHECK(length(btrim(name)) BETWEEN 1 AND 100),status_column uuid NOT NULL,match_label text NOT NULL CHECK(length(match_label) BETWEEN 1 AND 80),
 message text NOT NULL CHECK(length(btrim(message)) BETWEEN 1 AND 2000),enabled boolean NOT NULL DEFAULT true,archived_at timestamptz,
 PRIMARY KEY(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,status_column) REFERENCES os_v1.columns(workspace_id,dataset_id,board_id,id)
);
CREATE TABLE os_v1.automation_runs(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,rule_id uuid NOT NULL,id uuid NOT NULL DEFAULT gen_random_uuid(),item_id uuid NOT NULL,
 created_at timestamptz NOT NULL DEFAULT statement_timestamp(),
 PRIMARY KEY(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,rule_id) REFERENCES os_v1.automation_rules(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,item_id) REFERENCES os_v1.items(workspace_id,dataset_id,board_id,id)
);
CREATE TABLE os_v1.shared_dashboards(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,id uuid NOT NULL DEFAULT gen_random_uuid(),
 name text NOT NULL CHECK(length(btrim(name)) BETWEEN 1 AND 100),boards jsonb NOT NULL,archived_at timestamptz,
 PRIMARY KEY(workspace_id,dataset_id,id),
 FOREIGN KEY(workspace_id,dataset_id) REFERENCES os_v1.datasets(workspace_id,id)
);
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['automation_rules','automation_runs','shared_dashboards'] LOOP
 EXECUTE format('ALTER TABLE os_v1.%I ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE os_v1.%I FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('REVOKE ALL ON os_v1.%I FROM PUBLIC',t);
 EXECUTE format('GRANT SELECT,INSERT,UPDATE ON os_v1.%I TO os_v1_executor',t);
 EXECUTE format('CREATE POLICY executor_active ON os_v1.%I TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=%I.workspace_id AND d.id=%I.dataset_id AND d.kind=''active'')) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=%I.workspace_id AND d.id=%I.dataset_id AND d.kind=''active''))',t,t,t,t,t);
 EXECUTE format('CREATE TRIGGER active_dataset_guard BEFORE INSERT OR UPDATE OR DELETE ON os_v1.%I FOR EACH ROW EXECUTE FUNCTION os_v1.guard_dataset_rows()',t);
 END LOOP;
END $$;
CREATE FUNCTION os_v1.board_request_v11(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE ctx jsonb;snap jsonb;allowed jsonb;res jsonb;ids jsonb;old_ids jsonb;entry jsonb;cid uuid;iid uuid;rid uuid;did uuid;name_text text;label_text text;message_text text;kind_text text;cfg jsonb;rule_row record;new_value jsonb;
BEGIN
 IF op NOT IN ('set_cell','bulk_set_cell','automation_list','automation_create','automation_toggle','automation_archive','dashboard_list','dashboard_create','dashboard_archive','dashboard_read') THEN RETURN os_v1.board_request_v10(token_digest,w,d,b,op,p);END IF;
 IF p IS NULL OR jsonb_typeof(p)<>'object' OR octet_length(p::text)>32768 THEN RAISE EXCEPTION 'invalid payload' USING ERRCODE='22023';END IF;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 IF op NOT IN ('automation_list','dashboard_list','dashboard_read') THEN
  PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d FOR UPDATE;
  ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 END IF;
 IF op LIKE 'dashboard_%' THEN
  IF b IS NOT NULL THEN RAISE EXCEPTION 'invalid board' USING ERRCODE='22023';END IF;
  allowed:=os_v1.board_request(token_digest,w,d,NULL,'list','{}');
  IF op='dashboard_list' THEN
   RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.id,'name',x.name,'board_count',jsonb_array_length(x.boards)) ORDER BY x.name,x.id) FROM os_v1.shared_dashboards x WHERE x.workspace_id=w AND x.dataset_id=d AND x.archived_at IS NULL AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements_text(x.boards) z WHERE NOT EXISTS(SELECT 1 FROM jsonb_array_elements(allowed) a WHERE a->>'id'=z.value))),'[]');
  END IF;
  IF op='dashboard_create' THEN
   IF ctx->>'role'<>'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
   name_text:=btrim(coalesce(p->>'name',''));ids:=p->'board_ids';
   IF length(name_text) NOT BETWEEN 1 AND 100 OR jsonb_typeof(ids) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid dashboard' USING ERRCODE='22023';END IF;
   IF jsonb_array_length(ids) NOT BETWEEN 1 AND 20 OR jsonb_array_length(ids)<>(SELECT count(DISTINCT z.value) FROM jsonb_array_elements_text(ids) z) OR EXISTS(SELECT 1 FROM jsonb_array_elements_text(ids) z WHERE NOT EXISTS(SELECT 1 FROM jsonb_array_elements(allowed) a WHERE a->>'id'=z.value)) OR (SELECT count(*) FROM os_v1.shared_dashboards x WHERE x.workspace_id=w AND x.dataset_id=d)>=50 THEN RAISE EXCEPTION 'invalid dashboard boards or limit' USING ERRCODE='22023';END IF;
   INSERT INTO os_v1.shared_dashboards(workspace_id,dataset_id,name,boards) VALUES(w,d,name_text,ids) RETURNING id INTO did;RETURN jsonb_build_object('id',did);
  END IF;
  did:=(p->>'dashboard_id')::uuid;
  IF op='dashboard_archive' THEN
   IF ctx->>'role'<>'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
   UPDATE os_v1.shared_dashboards x SET archived_at=statement_timestamp() WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=did AND x.archived_at IS NULL;
   IF NOT FOUND THEN RAISE EXCEPTION 'invalid dashboard' USING ERRCODE='22023';END IF;RETURN jsonb_build_object('id',did);
  END IF;
  SELECT x.name,x.boards INTO name_text,ids FROM os_v1.shared_dashboards x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=did AND x.archived_at IS NULL;
  IF NOT FOUND OR EXISTS(SELECT 1 FROM jsonb_array_elements_text(ids) z WHERE NOT EXISTS(SELECT 1 FROM jsonb_array_elements(allowed) a WHERE a->>'id'=z.value)) THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
  WITH selected AS (SELECT x.id,x.name FROM os_v1.boards x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id::text IN (SELECT jsonb_array_elements_text(ids))),
  stats AS (SELECT q.id,q.name,count(i.id)::int total,count(i.id) FILTER(WHERE cv.typed_value='"Done"'::jsonb)::int done,count(i.id) FILTER(WHERE cv.typed_value='"Stuck"'::jsonb)::int stuck
   FROM selected q LEFT JOIN os_v1.items i ON i.workspace_id=w AND i.dataset_id=d AND i.board_id=q.id AND coalesce(i.source_state,'')<>'deleted'
   LEFT JOIN LATERAL (SELECT c.id FROM os_v1.columns c WHERE c.workspace_id=w AND c.dataset_id=d AND c.board_id=q.id AND c.kind='status' ORDER BY (lower(c.name)='status') DESC,c.position,c.id LIMIT 1) c ON true
   LEFT JOIN os_v1.cell_values cv ON cv.workspace_id=w AND cv.dataset_id=d AND cv.board_id=q.id AND cv.item_id=i.id AND cv.column_id=c.id GROUP BY q.id,q.name)
  SELECT jsonb_build_object('id',did,'name',name_text,'boards',coalesce(jsonb_agg(to_jsonb(stats) ORDER BY name,id),'[]'),'total',coalesce(sum(total),0),'done',coalesce(sum(done),0),'stuck',coalesce(sum(stuck),0)) INTO res FROM stats;
  RETURN res;
 END IF;
 IF b IS NULL THEN RAISE EXCEPTION 'invalid board' USING ERRCODE='22023';END IF;
 snap:=os_v1.board_request(token_digest,w,d,b,'read','{}');
 IF op LIKE 'automation_%' THEN
  IF ctx->>'role'<>'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
  IF op='automation_list' THEN
   RETURN jsonb_build_object('rules',coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.id,'name',x.name,'status_column',x.status_column,'match_label',x.match_label,'message',x.message,'enabled',x.enabled) ORDER BY x.name,x.id) FROM os_v1.automation_rules x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.archived_at IS NULL),'[]'),
    'runs',coalesce((SELECT jsonb_agg(to_jsonb(q) ORDER BY q.created_at DESC,q.id) FROM (SELECT x.id,x.rule_id,x.item_id,x.created_at,r.name rule_name,i.name item_name FROM os_v1.automation_runs x JOIN os_v1.automation_rules r ON (r.workspace_id,r.dataset_id,r.board_id,r.id)=(x.workspace_id,x.dataset_id,x.board_id,x.rule_id) JOIN os_v1.items i ON (i.workspace_id,i.dataset_id,i.board_id,i.id)=(x.workspace_id,x.dataset_id,x.board_id,x.item_id) WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND coalesce(i.source_state,'')<>'deleted' ORDER BY x.created_at DESC,x.id LIMIT 100) q),'[]'));
  END IF;
  IF op='automation_create' THEN
   name_text:=btrim(coalesce(p->>'name',''));label_text:=p->>'match_label';message_text:=btrim(coalesce(p->>'message',''));cid:=(p->>'status_column')::uuid;
   SELECT x.config INTO cfg FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=cid AND x.kind='status';
   IF NOT FOUND OR length(name_text) NOT BETWEEN 1 AND 100 OR length(message_text) NOT BETWEEN 1 AND 2000 OR label_text IS NULL OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(cfg->'labels','[{"name":"Not started"},{"name":"Working on it"},{"name":"Stuck"},{"name":"Done"}]')) z WHERE z->>'name'=label_text) OR (SELECT count(*) FROM os_v1.automation_rules x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b)>=10 THEN RAISE EXCEPTION 'invalid rule or limit' USING ERRCODE='22023';END IF;
   INSERT INTO os_v1.automation_rules(workspace_id,dataset_id,board_id,name,status_column,match_label,message) VALUES(w,d,b,name_text,cid,label_text,message_text) RETURNING id INTO rid;RETURN jsonb_build_object('id',rid);
  END IF;
  rid:=(p->>'rule_id')::uuid;
  IF op='automation_toggle' THEN
   IF jsonb_typeof(p->'enabled') IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'invalid state' USING ERRCODE='22023';END IF;
   UPDATE os_v1.automation_rules x SET enabled=(p->>'enabled')::boolean WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=rid AND x.archived_at IS NULL;
  ELSE UPDATE os_v1.automation_rules x SET enabled=false,archived_at=statement_timestamp() WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=rid AND x.archived_at IS NULL;END IF;
  IF NOT FOUND THEN RAISE EXCEPTION 'invalid rule' USING ERRCODE='22023';END IF;RETURN jsonb_build_object('id',rid);
 END IF;
 cid:=(p->>'column_id')::uuid;new_value:=p->'value';
 SELECT x.kind INTO kind_text FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=cid;
 IF kind_text IS DISTINCT FROM 'status' OR jsonb_typeof(new_value) IS DISTINCT FROM 'string' OR NOT EXISTS(SELECT 1 FROM os_v1.automation_rules x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.status_column=cid AND x.enabled AND x.archived_at IS NULL AND x.match_label=new_value#>>'{}') THEN RETURN os_v1.board_request_v10(token_digest,w,d,b,op,p);END IF;
 ids:=CASE WHEN op='set_cell' THEN jsonb_build_array(p->>'item_id') ELSE p->'item_ids' END;
 -- Let existing validation reject malformed requests; only inspect bounded selections.
 IF jsonb_typeof(ids) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid selection' USING ERRCODE='22023';END IF;
 IF jsonb_array_length(ids) NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'invalid selection' USING ERRCODE='22023';END IF;
 SELECT coalesce(jsonb_agg(j.value),'[]') INTO old_ids FROM jsonb_array_elements_text(ids) j WHERE NOT EXISTS(SELECT 1 FROM os_v1.cell_values x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.column_id=cid AND x.item_id::text=j.value AND x.typed_value IS NOT DISTINCT FROM new_value);
 res:=os_v1.board_request_v10(token_digest,w,d,b,op,p);
 -- No recursive rules, external calls or independent privileges. Bounded transactional execution.
 FOR rule_row IN SELECT x.id,x.message FROM os_v1.automation_rules x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.status_column=cid AND x.enabled AND x.archived_at IS NULL AND x.match_label=new_value#>>'{}' ORDER BY x.id LOOP
  FOR entry IN SELECT * FROM jsonb_array_elements(old_ids) LOOP
   iid:=(entry#>>'{}')::uuid;
   IF (SELECT count(*) FROM os_v1.automation_runs x WHERE x.workspace_id=w AND x.dataset_id=d)>=10000 THEN RAISE EXCEPTION 'automation history limit; disable rule before editing' USING ERRCODE='22023';END IF;
   PERFORM os_v1.board_request(token_digest,w,d,b,'post_update',jsonb_build_object('item_id',iid,'body','[Automation] '||rule_row.message));
   INSERT INTO os_v1.automation_runs(workspace_id,dataset_id,board_id,rule_id,item_id) VALUES(w,d,b,rule_row.id,iid);
  END LOOP;
 END LOOP;
 RETURN res;
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v11(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v11(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v11(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
COMMIT;
