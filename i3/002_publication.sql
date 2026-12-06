-- I3 separate, scoped publication authority; no I2 reader privileges changed.
BEGIN;
CREATE SCHEMA os_i3;
REVOKE ALL ON SCHEMA os_i3 FROM PUBLIC;
DO $$ BEGIN
 IF NOT EXISTS(SELECT 1 FROM pg_roles WHERE rolname='os_i3_publisher') THEN CREATE ROLE os_i3_publisher NOLOGIN; END IF;
END $$;
GRANT USAGE ON SCHEMA os_i3 TO os_i3_publisher;
CREATE TABLE os_i3.grants(
 token_digest text PRIMARY KEY CHECK(token_digest~'^[0-9a-f]{64}$'),
 workspace_id text NOT NULL REFERENCES os_i2.workspaces(id),expires_at timestamptz NOT NULL,revoked_at timestamptz
);
CREATE TABLE os_i3.publications(
 workspace_id text NOT NULL,revision integer NOT NULL,actor_ref uuid NOT NULL,manifest_hash text NOT NULL CHECK(manifest_hash~'^[0-9a-f]{64}$'),
 published_at timestamptz NOT NULL DEFAULT clock_timestamp(),PRIMARY KEY(workspace_id,revision),
 FOREIGN KEY(workspace_id,revision) REFERENCES os_i2.versions(workspace_id,revision)
);
REVOKE ALL ON ALL TABLES IN SCHEMA os_i3 FROM PUBLIC,os_i3_publisher,os_i2_reader,os_i2_operator;
CREATE FUNCTION os_i3.preview(w text,d text) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT CASE WHEN EXISTS(SELECT 1 FROM os_i3.grants g WHERE g.workspace_id=w AND g.token_digest=d AND g.revoked_at IS NULL AND g.expires_at>statement_timestamp())
 THEN jsonb_build_object('authorized',true,'snapshot',os_i2.current_snapshot(w)) ELSE jsonb_build_object('authorized',false) END
$$;
CREATE FUNCTION os_i3.publish(w text,d text,expected integer,manifest jsonb,manifest_hash text,actor_ref uuid) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE out jsonb;
BEGIN
 PERFORM 1 FROM os_i3.grants g WHERE g.workspace_id=w AND g.token_digest=d AND g.revoked_at IS NULL AND g.expires_at>clock_timestamp() FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Publication not authorized' USING ERRCODE='42501'; END IF;
 IF actor_ref IS NULL THEN RAISE EXCEPTION 'Actor reference required' USING ERRCODE='22023'; END IF;
 out:=os_i2.publish(w,expected,manifest,manifest_hash);
 INSERT INTO os_i3.publications(workspace_id,revision,actor_ref,manifest_hash) VALUES(w,(out->>'revision')::integer,actor_ref,manifest_hash);
 RETURN out;
END $$;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA os_i3 FROM PUBLIC,os_i3_publisher,os_i2_reader,os_i2_operator;
GRANT EXECUTE ON FUNCTION os_i3.preview(text,text),os_i3.publish(text,text,integer,jsonb,text,uuid) TO os_i3_publisher;
COMMIT;
