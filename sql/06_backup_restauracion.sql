/* =====================================================================
   COCHERA LOS ÁNGELES — Proyecto Final de Base de Datos (UPN 2026-2)
   Script 06: PLAN DE BACKUPS Y RECUPERACIÓN ANTE FALLOS (sección 5.9 del informe)

   Requisito: 01, 02 y 03 (o 04) ya ejecutados.

   Política
   ┌──────────┬──────────────────────────────┬────────────────────────────────────────┐
   │ Tipo     │ Frecuencia                   │ Para qué                               │
   ├──────────┼──────────────────────────────┼────────────────────────────────────────┤
   │ FULL     │ Diario 03:00                 │ Copia completa (base del restore)      │
   │ DIFF     │ Diario 14:15 (tras el cierre)│ Cambios desde el último FULL           │
   │ LOG      │ Cada 30 min, 06:00 a 23:30   │ Recuperar hasta un minuto exacto       │
   └──────────┴──────────────────────────────┴────────────────────────────────────────┘
   RPO (pérdida máxima de datos): 30 minutos.   RTO (tiempo para volver a operar): 1 hora.
   Retención: 14 días en el disco del servidor + copia semanal en un disco externo o la nube.

   SQL Server EXPRESS no tiene el Agente SQL: los backups se programan con el
   Programador de tareas de Windows, que ejecuta sql/backup_programado.bat
   (instrucciones en sql/LEEME_SQL.md). Express tampoco permite COMPRESSION.

   Este script: (1) crea el procedimiento de backup, (2) hace un FULL, un DIFF y un LOG,
   (3) los verifica, (4) hace un SIMULACRO de restauración en otra base y la compara,
   (5) muestra el historial. No modifica CocheraLosAngelesBD.
   ===================================================================== */

USE CocheraLosAngelesBD;
GO
SET NOCOUNT ON;
GO

/* El modelo de recuperación FULL es obligatorio para los backups de LOG. */
IF (SELECT recovery_model_desc FROM sys.databases WHERE name = 'CocheraLosAngelesBD') <> 'FULL'
    ALTER DATABASE CocheraLosAngelesBD SET RECOVERY FULL;
GO

/* ---------- 1. Procedimiento de backup (lo usa el .bat programado) ----------
   Guarda en la carpeta de backups de la instancia (el servicio de SQL Server ya tiene
   permiso de escritura ahí). Nombre: CocheraLosAngelesBD_<TIPO>_AAAAMMDD_HHMMSS.<ext> */
CREATE OR ALTER PROCEDURE dbo.sp_backup_ejecutar
    @tipo    VARCHAR(4) = 'FULL',              -- FULL, DIFF o LOG
    @carpeta NVARCHAR(260) = NULL,             -- NULL = carpeta por defecto de la instancia
    @archivo NVARCHAR(400) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @tipo = UPPER(@tipo);
    IF @tipo NOT IN ('FULL', 'DIFF', 'LOG')
        THROW 50200, N'Tipo de backup no válido: FULL, DIFF o LOG.', 1;

    SET @carpeta = ISNULL(@carpeta, CAST(SERVERPROPERTY('InstanceDefaultBackupPath') AS NVARCHAR(260)));
    IF RIGHT(@carpeta, 1) <> '\' SET @carpeta += '\';

    SET @archivo = @carpeta + N'CocheraLosAngelesBD_' + @tipo + N'_'
                 + FORMAT(SYSDATETIME(), 'yyyyMMdd_HHmmss')
                 + CASE @tipo WHEN 'LOG' THEN N'.trn' ELSE N'.bak' END;

    DECLARE @nombre NVARCHAR(128) = N'Cochera ' + @tipo + N' ' + CONVERT(NVARCHAR(19), SYSDATETIME(), 120);

    IF @tipo = 'FULL'
        BACKUP DATABASE CocheraLosAngelesBD TO DISK = @archivo WITH INIT, CHECKSUM, NAME = @nombre;
    ELSE IF @tipo = 'DIFF'
        BACKUP DATABASE CocheraLosAngelesBD TO DISK = @archivo WITH DIFFERENTIAL, INIT, CHECKSUM, NAME = @nombre;
    ELSE
        BACKUP LOG CocheraLosAngelesBD TO DISK = @archivo WITH INIT, CHECKSUM, NAME = @nombre;

    RESTORE VERIFYONLY FROM DISK = @archivo WITH CHECKSUM;    -- comprueba que el archivo se puede restaurar
    PRINT N'Backup ' + @tipo + N' correcto: ' + @archivo;
END;
GO


/* ---------- 2. Backups de demostración: FULL → (cambio) → DIFF → (cambio) → LOG ---------- */
DECLARE @full NVARCHAR(400), @diff NVARCHAR(400), @log NVARCHAR(400);

EXEC dbo.sp_backup_ejecutar 'FULL', NULL, @full OUTPUT;

-- Un cambio después del FULL (queda solo en el DIFF)
DECLARE @admin INT = (SELECT TOP 1 u.usuario_id FROM dbo.USUARIO u JOIN dbo.ROL r ON r.rol_id = u.rol_id
                      WHERE r.nombre = 'ADMIN' AND u.activo = 1);
DECLARE @marca INT;
IF NOT EXISTS (SELECT 1 FROM dbo.MARCA WHERE nombre = 'Suzuki')
    EXEC dbo.sp_marca_agregar 'Suzuki', @marca OUTPUT;

EXEC dbo.sp_backup_ejecutar 'DIFF', NULL, @diff OUTPUT;

-- Otro cambio después del DIFF (queda solo en el LOG)
IF NOT EXISTS (SELECT 1 FROM dbo.MARCA WHERE nombre = 'Mitsubishi')
    EXEC dbo.sp_marca_agregar 'Mitsubishi', @marca OUTPUT;

EXEC dbo.sp_backup_ejecutar 'LOG', NULL, @log OUTPUT;

/* ---------- 3. SIMULACRO DE RESTAURACIÓN en otra base (la original no se toca) ----------
   Orden obligatorio: FULL (NORECOVERY) → DIFF (NORECOVERY) → LOG (RECOVERY). */
DECLARE @carpeta_datos NVARCHAR(260) = CAST(SERVERPROPERTY('InstanceDefaultDataPath') AS NVARCHAR(260));
DECLARE @logico_datos SYSNAME = (SELECT name FROM sys.master_files WHERE database_id = DB_ID('CocheraLosAngelesBD') AND type = 0);
DECLARE @logico_log   SYSNAME = (SELECT name FROM sys.master_files WHERE database_id = DB_ID('CocheraLosAngelesBD') AND type = 1);
DECLARE @mdf NVARCHAR(400) = @carpeta_datos + N'CocheraLosAngelesBD_Simulacro.mdf';
DECLARE @ldf NVARCHAR(400) = @carpeta_datos + N'CocheraLosAngelesBD_Simulacro_log.ldf';

IF DB_ID('CocheraLosAngelesBD_Simulacro') IS NOT NULL
BEGIN
    ALTER DATABASE CocheraLosAngelesBD_Simulacro SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE CocheraLosAngelesBD_Simulacro;
END;

DECLARE @inicio DATETIME2 = SYSDATETIME();
RESTORE DATABASE CocheraLosAngelesBD_Simulacro FROM DISK = @full
    WITH MOVE @logico_datos TO @mdf, MOVE @logico_log TO @ldf, NORECOVERY, REPLACE;
RESTORE DATABASE CocheraLosAngelesBD_Simulacro FROM DISK = @diff WITH NORECOVERY;
RESTORE LOG CocheraLosAngelesBD_Simulacro FROM DISK = @log WITH RECOVERY;
DECLARE @segundos INT = DATEDIFF(SECOND, @inicio, SYSDATETIME());

/* ---------- 4. Comparación original vs restaurada ---------- */
SELECT N'Simulacro de restauración' AS prueba,
       (SELECT COUNT(*) FROM CocheraLosAngelesBD.dbo.TICKET)            AS tickets_original,
       (SELECT COUNT(*) FROM CocheraLosAngelesBD_Simulacro.dbo.TICKET)  AS tickets_restaurada,
       (SELECT COUNT(*) FROM CocheraLosAngelesBD.dbo.PAGO)              AS pagos_original,
       (SELECT COUNT(*) FROM CocheraLosAngelesBD_Simulacro.dbo.PAGO)    AS pagos_restaurada,
       CASE WHEN EXISTS (SELECT 1 FROM CocheraLosAngelesBD_Simulacro.dbo.MARCA WHERE nombre = 'Suzuki')
            THEN 'SÍ' ELSE 'NO' END AS cambio_del_DIFF_recuperado,
       CASE WHEN EXISTS (SELECT 1 FROM CocheraLosAngelesBD_Simulacro.dbo.MARCA WHERE nombre = 'Mitsubishi')
            THEN 'SÍ' ELSE 'NO' END AS cambio_del_LOG_recuperado,
       @segundos AS segundos_restauracion;

-- Se elimina la base del simulacro (los archivos .bak/.trn se quedan como evidencia).
ALTER DATABASE CocheraLosAngelesBD_Simulacro SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
DROP DATABASE CocheraLosAngelesBD_Simulacro;

-- Se deshacen las dos marcas de demostración (no tienen modelos).
DECLARE @id_marca INT = (SELECT marca_id FROM dbo.MARCA WHERE nombre = 'Suzuki');
IF @id_marca IS NOT NULL EXEC dbo.sp_marca_eliminar @id_marca;
SET @id_marca = (SELECT marca_id FROM dbo.MARCA WHERE nombre = 'Mitsubishi');
IF @id_marca IS NOT NULL EXEC dbo.sp_marca_eliminar @id_marca;
GO


/* ---------- 5. Historial de backups (evidencia para el informe) ---------- */
SELECT TOP 10 bs.database_name AS base,
       CASE bs.type WHEN 'D' THEN 'FULL' WHEN 'I' THEN 'DIFF' WHEN 'L' THEN 'LOG' END AS tipo,
       bs.backup_start_date AS inicio, bs.backup_finish_date AS fin,
       CAST(bs.backup_size / 1048576.0 AS DECIMAL(10, 2)) AS tamano_mb,
       bs.has_backup_checksums AS con_checksum, bmf.physical_device_name AS archivo
FROM msdb.dbo.backupset bs
JOIN msdb.dbo.backupmediafamily bmf ON bmf.media_set_id = bs.media_set_id
WHERE bs.database_name = 'CocheraLosAngelesBD'
ORDER BY bs.backup_finish_date DESC;
GO


/* =====================================================================
   6. RECUPERACIÓN REAL ANTE UN FALLO (procedimiento, NO ejecutar en la demo)

   Caso A — se dañó o se borró la base:
     1) Respaldar la cola del log si la base aún existe (para no perder lo último):
          BACKUP LOG CocheraLosAngelesBD TO DISK = N'...\cola.trn' WITH NO_TRUNCATE, NORECOVERY;
     2) Restaurar el último FULL con NORECOVERY:
          RESTORE DATABASE CocheraLosAngelesBD FROM DISK = N'...FULL....bak' WITH NORECOVERY, REPLACE;
     3) Restaurar el último DIFF con NORECOVERY.
     4) Restaurar en orden todos los LOG posteriores al DIFF con NORECOVERY,
        y el último (o la cola) con RECOVERY.

   Caso B — alguien borró datos por error a las 10:47 (restaurar a un punto en el tiempo):
     Igual que el caso A, pero en el último LOG usar:
          RESTORE LOG CocheraLosAngelesBD FROM DISK = N'...' WITH STOPAT = '2026-12-04T10:46:00', RECOVERY;
     Recomendado: restaurar primero con otro nombre (como en el simulacro) y copiar solo lo perdido.

   Verificación después de restaurar:
     DBCC CHECKDB (CocheraLosAngelesBD) WITH NO_INFOMSGS;
     SELECT COUNT(*) FROM dbo.TICKET;  -- y abrir la aplicación para probar una entrada y un cobro.
   ===================================================================== */
