BEGIN;
CREATE SCHEMA os_i4;
REVOKE ALL ON SCHEMA os_i4 FROM PUBLIC;
GRANT USAGE ON SCHEMA os_i4 TO os_i2_reader,os_i3_publisher;
CREATE TABLE os_i4.versions(
 workspace_id text NOT NULL,revision integer NOT NULL CHECK(revision>0),portfolio_revision integer NOT NULL,
 captured_at timestamptz NOT NULL DEFAULT date_trunc('milliseconds',clock_timestamp()),fingerprint text NOT NULL CHECK(fingerprint~'^[a-f0-9]{64}$'),actor_ref uuid NOT NULL,
 PRIMARY KEY(workspace_id,revision),FOREIGN KEY(workspace_id,portfolio_revision) REFERENCES os_i2.versions(workspace_id,revision));
CREATE TABLE os_i4.milestones(
 workspace_id text NOT NULL,revision integer NOT NULL,id text NOT NULL CHECK(id~'^[A-Za-z0-9_-]{1,100}$'),project_id text NOT NULL,
 title text NOT NULL CHECK(length(title) BETWEEN 1 AND 180 AND title=btrim(title) AND title!~'[[:cntrl:]]'),
 status text NOT NULL CHECK(status IN ('planned','active','blocked','completed','cancelled')),progress integer NOT NULL CHECK(progress BETWEEN 0 AND 100 AND ((status='completed')=(progress=100))),
 due_date date,source_updated_at timestamptz NOT NULL,PRIMARY KEY(workspace_id,revision,id),UNIQUE(workspace_id,revision,id,project_id),FOREIGN KEY(workspace_id,revision) REFERENCES os_i4.versions(workspace_id,revision));
CREATE TABLE os_i4.tasks(LIKE os_i4.milestones INCLUDING DEFAULTS INCLUDING CONSTRAINTS);
ALTER TABLE os_i4.tasks ADD PRIMARY KEY(workspace_id,revision,id),ADD UNIQUE(workspace_id,revision,id,project_id),ADD FOREIGN KEY(workspace_id,revision) REFERENCES os_i4.versions(workspace_id,revision),ADD COLUMN milestone_id text,ADD FOREIGN KEY(workspace_id,revision,milestone_id,project_id) REFERENCES os_i4.milestones(workspace_id,revision,id,project_id);
CREATE TABLE os_i4.dependencies(workspace_id text NOT NULL,revision integer NOT NULL,project_id text NOT NULL,task_id text NOT NULL,depends_on text NOT NULL CHECK(task_id<>depends_on),
 PRIMARY KEY(workspace_id,revision,task_id,depends_on),FOREIGN KEY(workspace_id,revision,task_id,project_id) REFERENCES os_i4.tasks(workspace_id,revision,id,project_id),FOREIGN KEY(workspace_id,revision,depends_on,project_id) REFERENCES os_i4.tasks(workspace_id,revision,id,project_id));
REVOKE ALL ON ALL TABLES IN SCHEMA os_i4 FROM PUBLIC,os_i2_reader,os_i3_publisher;
CREATE FUNCTION os_i4.current_snapshot(w text) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT jsonb_build_object('schema','omnidite.os.execution.v1','source','omnidite-os','workspace_id',v.workspace_id,'portfolio_revision',v.portfolio_revision,'revision',v.revision,'captured_at',to_char(v.captured_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),
 'milestones',coalesce((SELECT jsonb_agg(jsonb_build_object('id',m.id,'project_id',m.project_id,'title',m.title,'status',m.status,'progress',m.progress,'due_date',to_char(m.due_date,'YYYY-MM-DD'),'source_updated_at',to_char(m.source_updated_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"')) ORDER BY m.id COLLATE "C") FROM os_i4.milestones m WHERE m.workspace_id=w AND m.revision=v.revision),'[]'::jsonb),
 'tasks',coalesce((SELECT jsonb_agg(jsonb_build_object('id',t.id,'project_id',t.project_id,'title',t.title,'status',t.status,'progress',t.progress,'due_date',to_char(t.due_date,'YYYY-MM-DD'),'source_updated_at',to_char(t.source_updated_at AT TIME ZONE 'UTC','YYYY-MM-DD"T"HH24:MI:SS.MS"Z"'),'milestone_id',t.milestone_id,'depends_on',coalesce((SELECT jsonb_agg(d.depends_on ORDER BY d.depends_on COLLATE "C") FROM os_i4.dependencies d WHERE d.workspace_id=w AND d.revision=v.revision AND d.task_id=t.id),'[]'::jsonb)) ORDER BY t.id COLLATE "C") FROM os_i4.tasks t WHERE t.workspace_id=w AND t.revision=v.revision),'[]'::jsonb))
 FROM os_i4.versions v WHERE v.workspace_id=w ORDER BY v.revision DESC LIMIT 1
$$;
CREATE FUNCTION os_i4.read_snapshot(w text,d text) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT CASE WHEN EXISTS(SELECT 1 FROM os_i2.grants g WHERE g.workspace_id=w AND g.token_digest=d AND g.revoked_at IS NULL AND g.expires_at>statement_timestamp()) THEN jsonb_build_object('authorized',true,'snapshot',os_i4.current_snapshot(w)) ELSE jsonb_build_object('authorized',false) END
$$;
CREATE FUNCTION os_i4.preview(w text,d text) RETURNS jsonb LANGUAGE sql STABLE SECURITY DEFINER SET search_path='' AS $$
 SELECT CASE WHEN EXISTS(SELECT 1 FROM os_i3.grants g WHERE g.workspace_id=w AND g.token_digest=d AND g.revoked_at IS NULL AND g.expires_at>statement_timestamp()) THEN jsonb_build_object('authorized',true,'snapshot',os_i4.current_snapshot(w),'portfolio',os_i2.current_snapshot(w)) ELSE jsonb_build_object('authorized',false) END
$$;
CREATE FUNCTION os_i4.publish(w text,d text,expected integer,pr integer,ms jsonb,ts jsonb,f text,a uuid) RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE n integer; captured timestamptz; item jsonb; k text;
BEGIN
 PERFORM 1 FROM os_i3.grants g WHERE g.workspace_id=w AND g.token_digest=d AND g.revoked_at IS NULL AND g.expires_at>clock_timestamp() FOR SHARE;
 IF NOT FOUND THEN RAISE EXCEPTION 'Unauthorized' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM os_i2.workspaces WHERE id=w FOR UPDATE;
 IF NOT FOUND OR expected IS NULL OR pr IS NULL OR pr IS DISTINCT FROM (SELECT max(revision) FROM os_i2.versions WHERE workspace_id=w) THEN RAISE EXCEPTION 'Portfolio conflict' USING ERRCODE='40001'; END IF;
 SELECT coalesce(max(revision),0) INTO n FROM os_i4.versions WHERE workspace_id=w;
 IF n<>expected THEN RAISE EXCEPTION 'Execution revision conflict' USING ERRCODE='40001'; END IF;
 IF a IS NULL OR f IS NULL OR f!~'^[a-f0-9]{64}$' OR jsonb_typeof(ms) IS DISTINCT FROM 'array' OR jsonb_typeof(ts) IS DISTINCT FROM 'array' OR jsonb_array_length(ms)>400 OR jsonb_array_length(ts)>400 OR octet_length(ms::text)+octet_length(ts::text)>300000 THEN RAISE EXCEPTION 'Invalid execution manifest' USING ERRCODE='22023'; END IF;
 captured:=date_trunc('milliseconds',clock_timestamp());
 FOR item,k IN SELECT value,'m' FROM jsonb_array_elements(ms) UNION ALL SELECT value,'t' FROM jsonb_array_elements(ts) LOOP
 IF jsonb_typeof(item)<>'object' OR NOT(item ?& ARRAY['id','project_id','title','status','progress','due_date','source_updated_at']) OR (SELECT count(*) FROM jsonb_object_keys(item))<>(CASE WHEN k='m' THEN 7 ELSE 9 END) OR
 EXISTS(SELECT 1 FROM unnest(ARRAY['id','project_id','title','status','source_updated_at']) x WHERE jsonb_typeof(item->x)<>'string') OR
 jsonb_typeof(item->'progress')<>'number' OR (item->>'progress')!~'^[0-9]{1,3}$' OR
 NOT(item->'due_date'='null'::jsonb OR (jsonb_typeof(item->'due_date')='string' AND (item->>'due_date')~'^[0-9]{4}-[0-9]{2}-[0-9]{2}$')) OR
 (item->>'source_updated_at')!~'^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3}Z$' OR (item->>'source_updated_at')::timestamptz>captured OR
 NOT EXISTS(SELECT 1 FROM os_i2.project_versions p WHERE p.workspace_id=w AND p.revision=pr AND p.id=item->>'project_id') THEN RAISE EXCEPTION 'Invalid execution projection' USING ERRCODE='22023'; END IF;
 IF k='t' THEN
 IF NOT(item ?& ARRAY['milestone_id','depends_on']) OR NOT(item->'milestone_id'='null'::jsonb OR jsonb_typeof(item->'milestone_id')='string') OR jsonb_typeof(item->'depends_on')<>'array' OR jsonb_array_length(item->'depends_on')>50 OR EXISTS(SELECT 1 FROM jsonb_array_elements(item->'depends_on') x WHERE jsonb_typeof(x)<>'string') THEN RAISE EXCEPTION 'Invalid dependencies' USING ERRCODE='22023'; END IF;
 END IF;
 END LOOP;
 INSERT INTO os_i4.versions VALUES(w,n+1,pr,captured,f,a);
 INSERT INTO os_i4.milestones SELECT w,n+1,x.id,x.project_id,x.title,x.status,x.progress,x.due_date,x.source_updated_at FROM jsonb_to_recordset(ms) x(id text,project_id text,title text,status text,progress integer,due_date date,source_updated_at timestamptz);
 INSERT INTO os_i4.tasks(workspace_id,revision,id,project_id,title,status,progress,due_date,source_updated_at,milestone_id) SELECT w,n+1,x.id,x.project_id,x.title,x.status,x.progress,x.due_date,x.source_updated_at,x.milestone_id FROM jsonb_to_recordset(ts) x(id text,project_id text,title text,status text,progress integer,due_date date,source_updated_at timestamptz,milestone_id text);
 INSERT INTO os_i4.dependencies SELECT w,n+1,x->>'project_id',x->>'id',y FROM jsonb_array_elements(ts) x CROSS JOIN LATERAL jsonb_array_elements_text(x->'depends_on') y;
 IF EXISTS(WITH RECURSIVE reach(a,b) AS (SELECT task_id,depends_on FROM os_i4.dependencies WHERE workspace_id=w AND revision=n+1 UNION SELECT r.a,d.depends_on FROM reach r JOIN os_i4.dependencies d ON d.workspace_id=w AND d.revision=n+1 AND d.task_id=r.b) SELECT 1 FROM reach r WHERE r.a=r.b) THEN RAISE EXCEPTION 'Dependency cycle' USING ERRCODE='22023'; END IF;
 IF EXISTS(SELECT 1 FROM os_i4.dependencies e JOIN os_i4.tasks t ON (t.workspace_id,t.revision,t.id)=(e.workspace_id,e.revision,e.task_id) JOIN os_i4.tasks p ON (p.workspace_id,p.revision,p.id)=(e.workspace_id,e.revision,e.depends_on) WHERE e.workspace_id=w AND e.revision=n+1 AND t.status='completed' AND p.status<>'completed') OR EXISTS(SELECT 1 FROM os_i4.milestones m JOIN os_i4.tasks t ON (t.workspace_id,t.revision,t.milestone_id)=(m.workspace_id,m.revision,m.id) WHERE m.workspace_id=w AND m.revision=n+1 AND m.status='completed' AND t.status NOT IN ('completed','cancelled')) THEN RAISE EXCEPTION 'Completion conflict' USING ERRCODE='22023'; END IF;
 IF EXISTS(SELECT 1 FROM os_i2.project_versions p WHERE p.workspace_id=w AND p.revision=pr AND p.milestone_total IS NOT NULL AND (p.milestone_total<>(SELECT count(*) FROM os_i4.milestones m WHERE m.workspace_id=w AND m.revision=n+1 AND m.project_id=p.id) OR p.milestone_completed<>(SELECT count(*) FROM os_i4.milestones m WHERE m.workspace_id=w AND m.revision=n+1 AND m.project_id=p.id AND m.status='completed'))) THEN RAISE EXCEPTION 'Milestone count conflict' USING ERRCODE='22023'; END IF;
 RETURN os_i4.current_snapshot(w);
END $$;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA os_i4 FROM PUBLIC,os_i2_reader,os_i3_publisher;
GRANT EXECUTE ON FUNCTION os_i4.read_snapshot(text,text) TO os_i2_reader;
GRANT EXECUTE ON FUNCTION os_i4.preview(text,text),os_i4.publish(text,text,integer,integer,jsonb,jsonb,text,uuid) TO os_i3_publisher;
COMMIT;
