-- Preserve memberships and history while denying suspended linked-workspace access.
BEGIN;
CREATE TABLE os_v1.workspace_access_events(
 home_workspace_id uuid NOT NULL,home_dataset_id uuid NOT NULL,workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,
 id uuid NOT NULL DEFAULT gen_random_uuid(),principal_id text NOT NULL,recorded_by text NOT NULL,
 role text NOT NULL CHECK(role IN ('viewer','editor')),suspended boolean NOT NULL,reason text NOT NULL CHECK(length(btrim(reason)) BETWEEN 1 AND 1000),
 recorded_at timestamptz NOT NULL DEFAULT clock_timestamp(),
 PRIMARY KEY(home_workspace_id,id),
 FOREIGN KEY(home_workspace_id,home_dataset_id) REFERENCES os_v1.datasets(workspace_id,id),
 FOREIGN KEY(workspace_id,dataset_id) REFERENCES os_v1.datasets(workspace_id,id),
 FOREIGN KEY(workspace_id,principal_id) REFERENCES os_v1.memberships(workspace_id,principal_id),
 FOREIGN KEY(home_workspace_id,recorded_by) REFERENCES os_v1.memberships(workspace_id,principal_id)
);
CREATE INDEX workspace_access_latest ON os_v1.workspace_access_events(workspace_id,principal_id,recorded_at DESC,id DESC);
ALTER TABLE os_v1.workspace_access_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE os_v1.workspace_access_events FORCE ROW LEVEL SECURITY;
REVOKE ALL ON os_v1.workspace_access_events FROM PUBLIC;
GRANT SELECT,INSERT ON os_v1.workspace_access_events TO os_v1_executor;
CREATE POLICY executor_access_events ON os_v1.workspace_access_events TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=workspace_access_events.home_workspace_id AND d.id=workspace_access_events.home_dataset_id AND d.kind='active')) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=workspace_access_events.home_workspace_id AND d.id=workspace_access_events.home_dataset_id AND d.kind='active'));
-- Restrictive policy covers the original and versioned membership-aware routers,
-- including old internal scope tokens. Historical FK references are not removed.
CREATE POLICY executor_unsuspended_member ON os_v1.memberships AS RESTRICTIVE FOR SELECT TO os_v1_executor USING(NOT coalesce((SELECT e.suspended FROM os_v1.workspace_access_events e WHERE e.workspace_id=memberships.workspace_id AND e.principal_id=memberships.principal_id ORDER BY e.recorded_at DESC,e.id DESC LIMIT 1),false));
CREATE FUNCTION os_v1.organization_request_v14(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb,cookie_mode boolean,configured_home uuid,configured_dataset uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE catalog jsonb;target uuid;td uuid;actor text;member text;role_text text;home_role text;prior record;desired boolean;why text;result jsonb;members_data jsonb;
BEGIN
 IF op NOT IN ('workspace_grant_candidates','workspace_member_grant','workspace_member_suspend') THEN RETURN os_v1.organization_request_v13(token_digest,w,d,b,op,p,cookie_mode,configured_home,configured_dataset);END IF;
 IF b IS NOT NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>4096 THEN RAISE EXCEPTION 'invalid access request' USING ERRCODE='22023';END IF;
 target:=(p->>'workspace_id')::uuid;
 -- Existing candidate operation enforces both owner roles, root credentials and locks.
 result:=os_v1.organization_request_v13(token_digest,w,d,NULL,'workspace_grant_candidates',jsonb_build_object('workspace_id',target),cookie_mode,configured_home,configured_dataset);
 IF op='workspace_grant_candidates' THEN
  SELECT coalesce(jsonb_agg(z.value||CASE WHEN q.suspended THEN jsonb_build_object('workspace_role',q.role,'suspended',true) ELSE jsonb_build_object('suspended',false) END ORDER BY z.ordinality),'[]') INTO members_data
  FROM jsonb_array_elements(result->'members') WITH ORDINALITY z(value,ordinality)
  LEFT JOIN LATERAL (SELECT e.role,e.suspended FROM os_v1.workspace_access_events e WHERE e.home_workspace_id=w AND e.home_dataset_id=d AND e.workspace_id=target AND e.principal_id=z.value->>'principal_id' ORDER BY e.recorded_at DESC,e.id DESC LIMIT 1) q ON true;
  RETURN result||jsonb_build_object('members',members_data);
 END IF;
 member:=p->>'principal_id';
 SELECT e.role,e.suspended INTO prior FROM os_v1.workspace_access_events e WHERE e.home_workspace_id=w AND e.home_dataset_id=d AND e.workspace_id=target AND e.principal_id=member ORDER BY e.recorded_at DESC,e.id DESC LIMIT 1;
 IF op='workspace_member_grant' THEN
  IF prior.suspended IS TRUE THEN RAISE EXCEPTION 'resume existing access instead' USING ERRCODE='22023';END IF;
  RETURN os_v1.organization_request_v13(token_digest,w,d,b,op,p,cookie_mode,configured_home,configured_dataset);
 END IF;
 IF EXISTS(SELECT 1 FROM jsonb_object_keys(p) k WHERE k NOT IN ('workspace_id','principal_id','suspended','reason')) OR jsonb_typeof(p->'suspended') IS DISTINCT FROM 'boolean' OR jsonb_typeof(p->'reason') IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'invalid suspension request' USING ERRCODE='22023';END IF;
 desired:=(p->>'suspended')::boolean;why:=btrim(p->>'reason');
 IF length(why) NOT BETWEEN 1 AND 1000 OR coalesce(prior.suspended,false)=desired THEN RAISE EXCEPTION 'invalid state or reason' USING ERRCODE='22023';END IF;
 SELECT m.role INTO home_role FROM os_v1.memberships m WHERE m.workspace_id=w AND m.principal_id=member;
 IF NOT FOUND THEN RAISE EXCEPTION 'home member unavailable' USING ERRCODE='22023';END IF;
 IF desired THEN
  SELECT m.role INTO role_text FROM os_v1.memberships m WHERE m.workspace_id=target AND m.principal_id=member;
 ELSE role_text:=prior.role;
 END IF;
 IF role_text IS NULL OR role_text NOT IN ('editor','viewer') OR (NOT desired AND role_text='editor' AND home_role='viewer') THEN RAISE EXCEPTION 'protected or incompatible role' USING ERRCODE='22023';END IF;
 SELECT t.principal_id INTO actor FROM os_v1.access_tokens t WHERE t.digest=token_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 SELECT x.dataset_id INTO td FROM os_v1.organization_workspaces x WHERE x.home_workspace_id=w AND x.home_dataset_id=d AND x.workspace_id=target;
 INSERT INTO os_v1.workspace_access_events(home_workspace_id,home_dataset_id,workspace_id,dataset_id,principal_id,recorded_by,role,suspended,reason) VALUES(w,d,target,td,member,actor,role_text,desired,why);
 RETURN jsonb_build_object('principal_id',member,'workspace_id',target,'suspended',desired);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.organization_request_v14(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.organization_request_v14(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.organization_request_v14(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) TO os_v1_api;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
COMMIT;
