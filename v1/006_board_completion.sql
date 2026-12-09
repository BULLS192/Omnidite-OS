-- OS-03 completion: additive active-work-only capabilities. 004/005 remain unchanged.
BEGIN;
CREATE TABLE os_v1.item_dependencies(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,item_id uuid NOT NULL,predecessor_id uuid NOT NULL,
 PRIMARY KEY(workspace_id,dataset_id,board_id,item_id,predecessor_id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,item_id) REFERENCES os_v1.items(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,predecessor_id) REFERENCES os_v1.items(workspace_id,dataset_id,board_id,id),
 CHECK(item_id<>predecessor_id)
);
CREATE TABLE os_v1.attachment_blobs(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,attachment_id uuid NOT NULL,content bytea NOT NULL,
 PRIMARY KEY(workspace_id,dataset_id,board_id,attachment_id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,attachment_id) REFERENCES os_v1.attachments(workspace_id,dataset_id,board_id,id),
 CHECK(octet_length(content) BETWEEN 1 AND 262144)
);
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['item_dependencies','attachment_blobs'] LOOP
  EXECUTE format('ALTER TABLE os_v1.%I ENABLE ROW LEVEL SECURITY',t);
  EXECUTE format('ALTER TABLE os_v1.%I FORCE ROW LEVEL SECURITY',t);
  EXECUTE format('REVOKE ALL ON os_v1.%I FROM PUBLIC',t);
  EXECUTE format('GRANT SELECT,INSERT,DELETE ON os_v1.%I TO os_v1_executor',t);
  EXECUTE format('CREATE POLICY executor_active ON os_v1.%I TO os_v1_executor USING (EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=%I.workspace_id AND d.id=%I.dataset_id AND d.kind=''active'')) WITH CHECK (EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=%I.workspace_id AND d.id=%I.dataset_id AND d.kind=''active''))',t,t,t,t,t);
  EXECUTE format('CREATE TRIGGER active_dataset_guard BEFORE INSERT OR UPDATE OR DELETE ON os_v1.%I FOR EACH ROW EXECUTE FUNCTION os_v1.guard_dataset_rows()',t);
 END LOOP;
END $$;
CREATE FUNCTION os_v1.board_request_v2(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE snap jsonb; iid uuid; predecessor uuid; aid uuid; ids jsonb; entry jsonb; bytes bytea; filename text; item_count integer; a record; stored_bytes bigint; cycle_found boolean;
BEGIN
 IF p IS NULL OR jsonb_typeof(p)<>'object' OR octet_length(p::text)>360000 THEN RAISE EXCEPTION 'invalid payload' USING ERRCODE='22023'; END IF;
 IF op NOT IN ('read','bulk_set_cell','add_dependency','remove_dependency','upload_attachment','download_attachment','set_column_position','set_group_position','set_item_position') THEN
  RETURN os_v1.board_request(token_digest,w,d,b,op,p);
 END IF;
 snap:=os_v1.board_request(token_digest,w,d,b,'read','{}');
 IF op='read' THEN
  RETURN snap||jsonb_build_object('dependencies',coalesce((SELECT jsonb_agg(jsonb_build_object('item_id',x.item_id,'predecessor_id',x.predecessor_id))
    FROM os_v1.item_dependencies x
    JOIN os_v1.items i ON (i.workspace_id,i.dataset_id,i.board_id,i.id)=(x.workspace_id,x.dataset_id,x.board_id,x.item_id)
    JOIN os_v1.items j ON (j.workspace_id,j.dataset_id,j.board_id,j.id)=(x.workspace_id,x.dataset_id,x.board_id,x.predecessor_id)
    WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND coalesce(i.source_state,'')<>'deleted' AND coalesce(j.source_state,'')<>'deleted'),'[]'::jsonb));
 END IF;
 IF op='download_attachment' THEN
  aid:=(p->>'attachment_id')::uuid;
  IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(snap->'attachments') x WHERE x->>'id'=aid::text) THEN RAISE EXCEPTION 'invalid attachment' USING ERRCODE='22023'; END IF;
  SELECT x.filename,x.sha256,x.bytes,z.content INTO a FROM os_v1.attachments x JOIN os_v1.attachment_blobs z ON (z.workspace_id,z.dataset_id,z.board_id,z.attachment_id)=(x.workspace_id,x.dataset_id,x.board_id,x.id)
  WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=aid AND x.state='available';
  IF NOT FOUND OR encode(sha256(a.content),'hex')<>a.sha256 OR octet_length(a.content)<>a.bytes THEN RAISE EXCEPTION 'file unavailable or failed integrity verification' USING ERRCODE='22023'; END IF;
  RETURN jsonb_build_object('filename',a.filename,'bytes',a.bytes,'sha256',a.sha256,'base64',replace(encode(a.content,'base64'),E'\n',''));
 END IF;
 IF snap->>'editable' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
 PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d FOR UPDATE;
 -- Recheck authorization and board state after taking the dataset lock.
 snap:=os_v1.board_request(token_digest,w,d,b,'read','{}');
 IF snap->>'editable' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501'; END IF;
 IF op='bulk_set_cell' THEN
  ids:=p->'item_ids';
  IF ids IS NULL OR jsonb_typeof(ids)<>'array' THEN RAISE EXCEPTION 'invalid selection' USING ERRCODE='22023'; END IF;
  item_count:=jsonb_array_length(ids);
  IF item_count NOT BETWEEN 1 AND 100 OR (SELECT count(DISTINCT x) FROM jsonb_array_elements_text(ids) x)<>item_count THEN RAISE EXCEPTION 'invalid selection' USING ERRCODE='22023'; END IF;
  FOR entry IN SELECT * FROM jsonb_array_elements(ids) LOOP
   PERFORM os_v1.board_request(token_digest,w,d,b,'set_cell',jsonb_build_object('item_id',entry #>> '{}','column_id',p->>'column_id','value',p->'value'));
  END LOOP;
  RETURN jsonb_build_object('updated',item_count);
 END IF;
 IF op IN ('set_column_position','set_group_position','set_item_position') THEN
  IF (p->>'position')::integer NOT BETWEEN 0 AND 1000000 THEN RAISE EXCEPTION 'invalid position' USING ERRCODE='22023'; END IF;
  IF op='set_column_position' THEN UPDATE os_v1.columns x SET position=(p->>'position')::integer WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=(p->>'column_id')::uuid;
  ELSIF op='set_group_position' THEN UPDATE os_v1.groups x SET position=(p->>'position')::integer WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=(p->>'group_id')::uuid;
  ELSE UPDATE os_v1.items x SET position=(p->>'position')::integer WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=(p->>'item_id')::uuid AND coalesce(x.source_state,'')<>'deleted'; END IF;
  IF NOT FOUND THEN RAISE EXCEPTION 'invalid record' USING ERRCODE='22023'; END IF;
  RETURN jsonb_build_object('updated',1);
 END IF;
 iid:=(p->>'item_id')::uuid;
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(snap->'items') x WHERE x->>'id'=iid::text) THEN RAISE EXCEPTION 'invalid item' USING ERRCODE='22023'; END IF;
 IF op='upload_attachment' THEN
  filename:=btrim(coalesce(p->>'filename',''));
  IF length(filename) NOT BETWEEN 1 AND 180 OR filename ~ '[[:cntrl:]/]' OR position(chr(92) in filename)>0 OR filename IN ('.','..') OR p->>'base64' IS NULL THEN RAISE EXCEPTION 'invalid filename or content' USING ERRCODE='22023'; END IF;
  bytes:=decode(p->>'base64','base64');
  IF octet_length(bytes) NOT BETWEEN 1 AND 262144 THEN RAISE EXCEPTION 'file exceeds 256 KiB limit' USING ERRCODE='22023'; END IF;
  SELECT coalesce(sum(octet_length(x.content)),0) INTO stored_bytes FROM os_v1.attachment_blobs x WHERE x.workspace_id=w AND x.dataset_id=d;
  IF stored_bytes+octet_length(bytes)>10485760 THEN RAISE EXCEPTION 'active attachment quota reached' USING ERRCODE='22023'; END IF;
  aid:=gen_random_uuid();
  INSERT INTO os_v1.attachments(workspace_id,dataset_id,board_id,item_id,id,filename,state,sha256,bytes,private_object_key)
   VALUES(w,d,b,iid,aid,filename,'available',encode(sha256(bytes),'hex'),octet_length(bytes),'db:'||aid::text);
  INSERT INTO os_v1.attachment_blobs(workspace_id,dataset_id,board_id,attachment_id,content) VALUES(w,d,b,aid,bytes);
  RETURN jsonb_build_object('id',aid,'sha256',encode(sha256(bytes),'hex'),'bytes',octet_length(bytes));
 END IF;
 predecessor:=(p->>'predecessor_id')::uuid;
 IF predecessor=iid OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(snap->'items') x WHERE x->>'id'=predecessor::text) THEN RAISE EXCEPTION 'invalid predecessor' USING ERRCODE='22023'; END IF;
 IF op='remove_dependency' THEN
  DELETE FROM os_v1.item_dependencies x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.item_id=iid AND x.predecessor_id=predecessor;
 ELSE
  WITH RECURSIVE walk(id) AS (SELECT predecessor UNION SELECT x.predecessor_id FROM os_v1.item_dependencies x JOIN walk t ON x.item_id=t.id WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b)
   SELECT EXISTS(SELECT 1 FROM walk WHERE id=iid) INTO cycle_found;
  IF cycle_found THEN RAISE EXCEPTION 'dependency cycle' USING ERRCODE='22023'; END IF;
  INSERT INTO os_v1.item_dependencies VALUES(w,d,b,iid,predecessor) ON CONFLICT DO NOTHING;
 END IF;
 RETURN jsonb_build_object('item_id',iid,'predecessor_id',predecessor);
END $$;
-- Hosted Postgres requires CREATE privilege during ownership transfer; remove it immediately.
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v2(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v2(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v2(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
COMMIT;
