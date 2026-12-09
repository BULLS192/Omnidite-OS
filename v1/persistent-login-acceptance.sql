-- Disposable credentials only; no production records.
BEGIN;
DO $$
DECLARE w uuid;d uuid;a text:=repeat('a',64);s text:=repeat('b',64);p text:=repeat('c',64);q jsonb;
BEGIN
 INSERT INTO os_v1.workspaces(tenant_id,name) VALUES(gen_random_uuid(),'Auth fixture') RETURNING id INTO w;
 INSERT INTO os_v1.datasets(workspace_id,kind) VALUES(w,'active') RETURNING id INTO d;
 INSERT INTO os_v1.memberships VALUES(w,'auth-owner','owner');
 INSERT INTO os_v1.access_tokens(digest,workspace_id,principal_id,expires_at) VALUES(a,w,'auth-owner',now()+interval '2 days');
 q:=os_v1.auth_request('exchange',a,s,w,d,NULL,NULL,false);
 IF q->>'ok'<>'true' OR (q->>'max_age')::int>172800 THEN RAISE EXCEPTION 'exchange failed';END IF;
 IF os_v1.auth_request('check',s,NULL,w,d,NULL,NULL,true)->>'ok'<>'true' OR os_v1.auth_request('check',s,NULL,w,d,NULL,NULL,false)->>'ok'<>'false' THEN RAISE EXCEPTION 'cookie scope failed';END IF;
 IF os_v1.auth_request('enroll',s,NULL,w,d,'fixture@example.invalid','fixture-only-password',true)->>'ok'<>'true' THEN RAISE EXCEPTION 'enrollment failed';END IF;
 IF EXISTS(SELECT 1 FROM os_v1.login_accounts x WHERE x.workspace_id=w AND (x.password_hash='fixture-only-password' OR x.password_hash NOT LIKE '$2%')) THEN RAISE EXCEPTION 'password not hashed';END IF;
 IF os_v1.auth_request('enroll',a,NULL,w,d,'other@example.invalid','different-fixture-password',false)->>'ok'<>'false' THEN RAISE EXCEPTION 'account overwritten';END IF;
 IF os_v1.auth_request('login',NULL,p,w,d,'fixture@example.invalid','wrong-fixture-password',false)->>'ok'<>'false' THEN RAISE EXCEPTION 'wrong password accepted';END IF;
 IF os_v1.auth_request('login',NULL,p,w,d,'FIXTURE@example.invalid','fixture-only-password',false)->>'ok'<>'true' THEN RAISE EXCEPTION 'password login failed';END IF;
 UPDATE os_v1.access_tokens SET revoked_at=now() WHERE digest=a;
 IF os_v1.auth_request('check',s,NULL,w,d,NULL,NULL,true)->>'ok'<>'false' OR os_v1.auth_request('check',p,NULL,w,d,NULL,NULL,true)->>'ok'<>'true' THEN RAISE EXCEPTION 'recovery revocation not respected or password session tied to recovery';END IF;
 IF os_v1.auth_request('logout',p,NULL,w,d,NULL,NULL,true)->>'ok'<>'true' OR os_v1.auth_request('check',p,NULL,w,d,NULL,NULL,true)->>'ok'<>'false' THEN RAISE EXCEPTION 'logout failed';END IF;
 FOR i IN 1..5 LOOP
  IF os_v1.auth_request('login',NULL,repeat('d',64),w,d,'fixture@example.invalid','incorrect-fixture-password',false)->>'ok'<>'false' THEN RAISE EXCEPTION 'wrong password accepted';END IF;
 END LOOP;
 IF os_v1.auth_request('login',NULL,repeat('d',64),w,d,'fixture@example.invalid','fixture-only-password',false)->>'ok'<>'false' THEN RAISE EXCEPTION 'lockout failed';END IF;
END $$;
SET LOCAL ROLE os_v1_api;
DO $$ BEGIN
 BEGIN PERFORM count(*) FROM os_v1.login_accounts;RAISE EXCEPTION 'direct hash access';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
 BEGIN PERFORM count(*) FROM os_v1.login_sessions;RAISE EXCEPTION 'direct session access';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END $$;
RESET ROLE;
ROLLBACK;
