-- Identity-backed capacity calendar: Monday–Sunday minutes plus explicit date overrides.
BEGIN;
CREATE TABLE os_v1.resource_calendars(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,principal_id text NOT NULL,
 weekly_minutes jsonb NOT NULL,date_overrides jsonb NOT NULL,revision int NOT NULL DEFAULT 1 CHECK(revision>0),
 updated_at timestamptz NOT NULL DEFAULT statement_timestamp(),updated_by text NOT NULL,
 PRIMARY KEY(workspace_id,dataset_id,principal_id),
 FOREIGN KEY(workspace_id,dataset_id) REFERENCES os_v1.datasets(workspace_id,id),
 FOREIGN KEY(workspace_id,principal_id) REFERENCES os_v1.memberships(workspace_id,principal_id)
);
ALTER TABLE os_v1.resource_calendars ENABLE ROW LEVEL SECURITY;
ALTER TABLE os_v1.resource_calendars FORCE ROW LEVEL SECURITY;
REVOKE ALL ON os_v1.resource_calendars FROM PUBLIC;
GRANT SELECT,INSERT,UPDATE ON os_v1.resource_calendars TO os_v1_executor;
CREATE POLICY executor_active ON os_v1.resource_calendars TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=resource_calendars.workspace_id AND d.id=resource_calendars.dataset_id AND d.kind='active')) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=resource_calendars.workspace_id AND d.id=resource_calendars.dataset_id AND d.kind='active'));
CREATE TRIGGER active_dataset_guard BEFORE INSERT OR UPDATE OR DELETE ON os_v1.resource_calendars FOR EACH ROW EXECUTE FUNCTION os_v1.guard_dataset_rows();
CREATE FUNCTION os_v1.board_request_v18(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE ctx jsonb;actor text;member text;weekly jsonb;overrides jsonb;entry record;rev int;out_json jsonb;
BEGIN
 IF op NOT IN ('resource_plan_read','resource_calendar_save') THEN RETURN os_v1.board_request_v17(token_digest,w,d,b,op,p);END IF;
 IF b IS NOT NULL OR p IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>24000 THEN RAISE EXCEPTION 'invalid resource request' USING ERRCODE='22023';END IF;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 IF ctx->>'role' IS DISTINCT FROM 'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op='resource_plan_read' THEN
  WITH selected AS (
   SELECT i.id,i.board_id,i.name,br.name board_name
   FROM os_v1.items i JOIN os_v1.boards br ON (br.workspace_id,br.dataset_id,br.id)=(i.workspace_id,i.dataset_id,i.board_id)
   WHERE i.workspace_id=w AND i.dataset_id=d AND coalesce(i.source_state,'')<>'deleted' AND coalesce(br.source_state,'')<>'deleted'
   ORDER BY i.board_id,i.id LIMIT 1001
  ), projected AS (
   SELECT q.*,f.member_id,f.timeline,f.start_date,f.due_date,f.effort,f.status
   FROM (SELECT * FROM selected ORDER BY board_id,id LIMIT 1000) q
   LEFT JOIN LATERAL (
    SELECT
     (array_agg(cv.typed_value ORDER BY (lower(c.name)='assigned member') DESC,c.position,c.id) FILTER (WHERE c.kind='member'))[1] member_id,
     (array_agg(cv.typed_value ORDER BY (lower(c.name) IN ('planned timeline','timeline')) DESC,c.position,c.id) FILTER (WHERE c.kind='timeline' AND lower(c.name) NOT LIKE '%baseline%'))[1] timeline,
     (array_agg(cv.typed_value ORDER BY c.position,c.id) FILTER (WHERE c.kind='date' AND lower(c.name)='start date'))[1] start_date,
     (array_agg(cv.typed_value ORDER BY c.position,c.id) FILTER (WHERE c.kind='date' AND lower(c.name)='due date'))[1] due_date,
     (array_agg(cv.typed_value ORDER BY c.position,c.id) FILTER (WHERE c.kind='time_minutes' AND lower(c.name)='estimated effort'))[1] effort,
     (array_agg(cv.typed_value ORDER BY (lower(c.name)='status') DESC,c.position,c.id) FILTER (WHERE c.kind='status'))[1] status
    FROM os_v1.columns c LEFT JOIN os_v1.cell_values cv ON (cv.workspace_id,cv.dataset_id,cv.board_id,cv.column_id,cv.item_id)=(c.workspace_id,c.dataset_id,c.board_id,c.id,q.id)
    WHERE c.workspace_id=w AND c.dataset_id=d AND c.board_id=q.board_id
   ) f ON true
  )
  SELECT jsonb_build_object('members',coalesce((SELECT jsonb_agg(to_jsonb(m) ORDER BY m.name,m.principal_id) FROM (SELECT x.principal_id,coalesce(pr.display_name,x.principal_id) name FROM os_v1.memberships x LEFT JOIN os_v1.member_profiles pr ON pr.workspace_id=x.workspace_id AND pr.principal_id=x.principal_id WHERE x.workspace_id=w ORDER BY x.principal_id LIMIT 250) m),'[]'),
   'calendars',coalesce((SELECT jsonb_agg(jsonb_build_object('principal_id',x.principal_id,'weekly_minutes',x.weekly_minutes,'date_overrides',x.date_overrides,'revision',x.revision) ORDER BY x.principal_id) FROM os_v1.resource_calendars x JOIN os_v1.memberships m ON (m.workspace_id,m.principal_id)=(x.workspace_id,x.principal_id) WHERE x.workspace_id=w AND x.dataset_id=d),'[]'),
   'tasks',coalesce((SELECT jsonb_agg(to_jsonb(q) ORDER BY q.board_id,q.id) FROM projected q),'[]'),
   'has_more',(SELECT count(*)>1000 FROM selected),'members_truncated',(SELECT count(*)>250 FROM os_v1.memberships x WHERE x.workspace_id=w)) INTO out_json;
  RETURN out_json;
 END IF;
 PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d AND x.kind='active' FOR UPDATE;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 IF ctx->>'role' IS DISTINCT FROM 'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 SELECT t.principal_id INTO actor FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 member:=p->>'principal_id';weekly:=p->'weekly_minutes';overrides:=p->'date_overrides';rev:=(p->>'revision')::int;
 IF NOT EXISTS(SELECT 1 FROM os_v1.memberships x WHERE x.workspace_id=w AND x.principal_id=member) OR jsonb_typeof(weekly) IS DISTINCT FROM 'array' OR jsonb_typeof(overrides) IS DISTINCT FROM 'object' OR rev IS NULL OR rev<0 THEN RAISE EXCEPTION 'invalid calendar' USING ERRCODE='22023';END IF;
 IF jsonb_array_length(weekly)<>7 OR (SELECT count(*) FROM jsonb_object_keys(overrides))>366 THEN RAISE EXCEPTION 'invalid calendar limits' USING ERRCODE='22023';END IF;
 IF EXISTS(SELECT 1 FROM jsonb_array_elements(weekly) z WHERE jsonb_typeof(z.value)<>'number' OR z.value#>>'{}' !~ '^(0|[1-9][0-9]{0,3})$' OR (z.value#>>'{}')::numeric>1440) THEN RAISE EXCEPTION 'invalid weekly minutes' USING ERRCODE='22023';END IF;
 FOR entry IN SELECT * FROM jsonb_each(overrides) LOOP
  IF entry.key !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' OR to_char(entry.key::date,'YYYY-MM-DD')<>entry.key OR jsonb_typeof(entry.value)<>'number' OR entry.value#>>'{}' !~ '^(0|[1-9][0-9]{0,3})$' OR (entry.value#>>'{}')::numeric>1440 THEN RAISE EXCEPTION 'invalid date override' USING ERRCODE='22023';END IF;
 END LOOP;
 IF rev=0 THEN
  INSERT INTO os_v1.resource_calendars(workspace_id,dataset_id,principal_id,weekly_minutes,date_overrides,updated_by) VALUES(w,d,member,weekly,overrides,actor) ON CONFLICT DO NOTHING RETURNING revision INTO rev;
 ELSE
  UPDATE os_v1.resource_calendars x SET weekly_minutes=weekly,date_overrides=overrides,revision=x.revision+1,updated_at=statement_timestamp(),updated_by=actor WHERE x.workspace_id=w AND x.dataset_id=d AND x.principal_id=member AND x.revision=rev RETURNING x.revision INTO rev;
 END IF;
 IF NOT FOUND THEN RAISE EXCEPTION 'stale calendar revision' USING ERRCODE='22023';END IF;
 RETURN jsonb_build_object('principal_id',member,'revision',rev);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v18(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v18(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v18(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
CREATE FUNCTION os_v1.organization_request_v6(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb,cookie_mode boolean,configured_home uuid,configured_dataset uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE scope_key text;home_w uuid;
BEGIN
 IF op NOT IN ('resource_plan_read','resource_calendar_save') THEN RETURN os_v1.organization_request_v5(token_digest,w,d,b,op,p,cookie_mode,configured_home,configured_dataset);END IF;
 PERFORM os_v1.organization_request_v5(token_digest,w,d,NULL,'context','{}',cookie_mode,configured_home,configured_dataset);
 SELECT t.workspace_id INTO home_w FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF home_w=w THEN scope_key:=token_digest;ELSE
  SELECT s.scope_digest INTO scope_key FROM os_v1.workspace_session_scopes s WHERE s.home_digest=token_digest AND s.workspace_id=w;
  IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 END IF;
 RETURN os_v1.board_request_v18(scope_key,w,d,b,op,p);
END $$;
ALTER FUNCTION os_v1.organization_request_v6(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.organization_request_v6(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.organization_request_v6(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) TO os_v1_api;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
COMMIT;
