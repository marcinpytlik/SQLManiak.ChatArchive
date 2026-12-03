# SQLManiak.ChatArchive — konfiguracja SQL Server i instrukcja DBA

**Data:** 03.12.2026 | **Status:** POC, nie konfiguracja produkcyjna  
**Polityka obowiązująca:** HOT 90 dni, archiwizacja codziennie o 02:00 czasu lokalnego hosta SQL Server.  
**Źródło:** skrypty repozytorium po zmianie eef962f. Opisujemy konfigurację wynikającą z kodu; wartości zależne od konkretnej instancji odczytujemy zapytaniami kontrolnymi. Nie zmieniamy konfiguracji działającego środowiska.

## 1. Instancja i infrastruktura

| Parametr | Konfiguracja POC |
|---|---|
| Silnik | SQL Server 2022 Developer, Linux |
| Obraz | mcr.microsoft.com/mssql/server:2022-latest |
| Kontener | sqlmaniakchatarchive-sql-1 (nazwa z wykonanego testu) |
| Usługa Compose | sql |
| Port SQL w kontenerze | TCP 1433 |
| Port na hoście | TCP 15437, wyłącznie 127.0.0.1 |
| SQL Server Agent | MSSQL_AGENT_ENABLED=true |
| Dane trwałe | wolumen chatdata → /var/opt/mssql |
| Skrypty | ./sql → /lab, tylko odczyt |
| Uwierzytelnianie | SQL login sa oraz ChatSearchApp |
| Klient aplikacyjny | Microsoft.Data.SqlClient 6.1.3, .NET 10 |
| Szyfrowanie połączenia | Encrypt=True;TrustServerCertificate=True (wyłącznie lab) |

Definicja infrastruktury: [compose.yaml](../compose.yaml).

```yaml
services:
  sql:
    image: mcr.microsoft.com/mssql/server:2022-latest
    environment:
      ACCEPT_EULA: "Y"
      MSSQL_PID: Developer
      MSSQL_SA_PASSWORD: "${MSSQL_SA_PASSWORD:?Set password}"
      MSSQL_AGENT_ENABLED: "true"
    ports:
      - "127.0.0.1:15437:1433"
    volumes:
      - chatdata:/var/opt/mssql
      - ./sql:/lab:ro
volumes:
  chatdata:
```

Umieszczamy obie bazy na jednym wolumenie i jednej instancji. Oddzielenie baz nie oznacza fizycznego oddzielenia dysków ani domen awarii. Developer Edition jest przeznaczona do developmentu i testów. Tag latest nie zapewnia powtarzalnego builda; przed kolejnymi pomiarami zapisujemy dokładny build i digest obrazu.

### 1.1. Inwentaryzacja instancji (odczyt)

```sql
SELECT @@VERSION AS FullVersion,
       SERVERPROPERTY('ProductVersion') AS ProductVersion,
       SERVERPROPERTY('ProductLevel') AS ProductLevel,
       SERVERPROPERTY('ProductUpdateLevel') AS CU,
       SERVERPROPERTY('Edition') AS Edition,
       SERVERPROPERTY('Collation') AS ServerCollation,
       SERVERPROPERTY('IsIntegratedSecurityOnly') AS WindowsOnly;

SELECT name, value, value_in_use
FROM sys.configurations
WHERE name IN ('max server memory (MB)', 'min server memory (MB)',
               'max degree of parallelism', 'cost threshold for parallelism',
               'backup compression default');

SELECT servicename, status_desc, startup_type_desc
FROM sys.dm_server_services;

SELECT SYSDATETIMEOFFSET() AS HostTime,
       SYSUTCDATETIME() AS UtcTime;
```

W skryptach POC nie ustawiamy max server memory, MAXDOP, cost threshold, collation, recovery model, rozmiaru/autogrowth plików, konfiguracji tempdb ani limitów kontenera. Nie przedstawiamy wartości domyślnych jako zmierzonych parametrów instancji.

## 2. Bazy danych

| Baza | Odpowiedzialność |
|---|---|
| ChatHotDB | Tabela bieżąca, widok wyszukiwania, procedura i audyt |
| ChatColdDB | Tabela archiwalna |
| msdb | Definicja joba, harmonogram, historia Agent |
| tempdb | Zasoby tymczasowe, m.in. wersjonowanie zależnie od konfiguracji ADR |

Fragment rzeczywistej instalacji ([01-install.sql](../sql/01-install.sql)):

```sql
USE master;
GO
IF DB_ID('ChatHotDB') IS NULL CREATE DATABASE ChatHotDB;
GO
IF DB_ID('ChatColdDB') IS NULL CREATE DATABASE ChatColdDB;
GO
ALTER DATABASE ChatHotDB SET ALLOW_SNAPSHOT_ISOLATION ON;
ALTER DATABASE ChatColdDB SET ALLOW_SNAPSHOT_ISOLATION ON;
GO
```

Tworzymy bazy bez jawnego ustawiania plików i parametrów modelu. Nie włączamy RCSI w skrypcie. W aplikacji jawnie otwieramy transakcję SNAPSHOT dla odczytu; obie bazy muszą umożliwiać tę izolację. Nie używamy NOLOCK. Musimy jeszcze wykonać test współbieżności. Nie zakładamy, że wersje wierszy zawsze znajdują się w tempdb: zależy to również od ADR.

### 2.1. Kontrola konfiguracji i plików

```sql
SELECT name, state_desc, recovery_model_desc, compatibility_level,
       collation_name, snapshot_isolation_state_desc,
       is_read_committed_snapshot_on, is_accelerated_database_recovery_on,
       page_verify_option_desc, is_auto_close_on, is_auto_shrink_on,
       is_auto_create_stats_on, is_auto_update_stats_on,
       is_trustworthy_on, is_db_chaining_on, log_reuse_wait_desc
FROM sys.databases
WHERE name IN ('ChatHotDB','ChatColdDB');

SELECT DB_NAME(database_id) AS DatabaseName, name AS LogicalName,
       type_desc, physical_name, size / 128.0 AS SizeMB,
       max_size, growth, is_percent_growth
FROM sys.master_files
WHERE database_id IN (DB_ID('ChatHotDB'), DB_ID('ChatColdDB'));
```

size i growth (gdy is_percent_growth=0) są podawane w stronach 8 KB; max_size=-1 oznacza brak jawnego limitu w metadanych. Dla produkcji musimy ustalić pliki DATA/LOG, rozmiary początkowe, stały autogrowth w MB, zapas miejsca, recovery model i backup logu według SLA. Nie wykonujemy automatycznego SHRINK po archiwizacji.

## 3. Model fizyczny i DDL

```mermaid
flowchart LR
  subgraph HOT["ChatHotDB"]
    H["dbo.Chats"]
    V["dbo.vChatSearch"]
    P["dbo.usp_ArchiveChats"]
    L["dbo.ArchiveLog"]
    V --> H
    P --> H
    P --> L
  end
  subgraph COLD["ChatColdDB"]
    C["dbo.ChatsArchive"]
  end
  V --> C
  H -->|"DELETE OUTPUT INTO"| C
  J["msdb: ChatArchive - daily"] --> P
```

### 3.1. Tabela operacyjna — ChatHotDB.dbo.Chats

```sql
USE ChatHotDB;
GO
CREATE TABLE dbo.Chats
(
    ChatID bigint IDENTITY PRIMARY KEY,
    CustomerID int NOT NULL,
    CreatedAt datetime2(0) NOT NULL,
    Subject nvarchar(200) NOT NULL,
    Message nvarchar(max) NOT NULL
);
CREATE INDEX IX_Chats_Date
    ON dbo.Chats(CreatedAt, ChatID);
CREATE INDEX IX_Chats_Customer
    ON dbo.Chats(CustomerID, CreatedAt, ChatID);
```

Powyższy DDL przeznaczamy dla pustej bazy; nie wykonujemy go ponownie na istniejącej tabeli. W instalatorze opakowujemy tworzenie w IF OBJECT_ID IS NULL.

| Kolumna | Typ | Znaczenie |
|---|---|---|
| ChatID | bigint IDENTITY, PK | Identyfikator rozmowy; domyślnie seed 1 i increment 1 |
| CustomerID | int NOT NULL | Fikcyjny identyfikator klienta |
| CreatedAt | datetime2(0) NOT NULL | Data utworzenia w UTC, dokładność do sekundy, klucz retencji |
| Subject | nvarchar(200) NOT NULL | Temat rozmowy |
| Message | nvarchar(max) NOT NULL | Treść rozmowy, potencjalnie LOB |

Nie definiujemy FK do klienta, tabeli wiadomości, statusu zamknięcia, LastActivityAt ani domyślnej wartości CreatedAt. W POC traktujemy pojedynczy wiersz jako całą rozmowę. W rzeczywistym systemie musimy zweryfikować granicę archiwizacji całej rozmowy wraz z wiadomościami i załącznikami.

### 3.2. Tabela archiwalna — ChatColdDB.dbo.ChatsArchive

```sql
USE ChatColdDB;
GO
CREATE TABLE dbo.ChatsArchive
(
    ChatID bigint PRIMARY KEY WITH(DATA_COMPRESSION=PAGE),
    CustomerID int NOT NULL,
    CreatedAt datetime2(0) NOT NULL,
    Subject nvarchar(200) NOT NULL,
    Message nvarchar(max) NOT NULL
);
CREATE INDEX IX_Archive_Date
    ON dbo.ChatsArchive(CreatedAt, ChatID)
    WITH(DATA_COMPRESSION=PAGE);
CREATE INDEX IX_Archive_Customer
    ON dbo.ChatsArchive(CustomerID, CreatedAt, ChatID)
    WITH(DATA_COMPRESSION=PAGE);
```

Celowo nie definiujemy IDENTITY w archiwum: zachowujemy ChatID ze źródła. Nie stosujemy partycjonowania, CHECK, FK ani triggerów. PAGE compression ustawiliśmy na indeksach archiwum, w tym indeksie PK; nie obejmuje automatycznie danych przechowywanych poza wierszem. Archiwum pozostaje zapisywalne dla procesu DBA, nie jest bazą READ_ONLY. Nie ustaliliśmy terminu usuwania danych z COLD.

### 3.2.1. Dlaczego PAGE compression w archiwum?

**Decyzja architektoniczna:** zakładamy, że dane COLD będą rosnąć wraz z historią rozmów, a po przeniesieniu będziemy je przede wszystkim odczytywać, nie regularnie aktualizować. Dlatego w POC preferujemy oszczędność miejsca i ograniczenie I/O kosztem dodatkowej pracy CPU. Traktujemy to jako hipotezę projektową, którą musimy potwierdzić na rzeczywistych danych, a nie jako zmierzony zysk.

SQL Server przechowuje dane i indeksy na stronach 8 KB. PAGE compression wykorzystuje kompresję ROW, a na stronach liści dodatkowo kompresję prefiksów i słownikową, aby ograniczyć powtarzanie wartości w obrębie strony. Przykładowo powtarzalne identyfikatory klientów, fragmenty tematów i wartości kluczy mogą dobrze poddawać się kompresji. W indeksach nonclustered strony powyżej poziomu liści korzystają z kompresji ROW.

| Obszar | Oczekiwana korzyść / koszt |
|---|---|
| Przestrzeń dyskowa | Potencjalnie mniej stron zajmowanych przez dane i indeksy COLD |
| Odczyt | Mniej stron do odczytania dla porównywalnego zakresu danych; nie gwarantuje krótszego czasu każdego zapytania |
| Buffer pool | Więcej danych może mieścić się w tej samej ilości pamięci, ponieważ strony pozostają skompresowane w pamięci |
| CPU | Dodatkowy koszt kompresji i interpretacji skompresowanych danych |
| Zapis do COLD | Dodatkowy koszt podczas nocnego INSERT realizowanego przez DELETE OUTPUT INTO |
| Backup | Potencjalnie mniejsza ilość danych do backupu; efekt zależy m.in. od kompresji backupu |

W tabeli HOT pozostawiamy brak jawnej kompresji (NONE w świeżej instalacji), ponieważ zakładamy częste operacje INSERT i UPDATE oraz wrażliwość na koszt CPU. Nie oznacza to, że PAGE compression jest z definicji nieodpowiednia dla OLTP: jej zastosowanie w HOT wymagałoby osobnego pomiaru. Rozważamy również ROW jako kompromis.

**Istotne dla czatów:** kolumna Message jest typu nvarchar(max). Dane LOB przechowywane poza wierszem nie są automatycznie kompresowane przez PAGE compression. Nie obiecujemy więc wysokiego współczynnika kompresji całej historii, zwłaszcza gdy większość zajętości stanowią długie wiadomości. Kompresja nie szyfruje danych, nie zmienia ich logicznej zawartości i jest transparentna dla aplikacji.

#### Jak zweryfikować opłacalność?

Na reprezentatywnej próbce danych, poza szczytem obciążenia, porównujemy szacowane rozmiary NONE, ROW i PAGE dla wszystkich indeksów:

```sql
USE ChatColdDB;
GO
EXEC sys.sp_estimate_data_compression_savings
    @schema_name = N'dbo',
    @object_name = N'ChatsArchive',
    @index_id = NULL,
    @partition_number = NULL,
    @data_compression = N'NONE';

EXEC sys.sp_estimate_data_compression_savings
    @schema_name = N'dbo',
    @object_name = N'ChatsArchive',
    @index_id = NULL,
    @partition_number = NULL,
    @data_compression = N'ROW';

EXEC sys.sp_estimate_data_compression_savings
    @schema_name = N'dbo',
    @object_name = N'ChatsArchive',
    @index_id = NULL,
    @partition_number = NULL,
    @data_compression = N'PAGE';
```

Procedura zwraca szacowane rozmiary w KB; korzysta z próbkowania i zasobów tempdb, może generować obciążenie i blokady. Nie zmienia docelowego ustawienia kompresji. Porównanie wykonujemy dla tych samych indeksów i danych; wynik nie jest gwarancją rzeczywistej oszczędności.

Dodatkowo porównujemy na równoważnych kopiach testowych czas archiwizacji, CPU, logical reads (SET STATISTICS IO, TIME ON), opóźnienie wyszukiwania i wielkość danych oraz logu. Wybieramy PAGE, gdy korzyść przestrzenna i I/O uzasadnia koszt CPU; w przeciwnym przypadku rozważamy ROW lub NONE. Zmiana kompresji istniejącego indeksu wymaga jego przebudowy i planowania zasobów.

**Status POC:** Skonfigurowaliśmy PAGE w DDL archiwum. Nie wykonaliśmy izolowanego porównania NONE/ROW/PAGE, dlatego nie podajemy procentowej oszczędności ani nie przypisujemy uzyskanych czasów HTTP wyłącznie kompresji. Redukcja liczby rekordów HOT wynika z archiwizacji, a nie z kompresji.

### 3.3. Tabela audytu

```sql
USE ChatHotDB;
GO
CREATE TABLE dbo.ArchiveLog
(
    BatchID bigint IDENTITY PRIMARY KEY,
    ArchivedAt datetime2(0) NOT NULL DEFAULT SYSUTCDATETIME(),
    Cutoff datetime2(0) NOT NULL,
    RowsMoved int NOT NULL
);
```

Zapisujemy jeden wpis na zatwierdzoną niepustą paczkę. Nie zapisujemy RunID, czasu rozpoczęcia, czasu trwania, wpisów zerowych ani błędów. Historia SQL Agent uzupełnia diagnostykę. BatchID może mieć luki; nie jest licznikiem bez przerw.

## 4. Indeksy, rozmiar i brak partycjonowania

| Tabela | Indeks | Klucz | Cel |
|---|---|---|---|
| Chats | PK (nazwa systemowa) | ChatID | Odczyt po ID, unikalność lokalna |
| Chats | IX_Chats_Date | CreatedAt, ChatID | Wybór najstarszej paczki i porządek dat |
| Chats | IX_Chats_Customer | CustomerID, CreatedAt, ChatID | Filtr klienta |
| ChatsArchive | PK (nazwa systemowa) | ChatID | Odczyt i zachowanie ID |
| ChatsArchive | IX_Archive_Date | CreatedAt, ChatID | Zakres dat |
| ChatsArchive | IX_Archive_Customer | CustomerID, CreatedAt, ChatID | Historia klienta |

PK są domyślnie clustered w tym DDL. Wszystkie pozostałe indeksy są nonclustered. Wyszukiwanie tekstowe CHARINDEX nie jest wspierane specjalnym indeksem Full-Text i może powodować skanowanie. Nie definiujemy jawnych INCLUDE dla treści, aby nie powielać dużych kolumn w indeksach. Nazwy PK wygenerowane przez SQL Server odczytujemy z metadanych.

Poniższy skrypt wykonujemy w każdej bazie (zmieniamy USE):

```sql
USE ChatHotDB;
GO
SELECT OBJECT_SCHEMA_NAME(i.object_id) AS SchemaName,
       OBJECT_NAME(i.object_id) AS TableName,
       i.name AS IndexName, i.type_desc, i.is_primary_key,
       ds.name AS DataSpace, ds.type_desc AS DataSpaceType,
       p.partition_number, p.data_compression_desc,
       ps.row_count, ps.reserved_page_count / 128.0 AS ReservedMB,
       ps.used_page_count / 128.0 AS UsedMB
FROM sys.indexes i
JOIN sys.tables t ON t.object_id=i.object_id
JOIN sys.partitions p ON p.object_id=i.object_id AND p.index_id=i.index_id
JOIN sys.dm_db_partition_stats ps ON ps.partition_id=p.partition_id
LEFT JOIN sys.data_spaces ds ON ds.data_space_id=i.data_space_id
WHERE t.name IN ('Chats','ChatsArchive','ArchiveLog')
ORDER BY TableName,i.index_id,p.partition_number;

SELECT name FROM sys.partition_schemes;
```

Zwykły indeks także ma partition_number=1 w katalogu SQL Server. Dowodem braku fizycznego partycjonowania jest brak przypisania indeksu do PARTITION_SCHEME, a nie brak wierszy w sys.partitions. Nie sumujemy row_count ze wszystkich indeksów, ponieważ zawyża to liczbę rozmów. Do rozmiaru możemy sumować strony wszystkich indeksów.

## 5. Widok dostępu do danych

```sql
USE ChatHotDB;
GO
CREATE OR ALTER VIEW dbo.vChatSearch AS
    SELECT ChatID, CustomerID, CreatedAt, Subject, Message,
           CAST('HOT' AS varchar(4)) AS DataTier
    FROM dbo.Chats
    UNION ALL
    SELECT ChatID, CustomerID, CreatedAt, Subject, Message,
           CAST('COLD' AS varchar(4))
    FROM ChatColdDB.dbo.ChatsArchive;
GO
```

Widok jest logiczny, nie materializuje danych i nie ma własnego indeksu. Nie gwarantuje kolejności bez ORDER BY. UNION ALL nie deduplikuje rekordów. Nie definiujemy ograniczeń CHECK eliminujących gałąź według daty; nie deklarujemy automatycznej eliminacji archiwum przez optimizer. Udostępniamy odczyt obu baz przez jedno zapytanie. DataTier wykorzystujemy diagnostycznie i nie zwracamy go przez API.

```sql
SELECT ChatID, CustomerID, CreatedAt, Subject, Message
FROM ChatHotDB.dbo.vChatSearch
WHERE ChatID=1;
```

## 6. Procedura archiwizacji

Pełny kod obowiązujący: [sql/05-retention-90.sql](../sql/05-retention-90.sql) oraz [sql/01-install.sql](../sql/01-install.sql).

| Parametr | Domyślnie | Walidacja |
|---|---:|---|
| @BatchSize int | 5000 | 1–10000 |
| @MaxBatches int | 20 | 1–1000 |
| @Cutoff datetime2(0) | NULL | Nie później niż dopuszczalna granica UTC − 90 dni |

### 6.1. Wyliczenie granicy

```sql
DECLARE @Limit datetime2(0);
DECLARE @Now datetime2(7)=SYSUTCDATETIME();

SET @Limit=DATEADD(day,-90,
    DATETIME2FROMPARTS(YEAR(@Now),MONTH(@Now),DAY(@Now),
        DATEPART(hour,@Now),DATEPART(minute,@Now),
        DATEPART(second,@Now),0,0));

SET @Cutoff=COALESCE(@Cutoff,@Limit);
IF @Cutoff>@Limit THROW 50003,'Invalid cutoff',1;
```

Pobieramy czas raz i obcinamy go do sekund bez zaokrąglenia w przyszłość. Ścisłe CreatedAt < @Cutoff oznacza, że nie przenosimy rekordu dokładnie na granicy w tym przebiegu. Dopuszczamy ręczną starszą granicę. Zmiana retencji nie powoduje powrotu rekordów z COLD do HOT.

### 6.2. Algorytm pojedynczej paczki

```sql
BEGIN TRAN;
;WITH batch AS
(
    SELECT TOP(@BatchSize)
        ChatID,CustomerID,CreatedAt,Subject,Message
    FROM dbo.Chats
    WHERE CreatedAt<@Cutoff
    ORDER BY CreatedAt,ChatID
)
DELETE FROM batch
OUTPUT deleted.ChatID,deleted.CustomerID,deleted.CreatedAt,
       deleted.Subject,deleted.Message
INTO ChatColdDB.dbo.ChatsArchive
    (ChatID,CustomerID,CreatedAt,Subject,Message);

SET @n=@@ROWCOUNT;
IF @n>0
    INSERT dbo.ArchiveLog(Cutoff,RowsMoved) VALUES(@Cutoff,@n);
COMMIT;
```

To fragment procedury, nie samodzielny skrypt. W procedurze wykorzystujemy TRY/CATCH, XACT_ABORT ON, walidację @@TRANCOUNT i blokadę aplikacyjną. DELETE i zapis do COLD są atomowe; audyt zatwierdzamy w tej samej transakcji. Błąd bieżącej paczki powoduje rollback tej paczki, nie wcześniejszych commitów. Blokada sp_getapplock Exclusive, Session, LockTimeout=0 chroni przed drugim wywołaniem tej procedury w tym samym kontekście bazy; nie blokuje wszystkich innych modyfikacji aplikacji. Nie wymuszamy opóźnienia między paczkami, nie konfigurujemy retry ani limitu czasu całego przebiegu.

| Błąd | Znaczenie |
|---|---|
| 50001 | Wywołanie wewnątrz transakcji |
| 50002 | Nieprawidłowy rozmiar/limit paczek |
| 50003 | Granica nowsza niż 90 dni |
| 50004 | Nie udało się uzyskać blokady |
| Inne | Błędy SQL propagowane przez THROW |

Domyślnie przenosimy maksymalnie 100000 rekordów w jednym przebiegu; wcześniejsze paczki pozostają trwałe po awarii. Procedura kończy się, gdy paczka jest pusta lub osiągnięto limit, zwraca RowsMoved i Cutoff. Nie gwarantujemy opróżnienia całego backlogu każdej nocy.

### 6.3. Ręczne wykonanie i diagnostyka

```sql
USE ChatHotDB;
GO
EXEC dbo.usp_ArchiveChats @BatchSize=5000,@MaxBatches=20;

SELECT TOP (100) *
FROM dbo.ArchiveLog ORDER BY BatchID DESC;

SELECT COUNT_BIG(*) AS EligibleBacklog
FROM dbo.Chats
WHERE CreatedAt < DATEADD(day,-90,SYSUTCDATETIME());

SELECT DataTier, COUNT_BIG(*) AS Rows,
       MIN(CreatedAt) AS Oldest, MAX(CreatedAt) AS Newest
FROM dbo.vChatSearch GROUP BY DataTier;
```

Zapytanie backlogu jest diagnostyczne (dokładność bieżącego czasu może różnić się o ułamek sekundy od obciętej granicy procedury).

## 7. SQL Server Agent

Definicja: [sql/04-agent.sql](../sql/04-agent.sql). Job włączamy również w aktualizacji 05-retention-90.sql.

| Właściwość | Wartość |
|---|---|
| Job | ChatArchive - daily |
| Job enabled | 1 po wykonaniu instalatora |
| Step | Archive |
| Subsystem | TSQL |
| Database | ChatHotDB |
| Command | EXEC dbo.usp_ArchiveChats; |
| Schedule | Daily 02:00 |
| freq_type / freq_interval | 4 / 1 (codziennie) |
| active_start_time | 020000 |
| Target | lokalna instancja |
| Owner | domyślny login tworzący job, w labie skrypt wykonuje sa |
| Retry / alerty | brak jawnej konfiguracji |

Nie odtwarzamy istniejącego joba ani nie aktualizujemy jego harmonogramu w bloku IF NOT EXISTS; w instalatorze jedynie ponownie go włączamy. Sprawdzamy stan rzeczywisty. 02:00 to lokalny czas hosta SQL, nie zawsze Europe/Warsaw. Nie potwierdziliśmy jeszcze rzeczywistego nocnego uruchomienia. Musimy sprawdzić strefę, DST i działanie Agent.

```sql
SELECT j.name, SUSER_SNAME(j.owner_sid) AS JobOwner,
       j.enabled AS JobEnabled, s.name AS ScheduleName,
       s.enabled AS ScheduleEnabled, s.freq_type, s.freq_interval,
       s.active_start_time, js.next_run_date, js.next_run_time
FROM msdb.dbo.sysjobs j
JOIN msdb.dbo.sysjobschedules js ON js.job_id=j.job_id
JOIN msdb.dbo.sysschedules s ON s.schedule_id=js.schedule_id
WHERE j.name=N'ChatArchive - daily';

EXEC msdb.dbo.sp_help_jobstep @job_name=N'ChatArchive - daily';
EXEC msdb.dbo.sp_help_jobhistory @job_name=N'ChatArchive - daily';
```

Metadane next_run mogą być odświeżane z opóźnieniem. Ręczne uruchomienie joba (asynchroniczne w SQL Agent, nie jest dowodem sukcesu):

```sql
EXEC msdb.dbo.sp_start_job @job_name=N'ChatArchive - daily';
```

Po wykonaniu sprawdzamy historię i audyt. Na czas kontrolowanych testów wyłączamy job i sprawdzamy, czy nie ma aktywnego przebiegu; po testach przywracamy stan. Wyłączenie nie zatrzymuje trwającej archiwizacji.

## 8. Loginy i uprawnienia

Rzeczywista definicja: [sql/03-login.sql](../sql/03-login.sql).

```sql
USE master;
GO
-- Zmienna sqlcmd przekazywana przez instalator. Nie wstawiać hasła do Git.
IF SUSER_ID('ChatSearchApp') IS NULL
    CREATE LOGIN ChatSearchApp
    WITH PASSWORD='$(AppPassword)', CHECK_POLICY=ON;
GO
USE ChatHotDB;
GO
IF USER_ID('ChatSearchApp') IS NULL
    CREATE USER ChatSearchApp FOR LOGIN ChatSearchApp;
GRANT SELECT ON dbo.Chats TO ChatSearchApp;
GRANT SELECT ON dbo.vChatSearch TO ChatSearchApp;
GO
USE ChatColdDB;
GO
IF USER_ID('ChatSearchApp') IS NULL
    CREATE USER ChatSearchApp FOR LOGIN ChatSearchApp;
GRANT SELECT ON dbo.ChatsArchive TO ChatSearchApp;
GO
```

| Obiekt | ChatSearchApp |
|---|---|
| ChatHotDB.dbo.Chats | SELECT |
| ChatHotDB.dbo.vChatSearch | SELECT |
| ChatColdDB.dbo.ChatsArchive | SELECT |
| ChatHotDB.dbo.ArchiveLog | brak jawnego GRANT |
| ChatHotDB.dbo.usp_ArchiveChats | brak jawnego EXECUTE |
| INSERT/UPDATE/DELETE | brak jawnych GRANT |
| SQL Agent | brak przyznanych ról Agent |

Przedstawiamy listę grantów instalatora, nie pełną ocenę efektywnych uprawnień istniejącego loginu. Nie nadawaliśmy db_owner ani sysadmin. Nie włączaliśmy TRUSTWORTHY czy cross-database ownership chaining. W produkcji musimy ograniczyć dostęp do danych według tożsamości i zakresu klienta; rozważamy dedykowane konto archiwizacji i podpisywanie modułów. W POC nie implementujemy izolacji danych między użytkownikami.

```sql
SELECT name,type_desc,is_disabled
FROM sys.server_principals WHERE name=N'ChatSearchApp';

-- Uruchomić w każdej bazie:
SELECT u.name, p.state_desc,p.permission_name,
       OBJECT_SCHEMA_NAME(p.major_id) AS SchemaName,
       OBJECT_NAME(p.major_id) AS ObjectName
FROM sys.database_permissions p
JOIN sys.database_principals u ON u.principal_id=p.grantee_principal_id
WHERE u.name=N'ChatSearchApp';
```

Hasła w środowisku procesu i Dockerze mogą być dostępne administratorom. TrustServerCertificate=True nie weryfikuje tożsamości serwera certyfikatem. W produkcji wymagamy właściwego TLS, zarządzania sekretami i pełnej kontroli uprawnień.

## 9. Instalacja, dane testowe i aktualizacje

| Kolejność | Skrypt | Cel |
|---:|---|---|
| 1 | compose.yaml | Uruchomienie kontenera |
| 2 | 01-install.sql | Bazy, tabele, indeksy, widok, procedura |
| 3 | 03-login.sql | Login oraz użytkownicy |
| 4 | 04-agent.sql | Job |
| 5 | 02-seed.sql | Dane tylko gdy lab pusty |
| Osobno | 05-retention-90.sql | Aktualizacja istniejącej instalacji |
| Osobno | 02-demo.sql | Test spójności i archiwizacji |

Za pomocą generatora tworzymy 100000 syntetycznych wierszy z datami do 1460 dni wstecz, identyfikatorami 1–100000, 1000 wartościami CustomerID i przykładową treścią. IDENTITY_INSERT służy wyłącznie seedowi. Odrzucamy ponowne zasilenie niepustego labu. Nie resetujemy wolumenu na potrzeby zmiany retencji.

```powershell
. ./scripts/Start-Lab.ps1
```

Nie traktujemy instalatora jako systemu migracji schematu: IF OBJECT_ID nie zmienia istniejącej struktury tabel. Nie zmieniamy istniejących haseł loginów. Zmienne środowiskowe ustawiane w sesji muszą być dostępne przy uruchomieniu aplikacji.

Dla istniejącego labu:
```powershell
git pull --ff-only origin main
$SaPassword = Read-Host 'sa password' -MaskInput
try {
    docker exec -e "SQLCMDPASSWORD=$SaPassword" sqlmaniakchatarchive-sql-1 /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -i /lab/05-retention-90.sql
    if ($LASTEXITCODE -ne 0) { throw 'Upgrade failed' }
} finally { Remove-Variable SaPassword }
```

W skrypcie aktualizacji nie przenosimy danych. Docker exec omija ponowną interpolację compose.yaml. Podczas aktualizacji włączamy job; w przypadku kontrolowanych testów świadomie nim zarządzamy.

## 10. Walidacja poprawności i wyniki

W [02-demo.sql](../sql/02-demo.sql) zapisujemy stan wszystkich kolumn biznesowych w #before, przenosimy rekordy, wykonujemy EXCEPT w obie strony, sprawdzamy duplikaty ChatID i granice retencji obu tabel, powtarzamy archiwizację z identycznym cutoff i wyświetlamy wynik. Uruchamiamy skrypt bez innych zapisów i bez aktywnego joba; nie traktujemy go jako testu współbieżności.

Pierwotny test retencji 12 miesięcy: 100000 rekordów przed i po, 24752 HOT i 75248 COLD, drugi przebieg 0, PASS spójności. Po zmianie na 90 dni otrzymaliśmy od operatora potwierdzenie działania, lecz nie otrzymaliśmy dokładnej liczby rekordów ani historii joba. Nie przeliczamy wyników historycznych jako nowych pomiarów. Szczegóły: [POC-RESULTS.md](POC-RESULTS.md).

### 10.1. Diagnostyka spójności (tylko odczyt)
```sql
USE ChatHotDB;
GO
SELECT ChatID, COUNT_BIG(*) AS Copies
FROM dbo.vChatSearch
GROUP BY ChatID
HAVING COUNT_BIG(*)>1;

SELECT COUNT_BIG(*) AS TooYoungInArchive
FROM ChatColdDB.dbo.ChatsArchive
WHERE CreatedAt>=DATEADD(day,-90,SYSUTCDATETIME());
```
Na aktywnym systemie wykonujemy porównania w odpowiedniej spójnej transakcji odczytu. Sam brak duplikatów nie dowodzi kompletności danych bez niezależnej wartości odniesienia.

## 11. Eksploatacja i zalecenia produkcyjne (nie zaimplementowaliśmy)

- Rozmiar logu i wolne miejsce: monitorujemy osobno obie bazy; DELETE/INSERT oraz indeksy generują log. Małe paczki ograniczają pojedynczą transakcję, nie eliminują całkowitego kosztu.
- Monitorujemy tempdb i persistent version store zależnie od ADR; długie odczyty SNAPSHOT mogą utrzymywać wersje.
- Monitorujemy blokady, deadlocki, czas paczek i backlog; ustalamy wielkość paczki na podstawie testów, nie tylko liczby rekordów.
- Musimy ustalić rzeczywistą politykę backupów FULL/DIFF/LOG i spójnego odtwarzania obu baz; rozważamy transakcje znakowane i test restore do wspólnego punktu. Nie wystarczy niezależnie odtworzyć baz do przypadkowych chwil.
- Musimy zweryfikować zależności FK, triggery, CDC, replikację, audyt, procedury dostawcy i integralność całej rozmowy. OUTPUT INTO ogranicza konstrukcję tabeli docelowej.
- Musimy ustalić zasady usuwania i retencji archiwum, uprawnienia per klient, wymagania prawne i obsługę zmian historycznych.
- Musimy zaplanować rollback danych oraz routingu. Wyłączenie joba nie przenosi danych z powrotem.
- Nie wykonujemy rutynowego shrink; redukcja liczby rekordów HOT nie jest równoznaczna ze zmniejszeniem pliku fizycznego.

### 11.1. Przydatne zapytania diagnostyczne

```sql
-- Uruchomić osobno w ChatHotDB i ChatColdDB:
SELECT total_log_size_in_bytes / 1048576.0 AS LogMB,
       used_log_space_in_bytes / 1048576.0 AS UsedMB,
       used_log_space_in_percent
FROM sys.dm_db_log_space_usage;

-- Na instancji:
SELECT DB_NAME(database_id) AS DatabaseName,
       reserved_page_count / 128.0 AS VersionStoreMB
FROM sys.dm_tran_version_store_space_usage
WHERE database_id IN (DB_ID('ChatHotDB'),DB_ID('ChatColdDB'));

SELECT session_id,blocking_session_id,wait_type,wait_time,
       command,status,DB_NAME(database_id) AS DatabaseName
FROM sys.dm_exec_requests
WHERE database_id IN (DB_ID('ChatHotDB'),DB_ID('ChatColdDB'));
```

Zapytania DBA mogą wymagać odpowiednich uprawnień diagnostycznych; nie nadajemy ich loginowi wyszukiwarki tylko dla potrzeb tego dokumentu.

## 12. Checklista odbioru DBA

- [ ] Zapiszemy dokładny build, collation, konfigurację instancji i zasobów.
- [ ] Zweryfikujemy obie bazy, pliki, recovery model i izolację SNAPSHOT.
- [ ] Zweryfikujemy DDL, indeksy, kompresję i brak partition scheme.
- [ ] Zweryfikujemy procedurę, ścisły cutoff 90 dni i odrzucenie nowszej granicy.
- [ ] Potwierdzimy uprawnienia efektywne kont i kontekst joba.
- [ ] Potwierdzimy 02:00 w wymaganej strefie, działanie Agent i historię nocnego przebiegu.
- [ ] Zarejestrujemy liczby HOT/COLD po zmianie retencji na 90 dni oraz backlog.
- [ ] Wykonamy testy wydajności, współbieżności, awarii i spójnego odtwarzania przed produkcją.

**Status końcowy:** działający POC z udokumentowaną konfiguracją SQL Server. Nie jest to zatwierdzony standard produkcyjny. Brak dostępu do rzeczywistego systemu producenta oraz pozostałe ryzyka opisaliśmy w [INTEGRATION-RISKS.md](INTEGRATION-RISKS.md).
