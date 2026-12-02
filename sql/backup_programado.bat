@echo off
REM ======================================================================
REM  Cochera Los Angeles - Backup programado (SQL Server Express no tiene Agente SQL)
REM  Uso:  backup_programado.bat FULL | DIFF | LOG
REM  Se programa con el Programador de tareas de Windows (ver sql\LEEME_SQL.md).
REM  Requisito: haber ejecutado 06_backup_restauracion.sql (crea dbo.sp_backup_ejecutar).
REM ======================================================================

set SERVIDOR=localhost\SQLEXPRESS
set CARPETA=C:\Program Files\Microsoft SQL Server\MSSQL17.SQLEXPRESS\MSSQL\Backup
set DIAS_RETENCION=14
set TIPO=%1
if "%TIPO%"=="" set TIPO=FULL

sqlcmd -S %SERVIDOR% -E -C -I -b -Q "EXEC CocheraLosAngelesBD.dbo.sp_backup_ejecutar '%TIPO%'" >> "%~dp0backup_bitacora.log" 2>&1
if errorlevel 1 (
    echo %date% %time% ERROR en backup %TIPO% >> "%~dp0backup_bitacora.log"
    exit /b 1
)
echo %date% %time% Backup %TIPO% correcto >> "%~dp0backup_bitacora.log"

REM Borra los backups de mas de %DIAS_RETENCION% dias (solo los de esta base)
forfiles /p "%CARPETA%" /m "CocheraLosAngelesBD_*.*" /d -%DIAS_RETENCION% /c "cmd /c del @path" 2>nul
exit /b 0
