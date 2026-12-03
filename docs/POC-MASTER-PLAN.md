# SQLManiak.ChatArchive — POC Master Plan & Execution Record

**Data:** 03.12.2026  
**Wersja dokumentu:** 1.0  
**Status:** funkcjonalny POC laboratoryjny zakończony; rozszerzona walidacja i integracja z rzeczywistym produktem otwarte.  
**Zakres czasowy pierwotnego POC:** założony timebox 4 godzin, nie zarejestrowany rzeczywisty czas pracy.  
**Aktualny baseline funkcjonalny:** eef962f (retencja 90 dni); wcześniejsze wyniki liczbowe dotyczą pierwotnego baseline 12 miesięcy.  
**Charakter dokumentu:** retrospektywnie porządkuję wykonaną pracę według Phase i definiuję dalsze etapy. Numeracja nie oznacza, że wszystkie fazy były wcześniej formalnie zdefiniowane ani wykonane w tej kolejności.

## 1. Problem, hipotezy i decyzje

Moim celem jest wykazanie, że mogę rozdzielić dane bieżące i historyczne rozmów pomiędzy dwie zwykłe tabele SQL Server, bez partycjonowania, zachowując możliwość wyszukiwania i odczytu historii z tego samego interfejsu webowego.

| ID | Hipoteza / wymaganie | Kryterium weryfikacji |
|---|---|---|
| H01 | Rozdzielenie HOT/COLD bez partycjonowania | Dwie tabele na jednej instancji, brak partition scheme |
| H02 | Przeniesienie bez utraty treści i ID | Porównanie wszystkich kolumn w obie strony i brak duplikatów |
| H03 | Retencja ruchoma 90 dni | Wyłącznie CreatedAt < cutoff UTC; granica chroniona |
| H04 | Jednolity odczyt danych | Widok UNION ALL i ta sama odpowiedź szczegółów po przeniesieniu |
| H05 | Selektywny routing | Search/details przez facade, status przez mock |
| H06 | Transparentność interfejsu | Ten sam formularz, publiczny adres i kontrakt demonstracyjny |
| H07 | Automatyzacja | Job codziennie 02:00 czasu hosta; osobny dowód wykonania harmonogramu |
| H08 | Wykonalność wydajnościowa | Pomiary laboratoryjne; docelowe SLA do uzgodnienia |
| H09 | Gotowość do integracji z producentem | Rzeczywisty kontrakt, bezpieczeństwo, zgoda, testy; poza wykonanym POC |

Nie deklaruję poprawy wydajności tylko dlatego, że zmniejszam liczbę rekordów HOT. Nie utożsamiam przeniesienia danych ze zmniejszeniem plików. Nie projektuję usuwania archiwum po 90 dniach; termin retencji COLD pozostaje otwarty. PAGE compression wybieram jako hipotezę dotyczącą przestrzeni i I/O, bez zmierzonej przewagi nad ROW/NONE.

## 2. Zasady prowadzenia Phase

Każdą fazę opisuję przez cel, warunki wejścia, zakres, artefakty, kryteria akceptacji, dowody oraz warunek przejścia. Nie zamykam fazy na podstawie samego istnienia kodu. Rozróżniam potwierdzenie funkcjonalne, pomiar, konfigurację i brak dowodu.

| Status | Znaczenie |
|---|---|
| PASS | Kryteria wskazanego zakresu potwierdzone dostępnymi dowodami |
| PARTIAL | Część kryteriów potwierdzona, pozostałe wymagają dowodu |
| IMPLEMENTED | Kod istnieje; nie potwierdzono wszystkich testów |
| PLANNED | Etap przewidziany, niewykonany |
| BLOCKED | Nie można zamknąć bez zewnętrznej zależności |
| N/A | Nie dotyczy danego wariantu, z uzasadnieniem |

Wyniki wykonane przez operatora traktuję jako przekazane dowody; nie przedstawiam ich jako niezależnie odtworzonych w innym środowisku. Nie zmieniam historycznych pomiarów po zmianie retencji.

## 3. Mapa faz

```mermaid
flowchart TD
    P0["00 Scope & Constraints"] --> P1["01 Lab Foundation"]
    P1 --> P2["02 SQL Data Foundation"]
    P2 --> P3["03 Archive Engine"]
    P2 --> P4["04 Vendor Baseline"]
    P4 --> P5["05 Gateway & Facade"]
    P3 --> P6["06 End-to-End Validation"]
    P5 --> P6
    P6 --> P7["07 Performance & Dependency Audit"]
    P7 --> P8["08 Retention 90 & Agent"]
    P8 --> P9["09 Documentation & Lab Gate"]
    P9 --> P10["10 Extended Lab Qualification"]
    P9 --> P11["11 Vendor Discovery"]
    P10 --> P12["12 Real Integration"]
    P11 --> P12
    P12 --> P13["13 Production Readiness & Pilot"]
```

| Phase | Nazwa | Status na 03.12.2026 | Zakres |
|---|---|---|---|
| 00 | Scope & Constraints | PASS | Założenia |
| 01 | Lab Foundation | PASS | Uruchomienie labu |
| 02 | SQL Data Foundation | PASS | Model i seed |
| 03 | Archive Engine | PASS | Pierwotna retencja 12 miesięcy |
| 04 | Vendor Baseline | PASS | Symulator |
| 05 | Gateway & Facade | PASS | Minimalny demonstrator |
| 06 | End-to-End Validation | PASS | SQL, API, GUI w labie |
| 07 | Performance & Dependency Audit | PASS | Pomiary sekwencyjne i audyt NuGet, nie SLA |
| 08 | Retention 90 & Agent | PARTIAL | Działanie potwierdzone, brak pełnych logów i dowodu przebiegu nocnego |
| 09 | Documentation & Lab Gate | PASS | Dokumentacja i decyzja o prezentacji; nie pełna kwalifikacja |
| 10 | Extended Lab Qualification | PLANNED | Testy graniczne, awarie, współbieżność, kompresja |
| 11 | Vendor Discovery | BLOCKED | Dostęp i współpraca producenta |
| 12 | Real Integration | BLOCKED | Wybór wariantu i rzeczywisty kontrakt |
| 13 | Production Readiness & Pilot | BLOCKED | Akceptacja, DR, bezpieczeństwo, pilot |

## 4. Phase 00 — Scope & Constraints

**Cel:** ograniczam zakres do wykonalności technicznej, nie buduję produktu produkcyjnego w czterogodzinnym POC.

**Wejście:** potrzeba odciążenia tabeli operacyjnej oraz dostęp do lokalnego środowiska SQL Server.

**Zakres:**
- 00A: definiuję HOT i COLD, początkowo 12 miesięcy; docelowo 90 dni po zmianie wymagań (Phase 08).
- 00B: wykluczam partycjonowanie tabel i użycie rzeczywistych danych klientów.
- 00C: przyjmuję przykładowy kontrakt HTTP i symulator producenta, ponieważ nie mam dostępu do realnego API.
- 00D: rozdzielam demonstrację od kwalifikacji produkcyjnej.

**Artefakty:** README, [INTEGRATION-RISKS.md](INTEGRATION-RISKS.md), [TECHNICAL-DOCUMENTATION.md](TECHNICAL-DOCUMENTATION.md).

**Acceptance gate G00:** wymagania i ograniczenia udokumentowane. **PASS**; decyzja o rzeczywistej integracji nie należy do tej fazy.

## 5. Phase 01 — Lab Foundation

**Cel:** zapewniam powtarzalne środowisko lokalne bez zależności od infrastruktury produkcyjnej.

**Wejście:** Git, Docker Desktop, PowerShell 7, .NET 10 SDK.

**Zakres:**
- 01A: repozytorium i struktura skryptów.
- 01B: SQL Server 2022 Developer, port 15437 → 1433, wolumen chatdata, Agent.
- 01C: skrypt Start-Lab.ps1, zmienne środowiskowe, sprawdzenie gotowości SQL.
- 01D: build aplikacji oraz listenery 5087 i 5088.

**Artefakty:** [compose.yaml](../compose.yaml), [Start-Lab.ps1](../scripts/Start-Lab.ps1), projekt .NET.

```powershell
. ./scripts/Start-Lab.ps1
dotnet build ./src/ChatArchive/ChatArchive.csproj
dotnet run --project ./src/ChatArchive --no-build
```

**Testy:** LAB-01 uruchomienie SQL i SELECT 1; LAB-02 inicjalizacja; LAB-03 start obu listenerów.  
**Dowód:** operator uruchomił lab i aplikację; dalsze testy HTTP wykonano na tych listenerach. Dokładny build SQL i digest obrazu pozostają niezarejestrowane.  
**Gate G01:** środowisko działa — **PASS funkcjonalny**. Nie jest to test odtwarzalności na drugim komputerze.

## 6. Phase 02 — SQL Data Foundation

**Cel:** definiuję model fizyczny i warstwę wspólnego odczytu.

**Wejście:** G01.

**Zakres:**
- 02A: ChatHotDB i ChatColdDB, ALLOW_SNAPSHOT_ISOLATION ON w obu bazach.
- 02B: dbo.Chats, dbo.ChatsArchive, dbo.ArchiveLog.
- 02C: indeksy daty i klienta, PK ChatID, PAGE compression w COLD.
- 02D: dbo.vChatSearch z UNION ALL i DataTier.
- 02E: login ChatSearchApp z grantami SELECT.
- 02F: 100000 syntetycznych rekordów, daty do 1460 dni wstecz.

**Artefakty:** [01-install.sql](../sql/01-install.sql), [02-seed.sql](../sql/02-seed.sql), [03-login.sql](../sql/03-login.sql), [SQL-SERVER-CONFIGURATION.md](SQL-SERVER-CONFIGURATION.md).

```sql
SELECT DataTier, COUNT_BIG(*) AS Rows
FROM ChatHotDB.dbo.vChatSearch
GROUP BY DataTier;
```

**Acceptance:** na świeżym labie 100000 HOT i 0 COLD; struktura zgodna z DDL, widok udostępnia dane.  
**Dowód:** stan początkowy testu w POC-RESULTS; DDL potwierdza brak partycjonowania. Nie wykonano kompletnej niezależnej inwentaryzacji efektywnych uprawnień i konfiguracji instancji.  
**Gate G02:** **PASS** w zakresie modelu i danych laboratoryjnych.

## 7. Phase 03 — Archive Engine

**Cel:** implementuję transakcyjne przenoszenie rekordów.

**Wejście:** G02, początkowa retencja 12 miesięcy.

**Zakres:**
- 03A: cutoff UTC i wybór najstarszej paczki według CreatedAt, ChatID.
- 03B: DELETE OUTPUT INTO, 5000 rekordów domyślnie, osobna transakcja paczki.
- 03C: audyt w tej samej transakcji, TRY/CATCH i XACT_ABORT.
- 03D: sp_getapplock, limit paczek, powtarzalność.
- 03E: porównanie zawartości przed i po, duplikaty oraz retencja.

**Artefakty:** dbo.usp_ArchiveChats, [02-demo.sql](../sql/02-demo.sql).

| Test | Oczekiwanie | Dowód historyczny |
|---|---|---|
| ARC-01 | Zachowanie liczby wszystkich rozmów | 100000 → 100000 |
| ARC-02 | Przeniesienie wyłącznie rekordów kwalifikowanych | 75248 COLD / 24752 HOT |
| ARC-03 | Identyczna zawartość obu zbiorów | PASS content |
| ARC-04 | Brak duplikatów ChatID | PASS uniqueness |
| ARC-05 | Powtórzenie z tym samym cutoff | 0 rekordów |
| ARC-06 | Audyt paczek | Mechanizm w DDL; pełny log nie zachowany |

**Gate G03:** **PASS** dla funkcjonalnego przenoszenia z retencją 12 miesięcy. Testów awarii, kolizji blokady i współbieżności nie zaliczam na podstawie kodu.

## 8. Phase 04 — Vendor Baseline

**Cel:** tworzę punkt odniesienia reprezentujący aplikację, która widzi wyłącznie HOT.

**Wejście:** G02; przed przeniesieniem rekordów wykonujemy baseline.

**Zakres:** mock na 5088, kontrakt GET search/details/status, formularz webowy na 5087. Odczyt dbo.Chats, filtrowanie id/customer/q, TOP(100), sortowanie daty i ID.

**Artefakty:** [Program.cs](../src/ChatArchive/Program.cs), [index.html](../src/ChatArchive/index.html).

**Acceptance:** przed archiwizacją ChatID=1 zwraca oczekiwany obiekt; po przeniesieniu mock zwraca 404 dla szczegółów i pustą listę dla wyszukiwania.  
**Dowód:** wynik porównania JSON i testy API/GUI.  
**Gate G04:** **PASS dla symulatora**. Nie wnioskuję o rzeczywistym kontrakcie producenta.

## 9. Phase 05 — Gateway & Facade

**Cel:** zachowuję wspólny punkt wejścia i rozszerzam odczyt na HOT+COLD.

**Wejście:** G04, widok z G02.

**Zakres:**
- 05A: middleware routingu 5087 → 5088.
- 05B: selektywne GET search/details obsługiwane przez facade.
- 05C: parametryzowane zapytania SQL i jawna transakcja SNAPSHOT.
- 05D: X-Backend, przełącznik laboratoryjny vendor/facade.
- 05E: zachowanie /api/status po stronie mocka.

**Artefakty:** Program.cs, index.html, [API-GATEWAY-AND-INTEGRATION-OPTIONS.md](API-GATEWAY-AND-INTEGRATION-OPTIONS.md).

**Acceptance:** identyczne pola JSON dla tego samego ID, dostęp do obu warstw w facade, status zawsze vendor, jeden adres klienta.  
**Dowód:** testy PowerShell i GUI opisane w POC-RESULTS.  
**Gate G05:** **PASS dla minimalnego routingu**. Nie implementuję pełnego reverse proxy, autoryzacji ani produkcyjnego Feature Flag.

## 10. Phase 06 — End-to-End Validation

**Cel:** weryfikuję cały przepływ od SQL do przeglądarki.

**Wejście:** G03 i G05; lab bez innych zapisów w trakcie kontrolowanej walidacji.

| ID | Scenariusz | Wynik |
|---|---|---|
| E2E-01 | Przed archiwizacją identyczny JSON w obu trybach | PASS |
| E2E-02 | Po archiwizacji vendor GET szczegółów → 404 | PASS |
| E2E-03 | Facade GET szczegółów archiwalnych | PASS |
| E2E-04 | Porównanie treści przed/po | PASS |
| E2E-05 | Facade search odnajduje ChatID=1 | PASS |
| E2E-06 | Status 200 i X-Backend=vendor | PASS |
| GUI-01 | Vendor: wyszukiwanie ID 1 bez wyniku | PASS |
| GUI-02 | Facade: wyszukiwanie i otwarcie ID 1 | PASS |
| GUI-03 | Facade: odczyt bieżącego ID 1460 w pierwotnym teście | PASS |
| GUI-04 | Facade: wyszukiwanie Reklamacja | PASS |

```powershell
$base = 'http://127.0.0.1:5087'
Invoke-RestMethod -Method Post -Uri "$base/lab/mode/vendor"
Invoke-RestMethod -Uri "$base/api/chats/search?id=1"
Invoke-RestMethod -Method Post -Uri "$base/lab/mode/facade"
Invoke-RestMethod -Uri "$base/api/chats/search?id=1"
Invoke-RestMethod -Uri "$base/api/chats/1"
Invoke-WebRequest -Uri "$base/api/status" |
    Select-Object StatusCode, Headers
```

**Dowód:** 5 testów API po archiwizacji, osobny baseline oraz 4 testy GUI. Trzy zrzuty ekranowe znajdują się w rozmowie, nie w repozytorium.  
**Gate G06:** **PASS funkcjonalny**. Dalsza walidacja nie może polegać na stałym ID 1460, ponieważ z upływem czasu również ten rekord może stać się COLD.

## 11. Phase 07 — Performance & Dependency Audit

**Cel:** rejestruję podstawowe czasy odpowiedzi i usuwam wykryte problemy zależności laboratoryjnych.

**Wejście:** G06, pierwotna retencja.

**Zakres:** 30 sekwencyjnych próbek na scenariusz, 3 rozgrzewkowe, 210 próbek pomiarowych; restore/build, audyt zależności przechodnich.

| Scenariusz | Średnia ms | P95 ms |
|---|---:|---:|
| vendor — bieżący czat | 10,60 | 18,16 |
| facade — bieżący czat | 10,05 | 17,69 |
| vendor — klient | 13,52 | 22,58 |
| facade — klient | 15,36 | 24,40 |
| vendor — tekst | 14,36 | 18,97 |
| facade — tekst | 20,93 | 53,76 |
| facade — archiwalny czat | 11,78 | 19,98 |

```powershell
dotnet restore ./src/ChatArchive/ChatArchive.csproj
dotnet build ./src/ChatArchive/ChatArchive.csproj
dotnet list ./src/ChatArchive/ChatArchive.csproj package --vulnerable --include-transitive
```

**Dowód:** POC-RESULTS; aktualizacja PKCS 10.0.15 (2748989), następnie build bez ostrzeżeń i brak podatnych pakietów według audytu w dniu testu.  
**Gate G07:** **PASS zakresu pomiarowego**, nie akceptacja wydajności ani bezpieczeństwa. Różny zakres danych i dodatkowy hop mocka uniemożliwiają traktowanie tych liczb jako równoważnego benchmarku. Surowe próbki nie są dostępne.

## 12. Phase 08 — Retention 90 & Agent Automation

**Cel:** dostosowuję retencję do 90 dni oraz uruchamiam mechanizm codziennej archiwizacji.

**Wejście:** istniejący lab, decyzja o zmianie wymagań.

**Zakres:** 08A aktualizacja cutoff i walidacji granicy, 08B aktualizacja demo, 08C włączenie joba Daily 02:00, 08D walidacja i zapis dowodów.

**Artefakty:** commit eef962f, [05-retention-90.sql](../sql/05-retention-90.sql), [04-agent.sql](../sql/04-agent.sql), zaktualizowany 02-demo.sql.

| Test | Kryterium | Status |
|---|---|---|
| RET-01 | Aktualizacja istniejącej bazy bez resetu | Potwierdzenie operatora |
| RET-02 | Test demo dla 90 dni | Potwierdzenie operatora, brak logu |
| RET-03 | Dokładne HOT/COLD, cutoff i RowsMoved | Brak dowodu liczbowego |
| RET-04 | Odrzucenie granicy nowszej niż 90 dni, błąd 50003 | IMPLEMENTED, test negatywny otwarty |
| RET-05 | Rekord dokładnie na granicy nieprzenoszony | IMPLEMENTED, test graniczny otwarty |
| AGT-01 | Job i schedule enabled, 020000 | Konfiguracja w DDL, brak zarejestrowanego wyniku metadanych |
| AGT-02 | Agent running, właściwa strefa czasu | Do potwierdzenia |
| AGT-03 | Rzeczywisty przebieg o 02:00 i historia sukcesu | Do potwierdzenia |

```sql
SELECT DataTier, COUNT_BIG(*) AS Rows,
       MIN(CreatedAt) AS Oldest, MAX(CreatedAt) AS Newest
FROM ChatHotDB.dbo.vChatSearch GROUP BY DataTier;

SELECT TOP (20) * FROM ChatHotDB.dbo.ArchiveLog
ORDER BY BatchID DESC;

SELECT SYSDATETIMEOFFSET() AS HostTime, SYSUTCDATETIME() AS UTC;
EXEC msdb.dbo.sp_help_job @job_name=N'ChatArchive - daily';
EXEC msdb.dbo.sp_help_jobhistory @job_name=N'ChatArchive - daily';
```

**Gate G08:** **PARTIAL**. Potwierdzono działanie zmienionej polityki, nie pełne dowody. Nie podaję szacunków liczby rekordów jako pomiarów. Harmonogram 02:00 dotyczy lokalnego czasu hosta, nie potwierdzonego czasu Polski.

## 13. Phase 09 — Documentation & Lab Gate

**Cel:** zamykam dokumentację demonstratora oraz oddzielam decyzję o prezentacji od decyzji produkcyjnej.

**Artefakty:** niniejszy Master Plan, README, TECHNICAL-DOCUMENTATION, SQL-SERVER-CONFIGURATION, API-GATEWAY-AND-INTEGRATION-OPTIONS, POC-RESULTS, INTEGRATION-RISKS.

**Acceptance:** opisuję architekturę, instrukcje uruchomienia, rzeczywiste wyniki, ograniczenia i następne fazy. Kod pozostaje bez zmian.  
**Gate G09:** **GO na prezentację POC**, z jawnym G08 PARTIAL. Nie jest to finalny odbiór automatyzacji. Tag wydania nie jest wymagany do prezentacji; nie potwierdziłem utworzenia tagu v0.1.0-poc.

## 14. Phase 10 — Extended Lab Qualification (plan)

**Cel:** eliminuję luki dowodowe bez dostępu do produktu producenta. Nie rozszerzam zakresu pierwotnego czterogodzinnego POC wstecz.

**Wejście:** G09, odizolowana kopia labu; dodatkowy czas uzgodniony.

| Subphase | Test / wykonanie | Acceptance i dowód |
|---|---|---|
| 10A | Inwentaryzacja SQL i nowa retencja | Build, konfiguracja, dokładne liczniki, log 02-demo |
| 10B | Granice cutoff | Wiersze cutoff−1s, cutoff, cutoff+1s; przeniesiony tylko pierwszy przy stałej granicy |
| 10C | Parametry i blokada | Błędy 50001–50004 w kontrolowanych warunkach; brak utraty danych |
| 10D | Awaria paczki | Wymuszony błąd na kopii labu; rollback paczki i audytu, wcześniejsze commity zachowane |
| 10E | Restart i ponowne wykonanie | Zatwierdzone paczki pozostają, brak duplikatów i utraty po wznowieniu |
| 10F | Współbieżność | Równoległe odczyty SNAPSHOT i archiwizacja; kontrolowane zapisy i zasady ich kwalifikacji |
| 10G | Agent | Poprawna strefa, rzeczywisty nocny sukces, historia joba, backlog |
| 10H | Kompresja | Porównanie NONE/ROW/PAGE, rozmiar, CPU, I/O, czas archiwizacji |
| 10I | Wydajność | Powtarzalny benchmark z surowymi próbkami, równoważne zakresy, obciążenie i P95/P99 |
| 10J | Backup/restore | Spójne odtworzenie obu baz w izolowanym labie; kontrola treści i ID |

Testy awarii i modyfikacje DDL wykonujemy wyłącznie w odizolowanej kopii. Dla 10B ustawiamy cutoff wystarczająco stary, aby procedura go zaakceptowała; nie opieramy testu na ruchomej sekundzie systemowej. Dla 10D rejestrujemy stan przed i po, a wymuszony błąd usuwamy po teście. Dla 10F definiujemy oczekiwaną semantykę odczytu w czasie transakcji, nie oczekujemy niezmiennego wyniku przy legalnych modyfikacjach biznesowych. Dla 10I ustalamy progi przed testem; nie wymyślam SLA producenta.

**Deliverables:** proponowane skrypty testów i evidence bundle, raport PASS/FAIL per test, decyzje o batch size i kompresji. Nie są jeszcze zaimplementowane.  
**Gate G10:** wszystkie obowiązkowe testy uzgodnionego zakresu PASS, każde odstępstwo udokumentowane i zaakceptowane. **PLANNED**.

## 15. Phase 11 — Vendor Discovery & Architecture Decision (plan)

**Cel:** wybieram wspierany wariant integracji na podstawie rzeczywistej architektury, a nie założenia z mocka.

**Wejście:** G09 i zgoda właściciela na analizę.

- 11A: uzyskuję rzeczywisty kontrakt API, wersjonowanie, przykładowe odpowiedzi i reguły błędów.
- 11B: analizuję model SQL, FK, triggery, cykl życia rozmowy, ostatnią aktywność, wiadomości i załączniki.
- 11C: ustalam tożsamość, sesje, uprawnienia per rozmowa, Windows Authentication/Kerberos, jeśli występuje.
- 11D: ustalam punkt wejścia HTTP/HTTPS, właścicieli DNS/TLS i wspierane technologie.
- 11E: porównuję wariant A (zmiana odczytu u producenta), B (gateway + facade) i C (wspierane rozszerzenie / moduł archiwum); zapisuję ADR z uzasadnieniem wyboru i odrzuconych alternatyw.

**Deliverables:** uzgodniona specyfikacja, model danych, kontrakt, matryca uprawnień, ADR i kryteria SLA.  
**Gate G11:** właściciel systemu i producent potwierdzają zakres i wspierany wariant. **BLOCKED** — brak dostępu i uzgodnień. Nie wybieram jeszcze YARP, Nginx, Caddy ani IIS/ARR do produkcji.

## 16. Phase 12 — Real Integration POC (plan)

**Cel:** weryfikuję rozwiązanie na rzeczywistym produkcie w odizolowanym środowisku z danymi dopuszczonymi do testów.

**Wejście:** G10 i G11 zamknięte lub formalnie zaakceptowane odstępstwa; brak odstępstwa od obowiązkowej autoryzacji i zgody.

| Subphase | Zakres | Kryterium akceptacji |
|---|---|---|
| 12A | Implementacja wybranego wariantu | Zgodny kontrakt i wspierana konfiguracja |
| 12B | Testy kontraktowe | Metody, statusy, błędy, filtry, sortowanie, paginacja, formaty |
| 12C | Testy bezpieczeństwa | Dostęp legalny działa, dostęp niedozwolony odrzucony; brak bypass |
| 12D | Pełny cykl rozmowy | Tworzenie, edycja, odczyt, zamknięcie, ponowne otwarcie, usuwanie według uzgodnionych reguł |
| 12E | Routing i regresja | Pozostałe funkcje produktu działają; test aktualizacji producenta |
| 12F | Awaria i rollback | Przywrócenie routingu oraz widoczności danych COLD; bez naruszenia autoryzacji |

**Deliverables:** kod lub konfiguracja integracyjna, raport kontraktowy, testy negatywne, regresja, runbook rollback.  
**Gate G12:** **BLOCKED**; wymagane dowody i zgoda właściciela. Nie przenoszę demonstracyjnego publicznego przełącznika ani ręcznego middleware do produkcji.

## 17. Phase 13 — Production Readiness & Pilot (plan poza POC)

**Cel:** przygotowuję kontrolowaną decyzję wdrożeniową, nie deklaruję gotowości na podstawie testów syntetycznych.

**Wejście:** G12, wymagania SLA/RPO/RTO, akceptacja bezpieczeństwa i ochrony danych.

- 13A: capacity planning HOT/COLD, wzrost danych, log, tempdb/ADR, indeksy, retencja COLD.
- 13B: dostępność SQL i warstwy integracji, monitoring, alerty, dedykowane uprawnienia i sekrety.
- 13C: backup/restore obu baz, scenariusze DR, test rollbacku danych i routingu.
- 13D: plan pierwszej archiwizacji zaległości, limity, kontrola obciążenia i okno zmian.
- 13E: ograniczony pilot po akceptacji, obserwacja i kryteria przerwania.
- 13F: formalny odbiór i przekazanie do utrzymania.

**Gate G13:** **BLOCKED** do formalnego zatwierdzenia. Warunki NO-GO obejmują brak autoryzacji, brak spójnego odtwarzania, brak planu przywrócenia dostępu do archiwum, niespełnione SLA lub nieuzgodnioną retencję. Pilot nie jest automatycznie zgodą na pełne wdrożenie.

## 18. Evidence Management

Ustalam identyfikatory dowodów, aby odróżnić istniejący zapis od planowanego załącznika.

| Evidence ID | Zakres | Lokalizacja / stan |
|---|---|---|
| EV-01 | Kod pierwotnego POC | 61a37aa, baseline testów 41002aa |
| EV-02 | Wyniki SQL 12 miesięcy | POC-RESULTS.md |
| EV-03 | Testy HTTP 5/5 i baseline | POC-RESULTS.md |
| EV-04 | Pomiary 210 próbek | POC-RESULTS.md, agregaty; brak raw |
| EV-05 | Build i NuGet audit | POC-RESULTS.md, 2748989 |
| EV-06 | GUI 4/4 | Potwierdzenie operatora; 3 zrzuty w rozmowie |
| EV-07 | Retencja 90 dni | eef962f, potwierdzenie operatora; brak pełnego logu |
| EV-08 | Agent 02:00 i strefa | Otwarty dowód |
| EV-09 | Extended lab | Planowane |
| EV-10 | Rzeczywisty kontrakt i integracja | Zablokowane |

Dla kolejnych przebiegów proponuję strukturę (nie jest jeszcze utworzona):

```text
artifacts/evidence/<run-id>/
  manifest.json
  environment.txt
  sql-before.txt
  sql-archive.txt
  sql-after.txt
  agent-history.txt
  api-tests.json
  performance-raw.csv
  screenshots/
  acceptance.md
```

Manifest powinien zawierać identyfikator przebiegu, datę UTC, commit, dokładny build SQL, wersję aplikacji, cutoff, konfigurację testową, identyfikatory testów i status. Nie umieszczam haseł, tokenów, rzeczywistych treści rozmów ani danych klientów w repozytorium.

## 19. Traceability — wymaganie → faza → dowód

| Wymaganie | Phase | Dowód | Status |
|---|---|---|---|
| H01 | 02 | EV-01/02 | PASS |
| H02 | 03/06 | EV-02/03 | PASS pierwotnego baseline |
| H03 | 08/10B | EV-07/09 | PARTIAL |
| H04 | 05/06 | EV-03/06 | PASS mock |
| H05 | 05/06 | EV-03 | PASS mock |
| H06 | 06/12 | EV-06/10 | PASS mock, real BLOCKED |
| H07 | 08/10G | EV-08 | PARTIAL |
| H08 | 07/10I/13 | EV-04/09 | PASS pomiaru, SLA otwarte |
| H09 | 11/12/13 | EV-10 | BLOCKED |

## 20. Backlog, odpowiedzialność i decyzja

| Priorytet | Zadanie | Phase | Proponowany właściciel roli |
|---|---|---|---|
| P0 | Kontrakt i zgoda producenta | 11 | Właściciel aplikacji / producent |
| P0 | Model autoryzacji rozmów | 11/12 | Producent / bezpieczeństwo |
| P1 | Zapis dokładnych wyników 90 dni | 10A | DBA |
| P1 | Strefa i dowód wykonania joba | 10G | DBA / infrastruktura |
| P1 | Test cutoff, rollback paczki, współbieżność | 10B–F | DBA / QA |
| P1 | Spójne backup/restore i rollback dostępu | 10J/12F/13C | DBA / właściciel aplikacji |
| P2 | Kompresja i benchmark obciążeniowy | 10H–I | DBA / QA |
| P2 | Evidence bundle i zrzuty | 10 | Autor POC / QA |

Role są propozycją, nie uzgodnionym przypisaniem osób ani terminów. Rejestr ryzyk utrzymuję w INTEGRATION-RISKS.md (R01–R11); niniejszy backlog nie zastępuje formalnego rejestru.

**Decyzja na dziś:**
- **GO:** demonstracja działającego POC i przedstawienie wariantów architektury.
- **GO warunkowe:** rozszerzona kwalifikacja labu po uzgodnieniu zakresu.
- **NO-GO:** bezpośrednia integracja produkcyjna i archiwizacja rzeczywistych danych bez zamknięcia wymaganych bramek.

Potwierdziłem wykonalność techniczną na symulatorze. Nie przedstawiam faz PLANNED ani BLOCKED jako wykonanych. Kolejny krok laboratoryjny to Phase 10A — zebranie pełnego dowodu aktualnego baseline 90 dni — równolegle z uzyskaniem informacji wymaganych w Phase 11.
