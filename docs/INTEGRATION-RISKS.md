# API Facade — zakres POC i ryzyka integracyjne

## Decyzja
Aplikacja producenta jest webowa. Na etapie POC nie mamy dostępu do rzeczywistej aplikacji/API ani możliwości analizy ruchu HTTP. Budujemy przykładową fasadę i symulator API producenta, nie deklarujemy zgodności z rzeczywistym produktem.

## Zakres demonstracji (4 godziny)
- Przeglądarka korzysta z jednego adresu i kontraktu HTTP.
- Mock producenta odczytuje HOT; fasada odczytuje HOT + COLD poprzez dbo.vChatSearch.
- Przełączenie wyszukiwania i szczegółów nie zmienia kodu klienta.
- Pozostały przykładowy endpoint statusu pozostaje obsługiwany przez mock.
- Archiwizacja dwóch zwykłych tabel bez partycjonowania; walidacja zawartości przed i po.
- Wyłącznie syntetyczne dane, lokalne środowisko.

## Rejestr ryzyk
| ID | Ryzyko / niewiadoma | Wpływ | Warunek zamknięcia |
|---|---|---|---|
| R01 | Brak kontraktu API: metody, URL, payload, JSON, błędy, paginacja | Wysoki | Dokumentacja OpenAPI lub uzgodniona analiza żądań |
| R02 | Brak potwierdzenia, że wyszukiwanie i szczegóły mają osobne endpointy HTTP | Wysoki | Potwierdzenie architektury przez producenta; możliwa konieczność zmiany backendu |
| R03 | Nieznane uwierzytelnianie, sesje i autoryzacja rozmów | Krytyczny | Zachowanie tożsamości i wszystkich reguł dostępu; testy odmowy dostępu |
| R04 | Brak potwierdzonej kontroli nad routingiem, DNS, TLS i adresem API | Wysoki | Uzgodniony punkt wejścia i konfiguracja infrastruktury |
| R05 | Nieznany schemat danych, zależności, usuwanie i aktualizacja czatów | Wysoki | Analiza modelu i operacji producenta, w tym retencji i spójności |
| R06 | Zmiana kontraktu po aktualizacji producenta | Wysoki | Wersjonowanie, testy kontraktowe i uzgodnione wsparcie |
| R07 | Powrót do oryginalnego API nie przywraca widoczności przeniesionych rekordów | Wysoki | Opracowanie i przetestowanie planu rollback danych i routingu |
| R08 | Wydajność, odtwarzanie obu baz i równoczesna archiwizacja | Wysoki | Testy na reprezentatywnych danych i uzgodniona strategia DR |

## Kryterium akceptacji POC
Po przeniesieniu starej rozmowy oryginalny mock nie znajduje jej, a fasada znajduje i otwiera tę samą rozmowę przy identycznym kontrakcie klienta. Walidacja SQL potwierdza brak utraty danych i duplikatów. Nie jest to dowód kompatybilności z rzeczywistym API.

## Go / No-Go produkcji
Wdrożenie wymaga dostępu do dokumentacji i uzgodnienia z właścicielem systemu/producentem. Bez potwierdzenia kontraktu, autoryzacji oraz legalnego punktu routingu pozostajemy przy demonstracji. Nie obchodzimy zabezpieczeń. Alternatywa: producent zmienia źródło odczytu na widok lub procedurę DBA. 

## Uzupełnienie po zmianie retencji
- R09 (wysoki): 90 dni według CreatedAt nie musi oznaczać zamkniętej rozmowy. Potwierdzić kryteria biznesowe, ostatnią aktywność i zależności.
- R10 (średni): 02:00 czasu hosta może różnić się od czasu Polski; limit 100000 rekordów na domyślny przebieg może pozostawić backlog. Potwierdzić strefę, harmonogram, pojemność i alerty.
- R11 (wysoki): nieustalony okres retencji archiwum, usuwanie i obowiązki ochrony danych. Uzgodnić politykę przed produkcją.
