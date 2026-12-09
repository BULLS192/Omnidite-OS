-- OS-03.4 / 03.5: explicit board ACLs, identity-backed assignments and reusable structure templates.
BEGIN;
GRANT INSERT,UPDATE,DELETE ON os_v1.board_memberships TO os_v1_executor;
CREATE POLICY executor_board_members_insert ON os_v1.board_memberships FOR INSERT TO os_v1_executor WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=board_memberships.workspace_id AND d.id=board_memberships.dataset_id AND d.kind='active'));
CREATE POLICY executor_board_members_update ON os_v1.board_memberships FOR UPDATE TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=board_memberships.workspace_id AND d.id=board_memberships.dataset_id AND d.kind='active')) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=board_memberships.workspace_id AND d.id=board_memberships.dataset_id AND d.kind='active'));
CREATE POLICY executor_board_members_delete ON os_v1.board_memberships FOR DELETE TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=board_memberships.workspace_id AND d.id=board_memberships.dataset_id AND d.kind='active'));
GRANT UPDATE(role) ON os_v1.memberships TO os_v1_executor;
CREATE POLICY executor_member_role ON os_v1.memberships FOR UPDATE TO os_v1_executor USING(role IN ('editor','viewer')) WITH CHECK(role IN ('editor','viewer'));
CREATE TABLE os_v1.board_templates(
 workspace_id uuid NOT NULL REFERENCES os_v1.workspaces(id),dataset_id uuid NOT NULL,id uuid NOT NULL DEFAULT gen_random_uuid(),
 name text NOT NULL CHECK(length(btrim(name)) BETWEEN 1 AND 100), structure jsonb NOT NULL,
 created_by text NOT NULL,created_at timestamptz NOT NULL DEFAULT statement_timestamp(),archived_at timestamptz,
 PRIMARY KEY(workspace_id,dataset_id,id),
 FOREIGN KEY(workspace_id,dataset_id) REFERENCES os_v1.datasets(workspace_id,id),
 FOREIGN KEY(workspace_id,created_by) REFERENCES os_v1.memberships(workspace_id,principal_id)
);
ALTER TABLE os_v1.board_templates ENABLE ROW LEVEL SECURITY;
ALTER TABLE os_v1.board_templates FORCE ROW LEVEL SECURITY;
REVOKE ALL ON os_v1.board_templates FROM PUBLIC;
GRANT SELECT,INSERT,UPDATE ON os_v1.board_templates TO os_v1_executor;
CREATE POLICY executor_templates ON os_v1.board_templates TO os_v1_executor USING(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=board_templates.workspace_id AND d.id=board_templates.dataset_id AND d.kind='active')) WITH CHECK(EXISTS(SELECT 1 FROM os_v1.datasets d WHERE d.workspace_id=board_templates.workspace_id AND d.id=board_templates.dataset_id AND d.kind='active'));
CREATE TRIGGER active_dataset_guard BEFORE INSERT OR UPDATE OR DELETE ON os_v1.board_templates FOR EACH ROW EXECUTE FUNCTION os_v1.guard_dataset_rows();
CREATE FUNCTION os_v1.board_request_v9(token_digest text,w uuid,d uuid,b uuid,op text,p jsonb)
RETURNS jsonb LANGUAGE plpgsql SECURITY DEFINER SET search_path='' AS $$
DECLARE ctx jsonb;snap jsonb; actor text; wr text; member text; role_text text; kind_text text; cid uuid;iid uuid;tid uuid;bid uuid;name_text text;v jsonb;structure jsonb;entry jsonb;mapping jsonb:='{}';newid uuid;oldid text;cfg jsonb;cnt int; result jsonb; template_id uuid;
BEGIN
 IF op NOT IN ('read','create_column','set_cell','bulk_set_cell','board_access','set_board_access','set_member_role','template_save','template_list','template_create_board','template_archive') THEN RETURN os_v1.board_request_v8(token_digest,w,d,b,op,p);END IF;
 IF p IS NULL OR jsonb_typeof(p)<>'object' OR octet_length(p::text)>32768 THEN RAISE EXCEPTION 'invalid payload' USING ERRCODE='22023';END IF;
 IF op='create_column' AND coalesce(p->>'kind','') NOT IN ('member','team') THEN RETURN os_v1.board_request_v8(token_digest,w,d,b,op,p);END IF;
 IF op IN ('set_cell','bulk_set_cell') THEN
  snap:=os_v1.board_request(token_digest,w,d,b,'read','{}');
  SELECT x.kind INTO kind_text FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=(p->>'column_id')::uuid;
  IF coalesce(kind_text,'') NOT IN ('member','team') THEN RETURN os_v1.board_request_v8(token_digest,w,d,b,op,p);END IF;
 END IF;
 ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');wr:=ctx->>'role';
 SELECT t.principal_id INTO actor FROM os_v1.access_tokens t JOIN os_v1.memberships m ON m.workspace_id=t.workspace_id AND m.principal_id=t.principal_id WHERE t.digest=token_digest AND t.workspace_id=w AND t.revoked_at IS NULL AND t.expires_at>statement_timestamp();
 IF NOT FOUND THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op NOT IN ('read','board_access','template_list') THEN
  PERFORM 1 FROM os_v1.datasets x WHERE x.workspace_id=w AND x.id=d FOR UPDATE;
  ctx:=os_v1.board_request(token_digest,w,d,NULL,'context','{}');wr:=ctx->>'role';
 END IF;
 IF op IN ('set_member_role','template_list','template_create_board','template_archive') THEN
  IF b IS NOT NULL OR wr<>'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
  IF op='set_member_role' THEN
   member:=p->>'principal_id';role_text:=p->>'role';
   IF member IS NULL OR member=actor OR role_text IS NULL OR role_text NOT IN ('editor','viewer') THEN RAISE EXCEPTION 'invalid member role' USING ERRCODE='22023';END IF;
   UPDATE os_v1.memberships x SET role=role_text WHERE x.workspace_id=w AND x.principal_id=member AND x.role IN ('editor','viewer');
   IF NOT FOUND THEN RAISE EXCEPTION 'invalid member' USING ERRCODE='22023';END IF;
   RETURN jsonb_build_object('updated',true);
  END IF;
  IF op='template_list' THEN
   RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.id,'name',x.name,'groups',jsonb_array_length(x.structure->'groups'),'columns',jsonb_array_length(x.structure->'columns')) ORDER BY x.name,x.id) FROM os_v1.board_templates x WHERE x.workspace_id=w AND x.dataset_id=d AND x.archived_at IS NULL),'[]');
  END IF;
  template_id:=(p->>'template_id')::uuid;
  SELECT x.structure INTO structure FROM os_v1.board_templates x WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=template_id AND x.archived_at IS NULL;
  IF NOT FOUND THEN RAISE EXCEPTION 'invalid template' USING ERRCODE='22023';END IF;
  IF op='template_archive' THEN
   UPDATE os_v1.board_templates x SET archived_at=statement_timestamp() WHERE x.workspace_id=w AND x.dataset_id=d AND x.id=template_id;
   RETURN jsonb_build_object('id',template_id);
  END IF;
  name_text:=btrim(coalesce(p->>'name',''));
  IF length(name_text) NOT BETWEEN 1 AND 180 THEN RAISE EXCEPTION 'invalid name' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.boards(workspace_id,dataset_id,name,visibility,folder_id) VALUES(w,d,name_text,'private',(p->>'folder_id')::uuid) RETURNING id INTO bid;
  FOR entry IN SELECT * FROM jsonb_array_elements(structure->'groups') LOOP
   INSERT INTO os_v1.groups(workspace_id,dataset_id,board_id,name,color,position) VALUES(w,d,bid,entry->>'name',entry->>'color',(entry->>'position')::int);
  END LOOP;
  FOR entry IN SELECT * FROM jsonb_array_elements(structure->'columns') LOOP
   INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind,position,config) VALUES(w,d,bid,entry->>'name',entry->>'kind',(entry->>'position')::int,CASE WHEN entry->>'kind' IN ('formula','mirror') THEN '{}'::jsonb ELSE entry->'config' END) RETURNING id INTO newid;
   mapping:=mapping||jsonb_build_object(entry->>'id',newid);
  END LOOP;
  FOR entry IN SELECT * FROM jsonb_array_elements(structure->'columns') LOOP
   cfg:=entry->'config';oldid:=entry->>'id';
   IF entry->>'kind'='formula' AND mapping ? (cfg->>'left') AND mapping ? (cfg->>'right') THEN
    cfg:=jsonb_build_object('left',mapping->(cfg->>'left'),'right',mapping->(cfg->>'right'),'operator',cfg->>'operator');
   ELSIF entry->>'kind'='mirror' AND mapping ? (cfg->>'relation') THEN
    cfg:=jsonb_build_object('relation',mapping->(cfg->>'relation'),'target_name',cfg->>'target_name');
   ELSE CONTINUE;END IF;
   UPDATE os_v1.columns x SET config=cfg WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=bid AND x.id=(mapping->>oldid)::uuid;
  END LOOP;
  RETURN jsonb_build_object('id',bid);
 END IF;
 IF b IS NULL THEN RAISE EXCEPTION 'invalid board' USING ERRCODE='22023';END IF;
 snap:=os_v1.board_request_v8(token_digest,w,d,b,'read','{}');
 IF op='read' THEN
  -- Only names/IDs of members currently able to read this board, never token or contact data.
  WITH eligible AS (SELECT m.principal_id,coalesce(pr.display_name,m.principal_id) AS name FROM os_v1.memberships m LEFT JOIN os_v1.member_profiles pr ON pr.workspace_id=m.workspace_id AND pr.principal_id=m.principal_id WHERE m.workspace_id=w AND (m.role='owner' OR snap->'board'->>'visibility'='workspace' OR EXISTS(SELECT 1 FROM os_v1.board_memberships z WHERE z.workspace_id=w AND z.dataset_id=d AND z.board_id=b AND z.principal_id=m.principal_id))),
  eligible_teams AS (SELECT x.id,x.name FROM os_v1.teams x WHERE x.workspace_id=w AND x.archived_at IS NULL AND NOT EXISTS(SELECT 1 FROM os_v1.team_members tm WHERE tm.workspace_id=w AND tm.team_id=x.id AND NOT EXISTS(SELECT 1 FROM eligible e WHERE e.principal_id=tm.principal_id)))
  SELECT jsonb_build_object('members',coalesce((SELECT jsonb_agg(to_jsonb(e) ORDER BY e.name,e.principal_id) FROM eligible e),'[]'),'teams',coalesce((SELECT jsonb_agg(to_jsonb(t) ORDER BY t.name,t.id) FROM eligible_teams t),'[]')) INTO result;
  -- Strip unavailable identity values from the response (old assignments retained).
  snap:=jsonb_set(snap,'{values}',coalesce((SELECT jsonb_agg(j.value) FROM jsonb_array_elements(snap->'values') j WHERE NOT EXISTS(SELECT 1 FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id::text=j.value->>'column_id' AND ((x.kind='member' AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(result->'members') e WHERE e->>'principal_id'=j.value->'typed_value'#>>'{}')) OR (x.kind='team' AND NOT EXISTS(SELECT 1 FROM jsonb_array_elements(result->'teams') e WHERE e->>'id'=j.value->'typed_value'#>>'{}'))))),'[]'));
  RETURN snap||jsonb_build_object('assignment_options',result);
 END IF;
 IF op IN ('board_access','set_board_access','template_save') AND wr<>'owner' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op='board_access' THEN
  RETURN coalesce((SELECT jsonb_agg(jsonb_build_object('principal_id',m.principal_id,'name',coalesce(pr.display_name,m.principal_id),'workspace_role',m.role,'board_role',z.role) ORDER BY coalesce(pr.display_name,m.principal_id),m.principal_id) FROM os_v1.memberships m LEFT JOIN os_v1.member_profiles pr ON pr.workspace_id=m.workspace_id AND pr.principal_id=m.principal_id LEFT JOIN os_v1.board_memberships z ON z.workspace_id=w AND z.dataset_id=d AND z.board_id=b AND z.principal_id=m.principal_id WHERE m.workspace_id=w),'[]');
 END IF;
 IF op='set_board_access' THEN
  member:=p->>'principal_id';role_text:=p->>'role';
  IF NOT EXISTS(SELECT 1 FROM os_v1.memberships m WHERE m.workspace_id=w AND m.principal_id=member AND m.role<>'owner') OR (role_text IS NOT NULL AND role_text NOT IN ('viewer','editor')) THEN RAISE EXCEPTION 'invalid access' USING ERRCODE='22023';END IF;
  IF role_text='editor' AND NOT EXISTS(SELECT 1 FROM os_v1.memberships m WHERE m.workspace_id=w AND m.principal_id=member AND m.role='editor') THEN RAISE EXCEPTION 'workspace viewer cannot edit' USING ERRCODE='22023';END IF;
  IF role_text IS NULL THEN DELETE FROM os_v1.board_memberships x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.principal_id=member;
  ELSE INSERT INTO os_v1.board_memberships(workspace_id,dataset_id,board_id,principal_id,role) VALUES(w,d,b,member,role_text) ON CONFLICT(workspace_id,dataset_id,board_id,principal_id) DO UPDATE SET role=excluded.role;END IF;
  RETURN jsonb_build_object('updated',true);
 END IF;
 IF op='template_save' THEN
  name_text:=btrim(coalesce(p->>'name',''));
  IF length(name_text) NOT BETWEEN 1 AND 100 OR (SELECT count(*) FROM os_v1.board_templates x WHERE x.workspace_id=w AND x.dataset_id=d)>=100 OR jsonb_array_length(snap->'groups')>100 OR jsonb_array_length(snap->'columns')>100 THEN RAISE EXCEPTION 'invalid template or limit' USING ERRCODE='22023';END IF;
  SELECT jsonb_build_object('groups',coalesce((SELECT jsonb_agg(jsonb_build_object('name',x.name,'color',x.color,'position',x.position) ORDER BY x.position,x.id) FROM os_v1.groups x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b),'[]'),'columns',coalesce((SELECT jsonb_agg(jsonb_build_object('id',x.id,'name',x.name,'kind',x.kind,'position',x.position,'config',x.config) ORDER BY x.position,x.id) FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b),'[]')) INTO structure;
  IF octet_length(structure::text)>128000 THEN RAISE EXCEPTION 'template too large' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.board_templates(workspace_id,dataset_id,name,structure,created_by) VALUES(w,d,name_text,structure,actor) RETURNING id INTO tid;
  RETURN jsonb_build_object('id',tid);
 END IF;
 IF snap->>'editable' IS DISTINCT FROM 'true' THEN RAISE EXCEPTION 'not authorized' USING ERRCODE='42501';END IF;
 IF op='create_column' THEN
  name_text:=btrim(coalesce(p->>'name',''));
  IF length(name_text) NOT BETWEEN 1 AND 180 THEN RAISE EXCEPTION 'invalid name' USING ERRCODE='22023';END IF;
  INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind,position) VALUES(w,d,b,name_text,p->>'kind',(SELECT coalesce(max(x.position),-1)+1 FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b)) RETURNING id INTO cid;
  RETURN jsonb_build_object('id',cid);
 END IF;
 IF op<>'set_cell' THEN RAISE EXCEPTION 'unsupported assignment edit' USING ERRCODE='22023';END IF;
 cid:=(p->>'column_id')::uuid;iid:=(p->>'item_id')::uuid;v:=p->'value';
 SELECT x.kind INTO kind_text FROM os_v1.columns x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=cid;
 IF kind_text NOT IN ('member','team') OR v IS NULL OR NOT EXISTS(SELECT 1 FROM os_v1.items x WHERE x.workspace_id=w AND x.dataset_id=d AND x.board_id=b AND x.id=iid AND coalesce(x.source_state,'')<>'deleted') THEN RAISE EXCEPTION 'invalid assignment' USING ERRCODE='22023';END IF;
 IF v<>'null'::jsonb THEN
  IF jsonb_typeof(v)<>'string' THEN RAISE EXCEPTION 'invalid identity' USING ERRCODE='22023';END IF;
  member:=v#>>'{}';
  IF kind_text='member' THEN
   IF NOT EXISTS(SELECT 1 FROM os_v1.memberships m WHERE m.workspace_id=w AND m.principal_id=member AND (m.role='owner' OR snap->'board'->>'visibility'='workspace' OR EXISTS(SELECT 1 FROM os_v1.board_memberships z WHERE z.workspace_id=w AND z.dataset_id=d AND z.board_id=b AND z.principal_id=m.principal_id))) THEN RAISE EXCEPTION 'member has no board access' USING ERRCODE='22023';END IF;
  ELSE
   IF NOT EXISTS(SELECT 1 FROM os_v1.teams x WHERE x.workspace_id=w AND x.id::text=member AND x.archived_at IS NULL AND NOT EXISTS(SELECT 1 FROM os_v1.team_members tm JOIN os_v1.memberships m ON m.workspace_id=tm.workspace_id AND m.principal_id=tm.principal_id WHERE tm.workspace_id=w AND tm.team_id=x.id AND m.role<>'owner' AND snap->'board'->>'visibility'<>'workspace' AND NOT EXISTS(SELECT 1 FROM os_v1.board_memberships z WHERE z.workspace_id=w AND z.dataset_id=d AND z.board_id=b AND z.principal_id=m.principal_id))) THEN RAISE EXCEPTION 'team has inaccessible members' USING ERRCODE='22023';END IF;
  END IF;
 END IF;
 INSERT INTO os_v1.cell_values(workspace_id,dataset_id,board_id,item_id,column_id,typed_value) VALUES(w,d,b,iid,cid,v) ON CONFLICT(workspace_id,dataset_id,board_id,item_id,column_id) DO UPDATE SET typed_value=excluded.typed_value;
 RETURN jsonb_build_object('id',iid);
END $$;
GRANT CREATE ON SCHEMA os_v1 TO os_v1_executor;
ALTER FUNCTION os_v1.board_request_v9(text,uuid,uuid,uuid,text,jsonb) OWNER TO os_v1_executor;
REVOKE CREATE ON SCHEMA os_v1 FROM os_v1_executor;
REVOKE ALL ON FUNCTION os_v1.board_request_v9(text,uuid,uuid,uuid,text,jsonb) FROM PUBLIC;
GRANT EXECUTE ON FUNCTION os_v1.board_request_v9(text,uuid,uuid,uuid,text,jsonb) TO os_v1_api;
COMMIT;
