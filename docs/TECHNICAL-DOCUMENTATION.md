# SQLManiak.ChatArchive — dokumentacja techniczna POC

**Data:** 3 grudnia 2026 r.  
**Status:** POC funkcjonalnie potwierdzony; integracja produkcyjna niezweryfikowana.  
**Zakres:** SQL Server 2022, aplikacja WWW, symulator API producenta, selektywna fasada API.  
**Aktualna polityka:** 90 dni w HOT, archiwizacja codziennie o 02:00 czasu lokalnego hosta SQL Server.

## 1. Cel i wymagania
Naszym celem jest ograniczenie liczby rekordów w tabeli operacyjnej czatów bez fizycznego partycjonowania, przy zachowaniu wyszukiwania i odczytu historii z aplikacji webowej. Nie projektujemy usuwania danych po 90 dniach: starsze rekordy przenosimy do archiwum, a nie niszczymy. Nie ustaliliśmy okresu retencji samego archiwum.

Chcemy zachować niezależność warstwy aplikacyjnej od fizycznego miejsca przechowywania rozmowy. Rozpatrujemy dwa warianty integracji:
1. Preferujemy zmianę źródła odczytu przez producenta na widok lub procedurę DBA, jeśli producent wspiera takie rozwiązanie.
2. W uzgodnionej fasadzie API obsługujemy wybrane endpointy wyszukiwania i szczegółów; inne funkcje pozostawiamy u producenta.

W POC demonstrujemy drugi wariant na fikcyjnym kontrakcie i wspólnym widoku. Nie deklarujemy kompatybilności, ponieważ nie mamy dostępu do rzeczywistego API.

## 2. Architektura logiczna

```mermaid
flowchart TD
    UI["Przeglądarka / Szukaj"] --> GW["Gateway :5087"]
    GW -->|"vendor / inne endpointy"| V["Vendor Mock API :5088"]
    GW -->|"facade: search / details"| F["Search API"]
    V --> H["ChatHotDB.dbo.Chats"]
    F --> W["ChatHotDB.dbo.vChatSearch"]
    W --> H
    W --> C["ChatColdDB.dbo.ChatsArchive"]
    J["SQL Agent / 02:00"] --> P["dbo.usp_ArchiveChats"]
    H -->|"DELETE OUTPUT INTO"| C
    P -.-> H
    P --> L["dbo.ArchiveLog"]
```

Umieszczamy obie bazy na jednej instancji SQL Server. Gateway i mock uruchamiamy na różnych portach w jednym procesie ASP.NET Core. Świadomie upraszczamy POC; nie implementujemy pełnego reverse proxy ani rzeczywistego serwera producenta.

| Komponent | Lokalizacja | Funkcja |
|---|---|---|
| SQL Server 2022 Developer | localhost,15437 | Dwie bazy i Agent w Docker |
| HOT | ChatHotDB.dbo.Chats | Dane operacyjne |
| COLD | ChatColdDB.dbo.ChatsArchive | Archiwum |
| Widok | ChatHotDB.dbo.vChatSearch | Wspólny odczyt UNION ALL |
| Procedura | ChatHotDB.dbo.usp_ArchiveChats | Przenoszenie rekordów |
| Audyt | ChatHotDB.dbo.ArchiveLog | Zatwierdzone paczki |
| Job | ChatArchive - daily | Harmonogram archiwizacji |
| Web / gateway | http://127.0.0.1:5087 | Formularz i routing |
| Mock | http://127.0.0.1:5088 | Symulacja odczytu HOT |

## 3. Model danych i indeksy
W obu tabelach definiujemy wspólne kolumny: ChatID bigint (PK), CustomerID int, CreatedAt datetime2(0), Subject nvarchar(200), Message nvarchar(max). Wszystkie NOT NULL. W HOT stosujemy IDENTITY, a w COLD zachowujemy oryginalny identyfikator bez IDENTITY. W każdej tabeli tworzymy indeksy (CreatedAt, ChatID) i (CustomerID, CreatedAt, ChatID). W archiwum wykorzystujemy PAGE compression dla indeksów; nie oznacza to automatycznej kompresji wszystkich danych LOB. Nie tworzymy funkcji ani schematów partycjonowania.

Widok:
```sql
SELECT ChatID, CustomerID, CreatedAt, Subject, Message,
       CAST('HOT' AS varchar(4)) AS DataTier
FROM dbo.Chats
UNION ALL
SELECT ChatID, CustomerID, CreatedAt, Subject, Message,
       CAST('COLD' AS varchar(4))
FROM ChatColdDB.dbo.ChatsArchive;
```
DataTier wykorzystujemy diagnostycznie; nie ujawniamy tej kolumny w odpowiedziach API. UNION ALL nie usuwa duplikatów. PK chronią każdą tabelę osobno; proces przenoszenia i walidacja zapewniają kontrolę rozłączności w testowanym scenariuszu, nie globalne ograniczenie między bazami.

## 4. Mechanizm archiwizacji
Źródło: [sql/01-install.sql](../sql/01-install.sql), aktualizacja istniejącej instalacji: [sql/05-retention-90.sql](../sql/05-retention-90.sql).

Granicę wyznaczamy raz na przebieg: czas UTC pomniejszony o 90 dni, obcięty do pełnej sekundy. Warunek jest ścisły: CreatedAt < @Cutoff. Nie przenosimy rekordu na granicy. Odrzucamy ręczną granicę późniejszą niż dopuszczalna. Starsza granica pozwala ograniczyć zakres pracy.

| Parametr | Domyślnie | Znaczenie |
|---|---:|---|
| @BatchSize | 5000 | 1–10000 rekordów na paczkę |
| @MaxBatches | 20 | 1–1000 paczek |
| @Cutoff | NULL | Wyliczenie granicy UTC − 90 dni |
| Limit domyślny | 100000 | Maksymalna liczba rekordów w przebiegu |

Przebieg:
1. Walidujemy parametry i sprawdzamy brak nadrzędnej transakcji.
2. Pobieramy wyłączną blokadę aplikacyjną sp_getapplock (sesja).
3. Wybieramy najstarszą paczkę według CreatedAt, ChatID.
4. Rozpoczynamy BEGIN TRAN; wykonujemy DELETE z OUTPUT deleted.* INTO tabelę archiwalną (w rzeczywistym kodzie jawnie wymieniamy kolumny).
5. Zapisujemy liczbę przeniesionych rekordów do ArchiveLog w tej samej transakcji.
6. Zatwierdzamy paczkę przez COMMIT; powtarzamy do wyczerpania danych lub limitu.
7. Zwalniamy blokadę i zwracamy RowsMoved oraz Cutoff. Obsługujemy błędy przez TRY/CATCH i XACT_ABORT; wycofujemy niezatwierdzoną paczkę, zachowujemy wcześniejsze zatwierdzone paczki w archiwum.

```sql
USE ChatHotDB;
EXEC dbo.usp_ArchiveChats @BatchSize=5000, @MaxBatches=20;
```

Nie stosujemy osobnego kopiowania i kasowania bez transakcji. Obie bazy uczestniczą w tej samej lokalnej transakcji SQL Server. Tabela docelowa OUTPUT INTO ma ograniczenia dotyczące triggerów, CHECK i relacji FK — musimy zweryfikować model producenta. Archiwizacja według CreatedAt zakłada, że stare rozmowy mogą zostać przeniesione; w produkcji musimy ustalić status zamknięcia, ostatnią aktywność i zależności.

## 5. Harmonogram i nadzór DBA
Włączamy job po instalacji/aktualizacji. Codziennie o 02:00 według lokalnego zegara SQL Server wywołujemy procedurę z parametrami domyślnymi. Kontener może pracować w UTC; nie potwierdziliśmy jeszcze godziny 02:00 czasu Polski. Limit paczek chroni przed nieograniczonym pojedynczym przebiegiem, ale nie gwarantuje usunięcia całego backlogu każdej nocy. Musimy zapewnić działanie Agent i monitorować obciążenie oraz zaległości.

```sql
SELECT j.name, j.enabled AS JobEnabled, s.enabled AS ScheduleEnabled,
       s.freq_type, s.freq_interval, s.active_start_time
FROM msdb.dbo.sysjobs j
JOIN msdb.dbo.sysjobschedules js ON js.job_id=j.job_id
JOIN msdb.dbo.sysschedules s ON s.schedule_id=js.schedule_id
WHERE j.name=N'ChatArchive - daily';

SELECT SYSDATETIMEOFFSET() AS ServerTime,
       SYSUTCDATETIME() AS UTC;

SELECT servicename,status_desc FROM sys.dm_server_services;

SELECT TOP (100) * FROM ChatHotDB.dbo.ArchiveLog
ORDER BY BatchID DESC;

SELECT COUNT_BIG(*) AS Backlog
FROM ChatHotDB.dbo.Chats
WHERE CreatedAt < DATEADD(day,-90,SYSUTCDATETIME());
```

W ramach kontroli działania sprawdzamy historię joba, RowsMoved, czas ostatniej zatwierdzonej paczki i backlog. ArchiveLog nie zapisuje pełnej historii błędów ani przebiegów bez danych; korzystamy także z historii Agent. Nie uruchamiamy jednocześnie kontrolowanego testu demo i joba. Wyłączenie joba nie zatrzymuje już trwającej sesji i nie odwraca archiwizacji.

```sql
EXEC msdb.dbo.sp_update_job
     @job_name=N'ChatArchive - daily', @enabled=0;
-- Po zakończeniu kontrolowanych prac:
EXEC msdb.dbo.sp_update_job
     @job_name=N'ChatArchive - daily', @enabled=1;
```

## 6. API Facade i kontrakt demonstracyjny
Kod: [Program.cs](../src/ChatArchive/Program.cs). Definiujemy poniższe endpointy jako przykładowe; nie pochodzą z rzeczywistego produktu.

| Metoda / ścieżka | Vendor | Facade |
|---|---|---|
| GET /api/chats/search?id=1 | HOT | HOT + COLD |
| GET /api/chats/search?customer=2 | HOT | HOT + COLD |
| GET /api/chats/search?q=Reklamacja | HOT | HOT + COLD |
| GET /api/chats/1 | HOT | HOT + COLD |
| GET /api/status | mock | mock |
| POST /lab/mode/vendor lub facade | przełącznik laboratoryjny | przełącznik laboratoryjny |

W wyszukiwaniu zwracamy maksymalnie 100 elementów, sortowanych CreatedAt DESC, ChatID DESC. Stosujemy opcjonalne parametry id, customer i q, łączymy je AND; ograniczamy q do 200 znaków i wyszukujemy przez CHARINDEX w temacie lub treści. Brak wyników: HTTP 200 z pustą tablicą; brak szczegółów: HTTP 404. Nagłówek X-Backend wskazuje źródło obsługi. Przykład odpowiedzi szczegółów:
```json
{"chatId":1,"customerId":2,"createdAt":"2022-12-04T19:12:01","subject":"Reklamacja","message":"Fikcyjna rozmowa 1 - Reklamacja testowa"}
```
W aplikacji używamy Microsoft.Data.SqlClient, parametrów SQL i transakcji SNAPSHOT. W obu bazach włączamy ALLOW_SNAPSHOT_ISOLATION ON. Nie stosujemy NOLOCK. Nie przetestowaliśmy osobno równoczesnej archiwizacji i wyszukiwania. Przełącznik jest globalny dla procesu i po restarcie powraca do vendor; nie jest mechanizmem autoryzacji.

## 7. Instalacja, aktualizacja i demonstracja
Wymagania: PowerShell 7, Git, Docker Desktop, .NET 10 SDK. Polecenia z katalogu repozytorium:
```powershell
. ./scripts/Start-Lab.ps1
dotnet build ./src/ChatArchive/ChatArchive.csproj
dotnet run --project ./src/ChatArchive --no-build
```
Za pomocą skryptu inicjalizujemy bazy, login, job i 100000 syntetycznych rekordów, jeśli lab jest pusty. Nie wpisujemy haseł do repozytorium. Używamy tego samego terminala do startu aplikacji (zmienna ConnectionStrings__Chats).

W istniejącej instalacji wykonujemy git pull --ff-only origin main, następnie w SSMS jako administrator uruchamiamy sql/05-retention-90.sql. W tym skrypcie nie przenosimy danych. W celu kontrolowanej demonstracji wyłączamy job, upewniamy się, że nie działa, wykonujemy sql/02-demo.sql, a następnie przywracamy job. Alternatywa PowerShell:
```powershell
$SaPassword = Read-Host 'sa password' -MaskInput
try {
    docker exec -e "SQLCMDPASSWORD=$SaPassword" sqlmaniakchatarchive-sql-1 /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -i /lab/05-retention-90.sql
    if ($LASTEXITCODE -ne 0) { throw 'Upgrade failed' }
} finally { Remove-Variable SaPassword }
```
Hasło przekazywane w środowisku procesu jest dostępne administratorom Dockera; wyłącznie lab.

W demonstracji po archiwizacji otwieramy http://127.0.0.1:5087, vendor i ChatID=1 (0 wyników), facade i ten sam ID (1 wynik), następnie Otwórz #1. Status producenta pozostaje dostępny. W trybie facade wyszukujemy również ChatID=1460 i frazę Reklamacja. Przy powtarzaniu testu po długim czasie wybieramy aktualny rekord HOT dynamicznie. Nie usuwamy wolumenu w istniejącym labie.

## 8. Wyniki i dowody
Szczegóły: [POC-RESULTS.md](POC-RESULTS.md). Pierwotna retencja 12 miesięcy: 100000 rekordów przed i po, 24752 HOT, 75248 COLD, brak utraty i duplikatów; drugi przebieg 0. Potwierdziliśmy pięć testów API i cztery testy GUI. Średni odczyt archiwalnego czatu 11,78 ms, P95 19,98 ms; wyszukiwanie tekstowe facade 20,93 ms średnio, P95 53,76 ms. Pomiary 30 sekwencyjnych wywołań na scenariusz, nie test obciążeniowy.
Po zmianie na 90 dni otrzymaliśmy potwierdzenie działania od operatora po aktualizacji eef962f. Nie otrzymaliśmy szczegółowego logu nowej archiwizacji, dokładnej liczby HOT/COLD i czasu joba; nie przedstawiamy szacunków jako wyników. Oryginalny benchmark nie jest benchmarkiem 90 dni.
Zrzuty z pierwotnego POC pokazują brak wyniku vendor, wynik facade i szczegóły ChatID=1. Dysponujemy nimi w rozmowie; nie zapisaliśmy ich w repozytorium.

## 9. Bezpieczeństwo, ryzyka i dalsza decyzja
W labie nadajemy loginowi ChatSearchApp prawa odczytu widoku oraz obu tabel, nie modyfikacji danych. Nie włączamy globalnego cross-db ownership chaining. Lokalny HTTP, brak uwierzytelniania i autoryzacji per rozmowa; nie udostępniamy demonstratora użytkownikom produkcyjnym. Audyt NuGet po aktualizacji PKCS do 10.0.15 nie wykazał podatnych pakietów według bieżących źródeł w dniu testu.

Przed produkcją wymagamy: kontrakt API, uzgodniony routing i TLS, pełna autoryzacja, model rozmów i zależności FK, zasady retencji prawnej i usuwania, aktualizacje historycznych rozmów, bezpieczeństwo i audyt, pojemność logów, monitoring i alerty, testy wydajności oraz awarii i współbieżności, spójne backup/restore obu baz i plan rollback. Odwrócenie routingu nie przywraca historycznych rekordów do HOT. Przeniesienie nie oznacza fizycznego zmniejszenia plików bazy; nie wykonujemy rutynowego shrink tylko z tego powodu. Szczegóły: [INTEGRATION-RISKS.md](INTEGRATION-RISKS.md).

**GO:** przedstawiamy koncepcję i podejmujemy analizę z producentem.  
**NO-GO:** nie podejmujemy bezpośredniego wdrożenia na rzeczywistych danych bez zamknięcia ryzyk.
