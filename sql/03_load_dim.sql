-- Laduje stg.Terc do wymiaru jako SCD2. Bledne dane przerywaja calosc, wymiar zostaje bez zmian.
CREATE OR ALTER PROCEDURE dw.LoadDimJednostkaTerytorialna
    @RequestId int
AS
BEGIN
    SET NOCOUNT ON;
    SET XACT_ABORT ON;

    BEGIN TRY
        BEGIN TRANSACTION;

        DECLARE @StateDate date;
        SELECT @StateDate = StateDate
        FROM etl.DownloadRequest WITH (UPDLOCK, HOLDLOCK)
        WHERE RequestId = @RequestId AND CatalogName = 'TERC' AND Status = 'Downloaded';

        IF @StateDate IS NULL
            THROW 50001, N'Zlecenie nie istnieje albo nie ma statusu Downloaded.', 1;

        IF EXISTS (SELECT 1 FROM etl.DownloadRequest
                   WHERE CatalogName = 'TERC'
                     AND ((StateDate < @StateDate AND Status <> 'Loaded')
                       OR (StateDate > @StateDate AND Status = 'Loaded')))
            THROW 50002, N'Stany musza byc ladowane po kolei, od najstarszego.', 1;

        -- Dlugosc kodu wylapuje utracone zera wiodace.
        IF (SELECT COUNT(*) FROM stg.Terc WHERE ISNULL(POW, '') = '') <> 16
           OR EXISTS (SELECT 1 FROM stg.Terc WHERE LEN(CONCAT(WOJ, POW, GMI, RODZ)) NOT IN (2, 4, 7))
            THROW 50003, N'Plik jest pusty, nie ma 16 wojewodztw albo zawiera bledne kody.', 1;

        IF EXISTS (SELECT 1 FROM stg.Terc GROUP BY CONCAT(WOJ, POW, GMI, RODZ) HAVING COUNT(*) > 1)
            THROW 50004, N'Plik zawiera zduplikowane kody TERC.', 1;

        IF EXISTS (SELECT 1 FROM stg.Terc WHERE ISNULL(STAN_NA, '') <> CONVERT(varchar(10), @StateDate, 23))
            THROW 50005, N'STAN_NA w pliku rozni sie od daty zlecenia.', 1;

        SELECT CAST(CONCAT(t.WOJ, t.POW, t.GMI, t.RODZ) AS varchar(7)) AS TercCode,
               CAST(CASE WHEN ISNULL(t.POW, '') = '' THEN N'województwo'
                         WHEN ISNULL(t.GMI, '') = '' THEN N'powiat'
                         WHEN t.RODZ IN ('1', '2', '3') THEN N'gmina'
                         ELSE N'część gminy' END AS nvarchar(20)) AS Poziom,
               t.NAZWA     AS Nazwa,
               t.NAZWA_DOD AS Typ,
               w.NAZWA     AS WojewodztwoNazwa,
               p.NAZWA     AS PowiatNazwa
        INTO #Source
        FROM stg.Terc t
        LEFT JOIN stg.Terc w ON w.WOJ = t.WOJ AND ISNULL(w.POW, '') = ''
        LEFT JOIN stg.Terc p ON p.WOJ = t.WOJ AND p.POW = t.POW AND ISNULL(p.GMI, '') = '' AND p.POW <> '';

        IF EXISTS (SELECT 1 FROM #Source
                   WHERE WojewodztwoNazwa IS NULL OR (Poziom <> N'województwo' AND PowiatNazwa IS NULL))
            THROW 50006, N'Powiat bez wojewodztwa albo gmina bez powiatu.', 1;

        IF (SELECT COUNT(*) FROM #Source) <
           0.95 * (SELECT COUNT(*) FROM dw.DimJednostkaTerytorialna WHERE IsCurrent = 1)
            THROW 50007, N'Liczba jednostek spadla o ponad 5%. Plik wyglada na niepelny.', 1;

        -- Zamyka wersje zmienione i nieobecne w pliku. BIN2 wykrywa tez zmiane wielkosci liter, INTERSECT porownuje NULL.
        UPDATE d
        SET ValidTo = @StateDate, IsCurrent = 0
        FROM dw.DimJednostkaTerytorialna d
        WHERE d.IsCurrent = 1
          AND NOT EXISTS (
              SELECT 1 FROM #Source s
              WHERE s.TercCode = d.TercCode
                AND EXISTS (
                    SELECT s.Nazwa COLLATE Latin1_General_100_BIN2, s.Typ COLLATE Latin1_General_100_BIN2,
                           s.WojewodztwoNazwa COLLATE Latin1_General_100_BIN2, s.PowiatNazwa COLLATE Latin1_General_100_BIN2
                    INTERSECT
                    SELECT d.Nazwa COLLATE Latin1_General_100_BIN2, d.Typ COLLATE Latin1_General_100_BIN2,
                           d.WojewodztwoNazwa COLLATE Latin1_General_100_BIN2, d.PowiatNazwa COLLATE Latin1_General_100_BIN2));

        INSERT dw.DimJednostkaTerytorialna (TercCode, Poziom, Nazwa, Typ, WojewodztwoNazwa, PowiatNazwa, ValidFrom)
        SELECT s.TercCode, s.Poziom, s.Nazwa, s.Typ, s.WojewodztwoNazwa, s.PowiatNazwa, @StateDate
        FROM #Source s
        WHERE NOT EXISTS (SELECT 1 FROM dw.DimJednostkaTerytorialna d
                          WHERE d.TercCode = s.TercCode AND d.IsCurrent = 1);

        UPDATE etl.DownloadRequest
        SET Status = 'Loaded', LoadedAt = SYSDATETIME(), ErrorMessage = NULL
        WHERE RequestId = @RequestId;

        COMMIT;
    END TRY
    BEGIN CATCH
        IF @@TRANCOUNT > 0 ROLLBACK;
        THROW;
    END CATCH
END
GO
