-- V2-A: atomic guarded multi-cell patch. No production data mutation by migration.
BEGIN;
CREATE FUNCTION os_v1.board_request_v25(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE snap jsonb; entry jsonb; iid uuid; cid uuid; kind_text text; old_value jsonb; n int;
BEGIN
 IF op<>'patch_cells' THEN RETURN os_v1.board_request_v24(token_digest,w,d,b,op,p); END IF;
 IF b IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>32768 OR EXISTS(SELECT 1 FROM jsonb_object_keys(p) k WHERE k<>'cells') OR jsonb_typeof(p->'cells') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid patch' USING ERRCODE='22023'; END IF;
 n:=jsonb_array_length(p->'cells');
 IF n NOT BETWEEN 1 AND 100 THEN RAISE EXCEPTION 'invalid patch size' USING ERRCODE='22023'; END IF;
 snap:=os_v1.board_request_v24(token_digest,w,d,b,'read','{}');
 IF snap->>'editable' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d AND x.kind='active' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
 snap:=os_v1.board_request_v24(token_digest,w,d,b,'read','{}');
 IF snap->>'editable' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
 -- Validate every target and expected value before making any write.
 FOR entry IN SELECT value FROM jsonb_array_elements(p->'cells') LOOP
  IF jsonb_typeof(entry) IS DISTINCT FROM 'object' OR NOT (entry ?& ARRAY['item_id','column_id','expected','value']) OR EXISTS(SELECT 1 FROM jsonb_object_keys(entry) k WHERE k NOT IN ('item_id','column_id','expected','value')) OR jsonb_typeof(entry->'item_id') IS DISTINCT FROM 'string' OR jsonb_typeof(entry->'column_id') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'invalid cell patch' USING ERRCODE='22023'; END IF;
  iid:=(entry->>'item_id')::uuid;cid:=(entry->>'column_id')::uuid;
  IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(snap->'items') z WHERE z->>'id'=iid::text) THEN RAISE EXCEPTION 'item unavailable' USING ERRCODE='22023'; END IF;
  SELECT z->>'kind' INTO kind_text FROM jsonb_array_elements(snap->'columns') z WHERE z->>'id'=cid::text;
  IF NOT FOUND OR kind_text NOT IN ('text','person','number','date','checkbox','link') THEN RAISE EXCEPTION 'unsupported patch field' USING ERRCODE='22023'; END IF;
  SELECT z->'typed_value' INTO old_value FROM jsonb_array_elements(snap->'values') z WHERE z->>'item_id'=iid::text AND z->>'column_id'=cid::text;
  IF coalesce(old_value,'null'::jsonb) IS DISTINCT FROM entry->'expected' THEN RAISE EXCEPTION 'stale cell patch' USING ERRCODE='40001'; END IF;
 END LOOP;
 IF (SELECT count(DISTINCT ((z->>'item_id')::uuid,(z->>'column_id')::uuid)) FROM jsonb_array_elements(p->'cells') z)<>n THEN RAISE EXCEPTION 'duplicate patch cells' USING ERRCODE='22023'; END IF;
 -- Existing typed write, approval gates, dataset guards and authorization remain authoritative.
 FOR entry IN SELECT value FROM jsonb_array_elements(p->'cells') LOOP
  PERFORM os_v1.board_request_v24(token_digest,w,d,b,'set_cell',entry-'expected');
 END LOOP;
 RETURN jsonb_build_object('updated',n);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v25(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v25(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v25(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
CREATE FUNCTION os_v1.organization_request_v15(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb,cookie_mode boolean,configured_home uuid,configured_dataset uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE scope_key text;home_w uuid;
BEGIN
 IF op<>'patch_cells' THEN RETURN os_v1.organization_request_v14(token_digest,w,d,b,op,p,cookie_mode,configured_home,configured_dataset); END IF;
 PERFORM os_v1.organization_request_v14(token_digest,w,d,NULL,'context','{}',cookie_mode,configured_home,configured_dataset);
 SELECT t.workspace_id INTO home_w FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
 IF home_w=w THEN scope_key:=token_digest; ELSE
  SELECT s.scope_digest INTO scope_key FROM os_v1.workspace_session_scopes s WHERE s.home_digest=token_digest AND s.workspace_id=w;
  IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
 END IF;
 RETURN os_v1.board_request_v25(scope_key,w,d,b,op,p);
END $$;
ALTER FUNCTION os_v1.organization_request_v15(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.organization_request_v15(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.organization_request_v15(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) TO os_v1_api;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
COMMIT;
