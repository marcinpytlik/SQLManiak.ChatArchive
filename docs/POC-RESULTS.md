# ChatArchive — wyniki POC

Data: 2026-12-03. Status: potwierdziłem funkcjonalny PASS w laboratorium; nie deklaruję akceptacji produkcyjnej.
Testowałem kod: main 41002aa (implementacja 61a37aa).
Wykorzystałem środowisko: Windows, PowerShell 7.6.10, .NET SDK 10.0.115, Docker Desktop, SQL Server 2022 Developer (nie zarejestrowałem dokładnego builda). Wykorzystałem dane syntetyczne i oba listenery HTTP w jednym procesie.

## Archiwizacja
Granica UTC: 2025-12-03 19:16:53.
| Stan | HOT | COLD | Razem |
|---|---:|---:|---:|
| Przed | 100000 | 0 | 100000 |
| Po | 24752 | 75248 | 100000 |

Przeniosłem 75248 rekordów (75,248%); drugi przebieg z identyczną granicą: 0. SQL: PASS: content, uniqueness, retention. ChatID=1 (2022-12-04 19:12:01) znajduje się w COLD. Zgodnie z DDL nie partycjonowałem tabel. Nie utożsamiam redukcji liczby rekordów HOT z pomiarem redukcji rozmiaru plików.

## Testy funkcjonalne
Przed archiwizacją potwierdziłem identyczną odpowiedź szczegółów ChatID=1 dla mock i fasady.
Po archiwizacji:
1. PASS: Vendor API cannot find archived chat (404).
2. PASS: Archived chat found.
3. PASS: Identical data before and after archive.
4. PASS: Archived chat found by search.
5. PASS: Original vendor endpoint preserved (/api/status, X-Backend=vendor).

Testy wykonałem w PowerShell. Nie wykonałem testów równoczesnej archiwizacji i wyszukiwania. Po aktualizacji zależności potwierdziłem testy GUI (patrz poniżej).

## Pomiary HTTP po archiwizacji
Wykonałem 30 sekwencyjnych wywołań na scenariusz, 3 rozgrzewkowe, razem 210 próbek pomiarowych. Podaję czasy w ms; P95 obliczyłem metodą nearest rank. 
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
Za pomocą fasady odczytałem archiwalny czat średnio w 11,78 ms. Wyszukiwanie tekstowe: +45,75% średniego czasu względem mock; P95 53,76 ms. W implementacji używam CHARINDEX i TOP(100), a nie Full-Text. Różny zakres danych i potencjalnie różna liczba wyników; mock ma dodatkowy przeskok HTTP. Nie traktuję tego jako równoważnego benchmarku SQL ani dowodu przewagi wydajnościowej. Nie dysponuję surowymi próbkami ani testami obciążeniowymi; wykorzystałem małą próbę.

## Otwarte kwestie
- NU1902/NU1903: zamknąłem w zakresie audytu laboratoryjnego; zaktualizowałem PKCS do 10.0.15 (2748989).
- Nie mam dostępu do realnego API; patrz [INTEGRATION-RISKS.md](INTEGRATION-RISKS.md).
- Nie zweryfikowałem wydajności SQL, bezpieczeństwa, odtwarzania obu baz, obciążenia i konkurencyjności.
- Nie dysponuję dowodem kompatybilności z produktem producenta.

Wniosek: wykazałem wykonalność architektury HOT/COLD i selektywnego routingu dla przykładowego kontraktu HTTP. Dalszą optymalizację podejmę po decyzji o kontynuacji.

## Walidacja końcowa — 2026-12-03
Kod aplikacji: 2748989. Na podstawie wyników przekazanych przez operatora potwierdziłem dotnet restore i build bez ostrzeżeń oraz audyt dotnet list package --vulnerable --include-transitive bez wykrytych podatnych pakietów według nuget.org. Testy manualne GUI: 4/4 PASS (vendor: brak ChatID=1; facade: odczyt ChatID=1, odczyt ChatID=1460, wyszukiwanie Reklamacja). Wyniki GUI przyjąłem na podstawie potwierdzenia operatora, bez niezależnej rejestracji zrzutów na tym etapie. Zakończyłem POC funkcjonalnie. Nie deklaruję certyfikacji bezpieczeństwa ani gotowości produkcyjnej.

## Zmiana retencji na 90 dni — 2026-12-03
Commit eef962f: UTC minus 90 dni, ścisły warunek CreatedAt < Cutoff, job codziennie 02:00 czasu hosta. Otrzymałem od operatora potwierdzenie działania po aktualizacji. Nie otrzymałem dokładnych wyników liczbowych ani logu harmonogramu; muszę jeszcze zweryfikować godzinę w strefie Europe/Warsaw i rzeczywisty przebieg automatyczny. Powyżej przedstawiam wyniki pierwotnej retencji 12 miesięcy. Na podstawie trzech zrzutów GUI przekazanych w rozmowie potwierdzam zachowanie mock/facade i odczyt szczegółów; nie zapisałem ich w repozytorium.
