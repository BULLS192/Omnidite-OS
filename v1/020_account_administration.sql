-- One-time invitation and offline recovery codes. No email provider or new paid dependency.
BEGIN;
CREATE TABLE os_v1.account_codes(
 workspace_id uuid NOT NULL REFERENCES os_v1.workspaces(id),
 id uuid NOT NULL DEFAULT gen_random_uuid(),digest text NOT NULL UNIQUE CHECK(digest ~ '^[0-9a-f]{64}$'),
 kind text NOT NULL CHECK(kind IN ('invite','recovery')),email text NOT NULL,
 principal_id text,role text CHECK(role IN ('editor','viewer')),
 created_by text NOT NULL,created_at timestamptz NOT NULL DEFAULT statement_timestamp(),expires_at timestamptz NOT NULL,
 consumed_at timestamptz,revoked_at timestamptz,
 PRIMARY KEY(workspace_id,id),FOREIGN KEY(workspace_id,created_by) REFERENCES os_v1.memberships(workspace_id,principal_id),
 CHECK((kind='invite' AND principal_id IS NULL AND role IS NOT NULL) OR (kind='recovery' AND principal_id IS NOT NULL AND role IS NULL))
);
ALTER TABLE os_v1.account_codes ENABLE ROW LEVEL SECURITY;
ALTER TABLE os_v1.account_codes FORCE ROW LEVEL SECURITY;
REVOKE ALL ON os_v1.account_codes FROM PUBLIC;
GRANT SELECT,INSERT,UPDATE ON os_v1.account_codes TO os_v1_executor;
CREATE POLICY executor_account_codes ON os_v1.account_codes TO os_v1_executor USING(true) WITH CHECK(true);
CREATE FUNCTION os_v1.account_request(action text,credential_digest text,issued_digest text,submitted_digest text,w uuid,d uuid,p jsonb,cookie_mode boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor text;actor_role text;email_text text;role_text text;password_text text;name_text text;rec record;acct record;lim int;pid text;code_id uuid;rows_json jsonb;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d AND x.kind='active') OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>4096 THEN RETURN jsonb_build_object('ok',false);END IF;
 IF EXISTS(SELECT 1 FROM os_v1.organization_workspaces x WHERE x.workspace_id=w) THEN RETURN jsonb_build_object('ok',false);END IF;
 email_text:=lower(btrim(coalesce(p->>'email','')));password_text:=coalesce(p->>'password','');
 IF action IN ('invite_accept','recover','recovery_create') THEN
  -- Serialize issuance/consumption and share the bounded login attempt budget.
  INSERT INTO os_v1.login_limits(workspace_id) VALUES(w) ON CONFLICT DO NOTHING;
  UPDATE os_v1.login_limits x SET attempts=CASE WHEN x.window_start<statement_timestamp()-interval '15 minutes' THEN 1 ELSE x.attempts+1 END,window_start=CASE WHEN x.window_start<statement_timestamp()-interval '15 minutes' THEN statement_timestamp() ELSE x.window_start END WHERE x.workspace_id=w RETURNING attempts INTO lim;
  IF lim>60 THEN RETURN jsonb_build_object('ok',false);END IF;
 END IF;
 IF action IN ('invite_accept','recover') THEN
  IF length(email_text)>254 OR email_text !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' OR octet_length(password_text) NOT BETWEEN 12 AND 72 OR coalesce(submitted_digest,'') !~ '^[0-9a-f]{64}$' THEN RETURN jsonb_build_object('ok',false);END IF;
  PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d FOR UPDATE;
  SELECT x.* INTO rec FROM os_v1.account_codes x WHERE x.workspace_id=w AND x.digest=submitted_digest AND x.email=email_text AND x.kind=CASE WHEN action='invite_accept' THEN 'invite' ELSE 'recovery' END AND x.consumed_at IS NULL AND x.revoked_at IS NULL AND x.expires_at>statement_timestamp() FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok',false);END IF;
  IF action='invite_accept' THEN
   name_text:=btrim(coalesce(p->>'name',''));
   IF length(name_text) NOT BETWEEN 1 AND 100 OR name_text ~ '[[:cntrl:]]' OR EXISTS(SELECT 1 FROM os_v1.login_accounts x WHERE x.workspace_id=w AND x.email=email_text) OR NOT EXISTS(SELECT 1 FROM os_v1.memberships m WHERE m.workspace_id=w AND m.principal_id=rec.created_by AND m.role='owner') THEN RETURN jsonb_build_object('ok',false);END IF;
   pid:='member-'||gen_random_uuid()::text;
   INSERT INTO os_v1.memberships(workspace_id,principal_id,role) VALUES(w,pid,rec.role);
   INSERT INTO os_v1.login_accounts(workspace_id,principal_id,email,password_hash) VALUES(w,pid,email_text,public.crypt(password_text,public.gen_salt('bf',12)));
   INSERT INTO os_v1.member_profiles(workspace_id,principal_id,display_name) VALUES(w,pid,name_text);
  ELSE
   UPDATE os_v1.login_accounts x SET password_hash=public.crypt(password_text,public.gen_salt('bf',12)),failed_attempts=0,locked_until=NULL WHERE x.workspace_id=w AND x.principal_id=rec.principal_id AND x.email=email_text;
   IF NOT FOUND THEN RETURN jsonb_build_object('ok',false);END IF;
   -- Revoke all browser sessions; child scopes become unusable via root validation.
   UPDATE os_v1.access_tokens t SET revoked_at=statement_timestamp() WHERE t.workspace_id=w AND t.principal_id=rec.principal_id AND t.revoked_at IS NULL AND EXISTS(SELECT 1 FROM os_v1.login_sessions s WHERE s.digest=t.digest);
   UPDATE os_v1.account_codes x SET revoked_at=statement_timestamp() WHERE x.workspace_id=w AND x.kind='recovery' AND x.principal_id=rec.principal_id AND x.id<>rec.id AND x.consumed_at IS NULL AND x.revoked_at IS NULL;
  END IF;
  UPDATE os_v1.account_codes x SET consumed_at=statement_timestamp() WHERE x.workspace_id=w AND x.id=rec.id;
  RETURN jsonb_build_object('ok',true);
 END IF;
 IF os_v1.auth_request('check',credential_digest,NULL,w,d,NULL,NULL,cookie_mode)->>'ok' IS DISTINCT FROM 'true' THEN RETURN jsonb_build_object('ok',false);END IF;
 SELECT t.principal_id,m.role INTO actor,actor_role FROM os_v1.access_tokens t JOIN os_v1.memberships m ON m.workspace_id=t.workspace_id AND m.principal_id=t.principal_id WHERE t.digest=credential_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RETURN jsonb_build_object('ok',false);END IF;
 IF action LIKE 'invite_%' AND actor_role<>'owner' THEN RETURN jsonb_build_object('ok',false);END IF;
 IF action='invite_list' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.created_at DESC,q.id),'[]') INTO rows_json FROM (SELECT x.id,x.email,x.role,x.created_at,x.expires_at,CASE WHEN x.consumed_at IS NOT NULL THEN 'accepted' WHEN x.revoked_at IS NOT NULL THEN 'revoked' WHEN x.expires_at<=statement_timestamp() THEN 'expired' ELSE 'pending' END status FROM os_v1.account_codes x WHERE x.workspace_id=w AND x.kind='invite' ORDER BY x.created_at DESC,x.id LIMIT 100) q;
  RETURN jsonb_build_object('ok',true,'invitations',rows_json);
 END IF;
 IF action='recovery_status' THEN RETURN jsonb_build_object('ok',true,'active',EXISTS(SELECT 1 FROM os_v1.account_codes x WHERE x.workspace_id=w AND x.kind='recovery' AND x.principal_id=actor AND x.consumed_at IS NULL AND x.revoked_at IS NULL AND x.expires_at>statement_timestamp()));END IF;
 PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d FOR UPDATE;
 IF action='invite_revoke' THEN
  UPDATE os_v1.account_codes x SET revoked_at=statement_timestamp() WHERE x.workspace_id=w AND x.kind='invite' AND x.id=(p->>'id')::uuid AND x.consumed_at IS NULL AND x.revoked_at IS NULL;
  RETURN jsonb_build_object('ok',FOUND);
 END IF;
 IF action='recovery_revoke' THEN
  UPDATE os_v1.account_codes x SET revoked_at=statement_timestamp() WHERE x.workspace_id=w AND x.kind='recovery' AND x.principal_id=actor AND x.consumed_at IS NULL AND x.revoked_at IS NULL;
  RETURN jsonb_build_object('ok',true);
 END IF;
 IF coalesce(issued_digest,'') !~ '^[0-9a-f]{64}$' THEN RETURN jsonb_build_object('ok',false);END IF;
 IF action='invite_create' THEN
  role_text:=p->>'role';
  IF length(email_text)>254 OR email_text !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' OR role_text IS NULL OR role_text NOT IN ('editor','viewer') OR EXISTS(SELECT 1 FROM os_v1.login_accounts x WHERE x.workspace_id=w AND x.email=email_text) OR (SELECT count(*) FROM os_v1.account_codes x WHERE x.workspace_id=w AND x.kind='invite' AND x.consumed_at IS NULL AND x.revoked_at IS NULL AND x.expires_at>statement_timestamp())>=50 THEN RETURN jsonb_build_object('ok',false);END IF;
  UPDATE os_v1.account_codes x SET revoked_at=statement_timestamp() WHERE x.workspace_id=w AND x.kind='invite' AND x.email=email_text AND x.consumed_at IS NULL AND x.revoked_at IS NULL;
  INSERT INTO os_v1.account_codes(workspace_id,digest,kind,email,role,created_by,expires_at) VALUES(w,issued_digest,'invite',email_text,role_text,actor,statement_timestamp()+interval '48 hours') RETURNING id INTO code_id;
  RETURN jsonb_build_object('ok',true,'id',code_id);
 ELSIF action='recovery_create' THEN
  SELECT x.* INTO acct FROM os_v1.login_accounts x WHERE x.workspace_id=w AND x.principal_id=actor FOR UPDATE;
  IF NOT FOUND OR acct.locked_until>statement_timestamp() OR octet_length(password_text) NOT BETWEEN 12 AND 72 OR public.crypt(password_text,acct.password_hash)<>acct.password_hash THEN RETURN jsonb_build_object('ok',false);END IF;
  UPDATE os_v1.account_codes x SET revoked_at=statement_timestamp() WHERE x.workspace_id=w AND x.kind='recovery' AND x.principal_id=actor AND x.consumed_at IS NULL AND x.revoked_at IS NULL;
  INSERT INTO os_v1.account_codes(workspace_id,digest,kind,email,principal_id,created_by,expires_at) VALUES(w,issued_digest,'recovery',acct.email,actor,actor,statement_timestamp()+interval '365 days') RETURNING id INTO code_id;
  RETURN jsonb_build_object('ok',true,'id',code_id);
 END IF;
 RETURN jsonb_build_object('ok',false);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.account_request(text,text,text,text,uuid,uuid,jsonb,boolean) OWNER TO os_v1_executor;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.account_request(text,text,text,text,uuid,uuid,jsonb,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.account_request(text,text,text,text,uuid,uuid,jsonb,boolean) TO os_v1_api;
COMMIT;
