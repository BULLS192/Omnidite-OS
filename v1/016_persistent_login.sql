-- Persistent sign-in; recovery tokens remain intact. Credentials never stored in plaintext.
BEGIN;
CREATE EXTENSION IF NOT EXISTS pgcrypto WITH SCHEMA public;
CREATE TABLE os_v1.login_accounts(
 workspace_id uuid NOT NULL,principal_id text NOT NULL,email text NOT NULL,password_hash text NOT NULL,
 failed_attempts int NOT NULL DEFAULT 0,locked_until timestamptz,
 PRIMARY KEY(workspace_id,principal_id),UNIQUE(workspace_id,email),
 FOREIGN KEY(workspace_id,principal_id) REFERENCES os_v1.memberships(workspace_id,principal_id)
);
CREATE TABLE os_v1.login_sessions(
 digest text PRIMARY KEY REFERENCES os_v1.access_tokens(digest),
 recovery_digest text REFERENCES os_v1.access_tokens(digest),
 created_at timestamptz NOT NULL DEFAULT statement_timestamp()
);
CREATE TABLE os_v1.login_limits(
 workspace_id uuid PRIMARY KEY REFERENCES os_v1.workspaces(id),
 window_start timestamptz NOT NULL DEFAULT statement_timestamp(),attempts int NOT NULL DEFAULT 0
);
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['login_accounts','login_sessions','login_limits'] LOOP
 EXECUTE format('ALTER TABLE os_v1.%I ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE os_v1.%I FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('REVOKE ALL ON os_v1.%I FROM PUBLIC',t);
 EXECUTE format('GRANT SELECT,INSERT,UPDATE ON os_v1.%I TO os_v1_executor',t);
 EXECUTE format('CREATE POLICY executor_auth ON os_v1.%I TO os_v1_executor USING(true) WITH CHECK(true)',t);
 END LOOP;
END $$;
GRANT INSERT,UPDATE(revoked_at) ON os_v1.access_tokens TO os_v1_executor;
CREATE POLICY executor_session_insert ON os_v1.access_tokens FOR INSERT TO os_v1_executor WITH CHECK(true);
CREATE POLICY executor_session_revoke ON os_v1.access_tokens FOR UPDATE TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.login_sessions s WHERE s.digest=access_tokens.digest)) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.login_sessions s WHERE s.digest=access_tokens.digest));
CREATE FUNCTION os_v1.auth_request(action text,credential_digest text,new_digest text,w uuid,d uuid,email_input text,password_input text,cookie_mode boolean)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE actor text; expiry timestamptz; parent_digest text; has_session boolean; acct record; normalized text; lim int;
BEGIN
 IF NOT EXISTS(SELECT 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d AND x.kind='active') THEN RETURN jsonb_build_object('ok',false);END IF;
 IF action='login' THEN
  normalized:=lower(btrim(coalesce(email_input,'')));
  IF length(normalized)>254 OR normalized !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' OR octet_length(coalesce(password_input,'')) NOT BETWEEN 12 AND 72 THEN RETURN jsonb_build_object('ok',false);END IF;
  INSERT INTO os_v1.login_limits(workspace_id) VALUES(w) ON CONFLICT DO NOTHING;
  UPDATE os_v1.login_limits x SET attempts=CASE WHEN x.window_start<statement_timestamp()-interval '15 minutes' THEN 1 ELSE x.attempts+1 END,window_start=CASE WHEN x.window_start<statement_timestamp()-interval '15 minutes' THEN statement_timestamp() ELSE x.window_start END WHERE x.workspace_id=w RETURNING attempts INTO lim;
  IF lim>60 THEN RETURN jsonb_build_object('ok',false);END IF;
  SELECT x.* INTO acct FROM os_v1.login_accounts x WHERE x.workspace_id=w AND x.email=normalized FOR UPDATE;
  IF NOT FOUND THEN RETURN jsonb_build_object('ok',false);END IF;
  IF acct.locked_until>statement_timestamp() THEN RETURN jsonb_build_object('ok',false);END IF;
  IF public.crypt(password_input,acct.password_hash)<>acct.password_hash THEN
   UPDATE os_v1.login_accounts x SET failed_attempts=CASE WHEN x.locked_until IS NOT NULL THEN 1 ELSE x.failed_attempts+1 END,locked_until=CASE WHEN x.locked_until IS NULL AND x.failed_attempts>=4 THEN statement_timestamp()+interval '15 minutes' ELSE NULL END WHERE x.workspace_id=w AND x.principal_id=acct.principal_id;
   RETURN jsonb_build_object('ok',false);
  END IF;
  UPDATE os_v1.login_accounts x SET failed_attempts=0,locked_until=NULL WHERE x.workspace_id=w AND x.principal_id=acct.principal_id;
  actor:=acct.principal_id;expiry:=statement_timestamp()+interval '30 days';parent_digest:=NULL;
 ELSE
  SELECT t.principal_id,t.expires_at,s.digest IS NOT NULL,s.recovery_digest INTO actor,expiry,has_session,parent_digest FROM os_v1.access_tokens t JOIN os_v1.memberships m ON m.workspace_id=t.workspace_id AND m.principal_id=t.principal_id LEFT JOIN os_v1.login_sessions s ON s.digest=t.digest
   WHERE t.digest=credential_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
  IF NOT FOUND OR has_session IS DISTINCT FROM cookie_mode OR (parent_digest IS NOT NULL AND NOT EXISTS(SELECT 1 FROM os_v1.access_tokens t WHERE t.digest=parent_digest AND t.workspace_id=w AND t.principal_id=actor AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp())) THEN RETURN jsonb_build_object('ok',false);END IF;
  IF action='check' THEN RETURN jsonb_build_object('ok',true);END IF;
  IF action='logout' THEN
   IF has_session THEN UPDATE os_v1.access_tokens SET revoked_at=statement_timestamp() WHERE digest=credential_digest;END IF;
   RETURN jsonb_build_object('ok',true);
  END IF;
  IF action='account' THEN RETURN jsonb_build_object('ok',true,'email',(SELECT x.email FROM os_v1.login_accounts x WHERE x.workspace_id=w AND x.principal_id=actor));END IF;
  IF action='enroll' THEN
   normalized:=lower(btrim(coalesce(email_input,'')));
   IF length(normalized)>254 OR normalized !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' OR octet_length(coalesce(password_input,'')) NOT BETWEEN 12 AND 72 THEN RETURN jsonb_build_object('ok',false);END IF;
   INSERT INTO os_v1.login_accounts(workspace_id,principal_id,email,password_hash) VALUES(w,actor,normalized,public.crypt(password_input,public.gen_salt('bf',12))) ON CONFLICT DO NOTHING;
   IF NOT FOUND THEN RETURN jsonb_build_object('ok',false);END IF;
   RETURN jsonb_build_object('ok',true);
  END IF;
  IF action<>'exchange' OR has_session THEN RETURN jsonb_build_object('ok',false);END IF;
  parent_digest:=credential_digest;expiry:=least(expiry,statement_timestamp()+interval '30 days');
 END IF;
 IF new_digest IS NULL OR new_digest !~ '^[0-9a-f]{64}$' THEN RETURN jsonb_build_object('ok',false);END IF;
 IF (SELECT count(*) FROM os_v1.login_sessions s JOIN os_v1.access_tokens t ON t.digest=s.digest WHERE t.workspace_id=w AND t.principal_id=actor AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp())>=20 THEN RETURN jsonb_build_object('ok',false);END IF;
 INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at) VALUES(new_digest,w,actor,expiry);
 INSERT INTO os_v1.login_sessions(digest,recovery_digest) VALUES(new_digest,parent_digest);
 RETURN jsonb_build_object('ok',true,'max_age',greatest(0,floor(extract(epoch FROM expiry-statement_timestamp())))::int);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.auth_request(text,text,text,uuid,uuid,text,text,boolean) OWNER TO os_v1_executor;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.auth_request(text,text,text,uuid,uuid,text,text,boolean) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.auth_request(text,text,text,uuid,uuid,text,text,boolean) TO os_v1_api;
COMMIT;
