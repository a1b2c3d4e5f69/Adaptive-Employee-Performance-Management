# Run in PowerShell from this folder after installing PostgreSQL client tools.
# Get the CURRENT Supabase database connection string from the Supabase Dashboard.
# Do not commit, share, or embed that string in source files.
# Set it in the current PowerShell process only:
# $env:AEPM_DATABASE_URL = Read-Host 'Supabase database connection string'
$ErrorActionPreference = 'Stop'
if (-not (Get-Command pg_dump -ErrorAction SilentlyContinue)) {
  throw 'pg_dump not found. Install PostgreSQL client tools, then reopen PowerShell.'
}
if ([string]::IsNullOrWhiteSpace($env:AEPM_DATABASE_URL)) {
  throw 'Set $env:AEPM_DATABASE_URL in this terminal first.'
}
$destination = Join-Path $PSScriptRoot '..\sql\02_actual_schema_dump.sql'
& pg_dump --dbname="$env:AEPM_DATABASE_URL" --schema=public --schema-only --no-owner --no-privileges --file="$destination"
if ($LASTEXITCODE -ne 0) { throw "pg_dump failed with exit code $LASTEXITCODE" }
Write-Host "Schema exported: $destination"
Write-Host 'Review exported SQL for sensitive details before submitting.'
