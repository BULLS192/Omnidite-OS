-- OS-03.2A: board settings, group presentation and safe duplication/reordering.
BEGIN;
ALTER TABLE os_v1.boards ADD COLUMN description text NOT NULL DEFAULT '' CHECK(length(description)<=4000);
ALTER TABLE os_v1.groups ADD COLUMN color text NOT NULL DEFAULT '#4786b5' CHECK(color ~ '^#[0-9a-fA-F]{6}$');
CREATE FUNCTION os_v1.board_request_v5(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE snap jsonb; ctx jsonb; gid uuid; iid uuid; nid uuid; ids jsonb; entry jsonb; n int; pos int; copies jsonb:='[]'; orig record; title text; kind text; val jsonb; str text; cfg jsonb; 
BEGIN
 IF op NOT IN ('board_settings','group_color','reorder_groups','duplicate_items','create_column','set_cell') THEN RETURN os_v1.board_request_v4(token_digest,w,d,b,op,p);END IF;
 IF b IS NULL OR p IS NULL OR jsonb_typeof(p)<>'object' OR octet_length(p::text)>32768 THEN RAISE EXCEPTION 'invalid payload' USING ERRCODE='22023';END IF;
 -- Existing types are delegated unchanged. Extra native scalar columns are validated here.
 IF op='create_column' AND p->>'kind' NOT IN ('long_text','email','phone','hour','color','rating','country') THEN RETURN os_v1.board_request_v4(token_digest,w,d,b,op,p);END IF;
 IF op='set_cell' THEN
  -- Read first to ensure a caller cannot infer a hidden column or board.
  snap:=os_v1.board_request(token_digest,w,d,b,'read','{}');
  SELECT x.kind INTO kind FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=(p->>'column_id')::uuid;
  IF kind IS NULL OR kind NOT IN ('long_text','email','phone','hour','color','rating','country') THEN RETURN os_v1.board_request_v4(token_digest,w,d,b,op,p);END IF;
 END IF;
 snap:=os_v1.board_request(token_digest,w,d,b,'read','{}');
 IF snap->>'editable' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d FOR UPDATE;
 snap:=os_v1.board_request(token_digest,w,d,b,'read','{}');
 IF snap->>'editable' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op='board_settings' THEN
  ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
  IF ctx->>'role'<>'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
  title:=btrim(coalesce(p->>'name',''));kind:=p->>'visibility';str:=coalesce(p->>'description','');
  IF length(title) NOT BETWEEN 1 AND 180 OR length(str)>4000 OR kind IS NULL OR kind NOT IN ('private','workspace') THEN RAISE EXCEPTION 'invalid settings' USING ERRCODE='22023';END IF;
  UPDATE os_v1.boards x SET name=title,description=str,visibility=kind WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=b;
  RETURN jsonb_build_object('id',b);
 END IF;
 IF op='group_color' THEN
  str:=p->>'color';IF str IS NULL OR str !~ '^#[0-9a-fA-F]{6}$' THEN RAISE EXCEPTION 'invalid color' USING ERRCODE='22023';END IF;
  UPDATE os_v1.groups x SET color=lower(str) WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=(p->>'group_id')::uuid RETURNING x.id INTO gid;
  IF NOT FOUND THEN RAISE EXCEPTION 'invalid group' USING ERRCODE='22023';END IF;RETURN jsonb_build_object('id',gid);
 END IF;
 IF op='reorder_groups' THEN
  ids:=p->'group_ids';
  IF jsonb_typeof(ids) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid groups' USING ERRCODE='22023';END IF;
  n:=jsonb_array_length(ids);
  IF n NOT BETWEEN 1 AND 1000 OR n<>(SELECT count(*) FROM os_v1.groups x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b) OR n<>(SELECT count(DISTINCT j.value) FROM jsonb_array_elements_text(ids) j) THEN RAISE EXCEPTION 'invalid group order' USING ERRCODE='22023';END IF;
  pos:=0;
  FOR entry IN SELECT * FROM jsonb_array_elements(ids) LOOP
   UPDATE os_v1.groups x SET position=pos WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=(entry#>>'{}')::uuid;
   IF NOT FOUND THEN RAISE EXCEPTION 'invalid group' USING ERRCODE='22023';END IF;pos:=pos+1;
  END LOOP;
  RETURN jsonb_build_object('updated',n);
 END IF;
 IF op='duplicate_items' THEN
  ids:=p->'item_ids';IF jsonb_typeof(ids) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid selection' USING ERRCODE='22023';END IF;
  n:=jsonb_array_length(ids);IF n NOT BETWEEN 1 AND 100 OR n<>(SELECT count(DISTINCT j.value) FROM jsonb_array_elements_text(ids) j) THEN RAISE EXCEPTION 'invalid selection' USING ERRCODE='22023';END IF;
  FOR entry IN SELECT * FROM jsonb_array_elements(ids) LOOP
   iid:=(entry#>>'{}')::uuid;
   SELECT x.* INTO orig FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=iid AND coalesce(x.source_state,'')<>'deleted';
   IF NOT FOUND OR EXISTS(SELECT 1 FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.parent_id=iid AND coalesce(x.source_state,'')<>'deleted') THEN RAISE EXCEPTION 'duplicate leaf items only' USING ERRCODE='22023';END IF;
   INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,parent_id,name,position) VALUES(w,d,b,orig.group_id,orig.parent_id,left(orig.name,173)||' (copy)',orig.position) RETURNING id INTO nid;
   INSERT INTO os_v1.cell_values(workspace_id,dataset_id,board_id,item_id,column_id,typed_value) SELECT w,d,b,nid,x.column_id,x.typed_value FROM os_v1.cell_values x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.item_id=iid;
   copies:=copies||jsonb_build_array(nid);
  END LOOP;
  RETURN jsonb_build_object('ids',copies,'copied',n);
 END IF;
 IF op='create_column' THEN
  title:=btrim(coalesce(p->>'name',''));kind:=p->>'kind';
  IF length(title) NOT BETWEEN 1 AND 180 OR kind IS NULL OR kind NOT IN ('long_text','email','phone','hour','color','rating','country') THEN RAISE EXCEPTION 'invalid column' USING ERRCODE='22023';END IF;
  SELECT coalesce(max(x.position),-1)+1 INTO pos FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b;
  INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind,position) VALUES(w,d,b,title,kind,pos) RETURNING id INTO nid;
  RETURN jsonb_build_object('id',nid);
 END IF;
 iid:=(p->>'item_id')::uuid;nid:=(p->>'column_id')::uuid;val:=p->'value';
 IF val IS NULL OR NOT EXISTS(SELECT 1 FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=iid AND coalesce(x.source_state,'')<>'deleted') THEN RAISE EXCEPTION 'invalid item/value' USING ERRCODE='22023';END IF;
 SELECT x.kind INTO kind FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=nid;
 IF kind IS NULL OR kind NOT IN ('long_text','email','phone','hour','color','rating','country') THEN RAISE EXCEPTION 'invalid column' USING ERRCODE='22023';END IF;
 IF val<>'null'::jsonb THEN
  str:=val#>>'{}';
  IF kind='rating' THEN IF jsonb_typeof(val)<>'number' OR str !~ '^[0-5]$' THEN RAISE EXCEPTION 'invalid rating' USING ERRCODE='22023';END IF;
  ELSE
   IF jsonb_typeof(val)<>'string' OR length(str)>4000 THEN RAISE EXCEPTION 'invalid scalar' USING ERRCODE='22023';END IF;
   IF str<>'' AND ((kind='email' AND (length(str)>254 OR str !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$')) OR (kind='phone' AND (length(str)>40 OR str !~ '^[+0-9() .-]+$' OR str !~ '[0-9]')) OR (kind='hour' AND str !~ '^([01][0-9]|2[0-3]):[0-5][0-9]$') OR (kind='color' AND str !~ '^#[0-9a-fA-F]{6}$') OR (kind='country' AND str !~ '^[A-Z]{2}$')) THEN RAISE EXCEPTION 'invalid scalar' USING ERRCODE='22023';END IF;
  END IF;
 END IF;
 INSERT INTO os_v1.cell_values(workspace_id,dataset_id,board_id,item_id,column_id,typed_value) VALUES(w,d,b,iid,nid,val)
 ON CONFLICT(workspace_id,dataset_id,board_id,item_id,column_id) DO UPDATE SET typed_value=excluded.typed_value;
 RETURN jsonb_build_object('id',iid);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v5(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v5(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v5(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
COMMIT;
