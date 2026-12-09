-- Isolated profile/team authorization and persistence. All fixtures rolled back.
BEGIN;
DO $$
DECLARE w uuid; d uuid; other_w uuid; other_d uuid; t uuid; a text:=repeat('a',64); v text:=repeat('b',64); o text:=repeat('c',64); q jsonb;
BEGIN
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'Profile fixture') RETURNING id INTO w;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(w,'active') RETURNING id INTO d;
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'Other profile fixture') RETURNING id INTO other_w;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(other_w,'active') RETURNING id INTO other_d;
 INSERT INTO os_v1.memberships VALUES(w,'owner-fixture','owner'),(w,'viewer-fixture','viewer'),(other_w,'other-fixture','owner');
 INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at) VALUES(a,w,'owner-fixture',now()+interval '1 hour'),(v,w,'viewer-fixture',now()+interval '1 hour'),(o,other_w,'other-fixture',now()+interval '1 hour');
 q:=os_v1.board_request_v3(a,w,d,NULL,'profile_read','{}');
 IF q->>'principal_id'<>'owner-fixture' OR (q->>'saved')::boolean THEN RAISE EXCEPTION 'default profile failed'; END IF;
 PERFORM os_v1.board_request_v3(a,w,d,NULL,'profile_save','{"display_name":"Founder fixture","job_title":"Owner","theme":"dark","avatar_jpeg":null}');
 q:=os_v1.board_request_v3(a,w,d,NULL,'profile_read','{}');
 IF q->>'theme'<>'dark' OR q->>'display_name'<>'Founder fixture' THEN RAISE EXCEPTION 'profile not persisted'; END IF;
 PERFORM os_v1.board_request_v3(v,w,d,NULL,'profile_save','{"display_name":"Viewer fixture","job_title":"Member","theme":"light","avatar_jpeg":null}');
 BEGIN
  PERFORM os_v1.board_request_v3(v,w,d,NULL,'profile_save','{"display_name":"bad","theme":"light","principal_id":"owner-fixture"}');
  RAISE EXCEPTION 'principal override accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM os_v1.board_request_v3(a,w,d,NULL,'profile_save','{"display_name":"bad","theme":"dark","avatar_jpeg":"PHN2Zz4="}');
  RAISE EXCEPTION 'invalid avatar accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM os_v1.board_request_v3(v,w,d,NULL,'directory','{}');
  RAISE EXCEPTION 'viewer directory access';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 q:=os_v1.board_request_v3(a,w,d,NULL,'directory','{}');
 IF q->>'total'<>'2' OR q::text LIKE '%digest%' OR q::text LIKE '%other-fixture%' THEN RAISE EXCEPTION 'directory scope failed'; END IF;
 q:=os_v1.board_request_v3(a,w,d,NULL,'team_create','{"name":"Engineering","description":"Fixture only"}');
 t:=(q->>'id')::uuid;
 IF jsonb_array_length(os_v1.board_request_v3(v,w,d,NULL,'team_list','{}'))<>0 THEN RAISE EXCEPTION 'unjoined teams visible'; END IF;
 PERFORM os_v1.board_request_v3(a,w,d,NULL,'team_add_member',jsonb_build_object('team_id',t,'principal_id','viewer-fixture'));
 IF jsonb_array_length(os_v1.board_request_v3(v,w,d,NULL,'team_list','{}'))<>1 THEN RAISE EXCEPTION 'team member cannot see team'; END IF;
 BEGIN
  PERFORM os_v1.board_request_v3(v,w,d,NULL,'team_update',jsonb_build_object('team_id',t,'name','bad'));
  RAISE EXCEPTION 'viewer modified team';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN
  PERFORM os_v1.board_request_v3(a,w,d,NULL,'team_add_member',jsonb_build_object('team_id',t,'principal_id','other-fixture'));
  RAISE EXCEPTION 'cross workspace member accepted';
 EXCEPTION WHEN invalid_parameter_value THEN NULL; END;
 BEGIN
  PERFORM os_v1.board_request_v3(o,w,d,NULL,'profile_read','{}');
  RAISE EXCEPTION 'cross workspace token accepted';
 EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 PERFORM os_v1.board_request_v3(a,w,d,NULL,'team_update',jsonb_build_object('team_id',t,'name','Engineering revised','description','Updated fixture'));
 q:=os_v1.board_request_v3(a,w,d,NULL,'team_list','{}');
 IF q->0->>'name'<>'Engineering revised' THEN RAISE EXCEPTION 'team update failed'; END IF;
 PERFORM os_v1.board_request_v3(a,w,d,NULL,'team_remove_member',jsonb_build_object('team_id',t,'principal_id','viewer-fixture'));
 IF jsonb_array_length(os_v1.board_request_v3(v,w,d,NULL,'team_list','{}'))<>0 THEN RAISE EXCEPTION 'team removal failed'; END IF;
 IF NOT EXISTS(SELECT 1 FROM os_v1.memberships m WHERE m.workspace_id=w AND m.principal_id='viewer-fixture' AND m.role='viewer') THEN RAISE EXCEPTION 'team operation changed role'; END IF;
 PERFORM os_v1.board_request_v3(a,w,d,NULL,'team_archive',jsonb_build_object('team_id',t));
 IF jsonb_array_length(os_v1.board_request_v3(a,w,d,NULL,'team_list','{}'))<>0 THEN RAISE EXCEPTION 'team archive failed'; END IF;
END $$;
SET LOCAL ROLE os_v1_api;
DO $$ BEGIN
 BEGIN PERFORM count(*) FROM os_v1.member_profiles; RAISE EXCEPTION 'direct profile access'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
 BEGIN PERFORM count(*) FROM os_v1.teams; RAISE EXCEPTION 'direct team access'; EXCEPTION WHEN insufficient_privilege THEN NULL; END;
END $$;
RESET ROLE;
ROLLBACK;
