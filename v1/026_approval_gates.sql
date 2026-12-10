-- Audited opt-in completion gates, enforced at the cell write boundary.
BEGIN;
ALTER TABLE os_v1.approval_requests ADD COLUMN subject_snapshot jsonb;
CREATE TABLE os_v1.approval_gate_events(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,item_id uuid NOT NULL,id uuid NOT NULL DEFAULT gen_random_uuid(),
 status_column_id uuid NOT NULL,required boolean NOT NULL,reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 2000),
 recorded_by text NOT NULL,recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(workspace_id,dataset_id,board_id,item_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,item_id) REFERENCES os_v1.items(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,status_column_id) REFERENCES os_v1.columns(workspace_id,dataset_id,board_id,id)
);
ALTER TABLE os_v1.approval_gate_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE os_v1.approval_gate_events FORCE ROW LEVEL SECURITY;
REVOKE ALL ON os_v1.approval_gate_events FROM PUBLIC;
GRANT SELECT,INSERT ON os_v1.approval_gate_events TO os_v1_executor;
CREATE POLICY executor_active ON os_v1.approval_gate_events TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=approval_gate_events.workspace_id AND d.id=approval_gate_events.dataset_id AND d.kind='active')) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=approval_gate_events.workspace_id AND d.id=approval_gate_events.dataset_id AND d.kind='active'));
CREATE TRIGGER active_dataset_guard BEFORE INSERT OR UPDATE OR DELETE ON os_v1.approval_gate_events FOR EACH ROW EXECUTE FUNCTION os_v1.guard_dataset_rows();
CREATE FUNCTION os_v1.approval_subject(w uuid,d uuid,b uuid,i uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT jsonb_build_object('name',t.name,'group_id',t.group_id,'parent_id',t.parent_id,
 'cells',coalesce((SELECT jsonb_agg(jsonb_build_object('column_id',c.id,'kind',c.kind,'name',c.name,'value',v.typed_value) ORDER BY c.id) FROM os_v1.cell_values v JOIN os_v1.columns c ON (c.workspace_id,c.dataset_id,c.board_id,c.id)=(v.workspace_id,v.dataset_id,v.board_id,v.column_id) WHERE v.workspace_id=w AND v.dataset_id=d AND v.board_id=b AND v.item_id=i AND c.kind<>'status' AND v.typed_value IS NOT NULL AND v.typed_value<>'null'::jsonb),'[]'),
 'dependencies',coalesce((SELECT jsonb_agg(x.predecessor_id ORDER BY x.predecessor_id) FROM os_v1.item_dependencies x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.item_id=i),'[]'),
 'attachments',coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.id,'filename',x.filename,'sha256',x.sha256,'state',x.state) ORDER BY x.id) FROM os_v1.attachments x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.item_id=i),'[]'))
 FROM os_v1.items t WHERE t.workspace_id=w AND t.dataset_id=d AND t.board_id=b AND t.id=i;
$$;
CREATE FUNCTION os_v1.approval_gate_current(w uuid,d uuid,b uuid,i uuid)
RETURNS jsonb LANGUAGE sql STABLE SET search_path='' AS $$
 SELECT coalesce((SELECT jsonb_build_object('required',g.required,'status_column_id',g.status_column_id,'recorded_at',g.recorded_at,'recorded_by',g.recorded_by,'reason',g.reason,
 'satisfied',g.required AND coalesce((SELECT z.decision='approved' AND r.subject_snapshot IS NOT NULL AND r.subject_snapshot=os_v1.approval_subject(w,d,b,i) AND r.requested_at>=g.recorded_at FROM os_v1.approval_requests r LEFT JOIN os_v1.approval_decisions z ON (z.workspace_id,z.dataset_id,z.board_id,z.item_id,z.request_id)=(r.workspace_id,r.dataset_id,r.board_id,r.item_id,r.id) WHERE r.workspace_id=w AND r.dataset_id=d AND r.board_id=b AND r.item_id=i ORDER BY r.requested_at DESC,r.id DESC LIMIT 1),false),
 'completed',EXISTS(SELECT 1 FROM os_v1.cell_values cv WHERE cv.workspace_id=w AND cv.dataset_id=d AND cv.board_id=b AND cv.item_id=i AND cv.column_id=g.status_column_id AND cv.typed_value='"Done"'::jsonb))
 FROM os_v1.approval_gate_events g WHERE g.workspace_id=w AND g.dataset_id=d AND g.board_id=b AND g.item_id=i ORDER BY g.recorded_at DESC,g.id DESC LIMIT 1),jsonb_build_object('required',false,'satisfied',false,'completed',false));
$$;
CREATE FUNCTION os_v1.capture_approval_subject() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
 NEW.subject_snapshot:=os_v1.approval_subject(NEW.workspace_id,NEW.dataset_id,NEW.board_id,NEW.item_id);
 NEW.requested_at:=clock_timestamp();
 RETURN NEW;
END $$;
CREATE TRIGGER approval_subject_capture BEFORE INSERT ON os_v1.approval_requests FOR EACH ROW EXECUTE FUNCTION os_v1.capture_approval_subject();
CREATE FUNCTION os_v1.guard_approval_decision_snapshot() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
DECLARE gate jsonb;subject jsonb;requested timestamptz;
BEGIN
 IF NEW.decision<>'approved' THEN RETURN NEW;END IF;
 gate:=os_v1.approval_gate_current(NEW.workspace_id,NEW.dataset_id,NEW.board_id,NEW.item_id);
 IF gate->>'required' IS DISTINCT FROM 'true' THEN RETURN NEW;END IF;
 SELECT r.subject_snapshot,r.requested_at INTO subject,requested FROM os_v1.approval_requests r WHERE (r.workspace_id,r.dataset_id,r.board_id,r.item_id,r.id)=(NEW.workspace_id,NEW.dataset_id,NEW.board_id,NEW.item_id,NEW.request_id);
 IF subject IS NULL OR requested<(gate->>'recorded_at')::timestamptz OR subject IS DISTINCT FROM os_v1.approval_subject(NEW.workspace_id,NEW.dataset_id,NEW.board_id,NEW.item_id) THEN RAISE EXCEPTION 'approval evidence stale; withdraw or reject and request again' USING ERRCODE='22023';END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER approval_decision_snapshot BEFORE INSERT ON os_v1.approval_decisions FOR EACH ROW EXECUTE FUNCTION os_v1.guard_approval_decision_snapshot();
CREATE FUNCTION os_v1.guard_gated_cell() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
DECLARE gate jsonb;row_data os_v1.cell_values%ROWTYPE;col uuid;
BEGIN
 IF TG_OP='DELETE' THEN row_data:=OLD;ELSE row_data:=NEW;END IF;
 gate:=os_v1.approval_gate_current(row_data.workspace_id,row_data.dataset_id,row_data.board_id,row_data.item_id);
 IF gate->>'required'='true' THEN
  col:=(gate->>'status_column_id')::uuid;
  IF row_data.column_id=col THEN
   IF TG_OP<>'DELETE' AND NEW.typed_value='"Done"'::jsonb AND gate->>'satisfied' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'completion requires current independent approval' USING ERRCODE='22023';END IF;
  ELSIF gate->>'completed'='true' THEN
   IF TG_OP<>'UPDATE' OR NEW.typed_value IS DISTINCT FROM OLD.typed_value THEN RAISE EXCEPTION 'reopen completed gated item before editing' USING ERRCODE='22023';END IF;
  END IF;
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD;END IF;RETURN NEW;
END $$;
CREATE TRIGGER gated_cell_guard BEFORE INSERT OR UPDATE OR DELETE ON os_v1.cell_values FOR EACH ROW EXECUTE FUNCTION os_v1.guard_gated_cell();
CREATE FUNCTION os_v1.guard_gated_item() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
DECLARE gate jsonb;
BEGIN
 IF (NEW.name,NEW.group_id,NEW.parent_id) IS DISTINCT FROM (OLD.name,OLD.group_id,OLD.parent_id) THEN
  gate:=os_v1.approval_gate_current(OLD.workspace_id,OLD.dataset_id,OLD.board_id,OLD.id);
  IF gate->>'required'='true' AND gate->>'completed'='true' THEN RAISE EXCEPTION 'reopen completed gated item before editing' USING ERRCODE='22023';END IF;
 END IF;RETURN NEW;
END $$;
CREATE TRIGGER gated_item_guard BEFORE UPDATE ON os_v1.items FOR EACH ROW EXECUTE FUNCTION os_v1.guard_gated_item();
CREATE FUNCTION os_v1.guard_gated_relation() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
DECLARE gate jsonb;w uuid;d uuid;b uuid;i uuid;
BEGIN
 IF TG_OP='DELETE' THEN w:=OLD.workspace_id;d:=OLD.dataset_id;b:=OLD.board_id;i:=OLD.item_id;ELSE w:=NEW.workspace_id;d:=NEW.dataset_id;b:=NEW.board_id;i:=NEW.item_id;END IF;
 IF i IS NOT NULL THEN
  gate:=os_v1.approval_gate_current(w,d,b,i);
  IF gate->>'required'='true' AND gate->>'completed'='true' THEN RAISE EXCEPTION 'reopen completed gated item before changing evidence or dependencies' USING ERRCODE='22023';END IF;
 END IF;
 IF TG_OP='DELETE' THEN RETURN OLD;END IF;RETURN NEW;
END $$;
CREATE TRIGGER gated_dependency_guard BEFORE INSERT OR UPDATE OR DELETE ON os_v1.item_dependencies FOR EACH ROW EXECUTE FUNCTION os_v1.guard_gated_relation();
CREATE TRIGGER gated_attachment_guard BEFORE INSERT OR UPDATE OR DELETE ON os_v1.attachments FOR EACH ROW EXECUTE FUNCTION os_v1.guard_gated_relation();
CREATE FUNCTION os_v1.board_request_v19(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE ctx jsonb;snap jsonb;actor text;iid uuid;cid uuid;required_flag boolean;gate jsonb;reason_text text;out_json jsonb;
BEGIN
 IF op NOT IN ('approval_gate_set','approval_list') THEN RETURN os_v1.board_request_v18(token_digest,w,d,b,op,p);END IF;
 IF op='approval_list' THEN
  out_json:=os_v1.board_request_v18(token_digest,w,d,b,op,p);
  ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
  RETURN out_json||jsonb_build_object('gate',os_v1.approval_gate_current(w,d,b,(p->>'item_id')::uuid)||jsonb_build_object('can_manage',ctx->>'role'='owner'));
 END IF;
 IF b IS NULL OR p IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>12000 OR jsonb_typeof(p->'required') IS DISTINCT FROM 'boolean' OR jsonb_typeof(p->'reason') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'invalid gate request' USING ERRCODE='22023';END IF;
 PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d AND x.kind='active' FOR UPDATE;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 IF ctx->>'role' IS DISTINCT FROM 'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 snap:=os_v1.board_request(token_digest,w,d,b,'read','{}');
 iid:=(p->>'item_id')::uuid;required_flag:=(p->>'required')::boolean;reason_text:=btrim(p->>'reason');
 IF length(reason_text) NOT BETWEEN 1 AND 2000 OR NOT EXISTS(SELECT 1 FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=iid AND coalesce(x.source_state,'')<>'deleted') THEN RAISE EXCEPTION 'invalid item or reason' USING ERRCODE='22023';END IF;
 SELECT t.principal_id INTO actor FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 gate:=os_v1.approval_gate_current(w,d,b,iid);
 IF (gate->>'required')::boolean=required_flag THEN RAISE EXCEPTION 'gate already in requested state' USING ERRCODE='22023';END IF;
 IF required_flag THEN
  SELECT x.id INTO cid FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.kind='status' ORDER BY (lower(x.name)='status') DESC,x.position,x.id LIMIT 1;
  IF cid IS NULL OR EXISTS(SELECT 1 FROM os_v1.cell_values x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.item_id=iid AND x.column_id=cid AND x.typed_value='"Done"'::jsonb) THEN RAISE EXCEPTION 'add a status column or reopen item before enabling gate' USING ERRCODE='22023';END IF;
 ELSE cid:=(gate->>'status_column_id')::uuid;END IF;
 INSERT INTO os_v1.approval_gate_events(workspace_id,dataset_id,board_id,item_id,status_column_id,required,reason,recorded_by) VALUES(w,d,b,iid,cid,required_flag,reason_text,actor);
 RETURN os_v1.approval_gate_current(w,d,b,iid);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.approval_subject(uuid,uuid,uuid,uuid) OWNER TO os_v1_executor;
ALTER FUNCTION os_v1.approval_gate_current(uuid,uuid,uuid,uuid) OWNER TO os_v1_executor;
ALTER FUNCTION os_v1.capture_approval_subject() OWNER TO os_v1_executor;
ALTER FUNCTION os_v1.guard_approval_decision_snapshot() OWNER TO os_v1_executor;
ALTER FUNCTION os_v1.guard_gated_cell() OWNER TO os_v1_executor;
ALTER FUNCTION os_v1.guard_gated_item() OWNER TO os_v1_executor;
ALTER FUNCTION os_v1.guard_gated_relation() OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.approval_subject(uuid,uuid,uuid,uuid),os_v1.approval_gate_current(uuid,uuid,uuid,uuid),os_v1.capture_approval_subject(),os_v1.guard_approval_decision_snapshot(),os_v1.guard_gated_cell(),os_v1.guard_gated_item(),os_v1.guard_gated_relation() FROM PUBLIC;
ALTER FUNCTION os_v1.board_request_v19(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v19(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v19(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
CREATE FUNCTION os_v1.organization_request_v7(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb,cookie_mode boolean,configured_home uuid,configured_dataset uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE scope_key text;home_w uuid;
BEGIN
 IF op NOT IN ('approval_gate_set','approval_list') THEN RETURN os_v1.organization_request_v6(token_digest,w,d,b,op,p,cookie_mode,configured_home,configured_dataset);END IF;
 PERFORM os_v1.organization_request_v6(token_digest,w,d,NULL,'context','{}',cookie_mode,configured_home,configured_dataset);
 SELECT t.workspace_id INTO home_w FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF home_w=w THEN scope_key:=token_digest;ELSE
  SELECT s.scope_digest INTO scope_key FROM os_v1.workspace_session_scopes s WHERE s.home_digest=token_digest AND s.workspace_id=w;
  IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 END IF;
 RETURN os_v1.board_request_v19(scope_key,w,d,b,op,p);
END $$;
ALTER FUNCTION os_v1.organization_request_v7(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.organization_request_v7(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.organization_request_v7(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) TO os_v1_api;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
COMMIT;
