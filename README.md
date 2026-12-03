# SQLManiak.ChatArchive — 4-hour POC
SQL Server 2022 + .NET 10. Two ordinary tables on one instance, no partitioning.
Browser → gateway (5087) → mock vendor (5088) for normal endpoints; search/details switch between vendor HOT and our UNION ALL view. Same browser and JSON contract.

## Start (PowerShell 7, Docker Desktop, .NET 10 SDK)
Run from repo root in one terminal:
```powershell
. ./scripts/Start-Lab.ps1
dotnet build src/ChatArchive/ChatArchive.csproj
dotnet run --project src/ChatArchive --no-build
```
Open http://127.0.0.1:5087. Search "Reklamacja". Before archive both modes show the same results. Stop app with Ctrl+C only when needed. In a separate SSMS session (localhost,15437, sa) run sql/02-demo.sql while app stays up. Search by ID 1 (old conversation) in the UI: vendor mode loses it; facade mode finds and opens it. /api/status is always forwarded. The switch is a lab-only toggle; the browser's search URL never changes. SQL Agent job is enabled daily at 02:00 SQL Server host local time; disable it during controlled demos if needed.

## SQL architecture
ChatHotDB.dbo.Chats → batch DELETE OUTPUT INTO → ChatColdDB.dbo.ChatsArchive.
ChatHotDB.dbo.vChatSearch exposes both. UTC rolling 90 days (policy revised after original POC). Both databases use snapshot isolation; API explicitly opens snapshot transactions. No NOLOCK. Audit is committed with each batch.
Demo script compares all business columns before/after, checks IDs and retention, tests repeat run. Run in a quiet lab with no other writers.

## Limitations
Synthetic data only, local loopback HTTP, no user authentication or chat-level authorization. Mock vendor and gateway are two listeners in one process to save time. Explicit endpoint forwarding, not a general reverse proxy/YARP implementation. Real integration requires documented/authorized routing, matching contract, authentication, authorization, TLS and vendor agreement. CHARINDEX scans possible; no promise of performance improvement. No production backup/restore or concurrency certification. Lab account can read both tables, not write. No credentials in Git. Docker administrators can see container environment. Original 12-month POC was tested successfully; revised 90-day policy was reported working by the operator; detailed counts and schedule evidence were not supplied.

## Upgrade existing lab to 90 days
Run `sql/05-retention-90.sql` using sqlcmd as sa. This alters only the archive procedure and enables the existing daily job, preserving data. Run `sql/02-demo.sql` separately to validate the revised policy. The job uses SQL Server host local time (Docker commonly UTC); verify timezone before assuming 02:00 Warsaw. Default cap is 100000 rows per run; backlog may require further runs. Historical POC results remain based on 12 months.

## Documentation
- [Technical documentation (PL)](docs/TECHNICAL-DOCUMENTATION.md)
- [POC results](docs/POC-RESULTS.md)
- [Integration risks](docs/INTEGRATION-RISKS.md)

- [SQL Server configuration and DBA runbook (PL)](docs/SQL-SERVER-CONFIGURATION.md)
