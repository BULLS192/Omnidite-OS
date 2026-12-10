-- Organization-scoped workspaces. The home account stays the only browser credential.
BEGIN;
CREATE TABLE os_v1.organization_workspaces(
 home_workspace_id uuid NOT NULL,home_dataset_id uuid NOT NULL,
 workspace_id uuid PRIMARY KEY,dataset_id uuid NOT NULL,
 created_by text NOT NULL,created_at timestamptz NOT NULL DEFAULT statement_timestamp(),
 CHECK(home_workspace_id<>workspace_id),
 FOREIGN KEY(home_workspace_id,home_dataset_id) REFERENCES os_v1.datasets(workspace_id,id),
 FOREIGN KEY(workspace_id,dataset_id) REFERENCES os_v1.datasets(workspace_id,id),
 FOREIGN KEY(home_workspace_id,created_by) REFERENCES os_v1.memberships(workspace_id,principal_id)
);
CREATE TABLE os_v1.workspace_session_scopes(
 home_digest text NOT NULL REFERENCES os_v1.access_tokens(digest),
 workspace_id uuid NOT NULL REFERENCES os_v1.organization_workspaces(workspace_id),
 scope_digest text NOT NULL UNIQUE REFERENCES os_v1.access_tokens(digest),
 PRIMARY KEY(home_digest,workspace_id),CHECK(home_digest<>scope_digest)
);
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['organization_workspaces','workspace_session_scopes'] LOOP
  EXECUTE format('ALTER TABLE os_v1.%I ENABLE ROW LEVEL SECURITY',t);
  EXECUTE format('ALTER TABLE os_v1.%I FORCE ROW LEVEL SECURITY',t);
  EXECUTE format('REVOKE ALL ON os_v1.%I FROM PUBLIC',t);
  EXECUTE format('GRANT SELECT,INSERT ON os_v1.%I TO os_v1_executor',t);
  EXECUTE format('CREATE POLICY executor_organization ON os_v1.%I TO os_v1_executor USING(true) WITH CHECK(true)',t);
 END LOOP;
END $$;
GRANT INSERT,UPDATE(name) ON os_v1.workspaces TO os_v1_executor;
GRANT INSERT ON os_v1.memberships,os_v1.datasets TO os_v1_executor;
CREATE POLICY executor_workspace_insert ON os_v1.workspaces FOR INSERT TO os_v1_executor WITH CHECK(true);
CREATE POLICY executor_workspace_rename ON os_v1.workspaces FOR UPDATE TO os_v1_executor USING(true) WITH CHECK(true);
CREATE POLICY executor_membership_insert ON os_v1.memberships FOR INSERT TO os_v1_executor WITH CHECK(role IN ('owner','editor','viewer'));
CREATE POLICY executor_active_dataset_insert ON os_v1.datasets FOR INSERT TO os_v1_executor WITH CHECK(kind='active' AND state='staged');
CREATE FUNCTION os_v1.organization_request(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb,cookie_mode boolean,configured_home uuid,configured_dataset uuid)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE home_w uuid;home_d uuid;actor text;home_role text;tenant uuid;expiry timestamptz;scope_key text;target uuid;target_d uuid;target_name text;spaces jsonb;new_w uuid;new_d uuid;
BEGIN
 IF p IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>360000 THEN RAISE EXCEPTION 'invalid request' USING ERRCODE='22023';END IF;
 SELECT t.workspace_id,t.principal_id,t.expires_at,m.role,x.tenant_id INTO home_w,actor,expiry,home_role,tenant
 FROM os_v1.access_tokens t JOIN os_v1.memberships m ON m.workspace_id=t.workspace_id AND m.principal_id=t.principal_id
 JOIN os_v1.workspaces x ON x.id=t.workspace_id
 WHERE t.digest=token_digest AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp()
 AND NOT EXISTS(SELECT 1 FROM os_v1.workspace_session_scopes s WHERE s.scope_digest=t.digest);
 IF NOT FOUND OR (configured_home IS NOT NULL AND configured_home<>home_w) THEN RAISE EXCEPTION 'sign-in required' USING ERRCODE='28000';END IF;
 IF configured_home IS NOT NULL AND configured_dataset IS NOT NULL THEN home_d:=configured_dataset;
 ELSIF w=home_w THEN home_d:=d;
 ELSE SELECT x.home_dataset_id INTO home_d FROM os_v1.organization_workspaces x WHERE x.home_workspace_id=home_w AND x.workspace_id=w AND x.dataset_id=d;
 END IF;
 IF home_d IS NULL OR os_v1.auth_request('check',token_digest,NULL,home_w,home_d,NULL,NULL,cookie_mode)->>'ok' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'sign-in required' USING ERRCODE='28000';END IF;
 IF op IN ('workspace_list','workspace_create','workspace_rename') THEN
  IF w<>home_w OR d<>home_d OR b IS NOT NULL OR octet_length(p::text)>4096 THEN RAISE EXCEPTION 'invalid organization request' USING ERRCODE='22023';END IF;
  IF op='workspace_list' THEN
   SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.home DESC,q.name,q.id),'[]') INTO spaces FROM (
    SELECT x.id,home_d dataset_id,x.name,home_role role,true home FROM os_v1.workspaces x WHERE x.id=home_w
    UNION ALL
    SELECT x.id,s.dataset_id,x.name,m.role,false home FROM os_v1.organization_workspaces s JOIN os_v1.workspaces x ON x.id=s.workspace_id
     JOIN os_v1.memberships m ON m.workspace_id=x.id AND m.principal_id=actor
     JOIN os_v1.datasets ds ON ds.workspace_id=x.id AND ds.id=s.dataset_id AND ds.kind='active'
     WHERE s.home_workspace_id=home_w AND s.home_dataset_id=home_d AND x.tenant_id=tenant
   ) q;
   RETURN jsonb_build_object('workspaces',spaces,'can_create',home_role='owner');
  END IF;
  PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=home_w AND x.id=home_d FOR UPDATE;
  SELECT m.role INTO home_role FROM os_v1.memberships m WHERE m.workspace_id=home_w AND m.principal_id=actor;
  IF home_role IS DISTINCT FROM 'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
  IF EXISTS(SELECT 1 FROM os_v1.organization_workspaces x WHERE x.workspace_id=home_w) THEN RAISE EXCEPTION 'nested organizations unsupported' USING ERRCODE='22023';END IF;
  target_name:=btrim(coalesce(p->>'name',''));
  IF length(target_name) NOT BETWEEN 1 AND 100 OR target_name ~ '[[:cntrl:]]' THEN RAISE EXCEPTION 'invalid workspace name' USING ERRCODE='22023';END IF;
  target:=CASE WHEN op='workspace_rename' THEN (p->>'workspace_id')::uuid ELSE NULL END;
  IF EXISTS(SELECT 1 FROM os_v1.workspaces x WHERE (x.id=home_w OR EXISTS(SELECT 1 FROM os_v1.organization_workspaces s WHERE s.home_workspace_id=home_w AND s.home_dataset_id=home_d AND s.workspace_id=x.id)) AND x.id IS DISTINCT FROM target AND lower(x.name)=lower(target_name)) THEN RAISE EXCEPTION 'workspace name already used' USING ERRCODE='22023';END IF;
  IF op='workspace_rename' THEN
   IF target IS NULL OR NOT (target=home_w OR EXISTS(SELECT 1 FROM os_v1.organization_workspaces s JOIN os_v1.memberships m ON m.workspace_id=s.workspace_id AND m.principal_id=actor AND m.role='owner' WHERE s.home_workspace_id=home_w AND s.home_dataset_id=home_d AND s.workspace_id=target)) THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
   UPDATE os_v1.workspaces x SET name=target_name WHERE x.id=target AND x.tenant_id=tenant;
   IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
   RETURN jsonb_build_object('id',target,'name',target_name);
  END IF;
  IF (SELECT count(*) FROM os_v1.organization_workspaces s WHERE s.home_workspace_id=home_w)>=20 THEN RAISE EXCEPTION 'workspace limit' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(tenant,target_name) RETURNING id INTO new_w;
  INSERT INTO os_v1.memberships(workspace_id,principal_id,role) VALUES(new_w,actor,'owner');
  INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(new_w,'active') RETURNING id INTO new_d;
  INSERT INTO os_v1.organization_workspaces(home_workspace_id,home_dataset_id,workspace_id,dataset_id,created_by) VALUES(home_w,home_d,new_w,new_d,actor);
  RETURN jsonb_build_object('id',new_w,'dataset_id',new_d,'name',target_name,'role','owner','home',false);
 END IF;
 IF w=home_w THEN
  IF d<>home_d THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
  RETURN os_v1.board_request_v13(token_digest,w,d,b,op,p);
 END IF;
 -- Root membership plus explicit linked-workspace membership must both exist.
 IF NOT EXISTS(SELECT 1 FROM os_v1.organization_workspaces s JOIN os_v1.workspaces x ON x.id=s.workspace_id
 JOIN os_v1.memberships m ON m.workspace_id=s.workspace_id AND m.principal_id=actor
 JOIN os_v1.datasets ds ON ds.workspace_id=s.workspace_id AND ds.id=s.dataset_id AND ds.kind='active'
 WHERE s.home_workspace_id=home_w AND s.home_dataset_id=home_d AND s.workspace_id=w AND s.dataset_id=d AND x.tenant_id=tenant) THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 SELECT s.scope_digest INTO scope_key FROM os_v1.workspace_session_scopes s WHERE s.home_digest=token_digest AND s.workspace_id=w;
 IF NOT FOUND THEN
  PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d FOR UPDATE;
  SELECT s.scope_digest INTO scope_key FROM os_v1.workspace_session_scopes s WHERE s.home_digest=token_digest AND s.workspace_id=w;
  IF NOT FOUND THEN
   -- Internal random digest never leaves the database and has no corresponding browser bearer.
   scope_key:=encode(public.gen_random_bytes(32),'hex');
   INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at) VALUES(scope_key,w,actor,expiry);
   INSERT INTO os_v1.workspace_session_scopes(home_digest,workspace_id,scope_digest) VALUES(token_digest,w,scope_key);
  END IF;
 END IF;
 RETURN os_v1.board_request_v13(scope_key,w,d,b,op,p);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.organization_request(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) OWNER TO os_v1_executor;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.organization_request(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.organization_request(text,uuid,uuid,uuid,text,jsonb,boolean,uuid,uuid) TO os_v1_api;
COMMIT;
