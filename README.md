# SQLManiak.ChatArchive — 4-hour POC
We use SQL Server 2022 + .NET 10. We keep two ordinary tables on one instance, without partitioning.
We route requests from the browser → gateway (5087) → mock vendor (5088) for normal endpoints; search/details switch between vendor HOT and our UNION ALL view. We preserve the same browser and JSON contract.

## Start (PowerShell 7, Docker Desktop, .NET 10 SDK)
We run the following from the repo root in one terminal:
```powershell
. ./scripts/Start-Lab.ps1
dotnet build src/ChatArchive/ChatArchive.csproj
dotnet run --project src/ChatArchive --no-build
```
We open http://127.0.0.1:5087 and search "Reklamacja". Before archiving, we see the same results in both modes. We stop the app with Ctrl+C only when needed. In a separate SSMS session (localhost,15437, sa), we run sql/02-demo.sql while keeping the app up. We search by ID 1 (old conversation) in the UI: vendor mode loses it; facade mode finds and opens it. We always forward /api/status. We use a lab-only toggle and preserve the browser's search URL. We enable the SQL Agent job daily at 02:00 SQL Server host local time and disable it during controlled demos if needed.

## SQL architecture
ChatHotDB.dbo.Chats → batch DELETE OUTPUT INTO → ChatColdDB.dbo.ChatsArchive.
We expose both tables through ChatHotDB.dbo.vChatSearch. We use a rolling 90-day UTC cutoff (we revised the policy after the original POC). We enable snapshot isolation in both databases and explicitly open snapshot transactions in the API. We do not use NOLOCK. We commit audit records with each batch.
In our demo script, we compare all business columns before/after, check IDs and retention, and test a repeat run. We run it in a quiet lab with no other writers.

## Limitations
We use synthetic data only and local loopback HTTP, without user authentication or chat-level authorization. To save time, we run mock vendor and gateway as two listeners in one process. We implement explicit endpoint forwarding, not a general reverse proxy/YARP implementation. For real integration, we require documented/authorized routing, a matching contract, authentication, authorization, TLS and vendor agreement. We allow for possible CHARINDEX scans and do not promise performance improvements. We have not certified production backup/restore or concurrency. We grant the lab account read access to both tables, not write access. We keep credentials out of Git and recognize that Docker administrators can see the container environment. We successfully tested the original 12-month POC and received operator confirmation that the revised 90-day policy works; we do not yet have detailed counts or schedule evidence.

## Upgrade existing lab to 90 days
We run `sql/05-retention-90.sql` using sqlcmd as sa. We alter only the archive procedure and enable the existing daily job, preserving data. We run `sql/02-demo.sql` separately to validate the revised policy. We schedule the job in SQL Server host local time (Docker commonly UTC), so we verify the timezone before assuming 02:00 Warsaw. We retain the default cap of 100000 rows per run; we may need further runs to clear the backlog. We keep the historical POC results based on 12 months.

## Documentation
- [Technical documentation (PL)](docs/TECHNICAL-DOCUMENTATION.md)
- [POC results](docs/POC-RESULTS.md)
- [Integration risks](docs/INTEGRATION-RISKS.md)

- [SQL Server configuration and DBA runbook (PL)](docs/SQL-SERVER-CONFIGURATION.md)
