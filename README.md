# TERYT DW

Proces ETL w SSIS: pobiera rejestr jednostek terytorialnych Polski (TERYT/TERC) z API GUS i ładuje go do hurtowni w SQL Server z pełną historią zmian (SCD2).

**Technologie:** SSIS, SQL Server 2025, T-SQL, C#, SOAP z WS-Security, PowerShell.

```mermaid
flowchart LR
    R[(etl.DownloadRequest)] --> S[Script Component C#]
    A[API TERYT ws1] --> S
    S --> F[Plik CSV]
    F --> T[(stg.Terc)]
    T --> P[Kontrola jakości i SCD2]
    P --> D[(dw.DimJednostkaTerytorialna)]
```

## Przykład: co daje SCD2
1 stycznia 2026 gmina Nowe Miasto Lubawskie zmieniła nazwę na Bratian. Hurtownia pamięta obie nazwy:

```sql
SELECT TercCode, Nazwa, ValidFrom, ValidTo, IsCurrent
FROM dw.DimJednostkaTerytorialna
WHERE TercCode = '2812052'
ORDER BY ValidFrom;
```

| TercCode | Nazwa | ValidFrom | ValidTo | IsCurrent |
|---|---|---|---|---|
| 2812052 | Nowe Miasto Lubawskie | 2025-01-01 | 2026-01-01 | 0 |
| 2812052 | Bratian | 2026-01-01 | 9999-12-31 | 1 |

Tego samego dnia sześć gmin wiejskich stało się miejsko-wiejskimi. `ValidTo` nie należy do okresu ważności wersji.

## Decyzje projektowe
- **Najpierw plik, potem staging.** Ładowanie można powtórzyć bez ponownego pobierania z API.
- **SCD2 w T-SQL, a nie w kreatorze SSIS.** Operacje na zbiorach zamiast aktualizacji wiersz po wierszu, a logikę można testować bez pakietu.
- **Niepełny plik nie psuje historii.** Procedura sprawdza m.in. 16 województw, duplikaty, datę stanu, hierarchię i spadek liczby jednostek o ponad 5%. Błąd wycofuje całość.
- **Stany ładowane po kolei.** Nowszy stan czeka, aż załaduje się starszy.
- **Hasło poza kodem.** To parametr projektu *Sensitive*, a `DontSaveSensitive` nie zapisuje go w plikach. Klient usuwa je także z komunikatów błędów.

## Uruchomienie
Wymagania: SQL Server 2025 z Integration Services, Visual Studio 2022 z rozszerzeniem *SQL Server Integration Services Projects*, `sqlcmd`.

1. Utwórz bazę skryptami z `sql/`, w kolejności numerów. Dokładne polecenia są w [ssis/BUDOWA.md](ssis/BUDOWA.md).
2. Otwórz projekt z katalogu `ssis/` i uzupełnij parametry.
3. Uruchom `TerytDW.dtsx`. Oczekiwany wynik: 4367 wierszy w wymiarze, w tym 4360 bieżących.

Konto do **publicznego środowiska testowego** GUS: `TestPubliczny` / `1234abcd`. Dostęp produkcyjny nadaje GUS po zgłoszeniu na teryt_ws1@stat.gov.pl.

Samo połączenie z API można sprawdzić bez SSIS:

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\Test-Teryt.ps1 -User TestPubliczny -Password 1234abcd
```

## Testy
Nie wymagają dostępu do API. Testy SQL tworzą i usuwają bazę `TerytDW_Test` na `localhost`.

```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\run-sql-tests.ps1
```
```powershell
powershell -NoProfile -ExecutionPolicy Bypass -File .\tests\test-client.ps1
```

## Wdrożenie do SSISDB
1. W SSMS utwórz katalog: **Integration Services Catalogs → Create Catalog**.
2. W Visual Studio: prawy przycisk na projekcie → **Deploy**, folder `TERYT`.
3. W folderze utwórz środowisko `Test` ze zmiennymi o nazwach parametrów projektu. `TerytPassword` oznacz jako **Sensitive**: SSISDB przechowa je zaszyfrowane.
4. **Configure** na projekcie → **References**: dodaj środowisko, a w **Parameters** powiąż parametry ze zmiennymi.
5. Utwórz zadanie SQL Server Agent z krokiem **SQL Server Integration Services Package** i wybranym środowiskiem. Konto usługi Agent potrzebuje dostępu do bazy `TerytDW` i prawa zapisu w `DownloadFolder`.

## Źródło danych
Główny Urząd Statystyczny, rejestr TERYT, katalog TERC (stan na 2025-01-01 i 2026-01-01).
