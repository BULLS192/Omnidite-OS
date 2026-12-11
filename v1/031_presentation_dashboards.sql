-- Safe presentation metadata and bounded shared dashboard widgets.
BEGIN;
ALTER TABLE os_v1.shared_dashboards ADD COLUMN widgets jsonb NOT NULL DEFAULT '["total","done","stuck","completion","boards"]'::jsonb;
ALTER TABLE os_v1.shared_dashboards ADD COLUMN revision int NOT NULL DEFAULT 1 CHECK(revision>0);
CREATE FUNCTION os_v1.board_request_v24(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE ctx jsonb;snap jsonb;did uuid;cid uuid;description_text text;column_width int;alignment text;widget_list jsonb;result jsonb;rev int;old_config jsonb;cfg jsonb;
BEGIN
 IF op NOT IN ('column_presentation_save','dashboard_layout_save','dashboard_read') THEN RETURN os_v1.board_request_v23(token_digest,w,d,b,op,p);END IF;
 IF op='dashboard_read' THEN
  result:=os_v1.board_request_v23(token_digest,w,d,b,op,p);
  SELECT jsonb_build_object('widgets',x.widgets,'revision',x.revision) INTO cfg FROM os_v1.shared_dashboards x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=(result->>'id')::uuid AND x.archived_at IS NULL;
  RETURN result||cfg;
 END IF;
 IF jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>12000 THEN RAISE EXCEPTION 'invalid settings' USING ERRCODE='22023';END IF;
 PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d AND x.kind='active' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 IF ctx->>'role' IS DISTINCT FROM 'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op='column_presentation_save' THEN
  IF b IS NULL THEN RAISE EXCEPTION 'board required' USING ERRCODE='22023';END IF;
  snap:=os_v1.board_request(token_digest,w,d,b,'read','{}');
  IF snap->>'editable' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
  cid:=(p->>'column_id')::uuid;description_text:=btrim(p->>'description');alignment:=p->>'alignment';
  IF EXISTS(SELECT 1 FROM jsonb_object_keys(p) k WHERE k NOT IN ('column_id','description','width','alignment','expected')) OR jsonb_typeof(p->'description') IS DISTINCT FROM 'string' OR length(description_text)>500 OR jsonb_typeof(p->'width') IS DISTINCT FROM 'number' OR coalesce(p->>'width','')!~'^[0-9]{3}$' OR alignment IS NULL OR alignment NOT IN ('left','center','right') OR NOT (p?'expected') THEN RAISE EXCEPTION 'invalid column settings' USING ERRCODE='22023';END IF;
  column_width:=(p->>'width')::int;
  IF column_width NOT BETWEEN 120 AND 600 THEN RAISE EXCEPTION 'column width outside bounds' USING ERRCODE='22023';END IF;
  SELECT coalesce(x.config->'presentation','null'::jsonb) INTO old_config FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=cid;
  IF NOT FOUND OR old_config IS DISTINCT FROM p->'expected' THEN RAISE EXCEPTION 'stale or unavailable column settings' USING ERRCODE='22023';END IF;
  UPDATE os_v1.columns x SET config=x.config||jsonb_build_object('presentation',jsonb_build_object('description',description_text,'width',column_width,'alignment',alignment)) WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=cid;
  RETURN jsonb_build_object('id',cid);
 END IF;
 IF b IS NOT NULL OR EXISTS(SELECT 1 FROM jsonb_object_keys(p) k WHERE k NOT IN ('dashboard_id','widgets','revision')) THEN RAISE EXCEPTION 'invalid dashboard settings' USING ERRCODE='22023';END IF;
 result:=os_v1.board_request_v23(token_digest,w,d,NULL,'dashboard_read',jsonb_build_object('dashboard_id',p->>'dashboard_id'));
 did:=(result->>'id')::uuid;widget_list:=p->'widgets';rev:=(p->>'revision')::int;
 IF jsonb_typeof(widget_list) IS DISTINCT FROM 'array' OR rev IS NULL OR rev<1 THEN RAISE EXCEPTION 'invalid widget configuration' USING ERRCODE='22023';END IF;
 IF jsonb_array_length(widget_list) NOT BETWEEN 1 AND 7 OR jsonb_array_length(widget_list)<>(SELECT count(DISTINCT z.value) FROM jsonb_array_elements_text(widget_list) z) OR EXISTS(SELECT 1 FROM jsonb_array_elements(widget_list) z WHERE jsonb_typeof(z.value)<>'string' OR z.value#>>'{}' NOT IN ('total','done','stuck','completion','remaining','boards','progress')) THEN RAISE EXCEPTION 'invalid widgets' USING ERRCODE='22023';END IF;
 UPDATE os_v1.shared_dashboards x SET widgets=widget_list,revision=x.revision+1 WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=did AND x.archived_at IS NULL AND x.revision=rev;
 IF NOT FOUND THEN RAISE EXCEPTION 'stale dashboard layout' USING ERRCODE='22023';END IF;
 RETURN jsonb_build_object('id',did,'revision',rev+1);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v24(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v24(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v24(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
CREATE FUNCTION os_v1.organization_request_v12(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb,cookie_mode boolean,configured_home uuid,configured_dataset uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE scope_key text;home_w uuid;
BEGIN
 IF op NOT IN ('column_presentation_save','dashboard_layout_save','dashboard_read') THEN RETURN os_v1.organization_request_v11(token_digest,w,d,b,op,p,cookie_mode,configured_home,configured_dataset);END IF;
 PERFORM os_v1.organization_request_v11(token_digest,w,d,NULL,'context','{}',cookie_mode,configured_home,configured_dataset);
 SELECT t.workspace_id INTO home_w FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF home_w=w THEN scope_key:=token_digest;ELSE
  SELECT s.scope_digest INTO scope_key FROM os_v1.workspace_session_scopes s WHERE s.home_digest=token_digest AND s.workspace_id=w;
  IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 END IF;
 RETURN os_v1.board_request_v24(scope_key,w,d,b,op,p);
END $$;
ALTER FUNCTION os_v1.organization_request_v12(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.organization_request_v12(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.organization_request_v12(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) TO os_v1_api;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
COMMIT;
