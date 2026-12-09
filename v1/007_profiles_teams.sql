-- Work management personalization/directory slice. Additive; no seed users or teams.
BEGIN;
CREATE TABLE os_v1.member_profiles(
 workspace_id uuid NOT NULL,principal_id text NOT NULL,
 display_name text NOT NULL CHECK(length(btrim(display_name)) BETWEEN 1 AND 100),
 job_title text NOT NULL DEFAULT '' CHECK(length(job_title)<=120),
 theme text NOT NULL DEFAULT 'system' CHECK(theme IN ('light','dark','system')),
 avatar_jpeg text CHECK(avatar_jpeg IS NULL OR (length(avatar_jpeg) BETWEEN 4 AND 21848 AND avatar_jpeg ~ '^[A-Za-z0-9+/]+={0,2}$')),
 updated_at timestamptz NOT NULL DEFAULT statement_timestamp(),
 PRIMARY KEY(workspace_id,principal_id),
 FOREIGN KEY(workspace_id,principal_id) REFERENCES os_v1.memberships(workspace_id,principal_id)
);
CREATE TABLE os_v1.teams(
 workspace_id uuid NOT NULL REFERENCES os_v1.workspaces(id),id uuid NOT NULL DEFAULT gen_random_uuid(),
 name text NOT NULL CHECK(length(btrim(name)) BETWEEN 1 AND 100),
 description text NOT NULL DEFAULT '' CHECK(length(description)<=500),
 created_by text NOT NULL,created_at timestamptz NOT NULL DEFAULT statement_timestamp(),archived_at timestamptz,
 PRIMARY KEY(workspace_id,id),
 FOREIGN KEY(workspace_id,created_by) REFERENCES os_v1.memberships(workspace_id,principal_id)
);
CREATE UNIQUE INDEX team_active_name ON os_v1.teams(workspace_id,lower(name)) WHERE archived_at IS NULL;
CREATE TABLE os_v1.team_members(
 workspace_id uuid NOT NULL,team_id uuid NOT NULL,principal_id text NOT NULL,
 PRIMARY KEY(workspace_id,team_id,principal_id),
 FOREIGN KEY(workspace_id,team_id) REFERENCES os_v1.teams(workspace_id,id),
 FOREIGN KEY(workspace_id,principal_id) REFERENCES os_v1.memberships(workspace_id,principal_id)
);
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['member_profiles','teams','team_members'] LOOP
  EXECUTE format('ALTER TABLE os_v1.%I ENABLE ROW LEVEL SECURITY',t);
  EXECUTE format('ALTER TABLE os_v1.%I FORCE ROW LEVEL SECURITY',t);
  EXECUTE format('REVOKE ALL ON os_v1.%I FROM PUBLIC',t);
  EXECUTE format('GRANT SELECT,INSERT,UPDATE ON os_v1.%I TO os_v1_executor',t);
  EXECUTE format('CREATE POLICY executor_scoped_function ON os_v1.%I TO os_v1_executor USING(true) WITH CHECK(true)',t);
 END LOOP;
END $$;
GRANT DELETE ON os_v1.team_members TO os_v1_executor;
-- Scope, token expiration, revocation and active dataset checks are required for every op.
-- Teams are organizational metadata; never grant board/workspace access implicitly.
CREATE FUNCTION os_v1.board_request_v3(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE ctx jsonb; actor text; wr text; profile_name text; title text; appearance text; photo text; image_bytes bytea; tid uuid; member text; desc_text text; result jsonb;
BEGIN
 IF op NOT IN ('profile_read','profile_save','directory','team_list','team_create','team_update','team_add_member','team_remove_member','team_archive') THEN
  RETURN os_v1.board_request_v2(token_digest,w,d,b,op,p);
 END IF;
 IF b IS NOT NULL OR p IS NULL OR jsonb_typeof(p)<>'object' OR octet_length(p::text)>24000 THEN RAISE EXCEPTION 'invalid payload' USING ERRCODE='22023'; END IF;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 IF op NOT IN ('profile_read','directory','team_list') THEN
  PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d FOR UPDATE;
  ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 END IF;
 SELECT t.principal_id,m.role INTO actor,wr FROM os_v1.access_tokens t JOIN os_v1.memberships m ON m.workspace_id=t.workspace_id AND m.principal_id=t.principal_id
 WHERE t.digest=token_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
 IF op='profile_read' THEN
  SELECT jsonb_build_object('principal_id',actor,'display_name',coalesce(x.display_name,actor),'job_title',coalesce(x.job_title,''),'theme',coalesce(x.theme,'system'),'avatar_jpeg',x.avatar_jpeg,'saved',x.principal_id IS NOT NULL)
   INTO result FROM (SELECT 1) a LEFT JOIN os_v1.member_profiles x ON x.workspace_id=w AND x.principal_id=actor;
  RETURN result;
 END IF;
 IF op='profile_save' THEN
  IF EXISTS(SELECT 1 FROM jsonb_object_keys(p) k WHERE k NOT IN ('display_name','job_title','theme','avatar_jpeg')) THEN RAISE EXCEPTION 'invalid profile field' USING ERRCODE='22023'; END IF;
  profile_name:=btrim(coalesce(p->>'display_name',''));title:=btrim(coalesce(p->>'job_title',''));appearance:=p->>'theme';photo:=p->>'avatar_jpeg';
  IF length(profile_name) NOT BETWEEN 1 AND 100 OR length(title)>120 OR appearance IS NULL OR appearance NOT IN ('light','dark','system') OR profile_name ~ '[[:cntrl:]]' OR title ~ '[[:cntrl:]]' THEN RAISE EXCEPTION 'invalid profile' USING ERRCODE='22023'; END IF;
  IF photo IS NOT NULL THEN
   IF length(photo)>21848 OR photo !~ '^[A-Za-z0-9+/]+={0,2}$' THEN RAISE EXCEPTION 'invalid avatar' USING ERRCODE='22023'; END IF;
   image_bytes:=decode(photo,'base64');
   IF octet_length(image_bytes) NOT BETWEEN 4 AND 16384 OR substring(image_bytes from 1 for 3)<>decode('ffd8ff','hex') OR substring(image_bytes from octet_length(image_bytes)-1 for 2)<>decode('ffd9','hex') THEN RAISE EXCEPTION 'invalid avatar' USING ERRCODE='22023'; END IF;
  END IF;
  INSERT INTO os_v1.member_profiles(workspace_id,principal_id,display_name,job_title,theme,avatar_jpeg) VALUES(w,actor,profile_name,title,appearance,photo)
   ON CONFLICT(workspace_id,principal_id) DO UPDATE SET display_name=excluded.display_name,job_title=excluded.job_title,theme=excluded.theme,avatar_jpeg=excluded.avatar_jpeg,updated_at=statement_timestamp();
  RETURN jsonb_build_object('saved',true);
 END IF;
 IF op='team_list' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.name,q.id),'[]') INTO result FROM (
   SELECT x.id,x.name,x.description,coalesce((SELECT jsonb_agg(jsonb_build_object('principal_id',m.principal_id,'display_name',coalesce(pr.display_name,m.principal_id)) ORDER BY m.principal_id)
   FROM os_v1.team_members m LEFT JOIN os_v1.member_profiles pr ON pr.workspace_id=m.workspace_id AND pr.principal_id=m.principal_id WHERE m.workspace_id=w AND m.team_id=x.id),'[]') AS members
   FROM os_v1.teams x WHERE x.workspace_id=w AND x.archived_at IS NULL AND (wr='owner' OR EXISTS(SELECT 1 FROM os_v1.team_members m WHERE m.workspace_id=w AND m.team_id=x.id AND m.principal_id=actor)) ORDER BY x.name,x.id LIMIT 100
  ) q;
  RETURN result;
 END IF;
 IF wr<>'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
 IF op='directory' THEN
  SELECT coalesce(jsonb_agg(to_jsonb(q) ORDER BY q.display_name,q.principal_id),'[]') INTO result FROM (
   SELECT m.principal_id,m.role,coalesce(pr.display_name,m.principal_id) display_name,coalesce(pr.job_title,'') job_title FROM os_v1.memberships m LEFT JOIN os_v1.member_profiles pr ON pr.workspace_id=m.workspace_id AND pr.principal_id=m.principal_id WHERE m.workspace_id=w ORDER BY coalesce(pr.display_name,m.principal_id),m.principal_id LIMIT 250
  ) q;
  RETURN jsonb_build_object('members',result,'total',(SELECT count(*) FROM os_v1.memberships m WHERE m.workspace_id=w));
 END IF;
 IF op IN ('team_create','team_update') THEN
  profile_name:=btrim(coalesce(p->>'name',''));desc_text:=btrim(coalesce(p->>'description',''));
  IF length(profile_name) NOT BETWEEN 1 AND 100 OR length(desc_text)>500 OR profile_name ~ '[[:cntrl:]]' THEN RAISE EXCEPTION 'invalid team' USING ERRCODE='22023'; END IF;
 END IF;
 IF op='team_create' THEN
  IF (SELECT count(*) FROM os_v1.teams x WHERE x.workspace_id=w)>=100 THEN RAISE EXCEPTION 'team limit reached' USING ERRCODE='22023'; END IF;
  INSERT INTO os_v1.teams(workspace_id,name,description,created_by) VALUES(w,profile_name,desc_text,actor) RETURNING id INTO tid;
  RETURN jsonb_build_object('id',tid);
 END IF;
 tid:=(p->>'team_id')::uuid;
 IF NOT EXISTS(SELECT 1 FROM os_v1.teams x WHERE x.workspace_id=w AND x.id=tid AND x.archived_at IS NULL) THEN RAISE EXCEPTION 'invalid team' USING ERRCODE='22023'; END IF;
 IF op='team_update' THEN UPDATE os_v1.teams x SET name=profile_name,description=desc_text WHERE x.workspace_id=w AND x.id=tid;
 ELSIF op='team_archive' THEN UPDATE os_v1.teams x SET archived_at=statement_timestamp() WHERE x.workspace_id=w AND x.id=tid;
 ELSE
  member:=p->>'principal_id';
  IF NOT EXISTS(SELECT 1 FROM os_v1.memberships m WHERE m.workspace_id=w AND m.principal_id=member) THEN RAISE EXCEPTION 'invalid member' USING ERRCODE='22023'; END IF;
  IF op='team_add_member' THEN
   IF (SELECT count(*) FROM os_v1.team_members m WHERE m.workspace_id=w AND m.team_id=tid)>=250 THEN RAISE EXCEPTION 'team member limit' USING ERRCODE='22023'; END IF;
   INSERT INTO os_v1.team_members(workspace_id,team_id,principal_id) VALUES(w,tid,member) ON CONFLICT DO NOTHING;
  ELSE DELETE FROM os_v1.team_members m WHERE m.workspace_id=w AND m.team_id=tid AND m.principal_id=member;
  END IF;
 END IF;
 RETURN jsonb_build_object('id',tid);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v3(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v3(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v3(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
COMMIT;
