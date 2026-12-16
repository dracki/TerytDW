CREATE SCHEMA etl;
GO
CREATE SCHEMA stg;
GO
CREATE SCHEMA dw;
GO
CREATE TABLE etl.DownloadRequest
(
    RequestId    int IDENTITY(1,1) NOT NULL CONSTRAINT PK_DownloadRequest PRIMARY KEY,
    CatalogName  varchar(20)    NOT NULL,
    StateDate    date           NOT NULL,
    Status       varchar(20)    NOT NULL CONSTRAINT DF_DownloadRequest_Status DEFAULT 'Pending'
        CONSTRAINT CK_DownloadRequest_Status CHECK (Status IN ('Pending', 'Downloaded', 'Loaded', 'Error')),
    FilePath     nvarchar(260)  NULL,
    ErrorMessage nvarchar(1000) NULL,
    DownloadedAt datetime2(0)   NULL,
    LoadedAt     datetime2(0)   NULL,
    CONSTRAINT UQ_DownloadRequest UNIQUE (CatalogName, StateDate)
);

-- Kolumny jak w pliku CSV z GUS. Kody sa tekstem, bo maja zera wiodace.
-- nvarchar, bo Flat File Source czyta UTF-8 jako DT_WSTR i nie laduje varchar bez konwersji.
CREATE TABLE stg.Terc
(
    WOJ       nvarchar(2)   NULL,
    POW       nvarchar(2)   NULL,
    GMI       nvarchar(2)   NULL,
    RODZ      nvarchar(1)   NULL,
    NAZWA     nvarchar(100) NULL,
    NAZWA_DOD nvarchar(50)  NULL,
    STAN_NA   nvarchar(10)  NULL
);

CREATE TABLE dw.DimJednostkaTerytorialna
(
    JednostkaKey      int IDENTITY(1,1) NOT NULL CONSTRAINT PK_DimJednostkaTerytorialna PRIMARY KEY,
    TercCode          varchar(7)    NOT NULL,
    Poziom            nvarchar(20)  NOT NULL,
    Nazwa             nvarchar(100) NOT NULL,
    Typ               nvarchar(50)  NOT NULL,
    WojewodztwoNazwa  nvarchar(100) NOT NULL,
    PowiatNazwa       nvarchar(100) NULL,
    ValidFrom         date          NOT NULL,
    ValidTo           date          NOT NULL CONSTRAINT DF_DimJednostka_ValidTo DEFAULT '9999-12-31',
    IsCurrent         bit           NOT NULL CONSTRAINT DF_DimJednostka_IsCurrent DEFAULT 1,
    CONSTRAINT UQ_DimJednostka_Version UNIQUE (TercCode, ValidFrom),
    CONSTRAINT CK_DimJednostka_Dates CHECK (ValidTo > ValidFrom)
);

CREATE UNIQUE INDEX UX_DimJednostka_Current
    ON dw.DimJednostkaTerytorialna (TercCode) WHERE IsCurrent = 1;
GO
