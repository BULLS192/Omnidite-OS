BEGIN;
DO $$
DECLARE w uuid;d uuid;b uuid;g uuid;i uuid;j uuid;dc uuid;sc uuid;rid uuid;q jsonb;payload jsonb;a text:=repeat('h',64);v text:=repeat('i',64);today date:=timezone('UTC',statement_timestamp())::date;
BEGIN
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'Date recipe fixture') RETURNING id INTO w;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(w,'active') RETURNING id INTO d;
 INSERT INTO os_v1.memberships VALUES(w,'date-owner','owner'),(w,'date-viewer','viewer');
 -- Hex digests mirror API validation.
 a:=encode(sha256(convert_to(a,'UTF8')),'hex');v:=encode(sha256(convert_to(v,'UTF8')),'hex');
 INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at) VALUES(a,w,'date-owner',now()+interval '1 day'),(v,w,'date-viewer',now()+interval '1 day');
 INSERT INTO os_v1.boards(workspace_id,dataset_id,name,visibility) VALUES(w,d,'Date board','workspace') RETURNING id INTO b;
 INSERT INTO os_v1.groups(workspace_id,dataset_id,board_id,name) VALUES(w,d,b,'Tasks') RETURNING id INTO g;
 INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,name) VALUES(w,d,b,g,'Open task') RETURNING id INTO i;
 INSERT INTO os_v1.items(workspace_id,dataset_id,board_id,group_id,name) VALUES(w,d,b,g,'Completed task') RETURNING id INTO j;
 INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind,position) VALUES(w,d,b,'Due date','date',0) RETURNING id INTO dc;
 INSERT INTO os_v1.columns(workspace_id,dataset_id,board_id,name,kind,position) VALUES(w,d,b,'Status','status',1) RETURNING id INTO sc;
 INSERT INTO os_v1.cell_values(workspace_id,dataset_id,board_id,item_id,column_id,typed_value) VALUES(w,d,b,i,dc,to_jsonb((today-1)::text)),(w,d,b,j,dc,to_jsonb((today-1)::text)),(w,d,b,i,sc,'"Working on it"'),(w,d,b,j,sc,'"Done"');
 payload:=jsonb_build_object('name','Overdue review','date_column',dc,'status_column',sc,'exclude_label','Done','trigger_kind','overdue','days_ahead',0,'message','Review overdue work');
 BEGIN PERFORM os_v1.board_request_v22(v,w,d,b,'date_automation_create',payload);RAISE EXCEPTION 'viewer created rule';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 q:=os_v1.organization_request_v10(a,w,d,b,'date_automation_create',payload,false,w,d);rid:=(q->>'id')::uuid;
 q:=os_v1.board_request_v22(a,w,d,b,'date_automation_run','{}');
 IF q->>'executed' IS DISTINCT FROM '1' THEN RAISE EXCEPTION 'expected one run';END IF;
 q:=os_v1.board_request_v22(a,w,d,b,'date_automation_run','{}');
 IF q->>'executed' IS DISTINCT FROM '0' THEN RAISE EXCEPTION 'duplicate run';END IF;
 IF (SELECT count(*) FROM os_v1.updates x WHERE x.workspace_id=w AND x.item_id=i)<>1 OR (SELECT count(*) FROM os_v1.updates x WHERE x.workspace_id=w AND x.item_id=j)<>0 THEN RAISE EXCEPTION 'wrong update count';END IF;
 PERFORM os_v1.board_request_v22(a,w,d,b,'date_automation_toggle',jsonb_build_object('rule_id',rid,'enabled',false));
 PERFORM os_v1.board_request_v21(a,w,d,b,'set_cell',jsonb_build_object('item_id',i,'column_id',dc,'value',(today-2)::text));
 q:=os_v1.board_request_v22(a,w,d,b,'date_automation_run','{}');
 IF q->>'executed' IS DISTINCT FROM '0' THEN RAISE EXCEPTION 'disabled rule ran';END IF;
 q:=os_v1.board_request_v22(a,w,d,b,'date_automation_list','{}');
 IF jsonb_array_length(q->'runs')<>1 THEN RAISE EXCEPTION 'history missing';END IF;
END $$;
ROLLBACK;
