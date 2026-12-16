SET NOCOUNT ON;
IF DB_NAME() <> N'TerytDW_Test' THROW 60000, N'Testy wolno uruchamiac tylko w TerytDW_Test.', 1;
GO
CREATE PROCEDURE test.AssertEqual @Name nvarchar(200), @Expected int, @Actual int AS
BEGIN
    DECLARE @m nvarchar(400) = CONCAT(@Name, N': oczekiwano ', @Expected, N', jest ', @Actual);
    IF @Actual IS NULL OR @Actual <> @Expected THROW 60001, @m, 1;
    PRINT CONCAT(N'  ok  ', @Name);
END
GO
CREATE PROCEDURE test.Reset AS
BEGIN
    DELETE dw.DimJednostkaTerytorialna;
    DELETE etl.DownloadRequest;
    TRUNCATE TABLE stg.Terc;
END
GO
-- Laduje do stagingu plik z danego roku z podmieniona data stanu i zaklada pobrane zlecenie.
CREATE PROCEDURE test.Stage @Year int, @Date date AS
BEGIN
    TRUNCATE TABLE stg.Terc;
    IF @Year = 2025 INSERT stg.Terc SELECT * FROM test.Terc2025;
    ELSE            INSERT stg.Terc SELECT * FROM test.Terc2026;
    UPDATE stg.Terc SET STAN_NA = CONVERT(varchar(10), @Date, 23);
    INSERT etl.DownloadRequest (CatalogName, StateDate, Status) VALUES ('TERC', @Date, 'Downloaded');
END
GO
CREATE PROCEDURE test.LoadState @Date date AS
BEGIN
    DECLARE @id int = (SELECT RequestId FROM etl.DownloadRequest WHERE CatalogName = 'TERC' AND StateDate = @Date);
    EXEC dw.LoadDimJednostkaTerytorialna @RequestId = @id;
END
GO
CREATE PROCEDURE test.ExpectError @Name nvarchar(200), @Date date, @Number int AS
BEGIN
    DECLARE @before int = (SELECT CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dw.DimJednostkaTerytorialna),
            @status varchar(20) = (SELECT Status FROM etl.DownloadRequest WHERE StateDate = @Date),
            @actual int = 0;
    BEGIN TRY EXEC test.LoadState @Date; END TRY
    BEGIN CATCH SET @actual = ERROR_NUMBER(); END CATCH
    DECLARE @tran int = @@TRANCOUNT,
            @after int = (SELECT CHECKSUM_AGG(BINARY_CHECKSUM(*)) FROM dw.DimJednostkaTerytorialna),
            @unchanged int = (SELECT COUNT(*) FROM etl.DownloadRequest WHERE StateDate = @Date AND Status = @status);
    DECLARE @n1 nvarchar(200) = CONCAT(@Name, N' - numer bledu'), @n2 nvarchar(200) = CONCAT(@Name, N' - wymiar bez zmian'),
            @n3 nvarchar(200) = CONCAT(@Name, N' - status bez zmian'), @n4 nvarchar(200) = CONCAT(@Name, N' - transakcja zamknieta');
    EXEC test.AssertEqual @n1, @Number, @actual;
    EXEC test.AssertEqual @n2, @before, @after;
    EXEC test.AssertEqual @n3, 1, @unchanged;
    EXEC test.AssertEqual @n4, 0, @tran;
END
GO
PRINT N'Prawdziwe stany 2025 i 2026';
DECLARE @n int;
EXEC test.Reset;
EXEC test.Stage 2025, '2025-01-01'; EXEC test.LoadState '2025-01-01';
SELECT @n = COUNT(*) FROM dw.DimJednostkaTerytorialna; EXEC test.AssertEqual N'2025: wiersze', 4348, @n;
SELECT @n = COUNT(*) FROM dw.DimJednostkaTerytorialna WHERE IsCurrent = 1 AND ValidTo = '9999-12-31' AND ValidFrom = '2025-01-01'; EXEC test.AssertEqual N'2025: biezace', 4348, @n;
SELECT @n = COUNT(*) FROM dw.DimJednostkaTerytorialna WHERE Poziom = N'województwo'; EXEC test.AssertEqual N'2025: wojewodztwa', 16, @n;
SELECT @n = COUNT(*) FROM dw.DimJednostkaTerytorialna WHERE Poziom = N'powiat'; EXEC test.AssertEqual N'2025: powiaty', 380, @n;
SELECT @n = COUNT(*) FROM dw.DimJednostkaTerytorialna WHERE Poziom = N'gmina'; EXEC test.AssertEqual N'2025: gminy', 2479, @n;
SELECT @n = COUNT(*) FROM dw.DimJednostkaTerytorialna WHERE Poziom = N'część gminy'; EXEC test.AssertEqual N'2025: czesci gmin', 1473, @n;

EXEC test.Stage 2026, '2026-01-01'; EXEC test.LoadState '2026-01-01';
SELECT @n = COUNT(*) FROM dw.DimJednostkaTerytorialna; EXEC test.AssertEqual N'2026: wiersze', 4367, @n;
SELECT @n = COUNT(*) FROM dw.DimJednostkaTerytorialna WHERE IsCurrent = 1; EXEC test.AssertEqual N'2026: biezace', 4360, @n;
SELECT @n = COUNT(*) FROM dw.DimJednostkaTerytorialna WHERE IsCurrent = 0 AND ValidTo = '2026-01-01'; EXEC test.AssertEqual N'2026: zamkniete', 7, @n;
SELECT @n = COUNT(*) FROM dw.DimJednostkaTerytorialna WHERE TercCode = '2812052'
    AND ((Nazwa = N'Nowe Miasto Lubawskie' AND IsCurrent = 0) OR (Nazwa = N'Bratian' AND IsCurrent = 1 AND ValidFrom = '2026-01-01'));
EXEC test.AssertEqual N'2812052: zmiana nazwy na Bratian', 2, @n;
SELECT @n = COUNT(*) FROM dw.DimJednostkaTerytorialna WHERE TercCode = '0601052' AND IsCurrent = 0; EXEC test.AssertEqual N'0601052: zamkniety', 1, @n;
SELECT @n = COUNT(*) FROM dw.DimJednostkaTerytorialna WHERE TercCode IN ('0601053', '0601054', '0601055') AND IsCurrent = 1 AND ValidFrom = '2026-01-01'; EXEC test.AssertEqual N'Janow Podlaski: nowe kody', 3, @n;
SELECT @n = COUNT(*) FROM etl.DownloadRequest WHERE Status = 'Loaded' AND LoadedAt IS NOT NULL; EXEC test.AssertEqual N'Zlecenia Loaded', 2, @n;
EXEC test.ExpectError N'Drugi raz to samo zlecenie', '2026-01-01', 50001;
GO
PRINT N'Brak zmian poza STAN_NA';
DECLARE @n int;
EXEC test.Reset;
EXEC test.Stage 2025, '2025-01-01'; EXEC test.LoadState '2025-01-01';
EXEC test.Stage 2025, '2026-01-01'; EXEC test.LoadState '2026-01-01';
SELECT @n = COUNT(*) FROM dw.DimJednostkaTerytorialna; EXEC test.AssertEqual N'Bez nowych wersji', 4348, @n;
GO
PRINT N'Zmiana samej wielkosci liter w nazwie powiatu';
DECLARE @n int, @expected int;
EXEC test.Reset;
EXEC test.Stage 2025, '2025-01-01'; EXEC test.LoadState '2025-01-01';
EXEC test.Stage 2025, '2026-01-01';
UPDATE stg.Terc SET NAZWA = N'Bolesławiecki' WHERE WOJ = '02' AND POW = '01' AND GMI = '';
EXEC test.LoadState '2026-01-01';
SELECT @expected = 4348 + COUNT(*) FROM test.Terc2025 WHERE WOJ = '02' AND POW = '01';
SELECT @n = COUNT(*) FROM dw.DimJednostkaTerytorialna; EXEC test.AssertEqual N'Nowe wersje powiatu i jego jednostek', @expected, @n;
SELECT @n = COUNT(*) FROM dw.DimJednostkaTerytorialna WHERE IsCurrent = 1; EXEC test.AssertEqual N'Liczba biezacych bez zmian', 4348, @n;
GO
PRINT N'Kod znika i wraca';
DECLARE @n int;
EXEC test.Reset;
EXEC test.Stage 2025, '2025-01-01'; EXEC test.LoadState '2025-01-01';
EXEC test.Stage 2025, '2026-01-01'; DELETE stg.Terc WHERE CONCAT(WOJ, POW, GMI, RODZ) = '0601052'; EXEC test.LoadState '2026-01-01';
EXEC test.Stage 2025, '2027-01-01'; EXEC test.LoadState '2027-01-01';
SELECT @n = COUNT(*) FROM dw.DimJednostkaTerytorialna WHERE TercCode = '0601052'
    AND ((ValidFrom = '2025-01-01' AND ValidTo = '2026-01-01' AND IsCurrent = 0) OR (ValidFrom = '2027-01-01' AND IsCurrent = 1));
EXEC test.AssertEqual N'Dwie wersje z przerwa', 2, @n;
SELECT @n = COUNT(*) FROM dw.DimJednostkaTerytorialna; EXEC test.AssertEqual N'Reszta bez zmian', 4349, @n;
GO
PRINT N'Zepsute pliki';
EXEC test.Reset;
EXEC test.Stage 2025, '2025-01-01'; EXEC test.LoadState '2025-01-01';

EXEC test.Stage 2026, '2026-01-01'; DELETE stg.Terc;
EXEC test.ExpectError N'Pusty plik', '2026-01-01', 50003;
DELETE etl.DownloadRequest WHERE StateDate = '2026-01-01';

EXEC test.Stage 2026, '2026-01-01'; DELETE stg.Terc WHERE WOJ = '32';
EXEC test.ExpectError N'Brak wojewodztwa', '2026-01-01', 50003;
DELETE etl.DownloadRequest WHERE StateDate = '2026-01-01';

EXEC test.Stage 2026, '2026-01-01'; UPDATE stg.Terc SET WOJ = '2' WHERE WOJ = '02';
EXEC test.ExpectError N'Utracone zero wiodace', '2026-01-01', 50003;
DELETE etl.DownloadRequest WHERE StateDate = '2026-01-01';

EXEC test.Stage 2026, '2026-01-01'; INSERT stg.Terc SELECT * FROM stg.Terc WHERE WOJ = '02' AND POW = '01' AND GMI = '01';
EXEC test.ExpectError N'Duplikat', '2026-01-01', 50004;
DELETE etl.DownloadRequest WHERE StateDate = '2026-01-01';

EXEC test.Stage 2026, '2026-01-01'; UPDATE stg.Terc SET STAN_NA = '2025-12-31' WHERE WOJ = '02' AND POW = '01' AND GMI = '01';
EXEC test.ExpectError N'Inna data stanu', '2026-01-01', 50005;
DELETE etl.DownloadRequest WHERE StateDate = '2026-01-01';

EXEC test.Stage 2026, '2026-01-01'; DELETE stg.Terc WHERE WOJ = '02' AND POW = '01' AND GMI = '';
EXEC test.ExpectError N'Gmina bez powiatu', '2026-01-01', 50006;
DELETE etl.DownloadRequest WHERE StateDate = '2026-01-01';

EXEC test.Stage 2026, '2026-01-01'; DELETE stg.Terc WHERE RODZ = '5';
EXEC test.ExpectError N'Niepelny plik', '2026-01-01', 50007;
DELETE etl.DownloadRequest WHERE StateDate = '2026-01-01';

EXEC test.Stage 2025, '2024-01-01';
EXEC test.ExpectError N'Data starsza niz zaladowana', '2024-01-01', 50002;
UPDATE etl.DownloadRequest SET StateDate = '2025-07-01', Status = 'Error' WHERE StateDate = '2024-01-01';
EXEC test.Stage 2026, '2026-01-01';
EXEC test.ExpectError N'Starsze zlecenie niezaladowane', '2026-01-01', 50002;
GO
