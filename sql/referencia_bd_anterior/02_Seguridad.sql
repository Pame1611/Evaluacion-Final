/* =============================================================================
   COCHERA LOS ÁNGELES - 02. POLÍTICAS DE SEGURIDAD (roles, usuarios y permisos)
   Ejecutar DESPUÉS de 01_CocheraLosAngeles_BD.sql
   -----------------------------------------------------------------------------
   Principio de mínimo privilegio:
     - Nadie escribe directo en las tablas: todo INSERT/UPDATE pasa por los
       procedimientos, que validan las reglas del negocio.
     - El hash de la contraseña solo lo lee la cuenta de la aplicación.
     - Los pagos y tickets no se pueden borrar (DENY DELETE + triggers).
   ============================================================================= */
USE CocheraLosAngeles;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ---------------------------------------------------------------------------
   1. Limpieza (permite volver a ejecutar el script)
   --------------------------------------------------------------------------- */
DECLARE @sql NVARCHAR(MAX) = N'';
SELECT @sql += N'ALTER ROLE ' + QUOTENAME(r.name) + N' DROP MEMBER ' + QUOTENAME(m.name) + N';'
FROM sys.database_role_members rm
JOIN sys.database_principals r ON r.principal_id = rm.role_principal_id
JOIN sys.database_principals m ON m.principal_id = rm.member_principal_id
WHERE r.name IN ('rol_administrador', 'rol_cajero', 'rol_auditor', 'rol_aplicacion');
EXEC (@sql);
GO
DROP USER IF EXISTS usr_admin_demo;
DROP USER IF EXISTS usr_cajero_demo;
DROP USER IF EXISTS usr_auditor_demo;
DROP USER IF EXISTS usr_app_demo;
DROP ROLE IF EXISTS rol_administrador;
DROP ROLE IF EXISTS rol_cajero;
DROP ROLE IF EXISTS rol_auditor;
DROP ROLE IF EXISTS rol_aplicacion;
GO

/* ---------------------------------------------------------------------------
   2. Vista de seguridad: el cajero solo ve los cobros de SU turno abierto.
      La aplicación indica quién es con sp_set_session_context 'usuario_id'.
   --------------------------------------------------------------------------- */
CREATE OR ALTER VIEW dbo.vw_MisCobros
AS
SELECT d.*
FROM dbo.vw_DetallePagos d
JOIN dbo.TURNO_CAJA tc ON tc.turno_id = d.turno_id
WHERE tc.usuario_id = TRY_CAST(SESSION_CONTEXT(N'usuario_id') AS UNIQUEIDENTIFIER)
  AND tc.fecha_cierre IS NULL;
GO

/* ---------------------------------------------------------------------------
   3. Roles de base de datos
   --------------------------------------------------------------------------- */
CREATE ROLE rol_cajero;          -- operación de caja
CREATE ROLE rol_administrador;   -- supervisión, tarifario, usuarios y correcciones
CREATE ROLE rol_auditor;         -- solo lectura de reportes (contador, gerencia)
CREATE ROLE rol_aplicacion;      -- cuenta técnica del programa Java
GO

-- 3.1 CAJERO ---------------------------------------------------------------
GRANT EXECUTE ON dbo.usp_ValidarLogin      TO rol_cajero;
GRANT EXECUTE ON dbo.usp_AbrirTurno        TO rol_cajero;
GRANT EXECUTE ON dbo.usp_RegistrarEntrada  TO rol_cajero;
GRANT EXECUTE ON dbo.usp_RegistrarPago     TO rol_cajero;
GRANT EXECUTE ON dbo.usp_CerrarTurno       TO rol_cajero;
GRANT EXECUTE ON dbo.usp_CambiarMetodoPago TO rol_cajero;
GRANT SELECT  ON dbo.vw_AutosDentro        TO rol_cajero;
GRANT SELECT  ON dbo.vw_MisCobros          TO rol_cajero;
GRANT SELECT  ON dbo.TARIFA                TO rol_cajero;
GRANT SELECT  ON dbo.METODO_PAGO           TO rol_cajero;
GRANT SELECT  ON dbo.TIPO_COMPROBANTE      TO rol_cajero;
GRANT SELECT  ON dbo.CLIENTE               TO rol_cajero;
GRANT EXECUTE ON dbo.fn_CalcularTarifa     TO rol_cajero;
DENY  UPDATE  ON dbo.TARIFA                TO rol_cajero;   -- no puede alterar precios
DENY  SELECT  ON dbo.USUARIO               TO rol_cajero;
DENY  SELECT  ON dbo.vw_DetallePagos       TO rol_cajero;   -- no ve cobros de otros
GO

-- 3.2 ADMINISTRADOR ----------------------------------------------------------
GRANT EXECUTE ON dbo.usp_ValidarLogin      TO rol_administrador;
GRANT EXECUTE ON dbo.usp_RegistrarUsuario  TO rol_administrador;
GRANT EXECUTE ON dbo.usp_AnularTicket      TO rol_administrador;
GRANT EXECUTE ON dbo.usp_CambiarMetodoPago TO rol_administrador;
GRANT EXECUTE ON dbo.usp_ActualizarTarifa  TO rol_administrador;
GRANT EXECUTE ON dbo.usp_CierreGeneral     TO rol_administrador;
GRANT EXECUTE ON dbo.usp_ReporteVentas     TO rol_administrador;
GRANT SELECT  ON dbo.vw_Tickets            TO rol_administrador;
GRANT SELECT  ON dbo.vw_AutosDentro        TO rol_administrador;
GRANT SELECT  ON dbo.vw_DetallePagos       TO rol_administrador;
GRANT SELECT  ON dbo.vw_ReporteVentas      TO rol_administrador;
GRANT SELECT  ON dbo.vw_ArqueoTurnos       TO rol_administrador;
GRANT SELECT  ON dbo.vw_IngresosDiarios    TO rol_administrador;
GRANT SELECT  ON dbo.vw_Incidencias        TO rol_administrador;
GRANT SELECT  ON dbo.vw_Usuarios           TO rol_administrador;
GRANT SELECT  ON dbo.TARIFA                TO rol_administrador;
GRANT SELECT  ON dbo.AUDITORIA_TARIFA      TO rol_administrador;
GRANT SELECT  ON dbo.AUDITORIA_METODO_PAGO TO rol_administrador;
GRANT EXECUTE ON dbo.fn_CalcularTarifa     TO rol_administrador;
DENY  SELECT  ON dbo.USUARIO (password_hash) TO rol_administrador;  -- ni el admin ve los hash
GO

-- 3.3 AUDITOR (solo reportes) -------------------------------------------------
GRANT SELECT  ON dbo.vw_ReporteVentas      TO rol_auditor;
GRANT SELECT  ON dbo.vw_ArqueoTurnos       TO rol_auditor;
GRANT SELECT  ON dbo.vw_IngresosDiarios    TO rol_auditor;
GRANT SELECT  ON dbo.vw_Incidencias        TO rol_auditor;
GRANT EXECUTE ON dbo.usp_CierreGeneral     TO rol_auditor;
GO

-- 3.4 APLICACIÓN (programa Java) ----------------------------------------------
-- Lee las tablas para armar sus objetos y escribe SOLO con procedimientos.
GRANT SELECT  ON SCHEMA::dbo TO rol_aplicacion;
GRANT EXECUTE ON SCHEMA::dbo TO rol_aplicacion;
DENY  INSERT, UPDATE, DELETE ON SCHEMA::dbo TO rol_aplicacion;
GO

-- 3.5 Reglas para todos: nada de borrar el historial financiero ----------------
DENY DELETE ON dbo.PAGO      TO rol_administrador, rol_cajero, rol_auditor, rol_aplicacion;
DENY DELETE ON dbo.TICKET    TO rol_administrador, rol_cajero, rol_auditor, rol_aplicacion;
DENY DELETE ON dbo.ANULACION TO rol_administrador, rol_cajero, rol_auditor, rol_aplicacion;
GO

/* ---------------------------------------------------------------------------
   4. Usuarios de base de datos
   4.1 Usuarios de DEMOSTRACIÓN sin inicio de sesión: sirven para probar los
       permisos en SSMS con EXECUTE AS USER (ver la sección 5).
   --------------------------------------------------------------------------- */
CREATE USER usr_admin_demo   WITHOUT LOGIN;
CREATE USER usr_cajero_demo  WITHOUT LOGIN;
CREATE USER usr_auditor_demo WITHOUT LOGIN;
CREATE USER usr_app_demo     WITHOUT LOGIN;
ALTER ROLE rol_administrador ADD MEMBER usr_admin_demo;
ALTER ROLE rol_cajero        ADD MEMBER usr_cajero_demo;
ALTER ROLE rol_auditor       ADD MEMBER usr_auditor_demo;
ALTER ROLE rol_aplicacion    ADD MEMBER usr_app_demo;
GO

/* 4.2 Cuentas REALES (descomentar y adaptar en el servidor de producción)
   a) Con autenticación de Windows (recomendada, sin contraseñas en archivos):
        CREATE LOGIN [EQUIPO\cajero1] FROM WINDOWS;
        CREATE USER  [EQUIPO\cajero1] FOR LOGIN [EQUIPO\cajero1];
        ALTER ROLE rol_cajero ADD MEMBER [EQUIPO\cajero1];

   b) Con autenticación SQL (requiere modo mixto en el servidor). La clave se
      escribe al momento de crearla y NUNCA se guarda en el repositorio:
        CREATE LOGIN cochera_app WITH PASSWORD = N'<<escribir_clave_segura>>',
             CHECK_POLICY = ON, CHECK_EXPIRATION = OFF, DEFAULT_DATABASE = CocheraLosAngeles;
        CREATE USER cochera_app FOR LOGIN cochera_app;
        ALTER ROLE rol_aplicacion ADD MEMBER cochera_app;
*/

/* ---------------------------------------------------------------------------
   5. PRUEBA DE PERMISOS (se puede ejecutar por partes en SSMS)
   --------------------------------------------------------------------------- */
PRINT '--- Cajero: puede ver autos dentro y el tarifario';
EXECUTE AS USER = 'usr_cajero_demo';
    SELECT TOP (3) codigo_ticket, placa, alerta FROM dbo.vw_AutosDentro;
    BEGIN TRY
        UPDATE dbo.TARIFA SET costo_base_12h = 1 WHERE tarifa_id = 6;
    END TRY
    BEGIN CATCH
        PRINT 'Cajero NO puede cambiar precios -> ' + ERROR_MESSAGE();
    END CATCH
    BEGIN TRY
        SELECT TOP (1) email FROM dbo.USUARIO;
    END TRY
    BEGIN CATCH
        PRINT 'Cajero NO puede leer usuarios -> ' + ERROR_MESSAGE();
    END CATCH
REVERT;
GO

PRINT '--- Administrador: ve reportes, pero no el hash de las contraseñas';
EXECUTE AS USER = 'usr_admin_demo';
    SELECT TOP (3) fecha, total FROM dbo.vw_IngresosDiarios ORDER BY fecha DESC;
    BEGIN TRY
        SELECT TOP (1) password_hash FROM dbo.USUARIO;
    END TRY
    BEGIN CATCH
        PRINT 'Admin NO ve password_hash -> ' + ERROR_MESSAGE();
    END CATCH
    BEGIN TRY
        DELETE FROM dbo.PAGO WHERE 1 = 0;
    END TRY
    BEGIN CATCH
        PRINT 'Admin NO puede borrar pagos -> ' + ERROR_MESSAGE();
    END CATCH
REVERT;
GO

PRINT '--- Auditor: solo lectura de reportes';
EXECUTE AS USER = 'usr_auditor_demo';
    SELECT TOP (3) cajero, total_cobrado, diferencia FROM dbo.vw_ArqueoTurnos;
    BEGIN TRY
        SELECT TOP (1) * FROM dbo.TICKET;
    END TRY
    BEGIN CATCH
        PRINT 'Auditor NO lee tablas base -> ' + ERROR_MESSAGE();
    END CATCH
REVERT;
GO

PRINT '--- Aplicación: lee tablas, pero escribe solo con procedimientos';
EXECUTE AS USER = 'usr_app_demo';
    SELECT COUNT(*) AS tarifas FROM dbo.TARIFA;
    BEGIN TRY
        INSERT dbo.VEHICULO (placa) VALUES ('ZZZ999');
    END TRY
    BEGIN CATCH
        PRINT 'Aplicación NO inserta directo -> ' + ERROR_MESSAGE();
    END CATCH
REVERT;
GO

-- Resumen de permisos por rol (para el informe)
SELECT pr.name AS rol, pe.state_desc AS estado, pe.permission_name AS permiso,
       ISNULL(OBJECT_NAME(pe.major_id), pe.class_desc) AS objeto
FROM sys.database_permissions pe
JOIN sys.database_principals pr ON pr.principal_id = pe.grantee_principal_id
WHERE pr.name LIKE 'rol[_]%'
ORDER BY pr.name, pe.state_desc, objeto;
GO
