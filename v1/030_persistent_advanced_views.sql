-- Backward-compatible persisted compound view filters. Existing save paths authorize first.
BEGIN;
CREATE FUNCTION os_v1.validate_advanced_view(w uuid,d uuid,b uuid,cfg jsonb)
RETURNS jsonb LANGUAGE plpgsql STABLE SET search_path='' AS $$
DECLARE r jsonb;field_kind text;actual_kind text;field_id text;op text;v jsonb;rules jsonb:=cfg->'advanced_rules';sorts jsonb:=cfg->'advanced_sort';join_mode text:=cfg->>'advanced_join';
BEGIN
 IF jsonb_typeof(rules) IS DISTINCT FROM 'array' OR jsonb_typeof(sorts) IS DISTINCT FROM 'array' OR join_mode IS NULL OR join_mode NOT IN ('all','any') THEN RAISE EXCEPTION 'invalid advanced settings' USING ERRCODE='22023';END IF;
 IF jsonb_array_length(rules)>5 OR jsonb_array_length(sorts)>2 THEN RAISE EXCEPTION 'advanced view limit' USING ERRCODE='22023';END IF;
 FOR r IN SELECT value FROM jsonb_array_elements(rules||sorts) LOOP
  IF jsonb_typeof(r) IS DISTINCT FROM 'object' OR jsonb_typeof(r->'field') IS DISTINCT FROM 'string' OR jsonb_typeof(r->'kind') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'invalid field' USING ERRCODE='22023';END IF;
  field_id:=r->>'field';field_kind:=r->>'kind';
  IF field_id='name' THEN actual_kind:='text';ELSE
   SELECT CASE WHEN c.kind IN ('number','rating','progress','time_minutes') THEN 'number' WHEN c.kind='date' THEN 'date' WHEN c.kind IN ('member','team') THEN 'identity' WHEN c.kind IN ('text','long_text','status','priority','dropdown','person','email','phone','link','country','location') THEN 'text' ELSE NULL END INTO actual_kind
   FROM os_v1.columns c WHERE c.workspace_id=w AND c.dataset_id=d AND c.board_id=b AND c.id::text=field_id;
  END IF;
  IF actual_kind IS NULL OR field_kind IS DISTINCT FROM actual_kind THEN RAISE EXCEPTION 'unknown or incompatible column' USING ERRCODE='22023';END IF;
 END LOOP;
 FOR r IN SELECT value FROM jsonb_array_elements(rules) LOOP
  IF EXISTS(SELECT 1 FROM jsonb_object_keys(r) k WHERE k NOT IN ('field','kind','op','value')) THEN RAISE EXCEPTION 'invalid condition keys' USING ERRCODE='22023';END IF;
  field_kind:=r->>'kind';op:=r->>'op';v:=r->'value';
  IF op IS NULL OR op NOT IN ('empty','not_empty','eq','neq','contains','lt','lte','gt','gte') OR (op='contains' AND field_kind<>'text') OR (op IN ('lt','lte','gt','gte') AND field_kind NOT IN ('number','date')) THEN RAISE EXCEPTION 'invalid condition operator' USING ERRCODE='22023';END IF;
  IF op IN ('empty','not_empty') THEN
   IF v IS DISTINCT FROM '""'::jsonb THEN RAISE EXCEPTION 'empty conditions require empty value' USING ERRCODE='22023';END IF;
  ELSIF field_kind='number' THEN
   IF jsonb_typeof(v) IS DISTINCT FROM 'number' OR abs((v#>>'{}')::numeric)>1e15 THEN RAISE EXCEPTION 'invalid number' USING ERRCODE='22023';END IF;
  ELSE
   IF jsonb_typeof(v) IS DISTINCT FROM 'string' OR length(btrim(v#>>'{}')) NOT BETWEEN 1 AND 120 THEN RAISE EXCEPTION 'invalid text value' USING ERRCODE='22023';END IF;
   IF field_kind='date' THEN
    BEGIN
     IF v#>>'{}' !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' OR to_char((v#>>'{}')::date,'YYYY-MM-DD') IS DISTINCT FROM v#>>'{}' THEN RAISE EXCEPTION 'invalid date' USING ERRCODE='22023';END IF;
    EXCEPTION WHEN datetime_field_overflow OR invalid_datetime_format THEN RAISE EXCEPTION 'invalid date' USING ERRCODE='22023';END;
   END IF;
  END IF;
 END LOOP;
 FOR r IN SELECT value FROM jsonb_array_elements(sorts) LOOP
  IF EXISTS(SELECT 1 FROM jsonb_object_keys(r) k WHERE k NOT IN ('field','kind','direction')) OR coalesce(r->>'direction','') NOT IN ('asc','desc') THEN RAISE EXCEPTION 'invalid sorting' USING ERRCODE='22023';END IF;
 END LOOP;
 IF jsonb_array_length(sorts)<>(SELECT count(DISTINCT z->>'field') FROM jsonb_array_elements(sorts) z) THEN RAISE EXCEPTION 'duplicate sort columns' USING ERRCODE='22023';END IF;
 RETURN jsonb_build_object('advanced_rules',rules,'advanced_sort',sorts,'advanced_join',join_mode);
END $$;
CREATE FUNCTION os_v1.board_request_v23(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE cfg jsonb;extra jsonb;result jsonb;vid uuid;actor text;
BEGIN
 IF op NOT IN ('save_view','shared_view_save') OR NOT (coalesce(p->'settings','{}') ?| ARRAY['advanced_rules','advanced_sort','advanced_join']) THEN RETURN os_v1.board_request_v22(token_digest,w,d,b,op,p);END IF;
 IF b IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>32768 OR jsonb_typeof(p->'settings') IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid settings' USING ERRCODE='22023';END IF;
 cfg:=p->'settings';
 -- Legacy validation, permissions and lock are retained. Any later exception rolls back this write.
 result:=os_v1.board_request_v22(token_digest,w,d,b,op,jsonb_set(p,'{settings}',cfg-ARRAY['advanced_rules','advanced_sort','advanced_join']));
 extra:=os_v1.validate_advanced_view(w,d,b,cfg);vid:=(result->>'id')::uuid;
 IF op='save_view' THEN
  SELECT t.principal_id INTO actor FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
  IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
  UPDATE os_v1.saved_views x SET settings=x.settings||extra WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.principal_id=actor AND x.id=vid AND x.archived_at IS NULL;
 ELSE
  UPDATE os_v1.shared_views x SET settings=x.settings||extra WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=vid AND x.archived_at IS NULL;
 END IF;
 IF NOT FOUND THEN RAISE EXCEPTION 'view unavailable' USING ERRCODE='22023';END IF;
 RETURN result;
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.validate_advanced_view(uuid,uuid,uuid,jsonb) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.validate_advanced_view(uuid,uuid,uuid,jsonb) FROM PUBLIC;
ALTER FUNCTION os_v1.board_request_v23(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v23(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v23(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
CREATE FUNCTION os_v1.organization_request_v11(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb,cookie_mode boolean,configured_home uuid,configured_dataset uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE scope_key text;home_w uuid;
BEGIN
 IF op NOT IN ('save_view','shared_view_save') OR NOT (coalesce(p->'settings','{}') ?| ARRAY['advanced_rules','advanced_sort','advanced_join']) THEN RETURN os_v1.organization_request_v10(token_digest,w,d,b,op,p,cookie_mode,configured_home,configured_dataset);END IF;
 PERFORM os_v1.organization_request_v10(token_digest,w,d,NULL,'context','{}',cookie_mode,configured_home,configured_dataset);
 SELECT t.workspace_id INTO home_w FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF home_w=w THEN scope_key:=token_digest;ELSE
  SELECT s.scope_digest INTO scope_key FROM os_v1.workspace_session_scopes s WHERE s.home_digest=token_digest AND s.workspace_id=w;
  IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 END IF;
 RETURN os_v1.board_request_v23(scope_key,w,d,b,op,p);
END $$;
ALTER FUNCTION os_v1.organization_request_v11(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.organization_request_v11(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.organization_request_v11(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) TO os_v1_api;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
COMMIT;
