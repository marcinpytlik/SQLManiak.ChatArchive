# ChatArchive — wyniki POC

Data: 2026-12-03. Status: funkcjonalny PASS w laboratorium, nie akceptacja produkcyjna.
Kod testowany: main 41002aa (implementacja 61a37aa).
Środowisko: Windows, PowerShell 7.6.10, .NET SDK 10.0.115, Docker Desktop, SQL Server 2022 Developer (dokładny build nie został zarejestrowany). Dane syntetyczne. Oba listenery HTTP w jednym procesie.

## Archiwizacja
Granica UTC: 2025-12-03 19:16:53.
| Stan | HOT | COLD | Razem |
|---|---:|---:|---:|
| Przed | 100000 | 0 | 100000 |
| Po | 24752 | 75248 | 100000 |

Przeniesiono 75248 rekordów (75,248%); drugi przebieg z identyczną granicą: 0. SQL: PASS: content, uniqueness, retention. ChatID=1 (2022-12-04 19:12:01) znajduje się w COLD. Tabele niepartycjonowane zgodnie z DDL. Redukcja liczby rekordów HOT nie jest pomiarem redukcji rozmiaru plików.

## Testy funkcjonalne
Przed archiwizacją: odpowiedź szczegółów ChatID=1 identyczna dla mock i fasady.
Po archiwizacji:
1. PASS: Vendor API cannot find archived chat (404).
2. PASS: Archived chat found.
3. PASS: Identical data before and after archive.
4. PASS: Archived chat found by search.
5. PASS: Original vendor endpoint preserved (/api/status, X-Backend=vendor).

Testy wykonane przez użytkownika w PowerShell. Testy równoczesnej archiwizacji i wyszukiwania nie zostały wykonane. Testy GUI potwierdzono po aktualizacji zależności (patrz poniżej).

## Pomiary HTTP po archiwizacji
30 sekwencyjnych wywołań na scenariusz, 3 rozgrzewkowe, razem 210 próbek pomiarowych. Czasy w ms; P95 metodą nearest rank. 
| Mode | Test | Samples | Avg | Min | Max | P95 |
|---|---|---:|---:|---:|---:|---:|
| vendor | Current chat | 30 | 10.60 | 7.21 | 19.17 | 18.16 |
| vendor | Customer search | 30 | 13.52 | 8.84 | 23.30 | 22.58 |
| vendor | Text search | 30 | 14.36 | 10.22 | 32.64 | 18.97 |
| facade | Current chat | 30 | 10.05 | 7.03 | 20.99 | 17.69 |
| facade | Customer search | 30 | 15.36 | 10.90 | 27.59 | 24.40 |
| facade | Text search | 30 | 20.93 | 10.30 | 80.43 | 53.76 |
| facade | Archived chat | 30 | 11.78 | 8.22 | 25.80 | 19.98 |

Ścieżki: /api/chats/1460, /api/chats/search?customer=2, /api/chats/search?q=Reklamacja, /api/chats/1 (tylko facade).
Fasada pozwala odczytać archiwalny czat średnio w 11,78 ms. Wyszukiwanie tekstowe: +45,75% średniego czasu względem mock; P95 53,76 ms. Implementacja używa CHARINDEX i TOP(100), nie Full-Text. Różny zakres danych i potencjalnie różna liczba wyników; mock ma dodatkowy przeskok HTTP. Nie jest to równoważny benchmark SQL ani dowód przewagi wydajnościowej. Brak surowych próbek i testów obciążeniowych; mała próba.

## Otwarte kwestie
- NU1902/NU1903: zamknięte w zakresie audytu laboratoryjnego; aktualizacja PKCS do 10.0.15 (2748989).
- Brak dostępu do realnego API; patrz [INTEGRATION-RISKS.md](INTEGRATION-RISKS.md).
- Wydajność SQL, bezpieczeństwo, odtwarzanie obu baz, obciążenie i konkurencyjność niezweryfikowane.
- Brak dowodu kompatybilności z produktem producenta.

Wniosek: wykazano wykonalność architektury HOT/COLD i selektywnego routingu dla przykładowego kontraktu HTTP. Dalsza optymalizacja po decyzji o kontynuacji.

## Walidacja końcowa — 2026-12-03
Kod aplikacji: 2748989. Użytkownik potwierdził dotnet restore i build bez ostrzeżeń oraz audyt dotnet list package --vulnerable --include-transitive bez wykrytych podatnych pakietów według nuget.org. Testy manualne GUI: 4/4 PASS (vendor: brak ChatID=1; facade: odczyt ChatID=1, odczyt ChatID=1460, wyszukiwanie Reklamacja). Wyniki GUI na podstawie potwierdzenia użytkownika, bez niezależnej rejestracji zrzutów. POC zakończony funkcjonalnie. Nie jest to certyfikacja bezpieczeństwa ani gotowości produkcyjnej.

## Zmiana retencji na 90 dni — 2026-12-03
Commit eef962f: UTC minus 90 dni, ścisły warunek CreatedAt < Cutoff, job codziennie 02:00 czasu hosta. Operator potwierdził działanie po aktualizacji. Nie przekazano dokładnych wyników liczbowych ani logu harmonogramu; weryfikacja godziny w strefie Europe/Warsaw i rzeczywistego przebiegu automatycznego pozostaje otwarta. Wyniki powyżej dotyczą pierwotnej retencji 12 miesięcy. Trzy zrzuty GUI przekazane w rozmowie potwierdzają zachowanie mock/facade i odczyt szczegółów; nie zapisano ich w repozytorium.
