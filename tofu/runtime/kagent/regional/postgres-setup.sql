-- Adapted from Agent Substrate's vendored postgressetup/setup.sql
-- (tofu/runtime/agent-substrate/regional/postgres-setup.sql), the same upstream-documented
-- approach for provisioning an external (bring-your-own) PostgreSQL database that kagent's own
-- database configuration guide describes:
-- https://kagent.dev/docs/kagent/0.x/operations/operational-considerations/#database-configuration
--
-- Adapted for Cloud SQL: the administrator connection below is Cloud SQL's built-in postgres
-- login, which is cloudsqlsuperuser rather than a true PostgreSQL superuser. On PostgreSQL 16+,
-- role membership no longer implies SET ROLE by itself, so this script explicitly grants the
-- administrator owner_role membership with INHERIT and SET before using that role's authority to
-- create the schema and set its default privileges.

SELECT
    set_config('kagent.setup_schema', :'kagent_schema', true) AS schema,
    set_config('kagent.setup_owner_role', :'kagent_owner_role', true) AS owner_role,
    set_config('kagent.setup_owner_user', :'kagent_owner_user', true) AS owner_user,
    set_config('kagent.setup_owner_password', :'kagent_owner_password', true) AS owner_password,
    set_config('kagent.setup_readwrite_role', :'kagent_readwrite_role', true) AS readwrite_role,
    set_config('kagent.setup_readwrite_user', :'kagent_readwrite_user', true) AS readwrite_user,
    set_config('kagent.setup_readwrite_password', :'kagent_readwrite_password', true) AS readwrite_password
\gset

DO $setup$
DECLARE
    schema_name text := current_setting('kagent.setup_schema');
    owner_role text := current_setting('kagent.setup_owner_role');
    owner_user text := current_setting('kagent.setup_owner_user');
    owner_password text := NULLIF(current_setting('kagent.setup_owner_password'), '');
    readwrite_role text := current_setting('kagent.setup_readwrite_role');
    readwrite_user text := current_setting('kagent.setup_readwrite_user');
    readwrite_password text := NULLIF(current_setting('kagent.setup_readwrite_password'), '');
    managed record;
    role_attrs record;
    schema_owner text;
BEGIN
    PERFORM pg_advisory_xact_lock(hashtextextended('kagent:setup:' || schema_name, 0));

    FOR managed IN SELECT * FROM (VALUES
        (owner_role, false, NULL::text),
        (readwrite_role, false, NULL::text),
        (owner_user, true, owner_password),
        (readwrite_user, true, readwrite_password)
    ) AS roles(name, can_login, password) LOOP
        SELECT rolcanlogin, rolsuper, rolcreatedb, rolcreaterole, rolreplication, rolinherit
          INTO role_attrs FROM pg_roles WHERE rolname = managed.name;
        IF NOT FOUND THEN
            IF managed.can_login THEN
                EXECUTE format('CREATE ROLE %I LOGIN NOINHERIT NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION', managed.name);
            ELSE
                EXECUTE format('CREATE ROLE %I NOLOGIN NOSUPERUSER NOCREATEDB NOCREATEROLE NOREPLICATION', managed.name);
            END IF;
        ELSIF role_attrs.rolcanlogin <> managed.can_login OR role_attrs.rolsuper
           OR role_attrs.rolcreatedb OR role_attrs.rolcreaterole OR role_attrs.rolreplication
           OR (managed.can_login AND role_attrs.rolinherit) THEN
            RAISE EXCEPTION 'managed PostgreSQL role "%" conflicts with the required attributes', managed.name;
        END IF;
        IF managed.can_login THEN
            EXECUTE format('ALTER ROLE %I PASSWORD %L', managed.name, managed.password);
        END IF;
    END LOOP;

    EXECUTE format('GRANT %I TO %I', owner_role, owner_user);
    EXECUTE format('GRANT %I TO %I', readwrite_role, readwrite_user);

    -- Cloud SQL's postgres administrator is cloudsqlsuperuser, not a true superuser, so it must
    -- hold explicit, settable membership in owner_role before it can create a schema owned by
    -- that role or alter that role's default privileges below.
    EXECUTE format('GRANT %I TO %I WITH INHERIT TRUE, SET TRUE', owner_role, current_user);

    SELECT pg_get_userbyid(nspowner) INTO schema_owner FROM pg_namespace WHERE nspname = schema_name;
    IF NOT FOUND THEN
        EXECUTE format('CREATE SCHEMA %I AUTHORIZATION %I', schema_name, owner_role);
    ELSIF schema_owner <> owner_role THEN
        RAISE EXCEPTION 'PostgreSQL schema "%" is owned by "%", not "%"', schema_name, schema_owner, owner_role;
    END IF;

    REVOKE CREATE ON SCHEMA public FROM PUBLIC;
    EXECUTE format('REVOKE ALL ON SCHEMA %I FROM PUBLIC', schema_name);
    EXECUTE format('GRANT USAGE ON SCHEMA %I TO %I', schema_name, readwrite_role);
    EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA %I GRANT SELECT, INSERT, UPDATE, DELETE ON TABLES TO %I', owner_role, schema_name, readwrite_role);
    EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA %I GRANT USAGE, SELECT, UPDATE ON SEQUENCES TO %I', owner_role, schema_name, readwrite_role);
    EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA %I GRANT EXECUTE ON ROUTINES TO %I', owner_role, schema_name, readwrite_role);
    EXECUTE format('ALTER DEFAULT PRIVILEGES FOR ROLE %I IN SCHEMA %I GRANT USAGE ON TYPES TO %I', owner_role, schema_name, readwrite_role);
END
$setup$;
