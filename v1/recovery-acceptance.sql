-- Rehearsal uses only synthetic browser records restored into a different database.
BEGIN;
DO $$
DECLARE b uuid:='00000000-0000-4000-8000-000000000003';w uuid:='00000000-0000-4000-8000-000000000001';d uuid:='00000000-0000-4000-8000-000000000002';s jsonb;aid uuid;file jsonb;
BEGIN
 IF current_database()<>'os_recovery_fixture' THEN RAISE EXCEPTION 'incorrect recovery database';END IF;
 s:=os_v1.board_request_v2(encode(sha256(convert_to(repeat('y',43),'UTF8')),'hex'),w,d,b,'read','{}');
 IF s->>'editable'<>'false' OR NOT EXISTS(SELECT 1 FROM jsonb_array_elements(s->'items') x WHERE x->>'name'='Persistent connected task') THEN RAISE EXCEPTION 'restored board authorization/data mismatch';END IF;
 SELECT (x->>'id')::uuid INTO aid FROM jsonb_array_elements(s->'attachments') x WHERE x->>'filename'='test-note.txt';
 IF aid IS NULL THEN RAISE EXCEPTION 'restored attachment missing';END IF;
 file:=os_v1.board_request_v2(encode(sha256(convert_to(repeat('y',43),'UTF8')),'hex'),w,d,b,'download_attachment',jsonb_build_object('attachment_id',aid));
 IF convert_from(decode(file->>'base64','base64'),'UTF8')<>'isolated attachment test' THEN RAISE EXCEPTION 'restored file integrity mismatch';END IF;
 IF EXISTS(SELECT 1 FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace WHERE n.nspname='os_v1' AND c.relkind='r' AND NOT c.relforcerowsecurity) THEN RAISE EXCEPTION 'restored RLS missing';END IF;
END $$;
SET LOCAL ROLE os_v1_fixture_login;
DO $$ BEGIN
 BEGIN PERFORM count(*) FROM os_v1.attachment_blobs;RAISE EXCEPTION 'direct restored blob access';EXCEPTION WHEN insufficient_privilege THEN NULL;END;
END $$;
ROLLBACK;
