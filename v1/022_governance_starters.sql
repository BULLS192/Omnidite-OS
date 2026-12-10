-- Atomic private governance starter boards; no new data store, grants or sample records.
BEGIN;
CREATE FUNCTION os_v1.board_request_v15(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE ctx jsonb; title text; kind text; extras jsonb; entry jsonb; bid uuid; pos integer:=5;
BEGIN
 IF op<>'governance_board_create' THEN RETURN os_v1.board_request_v14(token_digest,w,d,b,op,p);END IF;
 IF b IS NOT NULL OR p IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>4096
 OR EXISTS(SELECT 1 FROM jsonb_object_keys(p) k WHERE k NOT IN ('name','kind'))
 OR jsonb_typeof(p->'name') IS DISTINCT FROM 'string' OR jsonb_typeof(p->'kind') IS DISTINCT FROM 'string' THEN
  RAISE EXCEPTION 'invalid starter request' USING ERRCODE='22023';
 END IF;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 IF ctx->>'role' IS DISTINCT FROM 'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d AND x.kind='active' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 IF ctx->>'role' IS DISTINCT FROM 'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 title:=btrim(p->>'name');kind:=p->>'kind';
 IF length(title) NOT BETWEEN 1 AND 180 OR title ~ '[[:cntrl:]]' THEN RAISE EXCEPTION 'invalid name' USING ERRCODE='22023';END IF;
 extras:=CASE kind
 WHEN 'risk' THEN '[["Probability","rating"],["Impact","rating"],["Mitigation","long_text"],["Contingency","long_text"]]'::jsonb
 WHEN 'decision' THEN '[["Decision requested","long_text"],["Alternatives","long_text"],["Rationale","long_text"],["Decision date","date"]]'::jsonb
 WHEN 'milestone' THEN '[["Exit criteria","long_text"],["Evidence link","link"],["Baseline date","date"],["Actual finish","date"]]'::jsonb
 WHEN 'goal' THEN '[["Target","number"],["Current value","number"],["Unit","text"],["Measurement method","long_text"]]'::jsonb
 WHEN 'budget' THEN '[["Currency","text"],["Planned amount","number"],["Actual amount","number"],["Cost category","text"]]'::jsonb
 ELSE NULL END;
 IF extras IS NULL THEN RAISE EXCEPTION 'unknown starter' USING ERRCODE='22023';END IF;
 IF EXISTS(SELECT 1 FROM os_v1.boards x WHERE x.workspace_id=w AND x.dataset_id=d AND coalesce(x.source_state,'')<>'deleted' AND lower(x.name)=lower(title)) THEN
  RAISE EXCEPTION 'board name already used' USING ERRCODE='22023';
 END IF;
 -- Reuse existing board CRUD: same ACL, workspace scope and standard columns.
 bid:=(os_v1.board_request_v14(token_digest,w,d,NULL,'create_board',jsonb_build_object('name',title))->>'id')::uuid;
 INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind,position) VALUES(w,d,bid,'Assigned member','member',pos),(w,d,bid,'Notes','long_text',pos+1);
 pos:=pos+2;
 FOR entry IN SELECT value FROM jsonb_array_elements(extras) LOOP
  INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind,position) VALUES(w,d,bid,entry->>0,entry->>1,pos);pos:=pos+1;
 END LOOP;
 RETURN jsonb_build_object('id',bid,'kind',kind);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v15(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v15(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v15(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
CREATE FUNCTION os_v1.organization_request_v3(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb,cookie_mode boolean,configured_home uuid,configured_dataset uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE ctx jsonb; scope_key text; home_w uuid;
BEGIN
 IF op<>'governance_board_create' THEN RETURN os_v1.organization_request_v2(token_digest,w,d,b,op,p,cookie_mode,configured_home,configured_dataset);END IF;
 IF b IS NOT NULL THEN RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';END IF;
 -- Validate the original root session, tenant and linked workspace membership
 -- through the unchanged organization router. Only its internal scoped digest is reused.
 ctx:=os_v1.organization_request_v2(token_digest,w,d,NULL,'context','{}',cookie_mode,configured_home,configured_dataset);
 IF ctx->>'role' IS DISTINCT FROM 'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 SELECT t.workspace_id INTO home_w FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF home_w=w THEN scope_key:=token_digest; ELSE
  SELECT s.scope_digest INTO scope_key FROM os_v1.workspace_session_scopes s WHERE s.home_digest=token_digest AND s.workspace_id=w;
  IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 END IF;
 RETURN os_v1.board_request_v15(scope_key,w,d,NULL,op,p);
END $$;
ALTER FUNCTION os_v1.organization_request_v3(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.organization_request_v3(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.organization_request_v3(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) TO os_v1_api;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
COMMIT;
