-- AEPM submission inventory: READ ONLY. Execute in Supabase SQL Editor.
-- Export the result of each query as CSV or screenshot as evidence.

-- 1. Public schema tables, views, materialized views
SELECT table_schema, table_name, table_type
FROM information_schema.tables
WHERE table_schema = 'public'
ORDER BY table_type, table_name;

-- 2. Functions / RPC definitions (includes function body)
SELECT n.nspname AS schema_name, p.proname AS function_name,
       pg_get_function_identity_arguments(p.oid) AS arguments,
       pg_get_functiondef(p.oid) AS definition
FROM pg_proc p JOIN pg_namespace n ON n.oid = p.pronamespace
WHERE n.nspname = 'public'
ORDER BY p.proname, arguments;

-- 3. Non-internal triggers
SELECT n.nspname AS schema_name, c.relname AS table_name,
       t.tgname AS trigger_name, pg_get_triggerdef(t.oid, true) AS definition
FROM pg_trigger t JOIN pg_class c ON c.oid=t.tgrelid
JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND NOT t.tgisinternal
ORDER BY c.relname,t.tgname;

-- 4. RLS policies
SELECT schemaname, tablename, policyname, permissive, roles, cmd,
       qual AS using_expression, with_check AS check_expression
FROM pg_policies WHERE schemaname='public'
ORDER BY tablename,policyname;

-- 5. RLS enabled/forced flags
SELECT n.nspname AS schema_name,c.relname AS table_name,
       c.relrowsecurity AS rls_enabled,c.relforcerowsecurity AS rls_forced
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname='public' AND c.relkind IN ('r','p')
ORDER BY c.relname;

-- 6. Extensions (scheduled pg_cron/pg_net may be relevant)
SELECT extname, extversion FROM pg_extension ORDER BY extname;

-- 7. Scheduled jobs, if pg_cron is installed (run separately ONLY if cron.job exists):
-- SELECT jobid, schedule, command, database, username, active FROM cron.job ORDER BY jobid;
-- DO NOT submit credentials or secrets that may occur in a job's command.
