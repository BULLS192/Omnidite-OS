-- Explicit existing-member grants into linked organization workspaces.
BEGIN;
CREATE TABLE os_v1.workspace_grant_events(
 home_workspace_id uuid NOT NULL,home_dataset_id uuid NOT NULL,workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,
 id uuid NOT NULL DEFAULT gen_random_uuid(),principal_id text NOT NULL,granted_by text NOT NULL,
 role text NOT NULL CHECK(role IN ('viewer','editor')),recorded_at timestamptz NOT NULL DEFAULT statement_timestamp(),
 PRIMARY KEY(home_workspace_id,id),
 FOREIGN KEY(home_workspace_id,home_dataset_id) REFERENCES os_v1.datasets(workspace_id,id),
 FOREIGN KEY(workspace_id,dataset_id) REFERENCES os_v1.datasets(workspace_id,id),
 FOREIGN KEY(workspace_id,principal_id) REFERENCES os_v1.memberships(workspace_id,principal_id),
 FOREIGN KEY(home_workspace_id,granted_by) REFERENCES os_v1.memberships(workspace_id,principal_id)
);
ALTER TABLE os_v1.workspace_grant_events ENABLE ROW LEVEL SECURITY;
ALTER TABLE os_v1.workspace_grant_events FORCE ROW LEVEL SECURITY;
REVOKE ALL ON os_v1.workspace_grant_events FROM PUBLIC;
GRANT SELECT,INSERT ON os_v1.workspace_grant_events TO os_v1_executor;
CREATE POLICY executor_grants ON os_v1.workspace_grant_events TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=workspace_grant_events.home_workspace_id AND d.id=workspace_grant_events.home_dataset_id AND d.kind='active')) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=workspace_grant_events.home_workspace_id AND d.id=workspace_grant_events.home_dataset_id AND d.kind='active'));
CREATE FUNCTION os_v1.organization_request_v13(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb,cookie_mode boolean,configured_home uuid,configured_dataset uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE catalog jsonb;ctx jsonb;target uuid;target_d uuid;actor text;actor_role text;member text;home_role text;grant_role text;rows_data jsonb;
BEGIN
 IF op NOT IN ('workspace_grant_candidates','workspace_member_grant') THEN RETURN os_v1.organization_request_v12(token_digest,w,d,b,op,p,cookie_mode,configured_home,configured_dataset);END IF;
 IF b IS NOT NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>4096 THEN RAISE EXCEPTION 'invalid membership request' USING ERRCODE='22023';END IF;
 -- Validates root credential, home dataset and cookie session through existing organization entrypoint.
 catalog:=os_v1.organization_request_v12(token_digest,w,d,NULL,'workspace_list','{}',cookie_mode,configured_home,configured_dataset);
 IF catalog->>'can_create' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'home owner required' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d AND x.kind='active' FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 SELECT t.principal_id,m.role INTO actor,actor_role FROM os_v1.access_tokens t JOIN os_v1.memberships m ON (m.workspace_id,m.principal_id)=(t.workspace_id,t.principal_id) WHERE t.digest=token_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND OR actor_role IS DISTINCT FROM 'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 target:=(p->>'workspace_id')::uuid;
 SELECT s.dataset_id INTO target_d FROM os_v1.organization_workspaces s JOIN os_v1.memberships m ON m.workspace_id=s.workspace_id AND m.principal_id=actor AND m.role='owner' JOIN os_v1.workspaces x ON x.id=s.workspace_id JOIN os_v1.workspaces h ON h.id=s.home_workspace_id AND h.tenant_id=x.tenant_id JOIN os_v1.datasets ds ON ds.workspace_id=s.workspace_id AND ds.id=s.dataset_id AND ds.kind='active' WHERE s.home_workspace_id=w AND s.home_dataset_id=d AND s.workspace_id=target;
 IF NOT FOUND THEN RAISE EXCEPTION 'linked workspace owner required' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=target AND x.id=target_d FOR UPDATE;
 IF op='workspace_grant_candidates' THEN
  IF EXISTS(SELECT 1 FROM jsonb_object_keys(p) k WHERE k<>'workspace_id') THEN RAISE EXCEPTION 'invalid request fields' USING ERRCODE='22023';END IF;
  SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.name,q.principal_id),'[]') INTO rows_data FROM (SELECT m.principal_id,coalesce(pr.display_name,m.principal_id) name,m.role home_role,cm.role workspace_role FROM os_v1.memberships m LEFT JOIN os_v1.member_profiles pr ON pr.workspace_id=m.workspace_id AND pr.principal_id=m.principal_id LEFT JOIN os_v1.memberships cm ON cm.workspace_id=target AND cm.principal_id=m.principal_id WHERE m.workspace_id=w ORDER BY coalesce(pr.display_name,m.principal_id),m.principal_id LIMIT 250) q;
  RETURN jsonb_build_object('members',rows_data,'truncated',(SELECT count(*)>250 FROM os_v1.memberships m WHERE m.workspace_id=w));
 END IF;
 IF EXISTS(SELECT 1 FROM jsonb_object_keys(p) k WHERE k NOT IN ('workspace_id','principal_id','role')) THEN RAISE EXCEPTION 'invalid request fields' USING ERRCODE='22023';END IF;
 member:=p->>'principal_id';grant_role:=p->>'role';
 SELECT m.role INTO home_role FROM os_v1.memberships m WHERE m.workspace_id=w AND m.principal_id=member;
 IF NOT FOUND OR grant_role IS NULL OR grant_role NOT IN ('editor','viewer') OR (grant_role='editor' AND home_role='viewer') THEN RAISE EXCEPTION 'invalid member or role' USING ERRCODE='22023';END IF;
 IF EXISTS(SELECT 1 FROM os_v1.memberships m WHERE m.workspace_id=target AND m.principal_id=member) THEN RAISE EXCEPTION 'member already has workspace access' USING ERRCODE='22023';END IF;
 IF (SELECT count(*) FROM os_v1.memberships m WHERE m.workspace_id=target)>=250 THEN RAISE EXCEPTION 'workspace member limit' USING ERRCODE='22023';END IF;
 INSERT INTO os_v1.memberships(workspace_id,principal_id,role) VALUES(target,member,grant_role);
 INSERT INTO os_v1.workspace_grant_events(home_workspace_id,home_dataset_id,workspace_id,dataset_id,principal_id,granted_by,role) VALUES(w,d,target,target_d,member,actor,grant_role);
 RETURN jsonb_build_object('principal_id',member,'workspace_id',target,'role',grant_role);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.organization_request_v13(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) OWNER TO os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.organization_request_v13(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.organization_request_v13(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) TO os_v1_api;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
COMMIT;
