/* =============================================================================
   COCHERA LOS ÁNGELES - 03. PLAN DE BACKUPS Y RECUPERACIÓN ANTE FALLOS
   -----------------------------------------------------------------------------
   Política (ver informe, sección 5.9):
     | Tipo         | Frecuencia                          | Retención |
     |--------------|-------------------------------------|-----------|
     | COMPLETO     | Diario, 03:00 (menor movimiento)    | 14 días   |
     | DIFERENCIAL  | Diario, 14:15 (tras el Cierre 2 PM) | 7 días    |
     | LOG          | Cada 30 minutos                     | 7 días    |
     RPO (pérdida máxima de datos): 30 minutos.
     RTO (tiempo máximo para volver a operar): 1 hora.
     Copia externa: el .bak completo se copia cada día a un disco externo o a
     la nube (regla 3-2-1: 3 copias, 2 medios, 1 fuera del local).
   Requisito: la base debe estar en modelo de recuperación FULL (lo deja así
   el script 01).
   ============================================================================= */
USE master;
GO

/* ---------------------------------------------------------------------------
   1. Carpeta de respaldos: la predeterminada de la instancia
   --------------------------------------------------------------------------- */
DECLARE @ruta NVARCHAR(260) = CAST(SERVERPROPERTY('InstanceDefaultBackupPath') AS NVARCHAR(260));
IF RIGHT(@ruta, 1) <> '\' SET @ruta += '\';
PRINT 'Carpeta de backups: ' + @ruta;

DECLARE @sello NVARCHAR(20) = FORMAT(SYSDATETIME(), 'yyyyMMdd_HHmmss');
DECLARE @archivo NVARCHAR(400);

/* ---------------------------------------------------------------------------
   2. Backup COMPLETO (con CHECKSUM para detectar páginas dañadas)
   --------------------------------------------------------------------------- */
SET @archivo = @ruta + N'CocheraLosAngeles_FULL_' + @sello + N'.bak';
BACKUP DATABASE CocheraLosAngeles
    TO DISK = @archivo
    WITH INIT, CHECKSUM, COMPRESSION, STATS = 25,
         NAME = N'CocheraLosAngeles - Completo',
         DESCRIPTION = N'Backup completo diario';
RESTORE VERIFYONLY FROM DISK = @archivo WITH CHECKSUM;

/* ---------------------------------------------------------------------------
   3. Backup DIFERENCIAL (solo lo que cambió desde el último completo)
   --------------------------------------------------------------------------- */
SET @archivo = @ruta + N'CocheraLosAngeles_DIFF_' + @sello + N'.bak';
BACKUP DATABASE CocheraLosAngeles
    TO DISK = @archivo
    WITH DIFFERENTIAL, INIT, CHECKSUM, COMPRESSION,
         NAME = N'CocheraLosAngeles - Diferencial';

/* ---------------------------------------------------------------------------
   4. Backup del REGISTRO DE TRANSACCIONES (permite volver a un minuto exacto)
   --------------------------------------------------------------------------- */
SET @archivo = @ruta + N'CocheraLosAngeles_LOG_' + @sello + N'.trn';
BACKUP LOG CocheraLosAngeles
    TO DISK = @archivo
    WITH INIT, CHECKSUM, COMPRESSION,
         NAME = N'CocheraLosAngeles - Log';
GO

/* ---------------------------------------------------------------------------
   5. Historial de backups (msdb)
   --------------------------------------------------------------------------- */
SELECT TOP (10)
    b.backup_start_date              AS inicio,
    CASE b.type WHEN 'D' THEN 'COMPLETO' WHEN 'I' THEN 'DIFERENCIAL' WHEN 'L' THEN 'LOG' END AS tipo,
    CAST(b.compressed_backup_size / 1024.0 / 1024 AS DECIMAL(10,2)) AS mb,
    m.physical_device_name           AS archivo
FROM msdb.dbo.backupset b
JOIN msdb.dbo.backupmediafamily m ON m.media_set_id = b.media_set_id
WHERE b.database_name = 'CocheraLosAngeles'
ORDER BY b.backup_start_date DESC;
GO

/* ---------------------------------------------------------------------------
   6. RECUPERACIÓN ANTE FALLOS (simulacro)
   Se restaura la cadena COMPLETO -> DIFERENCIAL -> LOG en una base de prueba
   (CocheraLosAngeles_Restaurada) para no tocar la base en uso.
   En un desastre real se restaura sobre CocheraLosAngeles con REPLACE.
   --------------------------------------------------------------------------- */
DECLARE @full NVARCHAR(400), @diff NVARCHAR(400), @log NVARCHAR(400);
SELECT TOP (1) @full = m.physical_device_name FROM msdb.dbo.backupset b
    JOIN msdb.dbo.backupmediafamily m ON m.media_set_id = b.media_set_id
    WHERE b.database_name = 'CocheraLosAngeles' AND b.type = 'D' ORDER BY b.backup_finish_date DESC;
SELECT TOP (1) @diff = m.physical_device_name FROM msdb.dbo.backupset b
    JOIN msdb.dbo.backupmediafamily m ON m.media_set_id = b.media_set_id
    WHERE b.database_name = 'CocheraLosAngeles' AND b.type = 'I' ORDER BY b.backup_finish_date DESC;
SELECT TOP (1) @log = m.physical_device_name FROM msdb.dbo.backupset b
    JOIN msdb.dbo.backupmediafamily m ON m.media_set_id = b.media_set_id
    WHERE b.database_name = 'CocheraLosAngeles' AND b.type = 'L' ORDER BY b.backup_finish_date DESC;

-- Rutas de los archivos de datos de la copia (misma carpeta que la base original)
DECLARE @dir_datos NVARCHAR(260) = CAST(SERVERPROPERTY('InstanceDefaultDataPath') AS NVARCHAR(260));
IF RIGHT(@dir_datos, 1) <> '\' SET @dir_datos += '\';
DECLARE @mdf NVARCHAR(400) = @dir_datos + N'CocheraLosAngeles_Restaurada.mdf';
DECLARE @ldf NVARCHAR(400) = @dir_datos + N'CocheraLosAngeles_Restaurada_log.ldf';
DECLARE @logico_datos SYSNAME = (SELECT name FROM CocheraLosAngeles.sys.database_files WHERE type = 0);
DECLARE @logico_log   SYSNAME = (SELECT name FROM CocheraLosAngeles.sys.database_files WHERE type = 1);

IF DB_ID(N'CocheraLosAngeles_Restaurada') IS NOT NULL
BEGIN
    ALTER DATABASE CocheraLosAngeles_Restaurada SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE CocheraLosAngeles_Restaurada;
END

-- 6.1 Completo, sin recuperar todavía (NORECOVERY: espera más backups)
RESTORE DATABASE CocheraLosAngeles_Restaurada FROM DISK = @full
    WITH MOVE @logico_datos TO @mdf, MOVE @logico_log TO @ldf, NORECOVERY, CHECKSUM, STATS = 25;
-- 6.2 Diferencial
RESTORE DATABASE CocheraLosAngeles_Restaurada FROM DISK = @diff WITH NORECOVERY, CHECKSUM;
-- 6.3 Log y puesta en línea (RECOVERY). Para volver a una hora exacta:
--     RESTORE LOG ... WITH STOPAT = '2026-11-26 13:45:00', RECOVERY;
RESTORE LOG CocheraLosAngeles_Restaurada FROM DISK = @log WITH RECOVERY, CHECKSUM;
GO

-- 6.4 Comprobación: la copia tiene los mismos datos que la original
SELECT 'Original' AS base, (SELECT COUNT(*) FROM CocheraLosAngeles.dbo.TICKET) AS tickets,
       (SELECT COUNT(*) FROM CocheraLosAngeles.dbo.PAGO) AS pagos,
       (SELECT SUM(monto_total) FROM CocheraLosAngeles.dbo.PAGO) AS recaudado
UNION ALL
SELECT 'Restaurada', (SELECT COUNT(*) FROM CocheraLosAngeles_Restaurada.dbo.TICKET),
       (SELECT COUNT(*) FROM CocheraLosAngeles_Restaurada.dbo.PAGO),
       (SELECT SUM(monto_total) FROM CocheraLosAngeles_Restaurada.dbo.PAGO);
DBCC CHECKDB (CocheraLosAngeles_Restaurada) WITH NO_INFOMSGS;
GO

-- 6.5 Al terminar el simulacro se puede borrar la copia:
-- ALTER DATABASE CocheraLosAngeles_Restaurada SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
-- DROP DATABASE CocheraLosAngeles_Restaurada;

/* ---------------------------------------------------------------------------
   7. AUTOMATIZACIÓN con el Agente SQL Server (SQL Server Agent)
   Descomentar para crear los tres trabajos programados. Requiere que el
   servicio "SQL Server Agent" esté iniciado (no existe en la edición Express;
   ahí se usa el Programador de tareas de Windows con sqlcmd).
   ---------------------------------------------------------------------------
USE msdb;
GO
EXEC dbo.sp_add_job        @job_name = N'Cochera - Backup completo diario';
EXEC dbo.sp_add_jobstep    @job_name = N'Cochera - Backup completo diario', @step_name = N'FULL',
     @subsystem = N'TSQL', @database_name = N'master',
     @command = N'DECLARE @f NVARCHAR(400) = CAST(SERVERPROPERTY(''InstanceDefaultBackupPath'') AS NVARCHAR(260))
                 + N''\CocheraLosAngeles_FULL_'' + FORMAT(SYSDATETIME(), ''yyyyMMdd'') + N''.bak'';
                 BACKUP DATABASE CocheraLosAngeles TO DISK = @f WITH INIT, CHECKSUM, COMPRESSION;';
EXEC dbo.sp_add_schedule   @schedule_name = N'Diario 03:00', @freq_type = 4, @freq_interval = 1, @active_start_time = 030000;
EXEC dbo.sp_attach_schedule @job_name = N'Cochera - Backup completo diario', @schedule_name = N'Diario 03:00';
EXEC dbo.sp_add_jobserver  @job_name = N'Cochera - Backup completo diario';

EXEC dbo.sp_add_job        @job_name = N'Cochera - Backup diferencial';
EXEC dbo.sp_add_jobstep    @job_name = N'Cochera - Backup diferencial', @step_name = N'DIFF',
     @subsystem = N'TSQL', @database_name = N'master',
     @command = N'DECLARE @f NVARCHAR(400) = CAST(SERVERPROPERTY(''InstanceDefaultBackupPath'') AS NVARCHAR(260))
                 + N''\CocheraLosAngeles_DIFF_'' + FORMAT(SYSDATETIME(), ''yyyyMMdd'') + N''.bak'';
                 BACKUP DATABASE CocheraLosAngeles TO DISK = @f WITH DIFFERENTIAL, INIT, CHECKSUM, COMPRESSION;';
EXEC dbo.sp_add_schedule   @schedule_name = N'Diario 14:15', @freq_type = 4, @freq_interval = 1, @active_start_time = 141500;
EXEC dbo.sp_attach_schedule @job_name = N'Cochera - Backup diferencial', @schedule_name = N'Diario 14:15';
EXEC dbo.sp_add_jobserver  @job_name = N'Cochera - Backup diferencial';

EXEC dbo.sp_add_job        @job_name = N'Cochera - Backup de log';
EXEC dbo.sp_add_jobstep    @job_name = N'Cochera - Backup de log', @step_name = N'LOG',
     @subsystem = N'TSQL', @database_name = N'master',
     @command = N'DECLARE @f NVARCHAR(400) = CAST(SERVERPROPERTY(''InstanceDefaultBackupPath'') AS NVARCHAR(260))
                 + N''\CocheraLosAngeles_LOG_'' + FORMAT(SYSDATETIME(), ''yyyyMMdd_HHmm'') + N''.trn'';
                 BACKUP LOG CocheraLosAngeles TO DISK = @f WITH INIT, CHECKSUM, COMPRESSION;';
EXEC dbo.sp_add_schedule   @schedule_name = N'Cada 30 minutos', @freq_type = 4, @freq_interval = 1,
     @freq_subday_type = 4, @freq_subday_interval = 30;
EXEC dbo.sp_attach_schedule @job_name = N'Cochera - Backup de log', @schedule_name = N'Cada 30 minutos';
EXEC dbo.sp_add_jobserver  @job_name = N'Cochera - Backup de log';
GO
*/
