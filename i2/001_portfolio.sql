-- I2 isolated migration; apply with schema-owner role, never application login.
BEGIN;
CREATE SCHEMA os_i2;
REVOKE ALL ON SCHEMA os_i2 FROM PUBLIC;
DO $$ BEGIN
 IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='os_i2_reader') THEN CREATE ROLE os_i2_reader NOLOGIN; END IF;
 IF NOT EXISTS (SELECT 1 FROM pg_roles WHERE rolname='os_i2_operator') THEN CREATE ROLE os_i2_operator NOLOGIN; END IF;
END $$;
GRANT USAGE ON SCHEMA os_i2 TO os_i2_reader,os_i2_operator;
CREATE TABLE os_i2.workspaces(id text PRIMARY KEY CHECK(id~'^[A-Za-z0-9_-]{1,100}$'));
CREATE TABLE os_i2.versions(
 workspace_id text NOT NULL REFERENCES os_i2.workspaces(id), revision integer NOT NULL CHECK(revision>0),
 captured_at timestamptz NOT NULL DEFAULT date_trunc('milliseconds',clock_timestamp()),
 source_hash text NOT NULL CHECK(source_hash~'^[0-9a-f]{64}$'), PRIMARY KEY(workspace_id,revision)
);
CREATE TABLE os_i2.project_versions(
 workspace_id text NOT NULL, revision integer NOT NULL,
 id text NOT NULL CHECK(id~'^[A-Za-z0-9_-]{1,100}$'),
 title text NOT NULL CHECK(length(title) BETWEEN 1 AND 180 AND title=btrim(title) AND title!~'[[:cntrl:]]'),
 status text NOT NULL CHECK(status IN ('planned','active','on_hold','completed')),
 priority text NOT NULL CHECK(priority IN ('P0','P1','P2','P3')),
 progress integer NOT NULL CHECK(progress BETWEEN 0 AND 100),
 milestone_total integer,milestone_completed integer,
 source_updated_at timestamptz NOT NULL,
 CHECK((milestone_total IS NULL AND milestone_completed IS NULL) OR
 (milestone_total IS NOT NULL AND milestone_completed IS NOT NULL AND milestone_total BETWEEN 0 AND 100000 AND milestone_completed BETWEEN 0 AND milestone_total)),
 PRIMARY KEY(workspace_id,revision,id),
 FOREIGN KEY(workspace_id,revision) REFERENCES os_i2.versions(workspace_id,revision)
);
CREATE TABLE os_i2.grants(
 token_digest text PRIMARY KEY CHECK(token_digest~'^[0-9a-f]{64}$'),
 workspace_id text NOT NULL REFERENCES os_i2.workspaces(id), expires_at timestamptz NOT NULL,
 revoked_at timestamptz
);
REVOKE ALL ON ALL TABLES IN SCHEMA os_i2 FROM PUBLIC,os_i2_reader,os_i2_operator;
CREATE FUNCTION os_i2.current_snapshot(w text) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT jsonb_build_object('schema','omnidite.os.portfolio.v1','source','omnidite-os','workspace_id',v.workspace_id,'revision',v.revision,
 'captured_at',to_char(v.captured_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
 'projects',coalesce((SELECT jsonb_agg(jsonb_build_object('id',p.id,'title',p.title,'status',p.status,'priority',p.priority,'progress',p.progress,
 'milestone_total',p.milestone_total,'milestone_completed',p.milestone_completed,
 'source_updated_at',to_char(p.source_updated_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')) ORDER BY p.id COLLATE "C")
 FROM os_i2.project_versions p WHERE p.workspace_id=v.workspace_id AND p.revision=v.revision),'[]'::jsonb))
 FROM os_i2.versions v WHERE v.workspace_id=w ORDER BY v.revision DESC LIMIT 1
$$;
-- Returns an authorization bit separately from "authorized but no snapshot".
CREATE FUNCTION os_i2.read_snapshot(w text,d text) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT CASE WHEN EXISTS(SELECT 1 FROM os_i2.grants g WHERE g.workspace_id=w AND g.token_digest=d AND g.revoked_at IS NULL AND g.expires_at>statement_timestamp())
 THEN jsonb_build_object('authorized',true,'snapshot',os_i2.current_snapshot(w)) ELSE jsonb_build_object('authorized',false) END
$$;
CREATE FUNCTION os_i2.publish(w text,expected integer,manifest jsonb,source_hash text) RETURNS jsonb
LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE n integer; captured timestamptz; item jsonb;
BEGIN
 IF expected IS NULL OR expected<0 OR source_hash IS NULL OR source_hash!~'^[0-9a-f]{64}$' OR jsonb_typeof(manifest) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid manifest' USING ERRCODE='22023'; END IF;
 IF jsonb_array_length(manifest)>200 OR octet_length(manifest::text)>256000 THEN RAISE EXCEPTION 'manifest limit' USING ERRCODE='22023'; END IF;
 PERFORM 1 FROM os_i2.workspaces WHERE id=w FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'workspace not authorized' USING ERRCODE='42501'; END IF;
 SELECT coalesce(max(revision),0) INTO n FROM os_i2.versions WHERE workspace_id=w;
 IF n<>expected THEN RAISE EXCEPTION 'revision conflict' USING ERRCODE='40001'; END IF;
 captured:=date_trunc('milliseconds',clock_timestamp());
 FOR item IN SELECT value FROM jsonb_array_elements(manifest) LOOP
  IF jsonb_typeof(item)<>'object' OR NOT (item ?& ARRAY['id','title','status','priority','progress','milestone_total','milestone_completed','source_updated_at']) THEN RAISE EXCEPTION 'invalid fields' USING ERRCODE='22023'; END IF;
  IF (SELECT count(*) FROM jsonb_object_keys(item))<>8 OR
   EXISTS(SELECT 1 FROM unnest(ARRAY['id','title','status','priority','source_updated_at']) AS k WHERE jsonb_typeof(item->k)<>'string') OR
   jsonb_typeof(item->'progress')<>'number' OR (item->>'progress')!~'^[0-9]+$' OR
   NOT ((item->'milestone_total'='null'::jsonb AND item->'milestone_completed'='null'::jsonb) OR
   (jsonb_typeof(item->'milestone_total')='number' AND jsonb_typeof(item->'milestone_completed')='number' AND (item->>'milestone_total')~'^[0-9]+$' AND (item->>'milestone_completed')~'^[0-9]+$')) OR
   (item->>'source_updated_at')!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3}Z$' OR
   (item->>'source_updated_at')::timestamptz>captured OR
   to_char((item->>'source_updated_at')::timestamptz AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')<>item->>'source_updated_at'
   THEN RAISE EXCEPTION 'invalid project projection' USING ERRCODE='22023'; END IF;
 END LOOP;
 INSERT INTO os_i2.versions(workspace_id,revision,captured_at,source_hash) VALUES(w,n+1,captured,source_hash);
 INSERT INTO os_i2.project_versions(workspace_id,revision,id,title,status,priority,progress,milestone_total,milestone_completed,source_updated_at)
 SELECT w,n+1,x.id,x.title,x.status,x.priority,x.progress,x.milestone_total,x.milestone_completed,x.source_updated_at
 FROM jsonb_to_recordset(manifest) AS x(id text,title text,status text,priority text,progress integer,milestone_total integer,milestone_completed integer,source_updated_at timestamptz);
 RETURN os_i2.current_snapshot(w);
END $$;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA os_i2 FROM PUBLIC,os_i2_reader,os_i2_operator;
GRANT EXECUTE ON FUNCTION os_i2.read_snapshot(text,text) TO os_i2_reader;
GRANT EXECUTE ON FUNCTION os_i2.current_snapshot(text),os_i2.publish(text,integer,jsonb,text) TO os_i2_operator;
COMMIT;
