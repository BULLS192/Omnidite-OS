-- Explicit date-based recipes with bounded idempotent execution.
BEGIN;
CREATE TABLE os_v1.date_automation_rules(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,id uuid NOT NULL DEFAULT gen_random_uuid(),
 name text NOT NULL CHECK(length(btrim(name)) BETWEEN 1 AND 100),date_column uuid NOT NULL,status_column uuid NOT NULL,exclude_label text NOT NULL CHECK(length(exclude_label) BETWEEN 1 AND 80),
 trigger_kind text NOT NULL CHECK(trigger_kind IN ('overdue','due_soon')),days_ahead integer NOT NULL CHECK(days_ahead BETWEEN 0 AND 30),
 message text NOT NULL CHECK(length(btrim(message)) BETWEEN 1 AND 1800),enabled boolean NOT NULL DEFAULT true,archived_at timestamptz,
 PRIMARY KEY(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,date_column) REFERENCES os_v1.columns(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,status_column) REFERENCES os_v1.columns(workspace_id,dataset_id,board_id,id)
);
CREATE TABLE os_v1.date_automation_runs(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,rule_id uuid NOT NULL,item_id uuid NOT NULL,due_date date NOT NULL,
 run_at timestamptz NOT NULL DEFAULT statement_timestamp(),run_by text NOT NULL,
 PRIMARY KEY(workspace_id,dataset_id,board_id,rule_id,item_id,due_date),
 FOREIGN KEY(workspace_id,dataset_id,board_id,rule_id) REFERENCES os_v1.date_automation_rules(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,item_id) REFERENCES os_v1.items(workspace_id,dataset_id,board_id,id)
);
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['date_automation_rules','date_automation_runs'] LOOP
 EXECUTE format('ALTER TABLE os_v1.%I ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE os_v1.%I FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('REVOKE ALL ON os_v1.%I FROM PUBLIC',t);
 EXECUTE format('GRANT SELECT,INSERT ON os_v1.%I TO os_v1_executor',t);
 EXECUTE format('CREATE POLICY executor_active ON os_v1.%I TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=%I.workspace_id AND d.id=%I.dataset_id AND d.kind=''active'')) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=%I.workspace_id AND d.id=%I.dataset_id AND d.kind=''active''))',t,t,t,t,t);
 EXECUTE format('CREATE TRIGGER active_dataset_guard BEFORE INSERT OR UPDATE OR DELETE ON os_v1.%I FOR EACH ROW EXECUTE FUNCTION os_v1.guard_dataset_rows()',t);
 END LOOP;
END $$;
GRANT UPDATE ON os_v1.date_automation_rules TO os_v1_executor;
CREATE FUNCTION os_v1.board_request_v22(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE ctx jsonb;snap jsonb;actor text;title text;message_text text;kind_text text;excluded text;dc uuid;sc uuid;rid uuid;days int;cfg jsonb;rec record;today_utc date:=timezone('UTC',statement_timestamp())::date;total int:=0;out_json jsonb;
BEGIN
 IF op NOT IN ('date_automation_list','date_automation_create','date_automation_toggle','date_automation_archive','date_automation_run') THEN RETURN os_v1.board_request_v21(token_digest,w,d,b,op,p);END IF;
 IF b IS NULL OR p IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>12000 THEN RAISE EXCEPTION 'invalid recipe request' USING ERRCODE='22023';END IF;
 IF op<>'date_automation_list' THEN PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d AND x.kind='active' FOR UPDATE;IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;END IF;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 IF ctx->>'role' IS DISTINCT FROM 'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 snap:=os_v1.board_request(token_digest,w,d,b,'read','{}');
 SELECT t.principal_id INTO actor FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op='date_automation_list' THEN
  SELECT jsonb_build_object('rules',coalesce((SELECT jsonb_agg(to_jsonb(x)-'workspace_id'-'dataset_id'-'board_id' ORDER BY x.name,x.id) FROM os_v1.date_automation_rules x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.archived_at IS NULL),'[]'),
  'runs',coalesce((SELECT jsonb_agg(to_jsonb(z) ORDER BY z.run_at DESC,z.rule_id,z.item_id) FROM (SELECT x.rule_id,x.item_id,x.due_date,x.run_at,x.run_by,r.name rule_name,i.name item_name FROM os_v1.date_automation_runs x JOIN os_v1.date_automation_rules r ON (r.workspace_id,r.dataset_id,r.board_id,r.id)=(x.workspace_id,x.dataset_id,x.board_id,x.rule_id) JOIN os_v1.items i ON (i.workspace_id,i.dataset_id,i.board_id,i.id)=(x.workspace_id,x.dataset_id,x.board_id,x.item_id) WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b ORDER BY x.run_at DESC,x.rule_id,x.item_id LIMIT 100) z),'[]'),'today',today_utc) INTO out_json;
  RETURN out_json;
 END IF;
 IF op='date_automation_create' THEN
  title:=btrim(coalesce(p->>'name',''));message_text:=btrim(coalesce(p->>'message',''));kind_text:=p->>'trigger_kind';excluded:=p->>'exclude_label';dc:=(p->>'date_column')::uuid;sc:=(p->>'status_column')::uuid;days:=(p->>'days_ahead')::int;
  SELECT c.config INTO cfg FROM os_v1.columns c WHERE c.workspace_id=w AND c.dataset_id=d AND c.board_id=b AND c.id=sc AND c.kind='status';
  IF NOT FOUND OR NOT EXISTS(SELECT 1 FROM os_v1.columns c WHERE c.workspace_id=w AND c.dataset_id=d AND c.board_id=b AND c.id=dc AND c.kind='date') OR length(title) NOT BETWEEN 1 AND 100 OR length(message_text) NOT BETWEEN 1 AND 1800 OR kind_text IS NULL OR kind_text NOT IN ('overdue','due_soon') OR days IS NULL OR days NOT BETWEEN 0 AND 30 OR (kind_text='overdue' AND days<>0) OR excluded IS NULL OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(cfg->'labels','[{"name":"Not started"},{"name":"Working on it"},{"name":"Stuck"},{"name":"Done"}]')) z WHERE z->>'name'=excluded) OR (SELECT count(*) FROM os_v1.date_automation_rules x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b)>=20 THEN RAISE EXCEPTION 'invalid date rule or limit' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.date_automation_rules(workspace_id,dataset_id,board_id,name,date_column,status_column,exclude_label,trigger_kind,days_ahead,message) VALUES(w,d,b,title,dc,sc,excluded,kind_text,days,message_text) RETURNING id INTO rid;
  RETURN jsonb_build_object('id',rid);
 END IF;
 IF op IN ('date_automation_toggle','date_automation_archive') THEN
  rid:=(p->>'rule_id')::uuid;
  IF op='date_automation_toggle' THEN
   IF jsonb_typeof(p->'enabled') IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'invalid enabled flag' USING ERRCODE='22023';END IF;
   UPDATE os_v1.date_automation_rules x SET enabled=(p->>'enabled')::boolean WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=rid AND x.archived_at IS NULL;
  ELSE UPDATE os_v1.date_automation_rules x SET enabled=false,archived_at=statement_timestamp() WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=rid AND x.archived_at IS NULL;END IF;
  IF NOT FOUND THEN RAISE EXCEPTION 'rule unavailable' USING ERRCODE='22023';END IF;
  RETURN jsonb_build_object('id',rid);
 END IF;
 IF p<>'{}'::jsonb THEN RAISE EXCEPTION 'no custom clock or execution payload allowed' USING ERRCODE='22023';END IF;
 FOR rec IN
  SELECT r.id rule_id,r.message,i.id item_id,(dv.typed_value#>>'{}')::date due
  FROM os_v1.date_automation_rules r
  JOIN os_v1.columns dc2 ON (dc2.workspace_id,dc2.dataset_id,dc2.board_id,dc2.id)=(r.workspace_id,r.dataset_id,r.board_id,r.date_column) AND dc2.kind='date'
  JOIN os_v1.columns sc2 ON (sc2.workspace_id,sc2.dataset_id,sc2.board_id,sc2.id)=(r.workspace_id,r.dataset_id,r.board_id,r.status_column) AND sc2.kind='status'
  JOIN os_v1.items i ON (i.workspace_id,i.dataset_id,i.board_id)=(r.workspace_id,r.dataset_id,r.board_id) AND coalesce(i.source_state,'')<>'deleted'
  JOIN os_v1.cell_values dv ON (dv.workspace_id,dv.dataset_id,dv.board_id,dv.item_id,dv.column_id)=(r.workspace_id,r.dataset_id,r.board_id,i.id,r.date_column)
  JOIN os_v1.cell_values sv ON (sv.workspace_id,sv.dataset_id,sv.board_id,sv.item_id,sv.column_id)=(r.workspace_id,r.dataset_id,r.board_id,i.id,r.status_column)
  WHERE r.workspace_id=w AND r.dataset_id=d AND r.board_id=b AND r.enabled AND r.archived_at IS NULL
  AND jsonb_typeof(dv.typed_value)='string' AND dv.typed_value#>>'{}'~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$'
  AND jsonb_typeof(sv.typed_value)='string' AND sv.typed_value#>>'{}'<>'' AND sv.typed_value#>>'{}'<>r.exclude_label
  AND EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(sc2.config->'labels','[{"name":"Not started"},{"name":"Working on it"},{"name":"Stuck"},{"name":"Done"}]')) z WHERE z->>'name'=r.exclude_label)
  AND ((r.trigger_kind='overdue' AND dv.typed_value#>>'{}'<to_char(today_utc,'YYYY-MM-DD')) OR (r.trigger_kind='due_soon' AND dv.typed_value#>>'{}' BETWEEN to_char(today_utc,'YYYY-MM-DD') AND to_char(today_utc+r.days_ahead,'YYYY-MM-DD')))
  AND NOT EXISTS(SELECT 1 FROM os_v1.date_automation_runs x WHERE (x.workspace_id,x.dataset_id,x.board_id,x.rule_id,x.item_id)=(r.workspace_id,r.dataset_id,r.board_id,r.id,i.id) AND x.due_date::text=dv.typed_value#>>'{}')
  ORDER BY r.id,i.id LIMIT 100
 LOOP
  IF (SELECT count(*) FROM os_v1.date_automation_runs x WHERE x.workspace_id=w AND x.dataset_id=d)>=10000 THEN RAISE EXCEPTION 'date automation history limit' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.date_automation_runs(workspace_id,dataset_id,board_id,rule_id,item_id,due_date,run_by) VALUES(w,d,b,rec.rule_id,rec.item_id,rec.due,actor) ON CONFLICT DO NOTHING;
  IF FOUND THEN
   PERFORM os_v1.board_request(token_digest,w,d,b,'post_update',jsonb_build_object('item_id',rec.item_id,'body','[Date automation · '||rec.due::text||'] '||rec.message));
   total:=total+1;
  END IF;
 END LOOP;
 RETURN jsonb_build_object('executed',total,'batch_limit',100,'today',today_utc);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v22(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v22(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v22(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
CREATE FUNCTION os_v1.organization_request_v10(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb,cookie_mode boolean,configured_home uuid,configured_dataset uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE scope_key text;home_w uuid;
BEGIN
 IF op NOT IN ('date_automation_list','date_automation_create','date_automation_toggle','date_automation_archive','date_automation_run') THEN RETURN os_v1.organization_request_v9(token_digest,w,d,b,op,p,cookie_mode,configured_home,configured_dataset);END IF;
 PERFORM os_v1.organization_request_v9(token_digest,w,d,NULL,'context','{}',cookie_mode,configured_home,configured_dataset);
 SELECT t.workspace_id INTO home_w FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF home_w=w THEN scope_key:=token_digest;ELSE
  SELECT s.scope_digest INTO scope_key FROM os_v1.workspace_session_scopes s WHERE s.home_digest=token_digest AND s.workspace_id=w;
  IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 END IF;
 RETURN os_v1.board_request_v22(scope_key,w,d,b,op,p);
END $$;
ALTER FUNCTION os_v1.organization_request_v10(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.organization_request_v10(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.organization_request_v10(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) TO os_v1_api;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
COMMIT;
