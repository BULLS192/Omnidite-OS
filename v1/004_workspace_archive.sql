-- OS-02: additive private schema; run only in an empty disposable database first.
-- No API exposure or application grants. Owner-only provisioning until authenticated
-- server-side authorization and archive ingestion are separately accepted.
BEGIN;
CREATE SCHEMA os_v1;
REVOKE ALL ON SCHEMA os_v1 FROM PUBLIC;
CREATE TABLE os_v1.workspaces (
 id uuid PRIMARY KEY DEFAULT gen_random_uuid(), tenant_id uuid NOT NULL,
 name text NOT NULL CHECK(length(btrim(name))>0), UNIQUE(tenant_id,id)
);
CREATE TABLE os_v1.memberships (
 workspace_id uuid REFERENCES os_v1.workspaces(id), principal_id text NOT NULL,
 role text NOT NULL CHECK(role IN ('owner','editor','viewer')),
 PRIMARY KEY(workspace_id,principal_id)
);
CREATE TABLE os_v1.datasets (
 workspace_id uuid REFERENCES os_v1.workspaces(id), id uuid DEFAULT gen_random_uuid(),
 kind text NOT NULL CHECK(kind IN ('active','archive')),
 source_system text, source_account text, manifest_sha256 text,
 state text NOT NULL DEFAULT 'staged' CHECK(state IN ('staged','verified','sealed')),
 CHECK(kind='active' OR (source_system IS NOT NULL AND source_account IS NOT NULL AND manifest_sha256 IS NOT NULL)),
 CHECK(manifest_sha256 IS NULL OR manifest_sha256 ~ '^[0-9a-f]{64}$'),
 PRIMARY KEY(workspace_id,id)
);
CREATE UNIQUE INDEX archive_manifest_identity ON os_v1.datasets(workspace_id,source_system,source_account,manifest_sha256) WHERE kind='archive';
CREATE TABLE os_v1.folders (
 workspace_id uuid NOT NULL, dataset_id uuid NOT NULL,id uuid DEFAULT gen_random_uuid(), parent_id uuid,
 name text NOT NULL, position integer NOT NULL DEFAULT 0, source_id text, raw jsonb NOT NULL DEFAULT '{}',
 PRIMARY KEY(workspace_id,dataset_id,id),
 FOREIGN KEY(workspace_id,dataset_id) REFERENCES os_v1.datasets(workspace_id,id),
 FOREIGN KEY(workspace_id,dataset_id,parent_id) REFERENCES os_v1.folders(workspace_id,dataset_id,id),
 UNIQUE(workspace_id,dataset_id,source_id), CHECK(parent_id IS NULL OR parent_id<>id)
);
CREATE TABLE os_v1.boards (
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,id uuid DEFAULT gen_random_uuid(),folder_id uuid,
 name text NOT NULL, position integer NOT NULL DEFAULT 0, visibility text NOT NULL DEFAULT 'private' CHECK(visibility IN ('private','workspace','shared')),
 source_id text, source_state text, raw jsonb NOT NULL DEFAULT '{}',
 PRIMARY KEY(workspace_id,dataset_id,id), FOREIGN KEY(workspace_id,dataset_id) REFERENCES os_v1.datasets(workspace_id,id),
 FOREIGN KEY(workspace_id,dataset_id,folder_id) REFERENCES os_v1.folders(workspace_id,dataset_id,id),
 UNIQUE(workspace_id,dataset_id,source_id)
);
CREATE TABLE os_v1.board_memberships (
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,principal_id text NOT NULL,
 role text NOT NULL CHECK(role IN ('owner','editor','viewer')),
 PRIMARY KEY(workspace_id,dataset_id,board_id,principal_id),
 FOREIGN KEY(workspace_id,dataset_id,board_id) REFERENCES os_v1.boards(workspace_id,dataset_id,id),
 FOREIGN KEY(workspace_id,principal_id) REFERENCES os_v1.memberships(workspace_id,principal_id)
);
CREATE TABLE os_v1.groups (
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,id uuid DEFAULT gen_random_uuid(),
 name text NOT NULL, position integer NOT NULL DEFAULT 0, source_id text, raw jsonb NOT NULL DEFAULT '{}',
 PRIMARY KEY(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id) REFERENCES os_v1.boards(workspace_id,dataset_id,id),
 UNIQUE(workspace_id,dataset_id,board_id,source_id)
);
CREATE TABLE os_v1.columns (
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,id uuid DEFAULT gen_random_uuid(),
 name text NOT NULL, kind text NOT NULL, position integer NOT NULL DEFAULT 0, config jsonb NOT NULL DEFAULT '{}',source_id text,raw jsonb NOT NULL DEFAULT '{}',
 PRIMARY KEY(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id) REFERENCES os_v1.boards(workspace_id,dataset_id,id),
 UNIQUE(workspace_id,dataset_id,board_id,source_id)
);
CREATE TABLE os_v1.items (
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,group_id uuid NOT NULL,id uuid DEFAULT gen_random_uuid(),parent_id uuid,
 name text NOT NULL, position integer NOT NULL DEFAULT 0, source_id text, source_board_id text, source_author text,
 source_created_at timestamptz,source_updated_at timestamptz,source_state text,raw jsonb NOT NULL DEFAULT '{}',
 PRIMARY KEY(workspace_id,dataset_id,board_id,id), UNIQUE(workspace_id,dataset_id,board_id,group_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,group_id) REFERENCES os_v1.groups(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,group_id,parent_id) REFERENCES os_v1.items(workspace_id,dataset_id,board_id,group_id,id),
 UNIQUE(workspace_id,dataset_id,board_id,source_id), CHECK(parent_id IS NULL OR parent_id<>id)
);
CREATE TABLE os_v1.cell_values (
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,item_id uuid NOT NULL,column_id uuid NOT NULL,
 typed_value jsonb, raw_value jsonb, display_value text,
 PRIMARY KEY(workspace_id,dataset_id,board_id,item_id,column_id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,item_id) REFERENCES os_v1.items(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,column_id) REFERENCES os_v1.columns(workspace_id,dataset_id,board_id,id)
);
CREATE TABLE os_v1.updates (
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,item_id uuid NOT NULL,id uuid DEFAULT gen_random_uuid(),parent_id uuid,
 body text NOT NULL,source_author text,source_created_at timestamptz,source_updated_at timestamptz,source_id text,raw jsonb NOT NULL DEFAULT '{}',
 PRIMARY KEY(workspace_id,dataset_id,board_id,item_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,item_id) REFERENCES os_v1.items(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,item_id,parent_id) REFERENCES os_v1.updates(workspace_id,dataset_id,board_id,item_id,id),
 UNIQUE(workspace_id,dataset_id,board_id,item_id,source_id),CHECK(parent_id IS NULL OR parent_id<>id)
);
CREATE TABLE os_v1.attachments (
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,board_id uuid NOT NULL,item_id uuid,update_id uuid,id uuid DEFAULT gen_random_uuid(),
 filename text NOT NULL,source_id text,state text NOT NULL CHECK(state IN ('available','missing','unverified')),
 sha256 text,bytes bigint CHECK(bytes>=0), private_object_key text,raw jsonb NOT NULL DEFAULT '{}',
 PRIMARY KEY(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id) REFERENCES os_v1.boards(workspace_id,dataset_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,item_id) REFERENCES os_v1.items(workspace_id,dataset_id,board_id,id),
 FOREIGN KEY(workspace_id,dataset_id,board_id,item_id,update_id) REFERENCES os_v1.updates(workspace_id,dataset_id,board_id,item_id,id),
 CHECK(update_id IS NULL OR item_id IS NOT NULL),
 CHECK(sha256 IS NULL OR sha256 ~ '^[0-9a-f]{64}$'),
 CHECK(state<>'available' OR (sha256 IS NOT NULL AND bytes IS NOT NULL AND private_object_key IS NOT NULL))
);
CREATE TABLE os_v1.import_exceptions (
 workspace_id uuid NOT NULL,dataset_id uuid NOT NULL,id uuid DEFAULT gen_random_uuid(),source_type text NOT NULL,source_id text,
 reason text NOT NULL, raw jsonb NOT NULL DEFAULT '{}', PRIMARY KEY(workspace_id,dataset_id,id),
 FOREIGN KEY(workspace_id,dataset_id) REFERENCES os_v1.datasets(workspace_id,id)
);
CREATE TABLE os_v1.restore_links (
 workspace_id uuid NOT NULL,archive_dataset_id uuid NOT NULL,active_dataset_id uuid NOT NULL,
 source_board_id uuid NOT NULL, restored_board_id uuid NOT NULL,
 PRIMARY KEY(workspace_id,archive_dataset_id,source_board_id,active_dataset_id,restored_board_id),
 FOREIGN KEY(workspace_id,archive_dataset_id,source_board_id) REFERENCES os_v1.boards(workspace_id,dataset_id,id),
 FOREIGN KEY(workspace_id,active_dataset_id,restored_board_id) REFERENCES os_v1.boards(workspace_id,dataset_id,id),
 CHECK(archive_dataset_id<>active_dataset_id)
);
-- Serialize graph writes per dataset via row lock. Prevent modifications of sealed archive
-- rows; keep archived data immutable once ingestion has reconciled and sealed it.
CREATE FUNCTION os_v1.guard_dataset_rows() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
DECLARE w uuid; d uuid; k text; s text;
BEGIN
 IF TG_OP='UPDATE' AND (OLD.workspace_id,OLD.dataset_id) IS DISTINCT FROM (NEW.workspace_id,NEW.dataset_id) THEN RAISE EXCEPTION 'dataset identity immutable'; END IF;
 IF TG_OP='DELETE' THEN w:=OLD.workspace_id;d:=OLD.dataset_id; ELSE w:=NEW.workspace_id;d:=NEW.dataset_id; END IF;
 SELECT kind,state INTO k,s FROM os_v1.datasets WHERE workspace_id=w AND id=d FOR UPDATE;
 IF NOT FOUND THEN RAISE EXCEPTION 'unknown dataset'; END IF;
 IF k='archive' AND s='sealed' THEN RAISE EXCEPTION 'sealed archive is immutable' USING ERRCODE='42501'; END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; ELSE RETURN NEW; END IF;
END $$;
CREATE FUNCTION os_v1.guard_dataset() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
 IF OLD.kind='archive' AND OLD.state='sealed' THEN RAISE EXCEPTION 'sealed archive is immutable' USING ERRCODE='42501'; END IF;
 IF TG_OP='DELETE' THEN RETURN OLD; END IF;
 IF (OLD.workspace_id,OLD.id,OLD.kind,OLD.source_system,OLD.source_account,OLD.manifest_sha256) IS DISTINCT FROM (NEW.workspace_id,NEW.id,NEW.kind,NEW.source_system,NEW.source_account,NEW.manifest_sha256) THEN RAISE EXCEPTION 'dataset identity immutable'; END IF;
 IF OLD.state='staged' AND NEW.state='sealed' THEN RAISE EXCEPTION 'verify before sealing'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER dataset_guard BEFORE UPDATE OR DELETE ON os_v1.datasets FOR EACH ROW EXECUTE FUNCTION os_v1.guard_dataset();
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['folders','boards','groups','columns','items','cell_values','updates','attachments','import_exceptions'] LOOP
 EXECUTE format('CREATE TRIGGER dataset_guard BEFORE INSERT OR UPDATE OR DELETE ON os_v1.%I FOR EACH ROW EXECUTE FUNCTION os_v1.guard_dataset_rows()',t);
 END LOOP;
 FOR t IN SELECT tablename FROM pg_tables WHERE schemaname='os_v1' LOOP
 EXECUTE format('ALTER TABLE os_v1.%I ENABLE ROW LEVEL SECURITY',t);
 EXECUTE format('ALTER TABLE os_v1.%I FORCE ROW LEVEL SECURITY',t);
 END LOOP;
END $$;
REVOKE ALL ON ALL TABLES IN SCHEMA os_v1 FROM PUBLIC;
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA os_v1 FROM PUBLIC;
-- Validate recursive parent chains within the same scope after dataset lock.
CREATE FUNCTION os_v1.guard_parent_cycle() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
DECLARE cycle_found boolean; scope_sql text;
BEGIN
 IF NEW.parent_id IS NULL THEN RETURN NEW; END IF;
 scope_sql := CASE TG_TABLE_NAME
 WHEN 'folders' THEN ''
 WHEN 'items' THEN ' AND t.board_id=$5 AND t.group_id=$6'
 WHEN 'updates' THEN ' AND t.board_id=$5 AND t.item_id=$6' END;
 IF TG_TABLE_NAME='folders' THEN
 EXECUTE 'WITH RECURSIVE chain(id,parent_id) AS (SELECT id,parent_id FROM os_v1.folders WHERE workspace_id=$1 AND dataset_id=$2 AND id=$3 UNION SELECT t.id,t.parent_id FROM os_v1.folders t JOIN chain c ON t.id=c.parent_id WHERE t.workspace_id=$1 AND t.dataset_id=$2) SELECT EXISTS(SELECT 1 FROM chain WHERE id=$4)' INTO cycle_found USING NEW.workspace_id,NEW.dataset_id,NEW.parent_id,NEW.id;
 ELSE
 EXECUTE format('WITH RECURSIVE chain(id,parent_id) AS (SELECT t.id,t.parent_id FROM os_v1.%I t WHERE t.workspace_id=$1 AND t.dataset_id=$2 AND t.id=$3%s UNION SELECT t.id,t.parent_id FROM os_v1.%I t JOIN chain c ON t.id=c.parent_id WHERE t.workspace_id=$1 AND t.dataset_id=$2%s) SELECT EXISTS(SELECT 1 FROM chain WHERE id=$4)',TG_TABLE_NAME,scope_sql,TG_TABLE_NAME,scope_sql)
 INTO cycle_found USING NEW.workspace_id,NEW.dataset_id,NEW.parent_id,NEW.id,NEW.board_id,CASE WHEN TG_TABLE_NAME='items' THEN (to_jsonb(NEW)->>'group_id')::uuid ELSE (to_jsonb(NEW)->>'item_id')::uuid END;
 END IF;
 IF NEW.parent_id=NEW.id OR cycle_found THEN RAISE EXCEPTION 'parent cycle' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $$;
DO $$ DECLARE t text; BEGIN
 FOREACH t IN ARRAY ARRAY['folders','items','updates'] LOOP
 EXECUTE format('CREATE TRIGGER graph_guard BEFORE INSERT OR UPDATE ON os_v1.%I FOR EACH ROW EXECUTE FUNCTION os_v1.guard_parent_cycle()',t);
 END LOOP;
END $$;
ALTER TABLE os_v1.datasets ALTER COLUMN state SET DEFAULT 'staged';
CREATE FUNCTION os_v1.guard_dataset_insert() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
 IF NEW.state<>'staged' THEN RAISE EXCEPTION 'new dataset must be staged'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER dataset_insert BEFORE INSERT ON os_v1.datasets FOR EACH ROW EXECUTE FUNCTION os_v1.guard_dataset_insert();
CREATE FUNCTION os_v1.guard_restore() RETURNS trigger LANGUAGE plpgsql SET search_path='' AS $$
BEGIN
 IF NOT EXISTS (SELECT 1 FROM os_v1.datasets WHERE workspace_id=NEW.workspace_id AND id=NEW.archive_dataset_id AND kind='archive' AND state='sealed') OR
 NOT EXISTS (SELECT 1 FROM os_v1.datasets WHERE workspace_id=NEW.workspace_id AND id=NEW.active_dataset_id AND kind='active') THEN RAISE EXCEPTION 'restore requires sealed archive to active dataset' USING ERRCODE='23514'; END IF;
 RETURN NEW;
END $$;
CREATE TRIGGER restore_guard BEFORE INSERT OR UPDATE ON os_v1.restore_links FOR EACH ROW EXECUTE FUNCTION os_v1.guard_restore();
REVOKE ALL ON ALL FUNCTIONS IN SCHEMA os_v1 FROM PUBLIC;
COMMIT;
