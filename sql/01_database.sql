-- Uruchom na master: sqlcmd -S localhost -E -C -b -I -f 65001 -i sql\01_database.sql
IF DB_ID('TerytDW') IS NULL
    CREATE DATABASE TerytDW COLLATE Polish_100_CI_AS;
