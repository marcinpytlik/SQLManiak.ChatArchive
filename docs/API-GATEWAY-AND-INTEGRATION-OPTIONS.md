# SQLManiak.ChatArchive — API Gateway, API Facade i warianty integracji

**Data:** 03.12.2026  
**Status:** dokument koncepcyjno-techniczny; POC potwierdzony dla symulatora, decyzja produkcyjna otwarta.  
**Powiązane dokumenty:** [architektura POC](TECHNICAL-DOCUMENTATION.md), [konfiguracja SQL Server](SQL-SERVER-CONFIGURATION.md), [wyniki](POC-RESULTS.md), [ryzyka](INTEGRATION-RISKS.md).

## 1. Cel i granice rozwiązania

Moim celem jest zachowanie jednej wyszukiwarki i możliwości otwierania zarówno bieżących, jak i archiwalnych rozmów. W SQL Server pozostawiam ostatnie 90 dni w HOT, a starsze rekordy przenoszę do COLD. Nie zmieniam mechanizmu archiwizacji na potrzeby integracji HTTP.

Na etapie POC nie mam dostępu do rzeczywistej aplikacji producenta, kontraktu API, konfiguracji sieci ani implementacji autoryzacji. Dlatego nie podejmuję decyzji o wdrożeniu konkretnego reverse proxy. Demonstruję selektywny routing na przykładowym kontrakcie i analizuję warianty, które można uzgodnić z producentem.

Rozróżniam trzy pojęcia:
- **Reverse proxy** — przyjmuje żądanie klienta i przekazuje je do wybranego backendu.
- **API Gateway** — punkt wejścia, który oprócz routingu może realizować polityki bezpieczeństwa, limity, monitoring i inne funkcje przekrojowe.
- **API Facade** — implementacja kontraktu wybranych operacji aplikacji, która ukrywa fizyczny podział danych i zwraca oczekiwany format odpowiedzi.

Gateway sam nie odczytuje archiwum i nie zastępuje logiki biznesowej. W POC realizuję minimalny gateway oraz fasadę w jednym procesie ASP.NET Core. W produkcji można rozdzielić te odpowiedzialności.

## 2. Stan wyjściowy i architektura koncepcyjna

```mermaid
flowchart LR
    B["Przeglądarka"] --> V["Backend producenta"]
    V --> H["Tabela HOT"]
```

Po przeniesieniu rekordów odczyt wyłącznie z HOT nie zwróci rozmów archiwalnych. Sama zmiana connection stringa nie rozwiązuje problemu dwóch źródeł.

```mermaid
flowchart LR
    B["Przeglądarka / ten sam publiczny URL"] --> G["Reverse proxy / API Gateway"]
    G -->|"search / details — uzgodnione trasy"| F["API Facade"]
    G -->|"pozostałe operacje"| V["Backend producenta"]
    V --> H["HOT"]
    F --> W["Widok UNION ALL"]
    W --> H
    W --> C["COLD"]
```

Zakładam zachowanie adresu publicznego i kontraktu klienta, o ile właściciel aplikacji pozwala zmienić punkt wejścia HTTP/HTTPS. Jeżeli wyszukiwanie odbywa się wewnątrz serwera (np. renderowanie HTML po stronie serwera), a nie przez wydzielony endpoint HTTP, selektywny routing może nie wystarczyć. Nie zakładam też, że wszystkie operacje GET są bezpieczne lub że nazwy endpointów producenta odpowiadają nazwom POC.

## 3. Wariant zrealizowany w POC

Źródło: [Program.cs](../src/ChatArchive/Program.cs), [index.html](../src/ChatArchive/index.html).

| Element | Konfiguracja |
|---|---|
| Gateway / UI | http://127.0.0.1:5087 |
| Vendor Mock | http://127.0.0.1:5088 |
| Runtime | ASP.NET Core / .NET 10 |
| SQL Server | localhost,15437 |
| Odczyt mock | ChatHotDB.dbo.Chats |
| Odczyt facade | ChatHotDB.dbo.vChatSearch |
| Tryb startowy | vendor |
| Przełączenie | POST /lab/mode/vendor albo /lab/mode/facade |

Oba listenery działają w jednym procesie. Middleware sprawdza lokalny port, ścieżkę i metodę. W trybie facade obsługuje lokalnie wyłącznie GET /api/chats/search oraz GET /api/chats/{id:long}. Pozostałe żądania z prefiksem /api kieruje do symulatora na 5088; poza tym prefiksem stosuje zwykły pipeline lokalny.

```mermaid
sequenceDiagram
    participant B as Przeglądarka
    participant G as Gateway 5087
    participant V as Mock 5088
    participant S as SQL Server
    B->>G: GET /api/chats/1 (vendor)
    G->>V: GET /api/chats/1
    V->>S: SELECT z dbo.Chats
    S-->>V: brak wiersza
    V-->>G: 404
    G-->>B: 404 / X-Backend vendor
    B->>G: POST /lab/mode/facade
    G-->>B: 200
    B->>G: GET /api/chats/1 (facade)
    G->>S: SELECT z dbo.vChatSearch
    S-->>G: rekord archiwalny
    G-->>B: 200 / X-Backend facade
```

### 3.1. Kontrakt demonstracyjny

| Metoda i ścieżka | vendor | facade |
|---|---|---|
| GET /api/chats/search?q=Reklamacja | HOT | HOT + COLD |
| GET /api/chats/search?id=1 | HOT | HOT + COLD |
| GET /api/chats/search?customer=2 | HOT | HOT + COLD |
| GET /api/chats/1 | HOT | HOT + COLD |
| GET /api/status | mock | mock |

Wyszukiwanie zwraca tablicę JSON do 100 rekordów, z filtrami id, customer i q łączonymi AND. Szczegóły zwracają obiekt albo 404. Puste wyszukiwanie zwraca 200 i pustą tablicę. Q powyżej 200 znaków zwraca 400. Nie zmieniam formatu danych w zależności od HOT/COLD. W POC nie implementuję paginacji, autoryzacji ani odrębnych operacji zapisu.

### 3.2. Co rzeczywiście przekazuje middleware?

W aktualnym kodzie przekazuję metodę, ścieżkę i query string, a z odpowiedzi status HTTP, Content-Type oraz strumień treści. Nagłówek X-Backend służy wyłącznie diagnostyce POC. HttpClient nie podąża automatycznie za redirectami i nie używa proxy systemowego.

Nie przekazuję automatycznie treści żądania, nagłówków autoryzacji, cookies, Set-Cookie, Location ani pełnego zestawu nagłówków odpowiedzi. Nie implementuję WebSocket, SSE, polityk timeout/retry, load balancing, health checks backendów, TLS termination ani produkcyjnego zarządzania sesjami. Dlatego nie nazywam obecnego kodu pełnym reverse proxy. Przełącznik jest globalny dla procesu, nietrwały, bez autoryzacji i dostępny tylko na listenerze 5087; nie przenoszę go bezpośrednio do produkcji.

### 3.3. Demonstracja w PowerShell

Przy uruchomionej aplikacji i po archiwizacji ChatID=1 wykonujemy:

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

W trybie vendor oczekujemy pustej listy dla archiwalnego ID, w trybie facade jednego wyniku i pełnych szczegółów. Status nadal pochodzi z mocka. W rzeczywistym systemie nie wolno wnioskować o prawach dostępu tylko z wartości CustomerID dostarczonej przez klienta.

## 4. Warianty integracji — kolejność rozważania

### A. Zmiana źródła odczytu przez producenta (preferowana)

```mermaid
flowchart LR
    B["Przeglądarka"] --> V["Backend producenta"]
    V -->|"zapis"| H["HOT"]
    V -->|"wyszukiwanie / odczyt"| W["Widok lub procedura"]
    W --> H
    W --> C["COLD"]
```

Proponuję producentowi zmianę zapytań wyszukujących i odczytujących rozmowy na widok dbo.vChatSearch lub dedykowane procedury. Zapis nadal trafia do HOT. Jeżeli producent wspiera tę zmianę, nie dokładam nowego punktu wejścia HTTP ani nie powielam autoryzacji. To mój pierwszy wybór, ponieważ zachowuję odpowiedzialność biznesową po stronie oryginalnego backendu.

Warunki: dostęp do wspieranej konfiguracji/kodu, zgodność ORM i schematu wyników, uprawnienia cross-database, poprawne filtrowanie i wydajność oraz obsługa ewentualnych modyfikacji historycznych. Nie podmieniam samowolnie tabeli producenta na widok o tej samej nazwie: UNION ALL nie jest automatycznie bezpiecznym zamiennikiem tabeli dla DML, IDENTITY, FK, ORM i migracji.

### B. Reverse proxy + dedykowana API Facade (wariant POC)

Kieruję wyłącznie uzgodnione endpointy odczytu do fasady; pozostałe funkcje pozostawiam producentowi. Zaletą jest możliwość zachowania istniejącego frontendu, jeżeli kontroluję publiczny adres, routing i kontrakt. Kosztem jest dodatkowy komponent krytyczny, utrzymanie kontraktu oraz konieczność odtworzenia lub delegowania wszystkich reguł autoryzacji.

Warunki: wydzielone endpointy, udokumentowana semantyka, zgoda producenta i właściciela, zgodne sesje i tożsamość, testy aktualizacji produktu. Jeżeli nie potrafię zagwarantować autoryzacji rozmów, nie kieruję ruchu produkcyjnego do fasady.

### C. Oficjalne rozszerzenie / zmiana aplikacji

Jako uzupełniający wariant do analizy rozważam wspierany plugin, dodatkowy endpoint producenta lub zmianę frontendu, która umożliwi wyszukiwanie w archiwum. Można zachować autoryzację producenta i wykorzystać widok lub dedykowane API, ale potrzebuję wsparcia dostawcy i testów UX. Osobna wyszukiwarka archiwum również jest możliwa, jeśli biznes zaakceptuje dodatkowy interfejs. Nie spełnia jednak automatycznie wymogu jednej transparentnej wyszukiwarki.

### D. Pozostałe mechanizmy SQL — czego nie traktuję jako rozwiązania integracji

Synonym może wskazywać jeden obiekt (także widok), nie łączy samodzielnie dwóch tabel. Linked Server nie jest potrzebny, gdy obie bazy są na jednej instancji; przy oddzielnych instancjach wprowadza dodatkowe wymagania sieciowe, bezpieczeństwa i spójności. Partycjonowanie pozostaje poza zakresem POC zgodnie z przyjętym ograniczeniem. Nie stosuję przechwytywania i przepisywania dowolnych zapytań SQL producenta. Powyższe uwagi są dodatkową analizą ograniczeń, a nie wariantami przetestowanymi w POC.

## 5. Technologie dla wariantu B

Wcześniej rozważałem YARP, Nginx, Caddy, IIS z ARR i URL Rewrite oraz ASP.NET Core Minimal API. Wszystkie mogą uczestniczyć w integracji, ale żadna technologia routingu sama nie zastąpi fasady i jej autoryzacji.

| Technologia | Rola | Kiedy rozważam | Ograniczenia / warunki |
|---|---|---|---|
| ASP.NET Core Minimal API | Implementacja fasady i demonstracyjnego routingu | Szybki POC, kontrola kontraktu | Ręczny middleware POC nie jest gotowym proxy |
| YARP | Reverse proxy jako biblioteka .NET | Środowisko .NET, rozszerzalny routing i integracja z middleware | Osobno projektuję hosting, bezpieczeństwo, monitoring i dostępność |
| Nginx | Reverse proxy HTTP/HTTPS | Istniejąca infrastruktura proxy, routing ścieżek | Wersję, moduły, polityki i sposób utrzymania uzgadniam z zespołem |
| Caddy | Reverse proxy i obsługa TLS | Istniejące środowisko Caddy lub prosty lab | Certyfikaty wewnętrzne, zaufanie i polityki banku wymagają uzgodnienia |
| IIS + ARR + URL Rewrite | Reverse proxy w środowisku Windows/IIS | Istniejący IIS i wspierane komponenty | Weryfikuję dostępność, wsparcie wersji, reguły i konfigurację uwierzytelniania |

Nie tworzę rankingu wydajności tych produktów: nie testowałem ich w tym projekcie. Nie przypisuję im konkretnych aktualnych wersji ani nie deklaruję zgodności z polityką organizacji. Jeżeli wybór wymaga wdrożenia w .NET, YARP jest naturalnym kandydatem do dalszego POC; jeżeli bank utrzymuje już wspierany reverse proxy, najpierw sprawdzam możliwość jego wykorzystania. Nie dokładam gateway tylko po to, aby użyć nowej technologii.

Przykładowa, niezależna od produktu polityka routingu (nie jest konfiguracją gotową do uruchomienia):

```text
Publiczny host: istniejący adres aplikacji (HTTPS)
Priorytet 1: GET /api/chats/search     -> facade
Priorytet 2: GET /api/chats/{id:long}  -> facade
Priorytet 3: wszystkie inne uzgodnione trasy -> vendor
```

Trasy rzeczywiste ustalam dopiero na podstawie kontraktu producenta. Dopasowanie ścieżek, kodowanie URL, wielkość liter, parametry, metody, priorytet reguł i przekazywanie nagłówków muszą być jednoznaczne. Nie stosuję szerokiej reguły /api/chats/* bez analizy metod i operacji zapisu.

## 6. Macierz decyzji

| Kryterium | A: zmiana backendu producenta | B: gateway + facade | C: rozszerzenie / osobny interfejs |
|---|---|---|---|
| Zmiana frontendu | Zwykle nie, do uzgodnienia | Potencjalnie nie | Możliwa lub wymagana |
| Zmiana backendu producenta | Tak lub wspierana konfiguracja | Potencjalnie nie | Zależnie od rozszerzenia |
| Dodatkowy komponent krytyczny | Niekoniecznie | Tak | Zależnie od wariantu |
| Autoryzacja | Preferencyjnie pozostaje u producenta | Muszę zachować lub delegować reguły | Zależnie od integracji |
| Zależność od producenta | Wysoka | Wysoka mimo braku zmian kodu | Wysoka |
| Jedna wyszukiwarka | Możliwa | Możliwa warunkowo | Nie zawsze |
| Status | Koncepcja | Potwierdzony demonstrator mock | Koncepcja uzupełniająca |

## 7. Bezpieczeństwo i niezawodność produkcyjna

Przed dopuszczeniem wariantu B wymagam:
- HTTPS, zaufanych certyfikatów i uzgodnionej terminacji TLS; szyfrowania odcinków backendowych zgodnie z polityką.
- Zachowania tożsamości użytkownika, sesji oraz autoryzacji na poziomie rozmowy; weryfikacji tokenów/cookies i reguł dostępu. Przy Windows Authentication weryfikuję SPN, Kerberos, ewentualny double hop i ograniczoną delegację; nie zakładam, że proxy automatycznie przekaże tożsamość.
- Uzgodnienia CORS/CSRF, cookies (domain/path/SameSite/Secure), redirectów, forwarded headers i zaufanych proxy; nie ufam nagłówkom tożsamości wprowadzonym bezpośrednio przez klienta.
- Zachowania kodów HTTP, nagłówków, typów treści, formatów błędów, paginacji, sortowania, filtrów, stref czasowych i zgodności wersji API.
- Ograniczenia uprawnień SQL oraz dostępu sieciowego do backendów, zarządzania sekretami i audytu bez ujawniania treści rozmów w logach.
- Health checks, timeoutów, limitów rozmiaru, ochrony przed przeciążeniem, identyfikatorów korelacji, monitoringu i alertów. Retry projektuję tylko tam, gdzie jest bezpieczne dla semantyki operacji.
- Usunięcia pojedynczego punktu awarii przez uzgodnioną architekturę HA gateway i facade, a także testów awarii SQL, proxy i backendu.

Nie wybieram automatycznego fallbacku do vendor w przypadku błędu autoryzacji lub awarii fasady: mogłoby to ukryć błąd lub zmienić zakres wyników. Odpowiedź awaryjna musi być uzgodniona z biznesem i nie może osłabiać kontroli dostępu.

## 8. Przełącznik funkcjonalny i rollback

W produkcji rozważam kontrolowany parametr konfiguracyjny, przykładowo ChatArchive.Enabled, lub równoważną wersjonowaną politykę routingu. Nie jest on zaimplementowany w aktualnym POC. Nie udostępniam publicznego endpointu przełączającego tryb. Zmiany powinny być ograniczone do uprawnionych operatorów, audytowane, spójne między instancjami i odwracalne.

Rozdzielam rollback routingu od rollbacku danych:
1. Wstrzymujemy dalszą archiwizację, jeśli wymaga tego plan awaryjny.
2. Przywracamy uzgodnione trasy do producenta.
3. Sprawdzamy widoczność rozmów i spójność stanu.
4. Jeżeli oryginalny backend odczytuje tylko HOT, przywrócenie routingu nie przywróci widoczności danych COLD. Potrzebuję osobnego, przetestowanego planu przywrócenia dostępu (wspierany odczyt archiwum lub kontrolowane przeniesienie danych z zachowaniem ID i zależności).

Nie deklaruję, że przełączenie routingu stanowi pełny rollback. Nie implementowałem produkcyjnego odwracania archiwizacji.

## 9. Pytania do producenta i plan walidacji

| Temat | Informacje, których potrzebuję |
|---|---|
| Architektura | Czy wyszukiwanie i szczegóły są osobnymi endpointami HTTP? Czy jest SSR, WebSocket lub SSE? |
| Kontrakt | OpenAPI lub uzgodniona specyfikacja żądań, odpowiedzi, błędów, filtrów i paginacji |
| Dostęp do SQL | Czy producent wspiera zmianę źródła odczytu na widok/procedurę? Czy są rozszerzenia? |
| Bezpieczeństwo | Jak powstaje sesja i jak egzekwowana jest autoryzacja konkretnej rozmowy? |
| Infrastruktura | Kto kontroluje DNS, TLS, IIS/proxy, firewall i publiczny adres? |
| Dane | Czy czat jest pojedynczym wierszem, czy agregatem wiadomości, załączników i metadanych? |
| Aktualizacje | Jak producent wersjonuje kontrakt i wspiera zmiany integracyjne? |
| Operacje | Jak działają edycja, usuwanie i ponowne otwieranie starej rozmowy? |
| SLA | Wymagania opóźnień, dostępności, audytu, RPO/RTO i rollbacku |

Kolejność dalszych prac: uzyskuję odpowiedzi i uzgodniony kontrakt, wybieram wariant A lub B (ewentualnie C), przygotowuję testy kontraktowe i negatywne autoryzacji, następnie w odizolowanym środowisku wykonujemy testy integracji, wydajności, współbieżności, awarii i rollbacku. Dopiero po formalnej akceptacji podejmuję decyzję produkcyjną.

## 10. Wnioski

W POC potwierdziłem, że przy przykładowym kontrakcie HTTP można zachować ten sam interfejs i udostępnić rozmowy z HOT oraz COLD przez selektywną fasadę. Wyniki funkcjonalne i pomiary przedstawiam w [POC-RESULTS.md](POC-RESULTS.md); nie traktuję ich jako porównania YARP, Nginx, Caddy lub IIS ani dowodu zgodności z produktem producenta.

**Preferuję:** wspieraną zmianę źródła odczytu po stronie producenta.  
**Alternatywnie rozważam:** reverse proxy/API Gateway z dedykowaną API Facade, gdy pozwalają na to rzeczywisty kontrakt, architektura i bezpieczeństwo.  
**Nie podejmuję:** wdrożenia bez dostępu do dokumentacji, potwierdzenia reguł autoryzacji oraz akceptacji producenta i właściciela systemu.
