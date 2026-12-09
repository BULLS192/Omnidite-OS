-- OS-03.2C: scoped board relationships, numeric formulas and date ranges.
BEGIN;
CREATE TABLE os_v1.board_connections(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,item_id uuid NOT NULL,column_id uuid NOT NULL,
 target_board_id uuid NOT NULL,target_item_id uuid NOT NULL,
 PRIMARY KEY(workspace_id,dataset_id,board_id,item_id,column_id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,item_id) REFERENCES os_v1.items(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,column_id) REFERENCES os_v1.columns(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,target_board_id,target_item_id) REFERENCES os_v1.items(workspace_id,dataset_id,board_id,id),
 CHECK(board_id<>target_board_id OR item_id<>target_item_id)
);
ALTER TABLE os_v1.board_connections ENABLE ROW LEVEL SECURITY;
ALTER TABLE os_v1.board_connections FORCE ROW LEVEL SECURITY;
REVOKE ALL ON os_v1.board_connections FROM PUBLIC;
GRANT SELECT,INSERT,UPDATE,DELETE ON os_v1.board_connections TO os_v1_executor;
CREATE POLICY executor_connections ON os_v1.board_connections TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=board_connections.workspace_id AND d.id=board_connections.dataset_id AND d.kind='active')) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=board_connections.workspace_id AND d.id=board_connections.dataset_id AND d.kind='active'));
CREATE TRIGGER active_dataset_guard BEFORE INSERT OR UPDATE OR DELETE ON os_v1.board_connections FOR EACH ROW EXECUTE FUNCTION os_v1.guard_dataset_rows();
CREATE FUNCTION os_v1.board_request_v7(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE snap jsonb;allowed jsonb; cid uuid;iid uuid;tb uuid;ti uuid;ctype text;name_text text;cfg jsonb;val jsonb;from_date date;to_date date;lhs uuid;rhs uuid;math_op text;rel uuid;mirror_name text;computed jsonb;links jsonb;
BEGIN
 IF op NOT IN ('read','create_column','set_cell','bulk_set_cell','configure_formula','configure_mirror','set_connection') THEN RETURN os_v1.board_request_v6(token_digest,w,d,b,op,p);END IF;
 IF b IS NULL OR p IS NULL OR jsonb_typeof(p)<>'object' OR octet_length(p::text)>32768 THEN RAISE EXCEPTION 'invalid payload' USING ERRCODE='22023';END IF;
 IF op='create_column' AND coalesce(p->>'kind','') NOT IN ('timeline','formula','connect_board','mirror') THEN RETURN os_v1.board_request_v6(token_digest,w,d,b,op,p);END IF;
 snap:=os_v1.board_request_v6(token_digest,w,d,b,'read','{}');
 IF op='read' THEN
  allowed:=os_v1.board_request(token_digest,w,d,NULL,'list','{}');
  -- Return only connections whose target is currently readable. No target IDs,
  -- names or mirrored data from inaccessible or deleted records.
  WITH permitted AS (SELECT (j.value->>'id')::uuid id FROM jsonb_array_elements(allowed) j),
  visible_links AS (
   SELECT x.item_id,x.column_id,x.target_board_id,x.target_item_id,i.name target_name,br.name target_board_name
   FROM os_v1.board_connections x JOIN permitted a ON a.id=x.target_board_id
   JOIN os_v1.items i ON (i.workspace_id,i.dataset_id,i.board_id,i.id)=(x.workspace_id,x.dataset_id,x.target_board_id,x.target_item_id)
   JOIN os_v1.items src ON (src.workspace_id,src.dataset_id,src.board_id,src.id)=(x.workspace_id,x.dataset_id,x.board_id,x.item_id)
   JOIN os_v1.boards br ON (br.workspace_id,br.dataset_id,br.id)=(x.workspace_id,x.dataset_id,x.target_board_id)
   WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND coalesce(i.source_state,'')<>'deleted' AND coalesce(src.source_state,'')<>'deleted'
  ), derived AS (
   SELECT i.id item_id,c.id column_id,
   CASE WHEN jsonb_typeof(l.typed_value)='number' AND jsonb_typeof(r.typed_value)='number' THEN
    CASE c.config->>'operator'
     WHEN '+' THEN to_jsonb((l.typed_value#>>'{}')::numeric+(r.typed_value#>>'{}')::numeric)
     WHEN '-' THEN to_jsonb((l.typed_value#>>'{}')::numeric-(r.typed_value#>>'{}')::numeric)
     WHEN '*' THEN to_jsonb((l.typed_value#>>'{}')::numeric*(r.typed_value#>>'{}')::numeric)
     WHEN '/' THEN to_jsonb(round((l.typed_value#>>'{}')::numeric/nullif((r.typed_value#>>'{}')::numeric,0),8))
    END ELSE NULL END typed_value
   FROM os_v1.items i JOIN os_v1.columns c ON (c.workspace_id,c.dataset_id,c.board_id)=(i.workspace_id,i.dataset_id,i.board_id) AND c.kind='formula'
   LEFT JOIN os_v1.cell_values l ON (l.workspace_id,l.dataset_id,l.board_id,l.item_id)=(i.workspace_id,i.dataset_id,i.board_id,i.id) AND l.column_id::text=c.config->>'left'
   LEFT JOIN os_v1.cell_values r ON (r.workspace_id,r.dataset_id,r.board_id,r.item_id)=(i.workspace_id,i.dataset_id,i.board_id,i.id) AND r.column_id::text=c.config->>'right'
   WHERE i.workspace_id=w AND i.dataset_id=d AND i.board_id=b AND coalesce(i.source_state,'')<>'deleted'
   UNION ALL
   SELECT x.item_id,c.id,v.typed_value FROM visible_links x JOIN os_v1.columns c ON c.workspace_id=w AND c.dataset_id=d AND c.board_id=b AND c.kind='mirror' AND c.config->>'relation'=x.column_id::text
   JOIN LATERAL (SELECT tc.id FROM os_v1.columns tc WHERE tc.workspace_id=w AND tc.dataset_id=d AND tc.board_id=x.target_board_id AND tc.name=c.config->>'target_name' AND tc.kind IN ('text','long_text','number','date','status','dropdown','checkbox','email','phone','rating','country','hour','color','link','timeline') ORDER BY tc.position,tc.id LIMIT 1) tc ON true
   JOIN os_v1.cell_values v ON v.workspace_id=w AND v.dataset_id=d AND v.board_id=x.target_board_id AND v.item_id=x.target_item_id AND v.column_id=tc.id
  )
  SELECT coalesce((SELECT jsonb_agg(to_jsonb(x)) FROM visible_links x),'[]'),coalesce((SELECT jsonb_agg(to_jsonb(x)) FROM derived x),'[]') INTO links,computed;
  RETURN snap||jsonb_build_object('connections',links,'computed',computed);
 END IF;
 IF op IN ('set_cell','bulk_set_cell') THEN
  SELECT x.kind INTO ctype FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=(p->>'column_id')::uuid;
  IF coalesce(ctype,'') NOT IN ('timeline','formula','mirror','connect_board') THEN RETURN os_v1.board_request_v6(token_digest,w,d,b,op,p);END IF;
 END IF;
 IF snap->>'editable' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d FOR UPDATE;
 snap:=os_v1.board_request_v6(token_digest,w,d,b,'read','{}');
 IF snap->>'editable' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op='create_column' THEN
  name_text:=btrim(coalesce(p->>'name',''));ctype:=p->>'kind';
  IF length(name_text) NOT BETWEEN 1 AND 180 THEN RAISE EXCEPTION 'invalid name' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind,position) VALUES(w,d,b,name_text,ctype,(SELECT coalesce(max(x.position),-1)+1 FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b)) RETURNING id INTO cid;
  RETURN jsonb_build_object('id',cid);
 END IF;
 cid:=(p->>'column_id')::uuid;
 SELECT x.kind INTO ctype FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=cid;
 IF NOT FOUND THEN RAISE EXCEPTION 'invalid column' USING ERRCODE='22023';END IF;
 IF op='configure_formula' THEN
  lhs:=(p->>'left')::uuid;rhs:=(p->>'right')::uuid;math_op:=p->>'operator';
  IF ctype<>'formula' OR math_op IS NULL OR math_op NOT IN ('+','-','*','/') OR NOT EXISTS(SELECT 1 FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=lhs AND x.kind='number') OR NOT EXISTS(SELECT 1 FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=rhs AND x.kind='number') THEN RAISE EXCEPTION 'invalid formula' USING ERRCODE='22023';END IF;
  UPDATE os_v1.columns x SET config=jsonb_build_object('left',lhs,'right',rhs,'operator',math_op) WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=cid;
  RETURN jsonb_build_object('id',cid);
 END IF;
 IF op='configure_mirror' THEN
  rel:=(p->>'relation')::uuid;mirror_name:=btrim(coalesce(p->>'target_name',''));
  IF ctype<>'mirror' OR length(mirror_name) NOT BETWEEN 1 AND 180 OR NOT EXISTS(SELECT 1 FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=rel AND x.kind='connect_board') THEN RAISE EXCEPTION 'invalid mirror' USING ERRCODE='22023';END IF;
  UPDATE os_v1.columns x SET config=jsonb_build_object('relation',rel,'target_name',mirror_name) WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=cid;
  RETURN jsonb_build_object('id',cid);
 END IF;
 iid:=(p->>'item_id')::uuid;
 IF NOT EXISTS(SELECT 1 FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=iid AND coalesce(x.source_state,'')<>'deleted') THEN RAISE EXCEPTION 'invalid item' USING ERRCODE='22023';END IF;
 IF op='set_connection' THEN
  IF ctype<>'connect_board' THEN RAISE EXCEPTION 'invalid connection column' USING ERRCODE='22023';END IF;
  tb:=(p->>'target_board_id')::uuid;ti:=(p->>'target_item_id')::uuid;
  IF tb IS NULL AND ti IS NULL THEN
   DELETE FROM os_v1.board_connections x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.item_id=iid AND x.column_id=cid;
  ELSE
   allowed:=os_v1.board_request(token_digest,w,d,NULL,'list','{}');
   IF tb IS NULL OR ti IS NULL OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(allowed) j WHERE j.value->>'id'=tb::text) THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
   IF NOT EXISTS(SELECT 1 FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=tb AND x.id=ti AND coalesce(x.source_state,'')<>'deleted') THEN RAISE EXCEPTION 'invalid target' USING ERRCODE='22023';END IF;
   INSERT INTO os_v1.board_connections(workspace_id,dataset_id,board_id,item_id,column_id,target_board_id,target_item_id) VALUES(w,d,b,iid,cid,tb,ti)
   ON CONFLICT(workspace_id,dataset_id,board_id,item_id,column_id) DO UPDATE SET target_board_id=excluded.target_board_id,target_item_id=excluded.target_item_id;
  END IF;
  RETURN jsonb_build_object('id',iid);
 END IF;
 IF op<>'set_cell' OR ctype<>'timeline' THEN RAISE EXCEPTION 'read only or unsupported bulk edit' USING ERRCODE='22023';END IF;
 val:=p->'value';
 IF val IS NULL THEN RAISE EXCEPTION 'missing value' USING ERRCODE='22023';END IF;
 IF val<>'null'::jsonb THEN
  IF jsonb_typeof(val)<>'object' OR coalesce(val->>'start','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' OR coalesce(val->>'end','') !~ '^[0-9]{4}-[0-9]{2}-[0-9]{2}$' OR EXISTS(SELECT 1 FROM jsonb_object_keys(val) k WHERE k NOT IN ('start','end')) THEN RAISE EXCEPTION 'invalid date range' USING ERRCODE='22023';END IF;
  from_date:=(val->>'start')::date;to_date:=(val->>'end')::date;
  IF from_date>to_date THEN RAISE EXCEPTION 'invalid date range' USING ERRCODE='22023';END IF;
 END IF;
 INSERT INTO os_v1.cell_values(workspace_id,dataset_id,board_id,item_id,column_id,typed_value) VALUES(w,d,b,iid,cid,val)
 ON CONFLICT(workspace_id,dataset_id,board_id,item_id,column_id) DO UPDATE SET typed_value=excluded.typed_value;
 RETURN jsonb_build_object('id',iid);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v7(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v7(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v7(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
COMMIT;
