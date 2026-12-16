INSERT INTO etl.DownloadRequest (CatalogName, StateDate)
SELECT v.CatalogName, v.StateDate
FROM (VALUES ('TERC', CAST('2025-01-01' AS date)), ('TERC', CAST('2026-01-01' AS date))) AS v (CatalogName, StateDate)
WHERE NOT EXISTS (SELECT 1 FROM etl.DownloadRequest r
                  WHERE r.CatalogName = v.CatalogName AND r.StateDate = v.StateDate);
