# AEPM FYP — Backend Reproducibility Supplement

## Findings from supplied source archives
I inspected the available archives `Adaptive-Employee-Performance-Management.zip`, `(1).zip`, `(2).zip`, `(3).zip` (archives internally dated October 14–17, 2026). The newest of these contained 91 Java files and **no `.sql` file**. It is not proven to be the user's final December 2026 build. Do not assume this supplement reconstructs functions added after October.

The October source explicitly uses these RPC names: `aepm_generate_daily_qr`, `aepm_scan_attendance`, `aepm_checkout_attendance`, `create_notification_once`. It references at least these tables: `attendance_qr_code_tbl`, `attendance_record_tbl`, `escalation_rule_tbl`, `holiday_tbl`, `kpi_component_tbl`, `kpi_config_tbl`, `kpi_result_tbl`, `notification_tbl`, `performance_feedback_tbl`, `role_tbl`, `task_category_tbl`, `task_dependency_tbl`, `task_escalation_tbl`, `task_progress_tbl`, `task_tbl`, `user_tbl`, `working_hours_tbl`. Newer code likely uses group-task, AI, and report-related objects as well.

## Why the actual Supabase backend must be exported
Java REST calls reveal *names*, not complete PostgreSQL DDL, policy logic, scheduled jobs, role grants or trigger conditions. Reconstructing these by guesswork could silently change permissions or deadline/KPI calculations. This package provides a read-only inventory query and an actual schema-export command; it does **not** purport to contain the user's live SQL definitions.

## Export the real schema from Supabase
1. In Supabase Dashboard > Project > Connect, copy a database connection string or obtain the supported direct/session-pooler connection URI. Use a database user permitted to dump the schema. Never paste database passwords into the report, ZIP, or Git repository.
2. On Windows install `pg_dump` (PostgreSQL client tools) matching the server major version or newer. Open PowerShell in `AEPM_Submission_Backend/scripts`.
3. Enter `$env:AEPM_DATABASE_URL = Read-Host 'Supabase database connection string'`. Paste the string into the private terminal prompt; do not put it in a file.
4. Run `./export_schema.ps1` to create `sql/02_actual_schema_dump.sql`. This exports public tables, relationships, functions, triggers, and policies, subject to database permissions. Check that the output contains `CREATE FUNCTION`, `CREATE TABLE` and `CREATE POLICY` clauses. `--no-privileges` intentionally omits GRANTs: export/document required RPC grants separately and verify permissions on a fresh environment.
5. In Supabase SQL Editor, execute `sql/01_inventory_existing_supabase.sql` and save results. It can reveal missing functions or policies. Check `pg_cron` jobs separately if installed (SQL query is commented out). Document schedules, timezone, and how jobs are activated. Review job commands for embedded credentials and redact them before submission.
6. Scheduled jobs and extensions can require separate activation in the destination project. Supabase Auth settings, Storage buckets/policies, Edge Functions, API secrets, Realtime settings, OAuth settings, and Supabase Vault secrets are **not fully reproduced by public schema dumps**. Create a redacted `BACKEND_SETUP.md` with these manual steps and the required environment variable names.
7. Seed only synthetic/test data (e.g. task categories, sample test accounts created through Auth) in a separate SQL or documented setup instructions. **Do not submit genuine employee information, Auth users, passwords, messages, tokens, or real incident reports.**
8. Verify with a brand-new Supabase project or isolated staging clone; run `mvn clean compile` then `mvn javafx:run`. Test role isolation and RPCs for employee, manager and administrator. Do not use the `service_role` key in a distributed desktop client.

## JavaFX project README checklist
- JDK 24 (`java -version`) and Maven (`mvn -version`)
- JavaFX dependency version (`pom.xml`)
- Entry point/Main class, `mvn javafx:run`
- Supabase Project URL and **publishable / anon** key handling (never include service role or database password)
- Gemini model name and `GEMINI_API_KEY` environment variable (only name, never its value)
- Supabase Auth and employee/manager/admin test account setup instructions
- Required extensions, storage buckets, RLS, RPC grants, cron jobs and timezone (`Asia/Kuala_Lumpur` where used)
- Sample data generation/reset and known assumptions
- Mapping of Java REST/RPC calls to backend objects

## Important security caution
Older inspected Java archives contain an embedded Supabase project URL and a publishable key in `AppConfig.java`. A publishable key is designed for client use, but it must not bypass RLS. Keep DB credentials, JWT secrets, service-role keys and Gemini API keys out of the submission archive. Check all `.env`, config files, Git history, screenshots and build output for secrets before uploading.
