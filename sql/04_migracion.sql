/* =====================================================================
   COCHERA LOS ÁNGELES — Proyecto Final de Base de Datos (UPN 2026-2)
   Script 04: MIGRACIÓN de la base anterior (versión POO) a la base normalizada

   Origen:  CocheraLosAngeles     (15 tablas, creada con sql/version_poo/01 y 02)
   Destino: CocheraLosAngelesBD   (24 tablas en 3FN, creada con 01 y 02)

   ORDEN PARA MIGRAR (en lugar de cargar los datos de demostración):
       01_crear_base.sql → 02_programacion.sql → 04_migracion.sql   (NO ejecutar el 03)
   Si la base de origen no existe en tu PC, créala primero con:
       sql/version_poo/01_crear_base.sql y sql/version_poo/02_datos_de_prueba.sql

   La base de origen solo se LEE: no se modifica nada en ella.
   Todo se hace en UNA transacción: si algo falla, el destino queda vacío como estaba.

   Qué transforma (sección 5.7 del informe):
     · nombre_completo → nombres + apellido_paterno + apellido_materno (regla automática;
       los casos dudosos se listan al final para revisarlos a mano)
     · CLIENTE.telefono → TELEFONO_CLIENTE (teléfono principal); los inválidos se listan
     · TARIFA.tipo_vehiculo → TIPO_VEHICULO + TARIFA (se conservan los id)
     · modelos "Desconocido" sin tipo → modelo "Genérico - <tipo>" de la marca Desconocido
     · TICKET.modelo_id / tarifa_id → VEHICULO.modelo_id (según el último ticket de la placa)
     · TICKET.ubicacion (texto) → espacio de la zona "MIG" + texto anterior en observacion
     · TICKET.fecha_inicio/fecha_fin → ALQUILER_MENSUAL (meses, precio y % pactados)
     · PAGO.cliente_id, PAGO.vuelto, TICKET.fecha_salida y la tabla VENTA se descartan
       (son datos derivados; se comprueba que VENTA coincida con PAGO)
   ===================================================================== */

USE CocheraLosAngelesBD;
GO
SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ---------- 0. Comprobaciones previas ---------- */
IF DB_ID(N'CocheraLosAngeles') IS NULL
BEGIN
    RAISERROR(N'No existe la base de origen CocheraLosAngeles. Créala con sql/version_poo/01 y 02.', 16, 1);
    SET NOEXEC ON;      -- detiene el resto del script
END;
GO
IF EXISTS (SELECT 1 FROM dbo.ROL) OR EXISTS (SELECT 1 FROM dbo.TICKET)
BEGIN
    RAISERROR(N'CocheraLosAngelesBD ya tiene datos. Vuelve a ejecutar 01 y 02 (sin el 03) antes de migrar.', 16, 1);
    SET NOEXEC ON;
END;
GO

/* ---------- Función auxiliar temporal: parte un nombre completo ----------
   1 palabra  → nombres = palabra, apellido_paterno = '(SIN APELLIDO)'
   2 palabras → nombres + apellido paterno
   3 o más    → las dos últimas son los apellidos; el resto, los nombres  */
CREATE OR ALTER FUNCTION dbo.fn_mig_partir_nombre (@texto VARCHAR(200))
RETURNS @r TABLE (nombres VARCHAR(60), apellido_paterno VARCHAR(40), apellido_materno VARCHAR(40), palabras INT)
AS
BEGIN
    DECLARE @s VARCHAR(200) = LTRIM(RTRIM(ISNULL(@texto, '')));
    WHILE CHARINDEX('  ', @s) > 0 SET @s = REPLACE(@s, '  ', ' ');
    IF @s = ''
    BEGIN
        INSERT INTO @r VALUES ('(SIN NOMBRE)', '(SIN APELLIDO)', NULL, 0);
        RETURN;
    END;

    DECLARE @n INT = LEN(@s) - LEN(REPLACE(@s, ' ', '')) + 1;
    IF @n = 1
    BEGIN
        INSERT INTO @r VALUES (LEFT(@s, 60), '(SIN APELLIDO)', NULL, 1);
        RETURN;
    END;

    DECLARE @ultima VARCHAR(100) = RIGHT(@s, CHARINDEX(' ', REVERSE(@s)) - 1);
    DECLARE @resto VARCHAR(200) = LEFT(@s, LEN(@s) - LEN(@ultima) - 1);
    IF @n = 2
    BEGIN
        INSERT INTO @r VALUES (LEFT(@resto, 60), LEFT(@ultima, 40), NULL, 2);
        RETURN;
    END;

    DECLARE @penultima VARCHAR(100) = RIGHT(@resto, CHARINDEX(' ', REVERSE(@resto)) - 1);
    DECLARE @nombres VARCHAR(200) = LEFT(@resto, LEN(@resto) - LEN(@penultima) - 1);
    INSERT INTO @r VALUES (LEFT(@nombres, 60), LEFT(@penultima, 40), LEFT(@ultima, 40), @n);
    RETURN;
END;
GO


BEGIN TRY
    BEGIN TRANSACTION;

    /* ---------- 1. Seguridad: roles y usuarios (se conservan los id) ---------- */
    SET IDENTITY_INSERT dbo.ROL ON;
    INSERT INTO dbo.ROL (rol_id, nombre, descripcion)
    SELECT rol_id, nombre, descripcion FROM CocheraLosAngeles.dbo.ROL;
    SET IDENTITY_INSERT dbo.ROL OFF;

    SET IDENTITY_INSERT dbo.USUARIO ON;
    INSERT INTO dbo.USUARIO (usuario_id, rol_id, dni, password_hash, nombres, apellido_paterno, apellido_materno,
                             activo, fecha_creacion)
    SELECT u.usuario_id, u.rol_id, u.dni, LOWER(u.password_hash), p.nombres, p.apellido_paterno, p.apellido_materno,
           u.activo, u.fecha_creacion
    FROM CocheraLosAngeles.dbo.USUARIO u
    CROSS APPLY dbo.fn_mig_partir_nombre(u.nombre_completo) p;
    SET IDENTITY_INSERT dbo.USUARIO OFF;

    /* ---------- 2. Catálogos ---------- */
    SET IDENTITY_INSERT dbo.METODO_PAGO ON;
    INSERT INTO dbo.METODO_PAGO (metodo_pago_id, nombre, es_efectivo)
    SELECT metodo_pago_id, nombre, es_efectivo FROM CocheraLosAngeles.dbo.METODO_PAGO;
    SET IDENTITY_INSERT dbo.METODO_PAGO OFF;

    INSERT INTO dbo.TIPO_DOCUMENTO (codigo, nombre, longitud_min, longitud_max, solo_digitos) VALUES
        ('DNI', 'Documento Nacional de Identidad', 8, 8, 1),
        ('CE',  'Carné de Extranjería',            9, 12, 0),
        ('PAS', 'Pasaporte',                       6, 12, 0);

    -- 3FN: el antiguo TARIFA.tipo_vehiculo pasa a TIPO_VEHICULO (mismo id que la tarifa)
    SET IDENTITY_INSERT dbo.TIPO_VEHICULO ON;
    INSERT INTO dbo.TIPO_VEHICULO (tipo_vehiculo_id, nombre, activo)
    SELECT tarifa_id, tipo_vehiculo, activo FROM CocheraLosAngeles.dbo.TARIFA;
    SET IDENTITY_INSERT dbo.TIPO_VEHICULO OFF;

    SET IDENTITY_INSERT dbo.TARIFA ON;
    INSERT INTO dbo.TARIFA (tarifa_id, tipo_vehiculo_id, costo_base_12h, sobrecargo_hora, tarifa_mensual)
    SELECT tarifa_id, tarifa_id, costo_base_12h, sobrecargo_hora, tarifa_mensual FROM CocheraLosAngeles.dbo.TARIFA;
    SET IDENTITY_INSERT dbo.TARIFA OFF;

    SET IDENTITY_INSERT dbo.MARCA ON;
    INSERT INTO dbo.MARCA (marca_id, nombre)
    SELECT marca_id, nombre FROM CocheraLosAngeles.dbo.MARCA;
    SET IDENTITY_INSERT dbo.MARCA OFF;
    IF NOT EXISTS (SELECT 1 FROM dbo.MARCA WHERE nombre = 'Desconocido')
        INSERT INTO dbo.MARCA (nombre) VALUES ('Desconocido');

    -- Solo los modelos con tipo; los "Desconocido" sin tipo se reemplazan por los "Genérico".
    SET IDENTITY_INSERT dbo.MODELO ON;
    INSERT INTO dbo.MODELO (modelo_id, marca_id, nombre, tipo_vehiculo_id)
    SELECT modelo_id, marca_id, nombre, tarifa_id FROM CocheraLosAngeles.dbo.MODELO WHERE tarifa_id IS NOT NULL;
    SET IDENTITY_INSERT dbo.MODELO OFF;

    INSERT INTO dbo.MODELO (marca_id, nombre, tipo_vehiculo_id)
    SELECT (SELECT marca_id FROM dbo.MARCA WHERE nombre = 'Desconocido'), LEFT('Genérico - ' + tv.nombre, 60), tv.tipo_vehiculo_id
    FROM dbo.TIPO_VEHICULO tv;

    /* ---------- 3. Ubigeo mínimo, sede y zona de migración ---------- */
    INSERT INTO dbo.DEPARTAMENTO (departamento_id, nombre) VALUES ('13', 'La Libertad');
    INSERT INTO dbo.PROVINCIA (provincia_id, departamento_id, nombre) VALUES ('1301', '13', 'Trujillo');
    INSERT INTO dbo.DISTRITO (distrito_id, provincia_id, nombre) VALUES
        ('130101', '1301', 'Trujillo'), ('130102', '1301', 'El Porvenir'), ('130103', '1301', 'Florencia de Mora'),
        ('130104', '1301', 'Huanchaco'), ('130105', '1301', 'La Esperanza'), ('130106', '1301', 'Laredo'),
        ('130107', '1301', 'Moche'), ('130108', '1301', 'Poroto'), ('130109', '1301', 'Salaverry'),
        ('130110', '1301', 'Simbal'), ('130111', '1301', 'Víctor Larco Herrera');
    INSERT INTO dbo.SEDE (nombre, direccion, distrito_id)
    VALUES ('Cochera Los Ángeles', 'Av. José Gabriel Condorcanqui 1413', '130105');
    INSERT INTO dbo.ZONA (sede_id, nombre, descripcion)
    VALUES (SCOPE_IDENTITY(), 'MIG', 'Espacios creados por la migración: el administrador debe reubicarlos');
    DECLARE @zona_mig INT = SCOPE_IDENTITY();

    /* ---------- 4. Clientes y teléfonos ---------- */
    DECLARE @dni_id INT = (SELECT tipo_documento_id FROM dbo.TIPO_DOCUMENTO WHERE codigo = 'DNI');

    SET IDENTITY_INSERT dbo.CLIENTE ON;
    INSERT INTO dbo.CLIENTE (cliente_id, tipo_documento_id, numero_documento, nombres, apellido_paterno, apellido_materno,
                             fecha_registro)
    SELECT c.cliente_id, @dni_id, c.numero_documento, p.nombres, p.apellido_paterno, p.apellido_materno, c.fecha_registro
    FROM CocheraLosAngeles.dbo.CLIENTE c
    CROSS APPLY dbo.fn_mig_partir_nombre(c.nombre_completo) p;
    SET IDENTITY_INSERT dbo.CLIENTE OFF;

    DECLARE @tel TABLE (cliente_id INT, numero VARCHAR(20));
    INSERT INTO @tel
    SELECT cliente_id, REPLACE(REPLACE(LTRIM(RTRIM(telefono)), ' ', ''), '-', '')
    FROM CocheraLosAngeles.dbo.CLIENTE
    WHERE NULLIF(LTRIM(RTRIM(telefono)), '') IS NOT NULL;

    INSERT INTO dbo.TELEFONO_CLIENTE (cliente_id, numero, tipo, es_principal)
    SELECT cliente_id, numero, CASE WHEN LEN(numero) = 9 AND LEFT(numero, 1) = '9' THEN 'CELULAR' ELSE 'FIJO' END, 1
    FROM @tel
    WHERE numero NOT LIKE '%[^0-9]%'
      AND ((LEN(numero) = 9 AND LEFT(numero, 1) = '9') OR (LEN(numero) BETWEEN 6 AND 9 AND LEFT(numero, 1) <> '9'));

    /* ---------- 5. Vehículos: modelo y propietario según el último ticket de cada placa ---------- */
    ;WITH ultimo AS (
        SELECT t.placa, t.cliente_id, t.tarifa_id, t.modelo_id,
               ROW_NUMBER() OVER (PARTITION BY t.placa ORDER BY t.fecha_entrada DESC, t.ticket_id DESC) AS rn
        FROM CocheraLosAngeles.dbo.TICKET t
    )
    INSERT INTO dbo.VEHICULO (placa, modelo_id, cliente_id, fecha_registro)
    SELECT v.placa,
           CASE WHEN m.modelo_id IS NOT NULL AND m.tipo_vehiculo_id = u.tarifa_id THEN m.modelo_id   -- modelo coherente
                ELSE g.modelo_id END,                                                               -- si no: Genérico del tipo cobrado
           u.cliente_id, v.fecha_registro
    FROM CocheraLosAngeles.dbo.VEHICULO v
    JOIN ultimo u ON u.placa = v.placa AND u.rn = 1
    LEFT JOIN dbo.MODELO m ON m.modelo_id = u.modelo_id
    JOIN dbo.MODELO g ON g.tipo_vehiculo_id = u.tarifa_id
                     AND g.marca_id = (SELECT marca_id FROM dbo.MARCA WHERE nombre = 'Desconocido')
                     AND g.nombre LIKE 'Genérico - %';

    /* ---------- 6. Turnos de caja (diferencia y estado ahora son calculados) ---------- */
    SET IDENTITY_INSERT dbo.TURNO_CAJA ON;
    INSERT INTO dbo.TURNO_CAJA (turno_id, usuario_id, fecha_apertura, fecha_cierre, efectivo_sistema, efectivo_declarado)
    SELECT turno_id, usuario_id, fecha_apertura, fecha_cierre,
           CASE WHEN fecha_cierre IS NULL THEN NULL ELSE ISNULL(efectivo_sistema, 0) END,
           CASE WHEN fecha_cierre IS NULL THEN NULL ELSE ISNULL(efectivo_declarado, 0) END
    FROM CocheraLosAngeles.dbo.TURNO_CAJA;
    SET IDENTITY_INSERT dbo.TURNO_CAJA OFF;

    /* ---------- 7. Espacios de la zona MIG: por cada tipo, tantos como vehículos dentro (mínimo 1) ---------- */
    DECLARE @tipos TABLE (tipo_vehiculo_id INT, cantidad INT);
    INSERT INTO @tipos
    SELECT mo.tipo_vehiculo_id,
           CASE WHEN SUM(CASE WHEN t.estado = 'EN_CURSO' THEN 1 ELSE 0 END) = 0 THEN 1
                ELSE SUM(CASE WHEN t.estado = 'EN_CURSO' THEN 1 ELSE 0 END) END
    FROM CocheraLosAngeles.dbo.TICKET t
    JOIN dbo.VEHICULO v ON v.placa = t.placa
    JOIN dbo.MODELO mo ON mo.modelo_id = v.modelo_id
    GROUP BY mo.tipo_vehiculo_id;

    DECLARE @tipo INT, @cant INT, @num SMALLINT = 1, @k INT;
    DECLARE cur CURSOR LOCAL FAST_FORWARD FOR SELECT tipo_vehiculo_id, cantidad FROM @tipos ORDER BY tipo_vehiculo_id;
    OPEN cur;
    FETCH NEXT FROM cur INTO @tipo, @cant;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        SET @k = 0;
        WHILE @k < @cant
        BEGIN
            INSERT INTO dbo.ESPACIO (zona_id, numero, tipo_vehiculo_id) VALUES (@zona_mig, @num, @tipo);
            SET @num += 1;
            SET @k += 1;
        END;
        FETCH NEXT FROM cur INTO @tipo, @cant;
    END;
    CLOSE cur;
    DEALLOCATE cur;

    /* ---------- 8. Tickets: los EN_CURSO ocupan un espacio distinto; los históricos usan el primero de su tipo ---------- */
    ;WITH t AS (
        SELECT o.*, mo.tipo_vehiculo_id,
               ROW_NUMBER() OVER (PARTITION BY mo.tipo_vehiculo_id, CASE WHEN o.estado = 'EN_CURSO' THEN 1 ELSE 0 END
                                  ORDER BY o.ticket_id) AS orden
        FROM CocheraLosAngeles.dbo.TICKET o
        JOIN dbo.VEHICULO v ON v.placa = o.placa
        JOIN dbo.MODELO mo ON mo.modelo_id = v.modelo_id
    ), e AS (
        SELECT espacio_id, tipo_vehiculo_id, ROW_NUMBER() OVER (PARTITION BY tipo_vehiculo_id ORDER BY numero) AS orden
        FROM dbo.ESPACIO WHERE zona_id = @zona_mig
    )
    SELECT t.ticket_id, t.codigo_ticket, t.placa, t.cliente_id,
           CASE WHEN t.estado = 'EN_CURSO' THEN e1.espacio_id ELSE e0.espacio_id END AS espacio_id,
           t.turno_entrada_id, t.tipo_alquiler, t.fecha_entrada,
           LEFT(NULLIF(CONCAT(t.observacion,
                CASE WHEN NULLIF(LTRIM(RTRIM(t.ubicacion)), '') IS NOT NULL
                     THEN CONCAT(CASE WHEN t.observacion IS NOT NULL THEN ' | ' END, '[Ubicación anterior: ', t.ubicacion, ']') END), ''), 200)
               AS observacion,
           t.estado
    INTO #tickets
    FROM t
    LEFT JOIN e e1 ON e1.tipo_vehiculo_id = t.tipo_vehiculo_id AND e1.orden = t.orden
    LEFT JOIN e e0 ON e0.tipo_vehiculo_id = t.tipo_vehiculo_id AND e0.orden = 1;

    SET IDENTITY_INSERT dbo.TICKET ON;
    INSERT INTO dbo.TICKET (ticket_id, codigo_ticket, placa, cliente_id, espacio_id, turno_entrada_id, tipo_alquiler,
                            fecha_entrada, observacion, estado)
    SELECT ticket_id, codigo_ticket, placa, cliente_id, espacio_id, turno_entrada_id, tipo_alquiler,
           fecha_entrada, observacion, estado
    FROM #tickets;
    SET IDENTITY_INSERT dbo.TICKET OFF;

    -- Alquiler mensual: meses = días contratados / 30; precio = tarifa mensual del tipo cobrado; 10 % de descuento.
    INSERT INTO dbo.ALQUILER_MENSUAL (ticket_id, meses_contratados, precio_mensual, porcentaje_descuento)
    SELECT o.ticket_id,
           CASE WHEN o.fecha_inicio IS NULL OR o.fecha_fin IS NULL THEN 1
                WHEN DATEDIFF(DAY, o.fecha_inicio, o.fecha_fin) / 30 < 1 THEN 1
                WHEN DATEDIFF(DAY, o.fecha_inicio, o.fecha_fin) / 30 > 12 THEN 12
                ELSE DATEDIFF(DAY, o.fecha_inicio, o.fecha_fin) / 30 END,
           f.tarifa_mensual, 10
    FROM CocheraLosAngeles.dbo.TICKET o
    JOIN CocheraLosAngeles.dbo.TARIFA f ON f.tarifa_id = o.tarifa_id
    WHERE o.tipo_alquiler = 'MENSUAL' AND f.tarifa_mensual > 0;

    /* ---------- 9. Pagos (sin cliente ni vuelto) y anulaciones ---------- */
    SET IDENTITY_INSERT dbo.PAGO ON;
    INSERT INTO dbo.PAGO (pago_id, ticket_id, turno_id, metodo_pago_id, numero_comprobante, monto_total, monto_recibido,
                          fecha_pago)
    SELECT pago_id, ticket_id, turno_id, metodo_pago_id, numero_comprobante, monto_total,
           CASE WHEN monto_recibido < monto_total THEN monto_total ELSE monto_recibido END, fecha_pago
    FROM CocheraLosAngeles.dbo.PAGO;
    SET IDENTITY_INSERT dbo.PAGO OFF;

    INSERT INTO dbo.ANULACION (ticket_id, usuario_id, motivo, fecha, usuario_bd)
    SELECT ticket_id, usuario_id, CASE WHEN LEN(motivo) < 5 THEN LEFT(motivo + ' (migrado)', 200) ELSE motivo END,
           fecha, usuario_bd
    FROM CocheraLosAngeles.dbo.ANULACION;

    /* ---------- 10. Auditorías ---------- */
    INSERT INTO dbo.AUDITORIA_TARIFA (tarifa_id, costo_base_anterior, costo_base_nuevo, sobrecargo_anterior, sobrecargo_nuevo,
                                      tarifa_mensual_anterior, tarifa_mensual_nuevo, usuario_id, usuario_bd, fecha)
    SELECT tarifa_id, costo_base_anterior, costo_base_nuevo, sobrecargo_anterior, sobrecargo_nuevo,
           tarifa_mensual_anterior, tarifa_mensual_nuevo, usuario_id, usuario_bd, fecha
    FROM CocheraLosAngeles.dbo.AUDITORIA_TARIFA;

    INSERT INTO dbo.AUDITORIA_METODO_PAGO (pago_id, metodo_anterior_id, metodo_nuevo_id, motivo, usuario_id, usuario_bd, fecha)
    SELECT pago_id, metodo_anterior_id, metodo_nuevo_id, motivo, usuario_id, usuario_bd, fecha
    FROM CocheraLosAngeles.dbo.AUDITORIA_METODO_PAGO;

    /* ---------- 11. Control: VENTA (descartada) debe coincidir con PAGO ---------- */
    IF EXISTS (SELECT 1
               FROM CocheraLosAngeles.dbo.VENTA v
               JOIN CocheraLosAngeles.dbo.PAGO p ON p.pago_id = v.pago_id
               WHERE v.total <> p.monto_total OR v.ticket_id <> p.ticket_id)
        THROW 50190, N'VENTA no coincide con PAGO en el origen: revisar antes de descartarla.', 1;

    COMMIT TRANSACTION;
    PRINT 'Migración completada.';
END TRY
BEGIN CATCH
    IF XACT_STATE() <> 0 ROLLBACK TRANSACTION;
    PRINT 'La migración se canceló y no se guardó nada: ' + ERROR_MESSAGE();
    THROW;
END CATCH;
GO

DROP FUNCTION IF EXISTS dbo.fn_mig_partir_nombre;
GO


/* =====================================================================
   Reporte de la migración (para el informe, sección 5.7)
   ===================================================================== */

/* Filas origen vs destino. */
SELECT 'Usuarios' AS dato, (SELECT COUNT(*) FROM CocheraLosAngeles.dbo.USUARIO) AS origen, (SELECT COUNT(*) FROM dbo.USUARIO) AS destino
UNION ALL SELECT 'Tipos de vehículo / tarifas', (SELECT COUNT(*) FROM CocheraLosAngeles.dbo.TARIFA), (SELECT COUNT(*) FROM dbo.TARIFA)
UNION ALL SELECT 'Clientes', (SELECT COUNT(*) FROM CocheraLosAngeles.dbo.CLIENTE), (SELECT COUNT(*) FROM dbo.CLIENTE)
UNION ALL SELECT 'Vehículos', (SELECT COUNT(*) FROM CocheraLosAngeles.dbo.VEHICULO), (SELECT COUNT(*) FROM dbo.VEHICULO)
UNION ALL SELECT 'Turnos', (SELECT COUNT(*) FROM CocheraLosAngeles.dbo.TURNO_CAJA), (SELECT COUNT(*) FROM dbo.TURNO_CAJA)
UNION ALL SELECT 'Tickets', (SELECT COUNT(*) FROM CocheraLosAngeles.dbo.TICKET), (SELECT COUNT(*) FROM dbo.TICKET)
UNION ALL SELECT 'Tickets mensuales', (SELECT COUNT(*) FROM CocheraLosAngeles.dbo.TICKET WHERE tipo_alquiler = 'MENSUAL'), (SELECT COUNT(*) FROM dbo.ALQUILER_MENSUAL)
UNION ALL SELECT 'Pagos', (SELECT COUNT(*) FROM CocheraLosAngeles.dbo.PAGO), (SELECT COUNT(*) FROM dbo.PAGO)
UNION ALL SELECT 'Ventas (→ vista v_ventas_cliente)', (SELECT COUNT(*) FROM CocheraLosAngeles.dbo.VENTA), (SELECT COUNT(*) FROM dbo.v_ventas_cliente)
UNION ALL SELECT 'Total cobrado S/', (SELECT CAST(SUM(monto_total) AS INT) FROM CocheraLosAngeles.dbo.PAGO), (SELECT CAST(SUM(monto_total) AS INT) FROM dbo.PAGO);

/* Nombres que conviene revisar a mano (1 palabra o 5 o más palabras). */
SELECT 'CLIENTE' AS tabla, c.cliente_id AS id, o.nombre_completo AS antes, c.nombres, c.apellido_paterno, c.apellido_materno
FROM dbo.CLIENTE c JOIN CocheraLosAngeles.dbo.CLIENTE o ON o.cliente_id = c.cliente_id
WHERE c.apellido_paterno = '(SIN APELLIDO)' OR LEN(o.nombre_completo) - LEN(REPLACE(o.nombre_completo, ' ', '')) >= 4
UNION ALL
SELECT 'USUARIO', u.usuario_id, o.nombre_completo, u.nombres, u.apellido_paterno, u.apellido_materno
FROM dbo.USUARIO u JOIN CocheraLosAngeles.dbo.USUARIO o ON o.usuario_id = u.usuario_id
WHERE u.apellido_paterno = '(SIN APELLIDO)' OR LEN(o.nombre_completo) - LEN(REPLACE(o.nombre_completo, ' ', '')) >= 4;

/* Teléfonos del origen que no tienen un formato válido y no se migraron. */
SELECT cliente_id, numero_documento, telefono AS telefono_no_migrado
FROM CocheraLosAngeles.dbo.CLIENTE c
WHERE NULLIF(LTRIM(RTRIM(telefono)), '') IS NOT NULL
  AND NOT EXISTS (SELECT 1 FROM dbo.TELEFONO_CLIENTE x WHERE x.cliente_id = c.cliente_id);

/* Vehículos dentro: ahora están en la zona MIG (reubicar desde la aplicación). */
SELECT codigo_ticket, placa, tipo_vehiculo, codigo_espacio, alerta, monto_actual FROM dbo.v_vehiculos_dentro;
GO

/* Agregar las zonas y espacios reales con sp_zona_agregar / sp_espacios_generar y luego
   desactivar la zona MIG cuando quede vacía:  EXEC dbo.sp_zona_actualizar <id>, 'MIG', NULL, 0; */
