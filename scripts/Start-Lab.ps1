$ErrorActionPreference='Stop'
$PSNativeCommandUseErrorActionPreference=$true
Set-Location (Split-Path $PSScriptRoot -Parent)
if (-not $env:MSSQL_SA_PASSWORD) { $env:MSSQL_SA_PASSWORD=Read-Host 'sa password' -MaskInput }
if (-not $env:CHAT_APP_PASSWORD) { $env:CHAT_APP_PASSWORD=Read-Host 'ChatSearchApp password' -MaskInput }
if ($env:CHAT_APP_PASSWORD -notmatch '^[A-Za-z0-9!@#%_+=.-]{12,128}$') { throw 'Use strong 12+ character lab password from A-Z a-z 0-9 !@#%_+=.-' }
docker compose up -d
$ready=$false
for($i=0;$i -lt 60;$i++){
 try {
 docker compose exec -T -e "SQLCMDPASSWORD=$env:MSSQL_SA_PASSWORD" sql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -Q 'SELECT 1' 2>$null | Out-Null
 if($LASTEXITCODE -eq 0){$ready=$true;break}
 } catch {}
 Start-Sleep 2
}
if(-not $ready){throw 'SQL not ready'}
function Invoke-LabSql($file){
 docker compose exec -T -e "SQLCMDPASSWORD=$env:MSSQL_SA_PASSWORD" sql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -i "/lab/$file"
}
Invoke-LabSql '01-install.sql'
docker compose exec -T -e "SQLCMDPASSWORD=$env:MSSQL_SA_PASSWORD" sql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -i /lab/03-login.sql -v "AppPassword=$env:CHAT_APP_PASSWORD"
Invoke-LabSql '04-agent.sql'
# Seed only once. Existing login passwords are not changed.
docker compose exec -T -e "SQLCMDPASSWORD=$env:MSSQL_SA_PASSWORD" sql /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -d ChatHotDB -Q "IF NOT EXISTS(SELECT 1 FROM dbo.vChatSearch) SELECT 'EMPTY' ELSE SELECT 'EXISTING'" | Tee-Object -Variable state | Out-Host
if (($state -join ' ') -match 'EMPTY'){Invoke-LabSql '02-seed.sql'}
$env:ConnectionStrings__Chats="Server=127.0.0.1,15437;Database=ChatHotDB;User ID=ChatSearchApp;Password=$env:CHAT_APP_PASSWORD;Encrypt=True;TrustServerCertificate=True"
Write-Host 'Ready. dotnet run --project src/ChatArchive'
