# SQLManiak.ChatArchive — HOT/COLD Data & API Facade

Proof of Concept (POC) archiwizacji rozmów w SQL Server 2022 i transparentnego dostępu do danych historycznych z aplikacji webowej.

**Status:** funkcjonalny POC laboratoryjny potwierdzony. Działanie retencji 90 dni potwierdzono; szczegółowe wyniki nowej retencji i dowód nocnego przebiegu pozostają otwarte. Nie deklaruję gotowości produkcyjnej ani zgodności z rzeczywistym API producenta.

---

# Część I — Jak czytać dokumentację

## 1. Cel rozwiązania

W projekcie rozdzielam rozmowy na dane operacyjne HOT i archiwalne COLD. Wykorzystuję dwie zwykłe tabele na jednej instancji SQL Server, bez partycjonowania. Starsze rozmowy przenoszę transakcyjnie do archiwum, zachowując identyfikatory i treść. Nie usuwam ich po 90 dniach.

Dostęp do obu warstw zapewniam przez widok UNION ALL. W warstwie aplikacyjnej demonstruję selektywny routing HTTP i API Facade, zachowując jeden interfejs wyszukiwania. Ponieważ nie mam dostępu do rzeczywistego API producenta, wykorzystuję symulator i dane syntetyczne.

## 2. Zalecana kolejność czytania

README pełni funkcję przewodnika. Dokumentację techniczną dzielę na sześć dokumentów o odrębnych odpowiedzialnościach.

| Kolejność | Dokument | Co w nim opisuję |
|---:|---|---|
| 1 | [POC-MASTER-PLAN.md](docs/POC-MASTER-PLAN.md) | Główny plan projektu: Phase 00–13, podetapy, wymagania, kryteria akceptacji, testy, dowody, zależności, backlog i bramki GO/NO-GO. Od tego dokumentu proponuję rozpocząć analizę. |
| 2 | [TECHNICAL-DOCUMENTATION.md](docs/TECHNICAL-DOCUMENTATION.md) | Architekturę całego rozwiązania, przepływ danych, komponenty SQL i HTTP, założenia projektowe i ograniczenia POC. |
| 3 | [SQL-SERVER-CONFIGURATION.md](docs/SQL-SERVER-CONFIGURATION.md) | Konfigurację instancji i baz, DDL, indeksy, uzasadnienie PAGE compression, widok, procedurę archiwizacji, SQL Agent, loginy, uprawnienia, diagnostykę i instrukcję DBA. |
| 4 | [API-GATEWAY-AND-INTEGRATION-OPTIONS.md](docs/API-GATEWAY-AND-INTEGRATION-OPTIONS.md) | Reverse Proxy, Gateway i Facade, implementację demonstratora, alternatywy integracji, macierz decyzji, TLS, uwierzytelnianie, Kerberos, Feature Flag i rollback. |
| 5 | [POC-RESULTS.md](docs/POC-RESULTS.md) | Wyniki SQL, API, GUI, pomiary HTTP i audyt zależności. Rozróżniam zmierzone wyniki pierwotnej retencji 12 miesięcy od potwierdzenia działania retencji 90 dni. |
| 6 | [INTEGRATION-RISKS.md](docs/INTEGRATION-RISKS.md) | Rejestr ryzyk R01–R11, niewiadome dotyczące produktu producenta, warunki zamknięcia ryzyk i kryteria decyzji wdrożeniowej. |

### 2.1. Ścieżki czytania według roli

| Odbiorca | Zalecana kolejność |
|---|---|
| Kierownik projektu / właściciel biznesowy | Master Plan → Wyniki → Ryzyka |
| Architekt | Master Plan → Dokumentacja techniczna → Gateway → Ryzyka → Wyniki |
| Administrator SQL Server | Master Plan → Konfiguracja SQL Server → Wyniki → Ryzyka |
| Programista / producent | Dokumentacja techniczna → Gateway → Konfiguracja SQL Server → Wyniki → Ryzyka |
| Bezpieczeństwo / infrastruktura | Gateway → Ryzyka → Konfiguracja SQL Server → Master Plan |
| Tester / QA | Master Plan → Wyniki → Konfiguracja SQL Server → Gateway |

### 2.2. Jak interpretuję statusy

W Master Plan rozróżniam PASS (potwierdzony zakres), PARTIAL (niepełne dowody), IMPLEMENTED (istnieje kod), PLANNED (etap niewykonany), BLOCKED (zależność blokująca) i N/A (nie dotyczy). PASS demonstratora nie oznacza akceptacji produkcyjnej.

## 3. Architektura w skrócie

```mermaid
flowchart TD
    UI["Przeglądarka / 5087"] --> G["Gateway"]
    G -->|"vendor / status"| V["Vendor Mock / 5088"]
    G -->|"facade: search / details"| F["API Facade"]
    V --> H["ChatHotDB.dbo.Chats"]
    F --> W["ChatHotDB.dbo.vChatSearch"]
    W --> H
    W --> C["ChatColdDB.dbo.ChatsArchive"]
    J["SQL Agent / 02:00"] --> P["dbo.usp_ArchiveChats"]
    P --> H
    H -->|"DELETE OUTPUT INTO"| C
    P --> L["dbo.ArchiveLog"]
```

| Parametr | Wartość |
|---|---|
| SQL Server | 2022 Developer, Docker |
| Aplikacja | ASP.NET Core Minimal API, .NET 10 |
| Retencja HOT | 90 dni, ruchoma granica UTC |
| Retencja COLD | Nieustalona; brak automatycznego usuwania |
| Przenoszenie | DELETE OUTPUT INTO, transakcja na paczkę |
| Domyślna paczka / limit | 5000 / 20 paczek (100000 rekordów na przebieg) |
| Indeksy COLD | PAGE compression |
| Harmonogram | Codziennie 02:00 czasu lokalnego hosta SQL Server |
| Dane | 100000 syntetycznych rozmów na świeżej instalacji |
| Partycjonowanie | Brak |

Gateway i mock działają jako dwa listenery w jednym procesie .NET uruchamianym na hoście. Konteneryzuję SQL Server, nie aplikację .NET. Nie implementuję pełnego reverse proxy ani autoryzacji rozmów.

## 4. Struktura repozytorium

```text
SQLManiak.ChatArchive/
├── README.md
├── compose.yaml
├── docs/
│   ├── POC-MASTER-PLAN.md
│   ├── TECHNICAL-DOCUMENTATION.md
│   ├── SQL-SERVER-CONFIGURATION.md
│   ├── API-GATEWAY-AND-INTEGRATION-OPTIONS.md
│   ├── POC-RESULTS.md
│   └── INTEGRATION-RISKS.md
├── scripts/
│   └── Start-Lab.ps1
├── sql/
│   ├── 01-install.sql
│   ├── 02-seed.sql
│   ├── 02-demo.sql
│   ├── 03-login.sql
│   ├── 04-agent.sql
│   └── 05-retention-90.sql
└── src/
    └── ChatArchive/
        ├── ChatArchive.csproj
        ├── Program.cs
        └── index.html
```

---

# Część II — Wymagania, instalacja i uruchomienie

## 5. Wymagania środowiskowe

| Komponent | Wymaganie / zastosowanie |
|---|---|
| System operacyjny | Przetestowałem Windows z Docker Desktop i kontenerami Linux |
| Git | Pobranie i aktualizacja repozytorium |
| PowerShell | PowerShell 7 (nie Windows PowerShell 5.1); testowałem 7.6.10 |
| Docker Desktop | Uruchomiony silnik Docker w trybie kontenerów Linux |
| Docker Compose | Compose z poleceniem docker compose (v2 lub nowszy); nie używam osobnego docker-compose |
| .NET SDK | 10.0, projekt net10.0; testowałem SDK 10.0.115 |
| SQL Server | Obraz mcr.microsoft.com/mssql/server:2022-latest; pobierany przez Compose |
| Przeglądarka | Współczesna przeglądarka obsługująca JavaScript |
| SSMS | Opcjonalnie do ręcznych zapytań i diagnostyki |
| Internet | Dostęp do GitHub, rejestru obrazów Microsoft i źródeł NuGet przy pierwszym uruchomieniu/restore |

Docker Desktop na Windows wymaga działającego mechanizmu wirtualizacji i odpowiednio skonfigurowanego backendu (np. WSL 2). Nie instalujemy SQL Server lokalnie na Windows: silnik i Agent uruchamiają się w kontenerze, a sqlcmd jest dostępny wewnątrz obrazu.

Jako praktyczny punkt startowy dla labu proponuję 4 vCPU, 8 GB RAM hosta lub więcej (preferowane 16 GB) i co najmniej 20 GB wolnego miejsca. Są to orientacyjne zalecenia, nie przetestowane minima ani wymagania produkcyjne. W Compose nie ustawiam limitów CPU, RAM i dysku. W przypadku firmowego użycia Docker Desktop weryfikujemy uprawnienia licencyjne organizacji; SQL Server Developer służy wyłącznie do developmentu i testów.

### 5.1. Sprawdzenie narzędzi

Otwieramy PowerShell 7 i wykonujemy:

```powershell
$PSVersionTable.PSVersion
git --version
docker version
docker compose version
docker info --format '{{.OSType}}'
dotnet --list-sdks
```

Oczekujemy dostępnego serwera Docker, typu linux oraz SDK 10.0.x.

### 5.2. Porty

| Port na hoście | Komponent | Adres |
|---:|---|---|
| 15437 | SQL Server (mapowanie na TCP 1433 w kontenerze) | 127.0.0.1,15437 |
| 5087 | Gateway, UI i API Facade | http://127.0.0.1:5087 |
| 5088 | Vendor Mock API | http://127.0.0.1:5088 |

Przed pierwszym uruchomieniem sprawdzamy, czy porty są wolne:

```powershell
Get-NetTCPConnection -State Listen -LocalPort 15437,5087,5088 -ErrorAction SilentlyContinue |
    Select-Object LocalAddress,LocalPort,OwningProcess
```

Brak wyników jest oczekiwany przed uruchomieniem nowego labu. Nie zatrzymujemy istniejących procesów bez rozpoznania ich przeznaczenia.

## 6. Pobranie projektu

### Nowa instalacja

```powershell
git clone https://github.com/marcinpytlik/SQLManiak.ChatArchive.git
Set-Location ./SQLManiak.ChatArchive
```

### Istniejące repozytorium

```powershell
git pull --ff-only origin main
git status
git log -1 --oneline
```

Polecenia w kolejnych krokach wykonujemy z katalogu głównego repozytorium.

## 7. Uruchomienie SQL Server i instalacja obiektów

W terminalu nr 1 wykonujemy:

```powershell
. ./scripts/Start-Lab.ps1
```

Kropka przed ścieżką (dot-sourcing) i spacja są celowe. Skrypt ustawia zmienne środowiskowe w bieżącym procesie PowerShell. Następnie w tym samym terminalu uruchomimy aplikację.

Jeśli zmienne nie są ustawione, skrypt pyta o dwa hasła:

| Zmienna | Przeznaczenie |
|---|---|
| MSSQL_SA_PASSWORD | Hasło administratora SQL Server |
| CHAT_APP_PASSWORD | Hasło loginu ChatSearchApp |

Hasło aplikacyjne musi mieć 12–128 znaków z zestawu A–Z, a–z, 0–9 oraz !@#%_+=.- i spełnić wymagania polityki SQL. Hasło sa również musi spełniać politykę silnika. Nie zapisuję haseł w repozytorium. Na istniejącym wolumenie podajemy aktualne hasła; instalator ich nie resetuje.

Skrypt automatycznie:
1. Uruchamia docker compose up -d i oczekuje na gotowość SQL Server.
2. Wykonuje 01-install.sql: tworzy bazy, tabele, indeksy, widok i procedurę.
3. Wykonuje 03-login.sql: konfiguruje konto odczytu.
4. Wykonuje 04-agent.sql: tworzy i włącza job SQL Agent.
5. Wykonuje 02-seed.sql tylko wtedy, gdy widok HOT+COLD jest pusty.
6. Ustawia ConnectionStrings__Chats potrzebny aplikacji.

Oczekiwany komunikat: Ready. dotnet run --project src/ChatArchive

```powershell
docker compose ps
```

W Compose definiuję wolumen chatdata montowany do /var/opt/mssql oraz katalog ./sql montowany jako /lab w trybie tylko do odczytu. Dane pozostają po zatrzymaniu kontenera.

## 8. Build i uruchomienie aplikacji

W tym samym terminalu nr 1:

```powershell
dotnet restore ./src/ChatArchive/ChatArchive.csproj
dotnet build ./src/ChatArchive/ChatArchive.csproj
dotnet run --project ./src/ChatArchive --no-build
```

Oczekujemy dwóch aktywnych listenerów: 5087 i 5088. Aplikację pozostawiamy uruchomioną podczas demonstracji.

Otwieramy **http://127.0.0.1:5087**.

Opcjonalny audyt zależności wykonujemy przed startem albo w drugim terminalu:

```powershell
dotnet list ./src/ChatArchive/ChatArchive.csproj package --vulnerable --include-transitive
```

W projekcie przypinam Microsoft.Data.SqlClient 6.1.3 oraz System.Security.Cryptography.Pkcs 10.0.15. Historyczny audyt zakończył się bez wykrytych podatnych pakietów; przy ponownym uruchomieniu sprawdzamy aktualny wynik.

## 9. Połączenie administracyjne i kontrolowana demonstracja

### 9.1. Połączenie z SQL Server

W SSMS używamy:
- Server name: 127.0.0.1,15437
- Authentication: SQL Server Authentication
- Login: sa
- Password: hasło wprowadzone przy instalacji
- Trust server certificate: włączone wyłącznie w lokalnym labie

Alternatywnie w terminalu nr 2, z katalogu repozytorium:

```powershell
$SaPassword = Read-Host 'Podaj aktualne haslo sa' -MaskInput
$SqlContainer = 'sqlmaniakchatarchive-sql-1'

docker exec -e "SQLCMDPASSWORD=$SaPassword" $SqlContainer /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -Q "SELECT @@VERSION;"
```

Nazwa kontenera odpowiada dotychczasowemu labowi. Przy innej nazwie katalogu/projektu Compose sprawdzamy rzeczywistą nazwę przez docker ps i zmieniamy SqlContainer. Używam docker exec w drugim terminalu, aby uniknąć konieczności ponownej interpolacji hasła przez compose.yaml.

### 9.2. Przygotowanie demonstracji

Na czas kontrolowanego testu wyłączamy job i upewniamy się, że nie trwa archiwizacja:

```sql
EXEC msdb.dbo.sp_update_job
     @job_name=N'ChatArchive - daily', @enabled=0;

EXEC msdb.dbo.sp_help_job
     @job_name=N'ChatArchive - daily';
```

Wyłączenie joba nie zatrzymuje już aktywnego przebiegu. Nie rozpoczynamy testu, dopóki poprzedni przebieg się nie zakończy. Na świeżym labie, przed archiwizacją, sprawdzamy ChatID=1 w obu trybach. Na istniejącym labie rekord może być już zarchiwizowany; nie resetujemy danych tylko po to, aby powtórzyć baseline.

### 9.3. Wykonanie archiwizacji i walidacji SQL

W SSMS uruchamiamy [sql/02-demo.sql](sql/02-demo.sql) albo w terminalu nr 2:

```powershell
docker exec -e "SQLCMDPASSWORD=$SaPassword" $SqlContainer /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -i /lab/02-demo.sql
if ($LASTEXITCODE -ne 0) { throw 'Test archiwizacji zakonczyl sie bledem' }
```

Skrypt przenosi kwalifikowane rekordy starsze niż 90 dni, porównuje zawartość obu zbiorów, sprawdza duplikaty i granice retencji, powtarza archiwizację z tym samym cutoff.

Oczekujemy komunikatu PASS: content, uniqueness, retention. Łączna liczba rekordów w świeżym labie pozostaje 100000. Dokładny podział HOT/COLD zależy od chwili seedowania i wykonania testu. Ponowne wywołanie z tym samym cutoff powinno zwrócić RowsMoved=0.

### 9.4. Demonstracja w przeglądarce

| Krok | Tryb / operacja | Oczekiwany rezultat po archiwizacji |
|---:|---|---|
| 1 | vendor, wyszukiwanie ChatID=1 | Brak wyników |
| 2 | facade, wyszukiwanie ChatID=1 | Jeden wynik |
| 3 | facade, Otwórz #1 | Pełna treść archiwalnej rozmowy |
| 4 | facade, wyszukiwanie bieżącej rozmowy | Rekord z HOT, jeśli istnieje |
| 5 | facade, fraza Reklamacja | Wyszukiwanie w obu warstwach, do 100 rekordów |
| 6 | Status | Nadal obsługiwany przez vendor mock |

Bieżący identyfikator wybieramy z aktualnej tabeli HOT, nie zakładamy, że historyczny testowy ID 1460 zawsze pozostanie bieżący:

```sql
SELECT TOP (1) ChatID, CreatedAt
FROM ChatHotDB.dbo.Chats
ORDER BY CreatedAt DESC, ChatID DESC;
```

### 9.5. Przywrócenie harmonogramu

Po zakończeniu kontrolowanych testów ponownie włączamy job:

```sql
EXEC msdb.dbo.sp_update_job
     @job_name=N'ChatArchive - daily', @enabled=1;

SELECT SYSDATETIMEOFFSET() AS HostTime,
       SYSUTCDATETIME() AS UtcTime;

EXEC msdb.dbo.sp_help_job
     @job_name=N'ChatArchive - daily';
```

Jeżeli chcemy zweryfikować rzeczywiste wykonanie nocne, pozostawiamy SQL Server i Agent uruchomione. Godzina 02:00 oznacza czas hosta SQL Server; weryfikujemy strefę przed interpretacją jako 02:00 czasu polskiego. Samo włączenie joba nie jest dowodem jego poprawnego przebiegu.

## 10. Aktualizacja istniejącego labu do retencji 90 dni

Ten krok dotyczy wcześniejszej instalacji z retencją 12 miesięcy. Nowa instalacja korzysta już z aktualnego 01-install.sql.

Po pobraniu zmian wykonujemy w terminalu nr 2 z ustawionymi zmiennymi z punktu 9.1:

```powershell
docker exec -e "SQLCMDPASSWORD=$SaPassword" $SqlContainer /opt/mssql-tools18/bin/sqlcmd -S localhost -U sa -C -b -i /lab/05-retention-90.sql
if ($LASTEXITCODE -ne 0) { throw 'Aktualizacja retencji nie powiodla sie' }
```

Skrypt aktualizuje procedurę i włącza job; nie usuwa baz, nie odtwarza seeda ani nie przenosi rekordów bezpośrednio. Następnie wykonujemy kontrolowaną demonstrację z punktu 9.

## 11. Zatrzymanie i ponowne uruchomienie

Aplikację zatrzymujemy przez Ctrl+C w terminalu nr 1. SQL Server może pozostać uruchomiony niezależnie od aplikacji.

Jeżeli kończymy cały lab, w terminalu z ustawionym MSSQL_SA_PASSWORD wykonujemy:

```powershell
docker compose stop
```

Przy kolejnym uruchomieniu powtarzamy punkty 7 i 8, podając istniejące hasła. Start-Lab nie seeduje ponownie niepustej bazy. Nie używamy docker compose down -v: usunięcie wolumenu oznacza utratę danych laboratoryjnych.

Po zakończeniu pracy zamykamy terminale zawierające hasła lub usuwamy zmienne:

```powershell
Remove-Item Env:MSSQL_SA_PASSWORD,Env:CHAT_APP_PASSWORD,Env:ConnectionStrings__Chats -ErrorAction SilentlyContinue
Remove-Variable SaPassword -ErrorAction SilentlyContinue
```

Usunięcie zmiennych z terminala nie usuwa sekretów z konfiguracji istniejącego kontenera ani nie zmienia haseł SQL.

## 12. Najczęstsze problemy

| Objaw | Co sprawdzamy |
|---|---|
| Docker daemon unavailable | Czy Docker Desktop działa i udostępnia kontenery Linux |
| Set password przy Compose | Czy MSSQL_SA_PASSWORD jest dostępne w danym terminalu |
| Port already allocated | Czy 15437, 5087 lub 5088 nie są używane przez inny proces |
| SQL not ready | Logi kontenera, hasło sa, zasoby i gotowość SQL |
| Login failed | Aktualne hasła istniejącego wolumenu, login ChatSearchApp |
| Brak ConnectionStrings__Chats | Czy Start-Lab.ps1 i dotnet run wykonujemy w tej samej sesji |
| SDK not found | Czy dostępny jest .NET SDK 10.0 |
| Vendor nie znajduje ID=1 przed demonstracją | Czy rekord znajduje się już w COLD |
| Job nie uruchamia się o oczekiwanej godzinie | Agent, enabled, harmonogram, strefa hosta i historia joba |

Przy problemach z kontenerem sprawdzamy docker ps -a oraz docker logs dla jego rzeczywistej nazwy. Nie usuwamy wolumenu jako pierwszego kroku naprawczego.

## 13. Granica POC i dalsze kroki

Nie wykorzystuję rzeczywistych danych klientów, nie wystawiam demonstratora poza loopback i nie traktuję TrustServerCertificate=True jako konfiguracji produkcyjnej. Nie implementuję pełnego uwierzytelniania ani autoryzacji per rozmowa. Administratorzy Dockera mogą odczytać środowisko kontenera.

Preferuję wspieraną zmianę źródła odczytu przez producenta. Jeżeli nie jest możliwa, rozważam uzgodniony reverse proxy / API Gateway z fasadą. Wybór technologii, rzeczywisty kontrakt, reguły dostępu, spójne backup/restore, testy współbieżności, SLA i rollback pozostają do potwierdzenia.

**GO:** prezentacja POC i dalsza analiza z producentem.  
**NO-GO:** bezpośrednie wdrożenie produkcyjne.

Dalsze etapy i kryteria odbioru opisuję w [POC-MASTER-PLAN.md](docs/POC-MASTER-PLAN.md), a szczegółową konfigurację i diagnostykę w [SQL-SERVER-CONFIGURATION.md](docs/SQL-SERVER-CONFIGURATION.md).
