RESTORE DATABASE [PsBee-Stg]
FROM DISK = '/var/bak/psbee-dev-full-bk-20251018.bak'
WITH MOVE 'PsBee-Dev' TO '/var/opt/mssql/data/PsBee-Stg.mdf',
     MOVE 'PsBee-Dev_log' TO '/var/opt/mssql/data/PsBee-Stg_log.ldf',
     REPLACE, 
     RECOVERY;
GO
