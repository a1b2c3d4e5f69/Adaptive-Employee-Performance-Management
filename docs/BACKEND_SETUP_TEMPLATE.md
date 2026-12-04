# AEPM Backend Setup (fill with the actual project configuration)

- Supabase project URL: `<SUPABASE_PROJECT_URL>`
- Public publishable/anon key: `<SUPABASE_PUBLISHABLE_KEY>`
- JDK: 24 (confirm actual build), JavaFX version: `<from pom.xml>`
- Gemini model: `<actual configured model>`
- Environment variable required for AI: `GEMINI_API_KEY` (never include value)
- Database schema: `sql/02_actual_schema_dump.sql` (must be exported from live/staging project)
- RLS policy verification evidence: `<filename>`
- SQL functions/RPC verification: `<filename>`
- Cron/scheduled jobs, intervals, timezone: `<record actual jobs and commands with secrets redacted>`
- Storage buckets, policies, supported file types/size: `<actual settings>`
- Supabase authentication providers, redirect urls, account provisioning: `<actual settings>`
- Seed/test data: `<synthetic data setup steps>`
- Start application: `mvn clean compile` then `mvn javafx:run`
- Verify roles: Administrator, Manager, Employee; include denied cross-team reads
