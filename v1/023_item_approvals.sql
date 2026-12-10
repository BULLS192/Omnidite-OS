-- Append-only item approval requests and decisions. Board ACLs remain authoritative.
BEGIN;
CREATE TABLE os_v1.approval_requests(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,item_id uuid NOT NULL,id uuid NOT NULL DEFAULT gen_random_uuid(),
 requested_by text NOT NULL,request_note text NOT NULL CHECK(length(btrim(request_note)) BETWEEN 1 AND 2000),requested_at timestamptz NOT NULL DEFAULT statement_timestamp(),
 PRIMARY KEY(workspace_id,dataset_id,board_id,item_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,item_id) REFERENCES os_v1.items(workspace_id,dataset_id,board_id,id)
);
CREATE TABLE os_v1.approval_decisions(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,item_id uuid NOT NULL,request_id uuid NOT NULL,
 decided_by text NOT NULL,decision text NOT NULL CHECK(decision IN ('approved','rejected','withdrawn')),
 decision_note text NOT NULL CHECK(length(btrim(decision_note)) BETWEEN 1 AND 2000),decided_at timestamptz NOT NULL DEFAULT statement_timestamp(),
 PRIMARY KEY(workspace_id,dataset_id,board_id,item_id,request_id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,item_id,request_id) REFERENCES os_v1.approval_requests(workspace_id,dataset_id,board_id,item_id,id)
);
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['approval_requests','approval_decisions'] LOOP
 EXECUTE format('ALTER TABLE os_v1.%I ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE os_v1.%I FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('REVOKE ALL ON os_v1.%I FROM PUBLIC',t);
 EXECUTE format('GRANT SELECT,INSERT ON os_v1.%I TO os_v1_executor',t);
 EXECUTE format('CREATE POLICY executor_active ON os_v1.%I TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=%I.workspace_id AND d.id=%I.dataset_id AND d.kind=''active'')) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=%I.workspace_id AND d.id=%I.dataset_id AND d.kind=''active''))',t,t,t,t,t);
 EXECUTE format('CREATE TRIGGER active_dataset_guard BEFORE INSERT OR UPDATE OR DELETE ON os_v1.%I FOR EACH ROW EXECUTE FUNCTION os_v1.guard_dataset_rows()',t);
 END LOOP;
END $$;
CREATE FUNCTION os_v1.board_request_v16(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE snap jsonb;ctx jsonb;actor text;iid uuid;rid uuid;note_text text;choice text;requester text;out_json jsonb;editable boolean;owner_role boolean;
BEGIN
 IF op NOT IN ('approval_list','approval_request','approval_decide') THEN RETURN os_v1.board_request_v15(token_digest,w,d,b,op,p);END IF;
 IF b IS NULL OR p IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>12000 THEN RAISE EXCEPTION 'invalid approval request' USING ERRCODE='22023';END IF;
 IF EXISTS(SELECT 1 FROM jsonb_object_keys(p) k WHERE k NOT IN ('item_id','request_id','note','decision')) THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023';END IF;
 IF op<>'approval_list' THEN
  PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d AND x.kind='active' FOR UPDATE;
 END IF;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 snap:=os_v1.board_request(token_digest,w,d,b,'read','{}');
 editable:=snap->>'editable'='true';owner_role:=ctx->>'role'='owner';
 SELECT t.principal_id INTO actor FROM os_v1.access_tokens t JOIN os_v1.memberships m ON m.workspace_id=t.workspace_id AND m.principal_id=t.principal_id WHERE t.digest=token_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 iid:=(p->>'item_id')::uuid;
 IF NOT EXISTS(SELECT 1 FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=iid AND coalesce(x.source_state,'')<>'deleted') THEN RAISE EXCEPTION 'item unavailable' USING ERRCODE='22023';END IF;
 IF op='approval_list' THEN
  SELECT coalesce(jsonb_agg(jsonb_build_object('id',r.id,'requested_by',r.requested_by,'request_note',r.request_note,'requested_at',r.requested_at,'decision',coalesce(z.decision,'pending'),'decided_by',z.decided_by,'decision_note',z.decision_note,'decided_at',z.decided_at,'can_decide',z.request_id IS NULL AND owner_role AND r.requested_by<>actor,'can_withdraw',z.request_id IS NULL AND editable AND r.requested_by=actor) ORDER BY r.requested_at DESC,r.id),'[]') INTO out_json
  FROM os_v1.approval_requests r LEFT JOIN os_v1.approval_decisions z ON (z.workspace_id,z.dataset_id,z.board_id,z.item_id,z.request_id)=(r.workspace_id,r.dataset_id,r.board_id,r.item_id,r.id)
  WHERE r.workspace_id=w AND r.dataset_id=d AND r.board_id=b AND r.item_id=iid;
  RETURN jsonb_build_object('requests',out_json,'can_request',editable AND jsonb_array_length(out_json)<100 AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(out_json) x WHERE x->>'decision'='pending'));
 END IF;
 IF jsonb_typeof(p->'note') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'note required' USING ERRCODE='22023';END IF;
 note_text:=btrim(p->>'note');
 IF length(note_text) NOT BETWEEN 1 AND 2000 THEN RAISE EXCEPTION 'invalid note' USING ERRCODE='22023';END IF;
 IF op='approval_request' THEN
  IF editable IS DISTINCT FROM true THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
  IF (SELECT count(*) FROM os_v1.approval_requests r WHERE r.workspace_id=w AND r.dataset_id=d AND r.board_id=b AND r.item_id=iid)>=100 OR EXISTS(SELECT 1 FROM os_v1.approval_requests r WHERE r.workspace_id=w AND r.dataset_id=d AND r.board_id=b AND r.item_id=iid AND NOT EXISTS(SELECT 1 FROM os_v1.approval_decisions z WHERE (z.workspace_id,z.dataset_id,z.board_id,z.item_id,z.request_id)=(r.workspace_id,r.dataset_id,r.board_id,r.item_id,r.id))) THEN RAISE EXCEPTION 'pending request or history limit' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.approval_requests(workspace_id,dataset_id,board_id,item_id,requested_by,request_note) VALUES(w,d,b,iid,actor,note_text) RETURNING id INTO rid;
  RETURN jsonb_build_object('id',rid);
 END IF;
 rid:=(p->>'request_id')::uuid;choice:=p->>'decision';
 IF choice IS NULL OR choice NOT IN ('approved','rejected','withdrawn') THEN RAISE EXCEPTION 'invalid decision' USING ERRCODE='22023';END IF;
 SELECT r.requested_by INTO requester FROM os_v1.approval_requests r WHERE r.workspace_id=w AND r.dataset_id=d AND r.board_id=b AND r.item_id=iid AND r.id=rid;
 IF NOT FOUND THEN RAISE EXCEPTION 'request unavailable' USING ERRCODE='22023';END IF;
 IF (choice='withdrawn' AND (editable IS DISTINCT FROM true OR requester<>actor)) OR (choice<>'withdrawn' AND (owner_role IS DISTINCT FROM true OR requester=actor)) THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF EXISTS(SELECT 1 FROM os_v1.approval_decisions z WHERE z.workspace_id=w AND z.dataset_id=d AND z.board_id=b AND z.item_id=iid AND z.request_id=rid) THEN RAISE EXCEPTION 'request already resolved' USING ERRCODE='22023';END IF;
 INSERT INTO os_v1.approval_decisions(workspace_id,dataset_id,board_id,item_id,request_id,decided_by,decision,decision_note) VALUES(w,d,b,iid,rid,actor,choice,note_text);
 RETURN jsonb_build_object('id',rid,'decision',choice);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v16(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v16(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v16(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
CREATE FUNCTION os_v1.organization_request_v4(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb,cookie_mode boolean,configured_home uuid,configured_dataset uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE scope_key text;home_w uuid;
BEGIN
 IF op NOT IN ('approval_list','approval_request','approval_decide') THEN RETURN os_v1.organization_request_v3(token_digest,w,d,b,op,p,cookie_mode,configured_home,configured_dataset);END IF;
 PERFORM os_v1.organization_request_v3(token_digest,w,d,NULL,'context','{}',cookie_mode,configured_home,configured_dataset);
 SELECT t.workspace_id INTO home_w FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF home_w=w THEN scope_key:=token_digest;ELSE
  SELECT s.scope_digest INTO scope_key FROM os_v1.workspace_session_scopes s WHERE s.home_digest=token_digest AND s.workspace_id=w;
  IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 END IF;
 RETURN os_v1.board_request_v16(scope_key,w,d,b,op,p);
END $$;
ALTER FUNCTION os_v1.organization_request_v4(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.organization_request_v4(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.organization_request_v4(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) TO os_v1_api;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
COMMIT;
