# Testy procedury SCD2 w bazie TerytDW_Test (tworzonej i usuwanej przez ten skrypt).
param([string] $Server = 'localhost')
$ErrorActionPreference = 'Stop'
$db = 'TerytDW_Test'
$root = Split-Path $PSScriptRoot

function Invoke-Sql([string] $Database, [string[]] $Query) {
    & sqlcmd -S $Server -d $Database -E -C -b -I -f 65001 @Query
    if ($LASTEXITCODE -ne 0) { throw "sqlcmd zakonczyl sie bledem: $Query" }
}

function Import-Terc([string] $Year) {
    Invoke-Sql $db @('-Q', "SELECT TOP 0 * INTO test.Terc$Year FROM stg.Terc")
    $table = New-Object Data.DataTable
    $columns = 'WOJ', 'POW', 'GMI', 'RODZ', 'NAZWA', 'NAZWA_DOD', 'STAN_NA'
    $columns | ForEach-Object { [void] $table.Columns.Add($_) }
    Import-Csv "$PSScriptRoot\data\TERC_$Year-01-01.csv" -Delimiter ';' -Encoding UTF8 | ForEach-Object {
        $row = $_
        [void] $table.Rows.Add([object[]] ($columns | ForEach-Object { $row.$_ }))
    }
    $bulk = New-Object Data.SqlClient.SqlBulkCopy "Server=$Server;Database=$db;Integrated Security=SSPI"
    try {
        $bulk.DestinationTableName = "test.Terc$Year"
        $bulk.WriteToServer($table)
    }
    finally { $bulk.Close() }
    Write-Host "test.Terc${Year}: $($table.Rows.Count) wierszy"
}

$drop = "IF DB_ID('$db') IS NOT NULL BEGIN ALTER DATABASE $db SET SINGLE_USER WITH ROLLBACK IMMEDIATE; DROP DATABASE $db; END"
try {
    Invoke-Sql master @('-Q', "$drop; CREATE DATABASE $db COLLATE Polish_100_CI_AS")
    Invoke-Sql $db @('-i', "$root\sql\02_tables.sql")
    Invoke-Sql $db @('-i', "$root\sql\03_load_dim.sql")
    Invoke-Sql $db @('-Q', 'CREATE SCHEMA test')
    Import-Terc 2025
    Import-Terc 2026
    Invoke-Sql $db @('-i', "$PSScriptRoot\scd2.sql")
    Write-Host 'OK: testy SQL przeszly.'
}
finally {
    [Data.SqlClient.SqlConnection]::ClearAllPools()
    & sqlcmd -S $Server -d master -E -C -b -Q $drop
}
