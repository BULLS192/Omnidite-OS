-- Board-scoped workdocs, authenticated intake forms, assignment inbox.
BEGIN;
CREATE TABLE os_v1.workdocs(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,id uuid NOT NULL DEFAULT gen_random_uuid(),
 title text NOT NULL CHECK(length(btrim(title)) BETWEEN 1 AND 180),body text NOT NULL DEFAULT '' CHECK(length(body)<=20000),
 revision integer NOT NULL DEFAULT 1 CHECK(revision>0),updated_by text NOT NULL,updated_at timestamptz NOT NULL DEFAULT statement_timestamp(),archived_at timestamptz,
 PRIMARY KEY(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id) REFERENCES os_v1.boards(workspace_id,dataset_id,id),
 FOREIGN KEY(workspace_id,updated_by) REFERENCES os_v1.memberships(workspace_id,principal_id)
);
CREATE TABLE os_v1.intake_forms(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,id uuid NOT NULL DEFAULT gen_random_uuid(),
 title text NOT NULL CHECK(length(btrim(title)) BETWEEN 1 AND 180),group_id uuid NOT NULL,fields jsonb NOT NULL,
 archived_at timestamptz,
 PRIMARY KEY(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,group_id) REFERENCES os_v1.groups(workspace_id,dataset_id,board_id,id)
);
CREATE TABLE os_v1.inbox_events(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,item_id uuid NOT NULL,id uuid NOT NULL DEFAULT gen_random_uuid(),
 recipient text NOT NULL,created_at timestamptz NOT NULL DEFAULT statement_timestamp(),read_at timestamptz,
 PRIMARY KEY(workspace_id,dataset_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,item_id) REFERENCES os_v1.items(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,recipient) REFERENCES os_v1.memberships(workspace_id,principal_id)
);
CREATE INDEX inbox_recipient ON os_v1.inbox_events(workspace_id,dataset_id,recipient,created_at DESC);
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['workdocs','intake_forms','inbox_events'] LOOP
 EXECUTE format('ALTER TABLE os_v1.%I ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE os_v1.%I FORCE ROW LEVEL SECURITY',t);
 EXECUTE format('REVOKE ALL ON os_v1.%I FROM PUBLIC',t);
 EXECUTE format('GRANT SELECT,INSERT,UPDATE ON os_v1.%I TO os_v1_executor',t);
 EXECUTE format('CREATE POLICY executor_active ON os_v1.%I TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=%I.workspace_id AND d.id=%I.dataset_id AND d.kind=''active'')) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=%I.workspace_id AND d.id=%I.dataset_id AND d.kind=''active''))',t,t,t,t,t);
 EXECUTE format('CREATE TRIGGER active_dataset_guard BEFORE INSERT OR UPDATE OR DELETE ON os_v1.%I FOR EACH ROW EXECUTE FUNCTION os_v1.guard_dataset_rows()',t);
 END LOOP;
END $$;
CREATE FUNCTION os_v1.board_request_v10(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE ctx jsonb;snap jsonb;actor text;did uuid;fid uuid;iid uuid;gid uuid;cid uuid;title_text text;body_text text;fields jsonb;entry jsonb;answers jsonb;answer jsonb;res jsonb;allowed jsonb;kind_text text;old_value jsonb;new_value jsonb;source_key text;rid uuid;rev int;
BEGIN
 IF op NOT IN ('read','set_cell','doc_save','doc_archive','form_create','form_archive','form_submit','inbox_list','inbox_read') THEN RETURN os_v1.board_request_v9(token_digest,w,d,b,op,p);END IF;
 IF p IS NULL OR jsonb_typeof(p)<>'object' OR octet_length(p::text)>100000 THEN RAISE EXCEPTION 'invalid payload' USING ERRCODE='22023';END IF;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 SELECT t.principal_id INTO actor FROM os_v1.access_tokens t JOIN os_v1.memberships m ON m.workspace_id=t.workspace_id AND m.principal_id=t.principal_id WHERE t.digest=token_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op NOT IN ('read','inbox_list') THEN
  PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d FOR UPDATE;
  ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 END IF;
 IF op IN ('inbox_list','inbox_read') THEN
  IF b IS NOT NULL THEN RAISE EXCEPTION 'invalid board' USING ERRCODE='22023';END IF;
  allowed:=os_v1.board_request(token_digest,w,d,NULL,'list','{}');
  IF op='inbox_read' THEN
   UPDATE os_v1.inbox_events x SET read_at=coalesce(x.read_at,statement_timestamp()) WHERE x.workspace_id=w AND x.dataset_id=d AND x.recipient=actor AND x.id=(p->>'event_id')::uuid AND EXISTS(SELECT 1 FROM jsonb_array_elements(allowed) j WHERE j->>'id'=x.board_id::text);
   IF NOT FOUND THEN RAISE EXCEPTION 'invalid event' USING ERRCODE='22023';END IF;
   RETURN jsonb_build_object('read',true);
  END IF;
  RETURN coalesce((SELECT jsonb_agg(to_jsonb(q) ORDER BY q.created_at DESC,q.id) FROM (
   SELECT x.id,x.board_id,x.item_id,i.name item_name,br.name board_name,x.created_at,x.read_at FROM os_v1.inbox_events x
   JOIN os_v1.items i ON (i.workspace_id,i.dataset_id,i.board_id,i.id)=(x.workspace_id,x.dataset_id,x.board_id,x.item_id)
   JOIN os_v1.boards br ON (br.workspace_id,br.dataset_id,br.id)=(x.workspace_id,x.dataset_id,x.board_id)
   WHERE x.workspace_id=w AND x.dataset_id=d AND x.recipient=actor AND coalesce(i.source_state,'')<>'deleted' AND EXISTS(SELECT 1 FROM jsonb_array_elements(allowed) j WHERE j->>'id'=x.board_id::text)
   ORDER BY x.created_at DESC,x.id LIMIT 100) q),'[]');
 END IF;
 IF b IS NULL THEN RAISE EXCEPTION 'invalid board' USING ERRCODE='22023';END IF;
 IF op='set_cell' THEN
  PERFORM os_v1.board_request(token_digest,w,d,b,'read','{}');
  cid:=(p->>'column_id')::uuid;iid:=(p->>'item_id')::uuid;
  SELECT x.kind INTO kind_text FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=cid;
  SELECT x.typed_value INTO old_value FROM os_v1.cell_values x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.item_id=iid AND x.column_id=cid;
  res:=os_v1.board_request_v9(token_digest,w,d,b,op,p);new_value:=p->'value';
  IF kind_text IN ('member','team') AND new_value IS DISTINCT FROM old_value AND jsonb_typeof(new_value)='string' THEN
   IF kind_text='member' THEN
    INSERT INTO os_v1.inbox_events(workspace_id,dataset_id,board_id,item_id,recipient) SELECT w,d,b,iid,new_value#>>'{}' WHERE new_value#>>'{}'<>actor AND (SELECT count(*) FROM os_v1.inbox_events x WHERE x.workspace_id=w AND x.dataset_id=d)<10000;
   ELSE
    INSERT INTO os_v1.inbox_events(workspace_id,dataset_id,board_id,item_id,recipient) SELECT w,d,b,iid,m.principal_id FROM os_v1.team_members m WHERE m.workspace_id=w AND m.team_id::text=new_value#>>'{}' AND m.principal_id<>actor LIMIT greatest(0,10000-(SELECT count(*) FROM os_v1.inbox_events x WHERE x.workspace_id=w AND x.dataset_id=d));
   END IF;
  END IF;
  RETURN res;
 END IF;
 snap:=os_v1.board_request_v9(token_digest,w,d,b,'read','{}');
 IF op='read' THEN
  RETURN snap||jsonb_build_object('workdocs',coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.id,'title',x.title,'body',x.body,'revision',x.revision,'updated_at',x.updated_at) ORDER BY x.title,x.id) FROM os_v1.workdocs x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.archived_at IS NULL),'[]'),
   'forms',coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.id,'title',x.title,'group_id',x.group_id,'fields',x.fields) ORDER BY x.title,x.id) FROM os_v1.intake_forms x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.archived_at IS NULL),'[]'));
 END IF;
 IF snap->>'editable' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op='doc_save' THEN
  did:=(p->>'doc_id')::uuid;title_text:=btrim(coalesce(p->>'title',''));body_text:=coalesce(p->>'body','');
  IF length(title_text) NOT BETWEEN 1 AND 180 OR length(body_text)>20000 THEN RAISE EXCEPTION 'invalid document' USING ERRCODE='22023';END IF;
  IF did IS NULL THEN
   IF (SELECT count(*) FROM os_v1.workdocs x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b)>=25 THEN RAISE EXCEPTION 'document limit' USING ERRCODE='22023';END IF;
   INSERT INTO os_v1.workdocs(workspace_id,dataset_id,board_id,title,body,updated_by) VALUES(w,d,b,title_text,body_text,actor) RETURNING id,revision INTO did,rev;
  ELSE
   UPDATE os_v1.workdocs x SET title=title_text,body=body_text,revision=x.revision+1,updated_by=actor,updated_at=statement_timestamp() WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=did AND x.archived_at IS NULL AND x.revision=(p->>'revision')::int RETURNING x.revision INTO rev;
   IF NOT FOUND THEN RAISE EXCEPTION 'document changed or unavailable' USING ERRCODE='40001';END IF;
  END IF;
  RETURN jsonb_build_object('id',did,'revision',rev);
 END IF;
 IF op='doc_archive' THEN
  UPDATE os_v1.workdocs x SET archived_at=statement_timestamp() WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=(p->>'doc_id')::uuid AND x.archived_at IS NULL AND x.revision=(p->>'revision')::int;
  IF NOT FOUND THEN RAISE EXCEPTION 'document changed or unavailable' USING ERRCODE='40001';END IF;RETURN jsonb_build_object('archived',true);
 END IF;
 IF op='form_create' THEN
  title_text:=btrim(coalesce(p->>'title',''));gid:=(p->>'group_id')::uuid;fields:=p->'fields';
  IF length(title_text) NOT BETWEEN 1 AND 180 OR jsonb_typeof(fields) IS DISTINCT FROM 'array' OR NOT EXISTS(SELECT 1 FROM os_v1.groups x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=gid) THEN RAISE EXCEPTION 'invalid form' USING ERRCODE='22023';END IF;
  IF jsonb_array_length(fields)>12 OR jsonb_array_length(fields)<>(SELECT count(DISTINCT j->>'column_id') FROM jsonb_array_elements(fields) j) OR (SELECT count(*) FROM os_v1.intake_forms x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b)>=25 THEN RAISE EXCEPTION 'form limit' USING ERRCODE='22023';END IF;
  FOR entry IN SELECT * FROM jsonb_array_elements(fields) LOOP
   IF jsonb_typeof(entry)<>'object' OR jsonb_typeof(entry->'required') IS DISTINCT FROM 'boolean' OR EXISTS(SELECT 1 FROM jsonb_object_keys(entry) k WHERE k NOT IN ('column_id','required')) OR NOT EXISTS(SELECT 1 FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id::text=entry->>'column_id' AND x.kind IN ('text','long_text')) THEN RAISE EXCEPTION 'invalid form field' USING ERRCODE='22023';END IF;
  END LOOP;
  INSERT INTO os_v1.intake_forms(workspace_id,dataset_id,board_id,title,group_id,fields) VALUES(w,d,b,title_text,gid,fields) RETURNING id INTO fid;RETURN jsonb_build_object('id',fid);
 END IF;
 fid:=(p->>'form_id')::uuid;
 IF op='form_archive' THEN
  UPDATE os_v1.intake_forms x SET archived_at=statement_timestamp() WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=fid AND x.archived_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'invalid form' USING ERRCODE='22023';END IF;RETURN jsonb_build_object('archived',true);
 END IF;
 SELECT x.group_id,x.fields INTO gid,fields FROM os_v1.intake_forms x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=fid AND x.archived_at IS NULL;
 IF NOT FOUND THEN RAISE EXCEPTION 'invalid form' USING ERRCODE='22023';END IF;
 title_text:=btrim(coalesce(p->>'name',''));answers:=p->'answers';rid:=(p->>'request_id')::uuid;
 IF rid IS NULL OR length(title_text) NOT BETWEEN 1 AND 180 OR jsonb_typeof(answers) IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid submission' USING ERRCODE='22023';END IF;
 source_key:='form:'||fid::text||':'||rid::text||':'||encode(sha256(convert_to(actor,'UTF8')),'hex');
 SELECT x.id INTO iid FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.source_id=source_key;
 IF FOUND THEN RETURN jsonb_build_object('id',iid,'reused',true);END IF;
 IF EXISTS(SELECT 1 FROM jsonb_object_keys(answers) k WHERE NOT EXISTS(SELECT 1 FROM jsonb_array_elements(fields) f WHERE f->>'column_id'=k)) THEN RAISE EXCEPTION 'unknown answer' USING ERRCODE='22023';END IF;
 FOR entry IN SELECT * FROM jsonb_array_elements(fields) LOOP
  answer:=answers->(entry->>'column_id');
  IF (entry->>'required')::boolean AND (answer IS NULL OR btrim(coalesce(answer#>>'{}',''))='') OR (answer IS NOT NULL AND (jsonb_typeof(answer)<>'string' OR length(answer#>>'{}')>4000)) THEN RAISE EXCEPTION 'invalid answer' USING ERRCODE='22023';END IF;
 END LOOP;
 INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,name,source_id) VALUES(w,d,b,gid,title_text,source_key) RETURNING id INTO iid;
 FOR entry IN SELECT * FROM jsonb_array_elements(fields) LOOP
  answer:=answers->(entry->>'column_id');
  IF answer IS NOT NULL THEN PERFORM os_v1.board_request_v9(token_digest,w,d,b,'set_cell',jsonb_build_object('item_id',iid,'column_id',entry->>'column_id','value',answer));END IF;
 END LOOP;
 RETURN jsonb_build_object('id',iid,'reused',false);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v10(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v10(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v10(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
COMMIT;
