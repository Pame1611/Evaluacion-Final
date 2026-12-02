/* =====================================================================
   COCHERA LOS ÁNGELES — Proyecto Final de Base de Datos (UPN 2026-2)
   Script 05: POLÍTICAS DE SEGURIDAD (sección 5.8 del informe)

   Requisito: 01, 02 y 03 (o 04) ya ejecutados. Se puede volver a ejecutar.

   Principio de MÍNIMO PRIVILEGIO:
     · Nadie escribe directo en las tablas: se escribe solo con procedimientos (sp_*).
       Los procedimientos son de dbo, igual que las tablas; por el ENCADENAMIENTO DE
       PROPIEDAD (ownership chaining) pueden escribir aunque el rol tenga DENY sobre la tabla.
     · Cada rol recibe solo lo que su trabajo necesita.

   Roles de base de datos
   ┌───────────────────┬──────────────────────────────────────────────────────────────┐
   │ rol_cajero        │ Opera la caja: turnos, entradas, cobros y clientes.          │
   │ rol_administrador │ Todo lo del cajero + tarifas, usuarios, espacios, anulación. │
   │ rol_auditor       │ Solo lectura de reportes y auditorías (contador, gerencia).  │
   │ rol_aplicacion    │ Cuenta técnica del programa Java: ejecuta SP y lee.          │
   └───────────────────┴──────────────────────────────────────────────────────────────┘
   Usuarios de demostración (sin login, solo para probar con EXECUTE AS):
     usr_cajero_demo, usr_admin_demo, usr_auditor_demo, usr_app_demo
   ===================================================================== */

USE CocheraLosAngelesBD;
GO
SET NOCOUNT ON;
GO

/* ---------- 0. Limpieza (para poder volver a ejecutar el script) ---------- */
DECLARE @sql NVARCHAR(MAX) = N'';
SELECT @sql += N'ALTER ROLE ' + QUOTENAME(r.name) + N' DROP MEMBER ' + QUOTENAME(m.name) + N';'
FROM sys.database_role_members rm
JOIN sys.database_principals r ON r.principal_id = rm.role_principal_id
JOIN sys.database_principals m ON m.principal_id = rm.member_principal_id
WHERE r.name IN ('rol_cajero', 'rol_administrador', 'rol_auditor', 'rol_aplicacion');
EXEC sp_executesql @sql;

DROP USER IF EXISTS usr_cajero_demo;
DROP USER IF EXISTS usr_admin_demo;
DROP USER IF EXISTS usr_auditor_demo;
DROP USER IF EXISTS usr_app_demo;
DROP ROLE IF EXISTS rol_cajero;
DROP ROLE IF EXISTS rol_administrador;
DROP ROLE IF EXISTS rol_auditor;
DROP ROLE IF EXISTS rol_aplicacion;
GO

/* ---------- 1. Roles ---------- */
CREATE ROLE rol_cajero;
CREATE ROLE rol_administrador;
CREATE ROLE rol_auditor;
CREATE ROLE rol_aplicacion;
GO

/* ---------- 2. Nadie (salvo dbo) escribe directo en las tablas ---------- */
DENY INSERT, UPDATE, DELETE ON SCHEMA::dbo TO rol_cajero, rol_administrador, rol_auditor, rol_aplicacion;
GO

/* ---------- 3. rol_cajero ---------- */
-- Lectura de catálogos y de las vistas de su trabajo
GRANT SELECT ON dbo.TIPO_DOCUMENTO TO rol_cajero;
GRANT SELECT ON dbo.TIPO_VEHICULO  TO rol_cajero;
GRANT SELECT ON dbo.TARIFA         TO rol_cajero;
GRANT SELECT ON dbo.MARCA          TO rol_cajero;
GRANT SELECT ON dbo.MODELO         TO rol_cajero;
GRANT SELECT ON dbo.METODO_PAGO    TO rol_cajero;
GRANT SELECT ON dbo.DEPARTAMENTO   TO rol_cajero;
GRANT SELECT ON dbo.PROVINCIA      TO rol_cajero;
GRANT SELECT ON dbo.DISTRITO       TO rol_cajero;
GRANT SELECT ON dbo.SEDE           TO rol_cajero;
GRANT SELECT ON dbo.ZONA           TO rol_cajero;
GRANT SELECT ON dbo.ESPACIO        TO rol_cajero;
GRANT SELECT ON dbo.CLIENTE        TO rol_cajero;
GRANT SELECT ON dbo.TELEFONO_CLIENTE TO rol_cajero;
GRANT SELECT ON dbo.VEHICULO       TO rol_cajero;
GRANT SELECT ON dbo.v_vehiculos_dentro     TO rol_cajero;
GRANT SELECT ON dbo.v_ocupacion_espacios   TO rol_cajero;
GRANT SELECT ON dbo.v_espacios_libres      TO rol_cajero;
GRANT SELECT ON dbo.v_tarifario            TO rol_cajero;
GRANT SELECT ON dbo.v_cliente_detalle      TO rol_cajero;
GRANT SELECT ON dbo.v_alquileres_mensuales TO rol_cajero;
GRANT SELECT ON dbo.v_ventas_cliente       TO rol_cajero;
GRANT SELECT ON dbo.v_arqueo_turno         TO rol_cajero;
GRANT EXECUTE ON dbo.fn_calcular_monto     TO rol_cajero;
GRANT EXECUTE ON dbo.fn_calcular_subtotal  TO rol_cajero;
-- Operación (solo por procedimientos)
GRANT EXECUTE ON dbo.sp_turno_abrir               TO rol_cajero;
GRANT EXECUTE ON dbo.sp_turno_cerrar              TO rol_cajero;
GRANT EXECUTE ON dbo.sp_cliente_registrar         TO rol_cajero;
GRANT EXECUTE ON dbo.sp_telefono_agregar          TO rol_cajero;
GRANT EXECUTE ON dbo.sp_telefono_marcar_principal TO rol_cajero;
GRANT EXECUTE ON dbo.sp_vehiculo_registrar        TO rol_cajero;
GRANT EXECUTE ON dbo.sp_checkin                   TO rol_cajero;
GRANT EXECUTE ON dbo.sp_cobrar                    TO rol_cajero;
GRANT EXECUTE ON dbo.sp_pago_cambiar_metodo       TO rol_cajero;   -- el SP solo le deja corregir su turno abierto
-- El cajero NO recibe permiso sobre USUARIO (contraseñas cifradas), TICKET/PAGO directos ni auditorías:
-- sin GRANT no hay acceso. (No se usa DENY de lectura para no bloquear a otros roles.)
GO

/* ---------- 4. rol_administrador: lectura de todo y todos los procedimientos ---------- */
GRANT SELECT  ON SCHEMA::dbo TO rol_administrador;
GRANT EXECUTE ON SCHEMA::dbo TO rol_administrador;
GO

/* ---------- 5. rol_auditor: solo lectura de reportes y auditoría ---------- */
GRANT SELECT ON dbo.v_ventas_cliente       TO rol_auditor;
GRANT SELECT ON dbo.v_arqueo_turno         TO rol_auditor;
GRANT SELECT ON dbo.v_alquileres_mensuales TO rol_auditor;
GRANT SELECT ON dbo.v_ocupacion_espacios   TO rol_auditor;
GRANT SELECT ON dbo.v_tarifario            TO rol_auditor;
GRANT SELECT ON dbo.AUDITORIA_TARIFA       TO rol_auditor;
GRANT SELECT ON dbo.AUDITORIA_METODO_PAGO  TO rol_auditor;
GRANT SELECT ON dbo.ANULACION              TO rol_auditor;
GRANT EXECUTE ON dbo.sp_consultar_transacciones TO rol_auditor;
GRANT EXECUTE ON dbo.fn_calcular_monto     TO rol_auditor;
GRANT EXECUTE ON dbo.fn_calcular_subtotal  TO rol_auditor;
GRANT EXECUTE ON dbo.fn_codigo_espacio     TO rol_auditor;
GO

/* ---------- 6. rol_aplicacion: el programa Java ---------- */
GRANT SELECT  ON SCHEMA::dbo TO rol_aplicacion;          -- carga los datos al iniciar
GRANT EXECUTE ON SCHEMA::dbo TO rol_aplicacion;          -- escribe solo con procedimientos
GO

/* ---------- 7. Usuarios de demostración ---------- */
CREATE USER usr_cajero_demo  WITHOUT LOGIN;
CREATE USER usr_admin_demo   WITHOUT LOGIN;
CREATE USER usr_auditor_demo WITHOUT LOGIN;
CREATE USER usr_app_demo     WITHOUT LOGIN;
ALTER ROLE rol_cajero        ADD MEMBER usr_cajero_demo;
ALTER ROLE rol_administrador ADD MEMBER usr_admin_demo;
ALTER ROLE rol_auditor       ADD MEMBER usr_auditor_demo;
ALTER ROLE rol_aplicacion    ADD MEMBER usr_app_demo;
GO


/* =====================================================================
   8. PRUEBAS DE PERMISOS con EXECUTE AS (se deshacen al final)
   ===================================================================== */
DECLARE @r TABLE (n INT IDENTITY, prueba NVARCHAR(120), esperado NVARCHAR(20), obtenido NVARCHAR(20), detalle NVARCHAR(300));
DECLARE @x INT;

BEGIN TRANSACTION;

-- Cajero: puede leer vistas de operación
EXECUTE AS USER = 'usr_cajero_demo';
BEGIN TRY SELECT @x = COUNT(*) FROM dbo.v_vehiculos_dentro;
      INSERT INTO @r VALUES (N'Cajero lee v_vehiculos_dentro', N'PERMITIDO', N'PERMITIDO', NULL); END TRY
BEGIN CATCH INSERT INTO @r VALUES (N'Cajero lee v_vehiculos_dentro', N'PERMITIDO', N'DENEGADO', ERROR_MESSAGE()); END CATCH
-- Cajero: NO puede insertar directo en las tablas
BEGIN TRY INSERT INTO dbo.TARIFA (tipo_vehiculo_id, costo_base_12h, sobrecargo_hora) VALUES (1, 0, 0);
      INSERT INTO @r VALUES (N'Cajero inserta directo en TARIFA', N'DENEGADO', N'PERMITIDO', NULL); END TRY
BEGIN CATCH INSERT INTO @r VALUES (N'Cajero inserta directo en TARIFA', N'DENEGADO', N'DENEGADO', ERROR_MESSAGE()); END CATCH
-- Cajero: NO puede ver usuarios (contraseñas)
BEGIN TRY SELECT @x = COUNT(*) FROM dbo.USUARIO;
      INSERT INTO @r VALUES (N'Cajero lee USUARIO', N'DENEGADO', N'PERMITIDO', NULL); END TRY
BEGIN CATCH INSERT INTO @r VALUES (N'Cajero lee USUARIO', N'DENEGADO', N'DENEGADO', ERROR_MESSAGE()); END CATCH
-- Cajero: NO puede cambiar tarifas (procedimiento de administrador)
BEGIN TRY EXEC dbo.sp_tarifa_actualizar 1, 1, 1, 1, 1;
      INSERT INTO @r VALUES (N'Cajero ejecuta sp_tarifa_actualizar', N'DENEGADO', N'PERMITIDO', NULL); END TRY
BEGIN CATCH INSERT INTO @r VALUES (N'Cajero ejecuta sp_tarifa_actualizar', N'DENEGADO',
            CASE WHEN ERROR_NUMBER() = 229 THEN N'DENEGADO' ELSE N'OTRO ERROR' END, ERROR_MESSAGE()); END CATCH
-- Cajero: SÍ puede registrar un cliente con el procedimiento (encadenamiento de propiedad)
BEGIN TRY EXEC dbo.sp_cliente_registrar 'DNI', '99887766', 'Prueba', 'Seguridad', NULL, NULL, NULL, NULL, NULL, @x OUTPUT;
      INSERT INTO @r VALUES (N'Cajero registra cliente con sp_cliente_registrar', N'PERMITIDO', N'PERMITIDO', NULL); END TRY
BEGIN CATCH INSERT INTO @r VALUES (N'Cajero registra cliente con sp_cliente_registrar', N'PERMITIDO', N'DENEGADO', ERROR_MESSAGE()); END CATCH
REVERT;

-- Auditor: lee auditoría, no ejecuta operaciones
EXECUTE AS USER = 'usr_auditor_demo';
BEGIN TRY SELECT @x = COUNT(*) FROM dbo.AUDITORIA_TARIFA;
      INSERT INTO @r VALUES (N'Auditor lee AUDITORIA_TARIFA', N'PERMITIDO', N'PERMITIDO', NULL); END TRY
BEGIN CATCH INSERT INTO @r VALUES (N'Auditor lee AUDITORIA_TARIFA', N'PERMITIDO', N'DENEGADO', ERROR_MESSAGE()); END CATCH
BEGIN TRY EXEC dbo.sp_turno_abrir 1, NULL, @x OUTPUT;
      INSERT INTO @r VALUES (N'Auditor abre turno', N'DENEGADO', N'PERMITIDO', NULL); END TRY
BEGIN CATCH INSERT INTO @r VALUES (N'Auditor abre turno', N'DENEGADO',
            CASE WHEN ERROR_NUMBER() = 229 THEN N'DENEGADO' ELSE N'OTRO ERROR' END, ERROR_MESSAGE()); END CATCH
BEGIN TRY SELECT @x = COUNT(*) FROM dbo.CLIENTE;
      INSERT INTO @r VALUES (N'Auditor lee CLIENTE (datos personales)', N'DENEGADO', N'PERMITIDO', NULL); END TRY
BEGIN CATCH INSERT INTO @r VALUES (N'Auditor lee CLIENTE (datos personales)', N'DENEGADO', N'DENEGADO', ERROR_MESSAGE()); END CATCH
REVERT;

-- Administrador: ve usuarios y cambia tarifas con el procedimiento
EXECUTE AS USER = 'usr_admin_demo';
BEGIN TRY SELECT @x = COUNT(*) FROM dbo.USUARIO;
      INSERT INTO @r VALUES (N'Administrador lee USUARIO', N'PERMITIDO', N'PERMITIDO', NULL); END TRY
BEGIN CATCH INSERT INTO @r VALUES (N'Administrador lee USUARIO', N'PERMITIDO', N'DENEGADO', ERROR_MESSAGE()); END CATCH
BEGIN TRY DELETE FROM dbo.CLIENTE WHERE 1 = 0;
      INSERT INTO @r VALUES (N'Administrador borra directo en CLIENTE', N'DENEGADO', N'PERMITIDO', NULL); END TRY
BEGIN CATCH INSERT INTO @r VALUES (N'Administrador borra directo en CLIENTE', N'DENEGADO', N'DENEGADO', ERROR_MESSAGE()); END CATCH
REVERT;

-- Aplicación: lee todo, escribe solo por procedimientos
EXECUTE AS USER = 'usr_app_demo';
BEGIN TRY SELECT @x = COUNT(*) FROM dbo.TICKET;
      INSERT INTO @r VALUES (N'Aplicación lee TICKET', N'PERMITIDO', N'PERMITIDO', NULL); END TRY
BEGIN CATCH INSERT INTO @r VALUES (N'Aplicación lee TICKET', N'PERMITIDO', N'DENEGADO', ERROR_MESSAGE()); END CATCH
BEGIN TRY UPDATE dbo.TICKET SET observacion = observacion WHERE 1 = 0;
      INSERT INTO @r VALUES (N'Aplicación actualiza directo TICKET', N'DENEGADO', N'PERMITIDO', NULL); END TRY
BEGIN CATCH INSERT INTO @r VALUES (N'Aplicación actualiza directo TICKET', N'DENEGADO', N'DENEGADO', ERROR_MESSAGE()); END CATCH
BEGIN TRY EXEC dbo.sp_marca_agregar 'Marca de prueba seguridad', @x OUTPUT;
      INSERT INTO @r VALUES (N'Aplicación agrega marca con sp_marca_agregar', N'PERMITIDO', N'PERMITIDO', NULL); END TRY
BEGIN CATCH INSERT INTO @r VALUES (N'Aplicación agrega marca con sp_marca_agregar', N'PERMITIDO', N'DENEGADO', ERROR_MESSAGE()); END CATCH
REVERT;

ROLLBACK TRANSACTION;    -- se deshacen el cliente y la marca de prueba

SELECT n, prueba, esperado, obtenido, CASE WHEN esperado = obtenido THEN 'OK' ELSE 'REVISAR' END AS resultado
FROM @r ORDER BY n;
GO


/* =====================================================================
   9. Matriz de permisos (para el informe): qué puede hacer cada rol.
   ===================================================================== */
SELECT pr.name AS rol, p.state_desc AS permiso, p.permission_name AS accion,
       CASE WHEN p.class = 3 THEN 'SCHEMA::' + SCHEMA_NAME(p.major_id) ELSE OBJECT_NAME(p.major_id) END AS objeto
FROM sys.database_permissions p
JOIN sys.database_principals pr ON pr.principal_id = p.grantee_principal_id
WHERE pr.name LIKE 'rol[_]%'
ORDER BY pr.name, p.state_desc, objeto, accion;
GO


/* =====================================================================
   10. (OPCIONAL) Cuenta real para la aplicación Java con usuario y contraseña SQL
   Tu servidor está en "Solo autenticación de Windows". Para usar esta cuenta:
     1) SSMS → clic derecho en el servidor → Properties → Security →
        "SQL Server and Windows Authentication mode" → OK.
     2) Reiniciar el servicio: clic derecho en el servidor → Restart.
     3) Quitar los comentarios de abajo, CAMBIAR la contraseña y ejecutar solo ese bloque.
     4) En servidor.txt de la aplicación poner usuario y clave (ver README).
   Con autenticación de Windows la aplicación entra con tu cuenta, que es sysadmin, y
   por eso NO se le aplican los DENY: para demostrar la seguridad se usan los EXECUTE AS de arriba.
   ===================================================================== */
/*
USE master;
CREATE LOGIN cochera_app WITH PASSWORD = N'<<ESCRIBE_UNA_CLAVE_SEGURA>>',
     DEFAULT_DATABASE = CocheraLosAngelesBD, CHECK_POLICY = ON;
GO
USE CocheraLosAngelesBD;
CREATE USER cochera_app FOR LOGIN cochera_app;
ALTER ROLE rol_aplicacion ADD MEMBER cochera_app;
GO
*/
