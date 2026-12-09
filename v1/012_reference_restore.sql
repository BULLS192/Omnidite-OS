-- OS-04 selective reference restoration. One explicitly selected board, owner only.
-- Private new board; never writes or uploads the original archive or attachment bytes.
BEGIN;
CREATE FUNCTION os_v1.board_request_v8(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE ctx jsonb;bid uuid;gid uuid;cid uuid;iid uuid;pid uuid;gmap jsonb:='{}';cmap jsonb:='{}';imap jsonb:='{}';entry jsonb;cell jsonb;source text;key_text text;name_text text;group_key text;parent_key text;col_key text;value_text text;pos int;cnt int:=0;restore_key text;
BEGIN
 IF op<>'restore_reference' THEN RETURN os_v1.board_request_v7(token_digest,w,d,b,op,p);END IF;
 IF b IS NOT NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>240000 OR p->>'confirmation' IS DISTINCT FROM 'private_reference_copy' THEN RAISE EXCEPTION 'invalid restore request' USING ERRCODE='22023';END IF;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 IF ctx->>'role'<>'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d FOR UPDATE;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 IF ctx->>'role'<>'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 source:=p->>'source_board_id';name_text:=btrim(coalesce(p->>'name',''));
 IF coalesce(source,'') !~ '^[0-9]{1,40}$' OR length(name_text) NOT BETWEEN 1 AND 160 OR EXISTS(SELECT 1 FROM jsonb_object_keys(p) k WHERE k NOT IN ('confirmation','source_board_id','name','groups','columns','items')) THEN RAISE EXCEPTION 'invalid restore metadata' USING ERRCODE='22023';END IF;
 IF jsonb_typeof(p->'groups') IS DISTINCT FROM 'array' OR jsonb_typeof(p->'columns') IS DISTINCT FROM 'array' OR jsonb_typeof(p->'items') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid restore arrays' USING ERRCODE='22023';END IF;
 IF jsonb_array_length(p->'groups') NOT BETWEEN 1 AND 60 OR jsonb_array_length(p->'columns')>60 OR jsonb_array_length(p->'items')>200 THEN RAISE EXCEPTION 'restore size limit' USING ERRCODE='22023';END IF;
 restore_key:='local-reference:'||encode(sha256(convert_to(p::text,'UTF8')),'hex');
 SELECT x.id INTO bid FROM os_v1.boards x WHERE x.workspace_id=w AND x.dataset_id=d AND x.source_id=restore_key;
 IF FOUND THEN
  IF EXISTS(SELECT 1 FROM os_v1.boards x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=bid AND coalesce(x.source_state,'')='deleted') THEN RAISE EXCEPTION 'previous reference copy deleted' USING ERRCODE='22023';END IF;
  RETURN jsonb_build_object('id',bid,'reused',true);
 END IF;
 INSERT INTO os_v1.boards(workspace_id,dataset_id,name,visibility,source_id,description) VALUES(w,d,'Recovered · '||name_text,'private',restore_key,'Reference copy of Monday board '||source||'. Display values are editable long text. Original archive retained locally. Updates, attachments, permissions, view settings and automation are not restored by this operation.') RETURNING id INTO bid;
 pos:=0;
 FOR entry IN SELECT * FROM jsonb_array_elements(p->'groups') LOOP
  key_text:=entry->>'id';name_text:=btrim(coalesce(entry->>'name',''));
  IF jsonb_typeof(entry)<>'object' OR length(coalesce(key_text,'')) NOT BETWEEN 1 AND 100 OR gmap ? key_text OR length(name_text) NOT BETWEEN 1 AND 180 THEN RAISE EXCEPTION 'invalid restore group' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.groups(workspace_id,dataset_id,board_id,name,position,source_id) VALUES(w,d,bid,name_text,pos,key_text) RETURNING id INTO gid;
  gmap:=gmap||jsonb_build_object(key_text,gid);pos:=pos+1;
 END LOOP;
 pos:=0;
 FOR entry IN SELECT * FROM jsonb_array_elements(p->'columns') LOOP
  key_text:=entry->>'id';name_text:=btrim(coalesce(entry->>'name',''));
  IF jsonb_typeof(entry)<>'object' OR length(coalesce(key_text,'')) NOT BETWEEN 1 AND 100 OR cmap ? key_text OR length(name_text) NOT BETWEEN 1 AND 180 THEN RAISE EXCEPTION 'invalid restore column' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind,position,source_id) VALUES(w,d,bid,name_text,'long_text',pos,key_text) RETURNING id INTO cid;
  cmap:=cmap||jsonb_build_object(key_text,cid);pos:=pos+1;
 END LOOP;
 pos:=0;
 FOR entry IN SELECT * FROM jsonb_array_elements(p->'items') LOOP
  key_text:=entry->>'id';name_text:=btrim(coalesce(entry->>'name',''));group_key:=entry->>'group';parent_key:=entry->>'parent';
  IF jsonb_typeof(entry)<>'object' OR length(coalesce(key_text,'')) NOT BETWEEN 1 AND 100 OR imap ? key_text OR length(name_text) NOT BETWEEN 1 AND 180 OR group_key IS NULL OR NOT (gmap ? group_key) OR (parent_key IS NOT NULL AND NOT (imap ? parent_key)) OR jsonb_typeof(entry->'cells') IS DISTINCT FROM 'object' THEN RAISE EXCEPTION 'invalid restore item or parent order' USING ERRCODE='22023';END IF;
  gid:=(gmap->>group_key)::uuid;pid:=(imap->>parent_key)::uuid;
  INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,parent_id,name,position,source_id,source_board_id) VALUES(w,d,bid,gid,pid,name_text,pos,key_text,source) RETURNING id INTO iid;
  imap:=imap||jsonb_build_object(key_text,iid);pos:=pos+1;
  FOR col_key,cell IN SELECT * FROM jsonb_each(entry->'cells') LOOP
   cnt:=cnt+1;
   IF cnt>2000 OR NOT (cmap ? col_key) OR jsonb_typeof(cell) IS DISTINCT FROM 'string' OR length(cell#>>'{}')>4000 THEN RAISE EXCEPTION 'invalid restore cell or limit' USING ERRCODE='22023';END IF;
   cid:=(cmap->>col_key)::uuid;
   INSERT INTO os_v1.cell_values(workspace_id,dataset_id,board_id,item_id,column_id,typed_value) VALUES(w,d,bid,iid,cid,cell);
  END LOOP;
 END LOOP;
 RETURN jsonb_build_object('id',bid,'reused',false,'groups',jsonb_array_length(p->'groups'),'columns',jsonb_array_length(p->'columns'),'items',jsonb_array_length(p->'items'),'cells',cnt);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v8(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v8(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v8(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
COMMIT;
