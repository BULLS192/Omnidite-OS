-- OS-03.1B: authenticated navigation, favorites, recents and bounded search.
BEGIN;
CREATE TABLE os_v1.board_navigation(
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,principal_id text NOT NULL,board_id uuid NOT NULL,
 favorite boolean NOT NULL DEFAULT false,last_opened timestamptz,
 PRIMARY KEY(workspace_id,dataset_id,principal_id,board_id),
 FOREIGN KEY(workspace_id,principal_id) REFERENCES os_v1.memberships(workspace_id,principal_id),
 FOREIGN KEY(workspace_id,dataset_id,board_id) REFERENCES os_v1.boards(workspace_id,dataset_id,id)
);
ALTER TABLE os_v1.board_navigation ENABLE ROW LEVEL SECURITY;
ALTER TABLE os_v1.board_navigation FORCE ROW LEVEL SECURITY;
REVOKE ALL ON os_v1.board_navigation FROM PUBLIC;
GRANT SELECT,INSERT,UPDATE ON os_v1.board_navigation TO os_v1_executor;
CREATE POLICY executor_navigation ON os_v1.board_navigation TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=board_navigation.workspace_id AND d.id=board_navigation.dataset_id AND d.kind='active')) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=board_navigation.workspace_id AND d.id=board_navigation.dataset_id AND d.kind='active'));
CREATE FUNCTION os_v1.board_request_v4(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE ctx jsonb; permitted jsonb; actor text; wr text; bid uuid; fid uuid; dest uuid; q text; answer jsonb; cyclic boolean;
BEGIN
 IF op NOT IN ('navigation','record_open','set_favorite','workspace_search','move_folder') THEN RETURN os_v1.board_request_v3(token_digest,w,d,b,op,p);END IF;
 IF b IS NOT NULL OR p IS NULL OR jsonb_typeof(p)<>'object' OR octet_length(p::text)>4000 THEN RAISE EXCEPTION 'invalid payload' USING ERRCODE='22023';END IF;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 IF op IN ('record_open','set_favorite','move_folder') THEN
  PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d FOR UPDATE;
  ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');
 END IF;
 SELECT t.principal_id,m.role INTO actor,wr FROM os_v1.access_tokens t JOIN os_v1.memberships m ON m.workspace_id=t.workspace_id AND m.principal_id=t.principal_id WHERE t.digest=token_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 permitted:=os_v1.board_request(token_digest,w,d,NULL,'list','{}');
 IF op='navigation' THEN
  SELECT jsonb_build_object('favorites',coalesce((SELECT jsonb_agg(z.board ORDER BY z.board->>'name',z.board->>'id') FROM (SELECT j.value board FROM jsonb_array_elements(permitted) j JOIN os_v1.board_navigation n ON n.board_id=(j.value->>'id')::uuid WHERE n.workspace_id=w AND n.dataset_id=d AND n.principal_id=actor AND n.favorite ORDER BY j.value->>'name',j.value->>'id' LIMIT 100) z),'[]'),
   'recent',coalesce((SELECT jsonb_agg(z.board ORDER BY z.last_opened DESC,z.board->>'id') FROM (SELECT j.value board,n.last_opened FROM jsonb_array_elements(permitted) j JOIN os_v1.board_navigation n ON n.board_id=(j.value->>'id')::uuid WHERE n.workspace_id=w AND n.dataset_id=d AND n.principal_id=actor AND n.last_opened IS NOT NULL ORDER BY n.last_opened DESC,j.value->>'id' LIMIT 20) z),'[]')) INTO answer;
  RETURN answer;
 END IF;
 IF op='workspace_search' THEN
  q:=btrim(coalesce(p->>'query',''));
  IF length(q) NOT BETWEEN 1 AND 120 THEN RAISE EXCEPTION 'invalid search' USING ERRCODE='22023';END IF;
  WITH allowed AS (SELECT (j.value->>'id')::uuid id,j.value->>'name' name FROM jsonb_array_elements(permitted) j),
  hits AS (
    SELECT 0 rank,'board'::text kind,a.id board_id,NULL::uuid item_id,a.name title,a.name board_name FROM allowed a WHERE strpos(lower(a.name),lower(q))>0
    UNION ALL
    SELECT 1,'item',i.board_id,i.id,i.name,a.name FROM os_v1.items i JOIN allowed a ON a.id=i.board_id WHERE i.workspace_id=w AND i.dataset_id=d AND coalesce(i.source_state,'')<>'deleted' AND strpos(lower(i.name),lower(q))>0
  ), bounded AS (SELECT * FROM hits ORDER BY rank,title,board_id,item_id LIMIT 101)
  SELECT jsonb_build_object('results',coalesce((SELECT jsonb_agg(to_jsonb(z)-'rank' ORDER BY z.rank,z.title,z.board_id,z.item_id) FROM (SELECT * FROM bounded LIMIT 100) z),'[]'),'has_more',(SELECT count(*)>100 FROM bounded)) INTO answer;
  RETURN answer;
 END IF;
 IF op='move_folder' THEN
  IF wr<>'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
  fid:=(p->>'folder_id')::uuid;dest:=(p->>'parent_id')::uuid;
  IF NOT EXISTS(SELECT 1 FROM os_v1.folders x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=fid) OR (dest IS NOT NULL AND NOT EXISTS(SELECT 1 FROM os_v1.folders x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=dest)) THEN RAISE EXCEPTION 'invalid folder' USING ERRCODE='22023';END IF;
  WITH RECURSIVE ancestors(id,parent_id) AS (SELECT x.id,x.parent_id FROM os_v1.folders x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=dest UNION SELECT x.id,x.parent_id FROM os_v1.folders x JOIN ancestors a ON x.id=a.parent_id WHERE x.workspace_id=w AND x.dataset_id=d)
  SELECT EXISTS(SELECT 1 FROM ancestors WHERE id=fid) INTO cyclic;
  IF cyclic THEN RAISE EXCEPTION 'folder cycle' USING ERRCODE='22023';END IF;
  UPDATE os_v1.folders x SET parent_id=dest WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=fid;
  RETURN jsonb_build_object('id',fid);
 END IF;
 bid:=(p->>'board_id')::uuid;
 IF NOT EXISTS(SELECT 1 FROM jsonb_array_elements(permitted) j WHERE j.value->>'id'=bid::text) THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op='record_open' THEN
  INSERT INTO os_v1.board_navigation(workspace_id,dataset_id,principal_id,board_id,last_opened) VALUES(w,d,actor,bid,statement_timestamp()) ON CONFLICT(workspace_id,dataset_id,principal_id,board_id) DO UPDATE SET last_opened=excluded.last_opened;
 ELSE
  IF jsonb_typeof(p->'favorite') IS DISTINCT FROM 'boolean' THEN RAISE EXCEPTION 'invalid favorite' USING ERRCODE='22023';END IF;
  IF (p->>'favorite')::boolean AND NOT EXISTS(SELECT 1 FROM os_v1.board_navigation n WHERE n.workspace_id=w AND n.dataset_id=d AND n.principal_id=actor AND n.board_id=bid AND n.favorite) AND (SELECT count(*) FROM os_v1.board_navigation n WHERE n.workspace_id=w AND n.dataset_id=d AND n.principal_id=actor AND n.favorite)>=100 THEN RAISE EXCEPTION 'favorite limit' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.board_navigation(workspace_id,dataset_id,principal_id,board_id,favorite) VALUES(w,d,actor,bid,(p->>'favorite')::boolean) ON CONFLICT(workspace_id,dataset_id,principal_id,board_id) DO UPDATE SET favorite=excluded.favorite;
 END IF;
 RETURN jsonb_build_object('id',bid);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v4(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v4(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v4(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
COMMIT;
