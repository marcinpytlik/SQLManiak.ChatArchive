# SQLManiak.ChatArchive — czterogodzinny POC

W rozwiązaniu wykorzystuję SQL Server 2022 i .NET 10. Utrzymuję dwie zwykłe tabele na jednej instancji, bez partycjonowania.

Żądania przeglądarki kieruję przez gateway (5087) do symulatora API producenta (5088). Wyszukiwanie i szczegóły przełączam między danymi HOT producenta a widokiem UNION ALL. Zachowuję ten sam interfejs przeglądarki i kontrakt JSON.

## Uruchomienie (PowerShell 7, Docker Desktop, .NET 10 SDK)

W jednym terminalu, z katalogu głównego repozytorium, wykonujemy:

```powershell
. ./scripts/Start-Lab.ps1
dotnet build src/ChatArchive/ChatArchive.csproj
dotnet run --project src/ChatArchive --no-build
```

Otwieramy http://127.0.0.1:5087 i wyszukujemy „Reklamacja”. Przed archiwizacją oba tryby zwracają te same wyniki. Aplikację zatrzymujemy przez Ctrl+C tylko w razie potrzeby. W osobnej sesji SSMS (localhost,15437, sa) uruchamiamy sql/02-demo.sql, pozostawiając aplikację uruchomioną. W interfejsie wyszukujemy ChatID=1: tryb vendor nie znajduje starej rozmowy, a facade znajduje ją i umożliwia otwarcie. Endpoint /api/status zawsze przekazuję do symulatora. Przełącznik służy wyłącznie do demonstracji; adres wyszukiwania w przeglądarce pozostaje niezmienny. Job SQL Agent włączam codziennie o 02:00 czasu lokalnego hosta SQL Server; podczas kontrolowanych demonstracji wyłączamy go w razie potrzeby.

## Architektura SQL

ChatHotDB.dbo.Chats → wsadowy DELETE OUTPUT INTO → ChatColdDB.dbo.ChatsArchive.

Obie tabele udostępniam poprzez ChatHotDB.dbo.vChatSearch. Stosuję ruchomą granicę 90 dni w UTC (zmieniłem politykę po pierwotnym POC). W obu bazach włączam snapshot isolation i jawnie otwieram transakcje SNAPSHOT w API. Nie używam NOLOCK. Audyt zatwierdzam razem z każdą paczką.

W skrypcie demonstracyjnym porównujemy wszystkie kolumny biznesowe przed i po archiwizacji, sprawdzamy identyfikatory, retencję oraz ponowny przebieg. Uruchamiamy go w spokojnym środowisku testowym bez innych zapisów.

## Ograniczenia

Wykorzystuję wyłącznie dane syntetyczne i lokalne HTTP (loopback), bez uwierzytelniania użytkowników ani autoryzacji poszczególnych rozmów. Aby ograniczyć czas realizacji, uruchamiam symulator i gateway jako dwa listenery w jednym procesie. Implementuję jawne przekazywanie wybranych endpointów, a nie pełny reverse proxy/YARP.

Przed rzeczywistą integracją wymagam udokumentowanego i autoryzowanego routingu, zgodnego kontraktu, uwierzytelniania, autoryzacji, TLS oraz uzgodnienia z producentem. CHARINDEX może powodować skanowanie; nie gwarantuję poprawy wydajności. Nie zweryfikowałem produkcyjnego backup/restore ani współbieżności. Kontu laboratoryjnemu nadaję odczyt obu tabel, bez uprawnień zapisu. Nie przechowuję poświadczeń w Git; administratorzy Dockera mają dostęp do środowiska kontenera.

Pierwotny POC z retencją 12 miesięcy przetestowałem pomyślnie. Działanie zmienionej polityki 90 dni zostało potwierdzone; nie dysponuję jeszcze dokładnymi licznikami ani dowodami wykonania harmonogramu.

## Aktualizacja istniejącego środowiska do 90 dni

Uruchamiamy `sql/05-retention-90.sql` przez sqlcmd jako sa. Zmieniam wyłącznie procedurę archiwizacyjną i włączam istniejący job, zachowując dane. Osobno wykonujemy `sql/02-demo.sql`, aby zweryfikować nową politykę. Job korzysta z lokalnego czasu hosta SQL Server (Docker często pracuje w UTC), dlatego sprawdzamy strefę czasową przed przyjęciem godziny 02:00 czasu Warszawy. Zachowuję domyślny limit 100000 rekordów na przebieg; usunięcie zaległości może wymagać kolejnych przebiegów. Wyniki historyczne pozostawiam dla retencji 12 miesięcy.

## Dokumentacja

- [POC Master Plan — fazy, kryteria akceptacji i dowody](docs/POC-MASTER-PLAN.md)

- [Dokumentacja techniczna i architektura](docs/TECHNICAL-DOCUMENTATION.md)
- [Wyniki POC](docs/POC-RESULTS.md)
- [Ryzyka integracyjne](docs/INTEGRATION-RISKS.md)
- [Konfiguracja SQL Server i instrukcja DBA](docs/SQL-SERVER-CONFIGURATION.md)

- [API Gateway, API Facade i warianty integracji](docs/API-GATEWAY-AND-INTEGRATION-OPTIONS.md)
