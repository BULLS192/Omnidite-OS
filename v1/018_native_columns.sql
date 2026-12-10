-- Native typed columns. Existing records and all previous column kinds remain unchanged.
BEGIN;
CREATE FUNCTION os_v1.board_request_v13(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE snap jsonb;kind_text text;cid uuid;iid uuid;name_text text;v jsonb;str text;entry jsonb;ids jsonb;cfg jsonb;pos int;derived jsonb;week_year int;week_num int;year_last_week int;
BEGIN
 IF op NOT IN ('read','create_column','set_cell','bulk_set_cell','configure_labels') THEN RETURN os_v1.board_request_v12(token_digest,w,d,b,op,p);END IF;
 IF b IS NULL OR p IS NULL OR jsonb_typeof(p) IS DISTINCT FROM 'object' OR octet_length(p::text)>32768 THEN RAISE EXCEPTION 'invalid payload' USING ERRCODE='22023';END IF;
 IF op='read' THEN
  snap:=os_v1.board_request_v12(token_digest,w,d,b,op,p);
  SELECT coalesce(jsonb_agg(jsonb_build_object('item_id',i.id,'column_id',c.id,'typed_value',to_jsonb(i.id::text))),'[]') INTO derived
  FROM os_v1.items i JOIN os_v1.columns c ON (c.workspace_id,c.dataset_id,c.board_id)=(i.workspace_id,i.dataset_id,i.board_id) AND c.kind='item_id'
  WHERE i.workspace_id=w AND i.dataset_id=d AND i.board_id=b AND coalesce(i.source_state,'')<>'deleted';
  RETURN jsonb_set(snap,'{computed}',coalesce(snap->'computed','[]')||derived);
 END IF;
 IF op='create_column' THEN
  kind_text:=p->>'kind';
 ELSE
  -- Authorize before examining column metadata.
  PERFORM os_v1.board_request(token_digest,w,d,b,'read','{}');
  cid:=(p->>'column_id')::uuid;
  SELECT x.kind INTO kind_text FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=cid;
 END IF;
 IF coalesce(kind_text,'') NOT IN ('priority','tags','multi_dropdown','progress','week','location','world_clock','time_minutes','item_id') THEN RETURN os_v1.board_request_v12(token_digest,w,d,b,op,p);END IF;
 PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d FOR UPDATE;
 snap:=os_v1.board_request(token_digest,w,d,b,'read','{}');
 IF snap->>'editable' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op='create_column' THEN
  name_text:=btrim(coalesce(p->>'name',''));
  IF length(name_text) NOT BETWEEN 1 AND 180 OR (SELECT count(*) FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b)>=100 THEN RAISE EXCEPTION 'invalid column or limit' USING ERRCODE='22023';END IF;
  SELECT coalesce(max(x.position),-1)+1 INTO pos FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b;
  INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind,position,config) VALUES(w,d,b,name_text,kind_text,pos,CASE WHEN kind_text='multi_dropdown' THEN '{"labels":[]}'::jsonb ELSE '{}'::jsonb END) RETURNING id INTO cid;
  RETURN jsonb_build_object('id',cid);
 END IF;
 SELECT x.kind,x.config INTO kind_text,cfg FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=cid;
 IF op='configure_labels' THEN
  IF kind_text<>'multi_dropdown' OR jsonb_typeof(p->'labels') IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid labels' USING ERRCODE='22023';END IF;
  ids:=p->'labels';
  IF jsonb_array_length(ids) NOT BETWEEN 1 AND 40 THEN RAISE EXCEPTION 'label limit' USING ERRCODE='22023';END IF;
  FOR entry IN SELECT * FROM jsonb_array_elements(ids) LOOP
   IF jsonb_typeof(entry) IS DISTINCT FROM 'object' OR jsonb_typeof(entry->'name') IS DISTINCT FROM 'string' OR length(btrim(entry->>'name')) NOT BETWEEN 1 AND 80 OR entry->>'name'<>btrim(entry->>'name') OR entry->>'name' ~ '[[:cntrl:]]' OR coalesce(entry->>'color','') !~ '^#[0-9a-fA-F]{6}$' OR EXISTS(SELECT 1 FROM jsonb_object_keys(entry) k WHERE k NOT IN ('name','color')) THEN RAISE EXCEPTION 'invalid label' USING ERRCODE='22023';END IF;
  END LOOP;
  IF (SELECT count(DISTINCT j.value->>'name') FROM jsonb_array_elements(ids) j)<>jsonb_array_length(ids) THEN RAISE EXCEPTION 'duplicate labels' USING ERRCODE='22023';END IF;
  IF EXISTS(SELECT 1 FROM os_v1.cell_values x CROSS JOIN LATERAL jsonb_array_elements_text(CASE WHEN jsonb_typeof(x.typed_value)='array' THEN x.typed_value ELSE '[]'::jsonb END) vname WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.column_id=cid AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(ids) j WHERE j.value->>'name'=vname.value)) THEN RAISE EXCEPTION 'label in use' USING ERRCODE='22023';END IF;
  UPDATE os_v1.columns x SET config=x.config||jsonb_build_object('labels',ids) WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=cid;
  RETURN jsonb_build_object('id',cid);
 END IF;
 IF kind_text='item_id' THEN RAISE EXCEPTION 'read-only item ID' USING ERRCODE='22023';END IF;
 v:=p->'value';
 IF v IS NULL THEN RAISE EXCEPTION 'missing value' USING ERRCODE='22023';END IF;
 IF v<>'null'::jsonb THEN
  str:=v#>>'{}';
  IF kind_text IN ('tags','multi_dropdown') THEN
   IF jsonb_typeof(v) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'array required' USING ERRCODE='22023';END IF;
   IF jsonb_array_length(v)>20 OR (SELECT count(DISTINCT j.value) FROM jsonb_array_elements_text(v) j)<>jsonb_array_length(v) THEN RAISE EXCEPTION 'invalid selection' USING ERRCODE='22023';END IF;
   FOR entry IN SELECT * FROM jsonb_array_elements(v) LOOP
    IF jsonb_typeof(entry) IS DISTINCT FROM 'string' OR length(btrim(entry#>>'{}')) NOT BETWEEN 1 AND 80 OR entry#>>'{}'<>btrim(entry#>>'{}') OR entry#>>'{}' ~ '[[:cntrl:]]' OR (kind_text='multi_dropdown' AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(coalesce(cfg->'labels','[]')) j WHERE j.value->>'name'=entry#>>'{}')) THEN RAISE EXCEPTION 'invalid selection label' USING ERRCODE='22023';END IF;
   END LOOP;
  ELSIF kind_text IN ('progress','time_minutes') THEN
   IF jsonb_typeof(v) IS DISTINCT FROM 'number' OR str !~ '^[0-9]{1,7}$' THEN RAISE EXCEPTION 'integer required' USING ERRCODE='22023';END IF;
   IF (kind_text='progress' AND str::int>100) OR (kind_text='time_minutes' AND str::int>525600) THEN RAISE EXCEPTION 'value out of range' USING ERRCODE='22023';END IF;
  ELSE
   IF jsonb_typeof(v) IS DISTINCT FROM 'string' THEN RAISE EXCEPTION 'string required' USING ERRCODE='22023';END IF;
   IF str<>'' THEN
    IF kind_text='priority' AND str NOT IN ('Low','Medium','High','Urgent') THEN RAISE EXCEPTION 'invalid priority' USING ERRCODE='22023';END IF;
    IF kind_text='location' AND (length(str)>500 OR str ~ '[[:cntrl:]]') THEN RAISE EXCEPTION 'invalid address' USING ERRCODE='22023';END IF;
    IF kind_text='world_clock' AND (length(str)>100 OR NOT EXISTS(SELECT 1 FROM pg_catalog.pg_timezone_names z WHERE z.name=str)) THEN RAISE EXCEPTION 'invalid timezone' USING ERRCODE='22023';END IF;
    IF kind_text='week' THEN
     IF str !~ '^[0-9]{4}-W[0-9]{2}$' THEN RAISE EXCEPTION 'invalid ISO week' USING ERRCODE='22023';END IF;
     week_year:=left(str,4)::int;week_num:=right(str,2)::int;
     IF week_year NOT BETWEEN 1 AND 9999 THEN RAISE EXCEPTION 'invalid ISO year' USING ERRCODE='22023';END IF;
     year_last_week:=extract(week FROM make_date(week_year,12,28))::int;
     IF week_num NOT BETWEEN 1 AND year_last_week THEN RAISE EXCEPTION 'invalid ISO week' USING ERRCODE='22023';END IF;
    END IF;
   END IF;
  END IF;
 END IF;
 ids:=CASE WHEN op='bulk_set_cell' THEN p->'item_ids' ELSE jsonb_build_array(p->>'item_id') END;
 IF jsonb_typeof(ids) IS DISTINCT FROM 'array' THEN RAISE EXCEPTION 'invalid selection' USING ERRCODE='22023';END IF;
 IF jsonb_array_length(ids) NOT BETWEEN 1 AND 100 OR (SELECT count(DISTINCT j.value) FROM jsonb_array_elements_text(ids) j)<>jsonb_array_length(ids) THEN RAISE EXCEPTION 'invalid selection' USING ERRCODE='22023';END IF;
 FOR entry IN SELECT * FROM jsonb_array_elements(ids) LOOP
  iid:=(entry#>>'{}')::uuid;
  IF NOT EXISTS(SELECT 1 FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=iid AND coalesce(x.source_state,'')<>'deleted') THEN RAISE EXCEPTION 'invalid item' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.cell_values(workspace_id,dataset_id,board_id,item_id,column_id,typed_value) VALUES(w,d,b,iid,cid,v) ON CONFLICT(workspace_id,dataset_id,board_id,item_id,column_id) DO UPDATE SET typed_value=excluded.typed_value;
 END LOOP;
 RETURN jsonb_build_object('id',iid,'updated',jsonb_array_length(ids));
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v13(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v13(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v13(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
COMMIT;
