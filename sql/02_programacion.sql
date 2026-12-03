/* =====================================================================
   COCHERA LOS ÁNGELES — Proyecto Final de Base de Datos (UPN 2026-2)
   Script 02: funciones, vistas, triggers y procedimientos almacenados

   Requisito: haber ejecutado 01_crear_base.sql.
   Se puede volver a ejecutar: usa CREATE OR ALTER.

   Regla general: la aplicación Java NO escribe directo en las tablas; llama a estos
   procedimientos (sp_*). Así las reglas del negocio viven en la base y la cuenta de la
   aplicación puede tener DENY INSERT/UPDATE/DELETE (ver 05_seguridad.sql).

   Errores: los procedimientos lanzan THROW 5xxxx con un mensaje en español listo para
   mostrarse en la aplicación.
     50001-50099 validación de datos      50100-50199 reglas de operación
   ===================================================================== */

USE CocheraLosAngelesBD;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO


/* =====================================================================
   1. FUNCIONES
   ===================================================================== */

/* Meses cobrados en un alquiler mensual: cada periodo de 30 días iniciado cuenta como un mes
   (mínimo 1). 43 200 minutos = 30 días. Igual que AlquilerMensual.mesesHasta() en Java. */
CREATE OR ALTER FUNCTION dbo.fn_meses_cobrados (@entrada DATETIME2(0), @hasta DATETIME2(0))
RETURNS INT
AS
BEGIN
    DECLARE @minutos BIGINT = DATEDIFF_BIG(SECOND, @entrada, @hasta) / 60;
    IF @minutos <= 0 RETURN 1;
    RETURN CAST((@minutos + 43199) / 43200 AS INT);
END;
GO

/* Monto de un ticket si sale en @hasta (misma regla que Alquiler.calcularMonto() en Java).
   POR_HORA: bloques de 12 h; si no completa un bloque paga la tarifa base. Con k >= 1 bloques,
             las horas pasadas el último bloque se cobran solo si pasan 30 min (cada fracción =
             hora completa) y el extra nunca supera la tarifa base.
   MENSUAL:  precio pactado x meses x (1 - % descuento). Meses = el mayor entre los contratados
             y los meses iniciados. */
CREATE OR ALTER FUNCTION dbo.fn_calcular_monto (@ticket_id INT, @hasta DATETIME2(0))
RETURNS DECIMAL(10, 2)
AS
BEGIN
    DECLARE @tipo VARCHAR(10), @entrada DATETIME2(0), @base DECIMAL(10, 2), @sobrecargo DECIMAL(10, 2);

    SELECT @tipo = t.tipo_alquiler, @entrada = t.fecha_entrada,
           @base = f.costo_base_12h, @sobrecargo = f.sobrecargo_hora
    FROM dbo.TICKET t
    JOIN dbo.VEHICULO v ON v.placa = t.placa
    JOIN dbo.MODELO mo ON mo.modelo_id = v.modelo_id
    JOIN dbo.TARIFA f ON f.tipo_vehiculo_id = mo.tipo_vehiculo_id
    WHERE t.ticket_id = @ticket_id;

    IF @tipo IS NULL RETURN NULL;

    IF @tipo = 'MENSUAL'
    BEGIN
        DECLARE @precio DECIMAL(10, 2), @porcentaje DECIMAL(5, 2), @contratados INT, @meses INT;
        SELECT @precio = precio_mensual, @porcentaje = porcentaje_descuento, @contratados = meses_contratados
        FROM dbo.ALQUILER_MENSUAL
        WHERE ticket_id = @ticket_id;

        SET @meses = dbo.fn_meses_cobrados(@entrada, @hasta);
        IF @meses < @contratados SET @meses = @contratados;
        RETURN ROUND(@precio * @meses * (100 - @porcentaje) / 100, 2);
    END;

    DECLARE @minutos BIGINT = DATEDIFF_BIG(SECOND, @entrada, @hasta) / 60;   -- minutos completos
    IF @minutos < 0 SET @minutos = 0;

    DECLARE @k BIGINT = @minutos / 720;                                         -- 720 min = 12 h
    IF @k = 0 RETURN @base;

    DECLARE @resto BIGINT = @minutos - @k * 720;
    DECLARE @horas BIGINT = CASE WHEN @resto > 30 THEN (@resto + 59) / 60 ELSE 0 END;
    DECLARE @extra DECIMAL(10, 2) = @horas * @sobrecargo;
    IF @extra > @base SET @extra = @base;
    RETURN @base * @k + @extra;
END;
GO

/* Subtotal antes del descuento (solo el mensual tiene descuento). */
CREATE OR ALTER FUNCTION dbo.fn_calcular_subtotal (@ticket_id INT, @hasta DATETIME2(0))
RETURNS DECIMAL(10, 2)
AS
BEGIN
    DECLARE @tipo VARCHAR(10), @entrada DATETIME2(0);
    SELECT @tipo = tipo_alquiler, @entrada = fecha_entrada FROM dbo.TICKET WHERE ticket_id = @ticket_id;
    IF @tipo IS NULL RETURN NULL;
    IF @tipo = 'POR_HORA' RETURN dbo.fn_calcular_monto(@ticket_id, @hasta);

    DECLARE @precio DECIMAL(10, 2), @contratados INT, @meses INT;
    SELECT @precio = precio_mensual, @contratados = meses_contratados
    FROM dbo.ALQUILER_MENSUAL WHERE ticket_id = @ticket_id;
    SET @meses = dbo.fn_meses_cobrados(@entrada, @hasta);
    IF @meses < @contratados SET @meses = @contratados;
    RETURN ROUND(@precio * @meses, 2);
END;
GO

/* Código visible del espacio: zona + número, ej. A-07. */
CREATE OR ALTER FUNCTION dbo.fn_codigo_espacio (@zona VARCHAR(20), @numero SMALLINT)
RETURNS VARCHAR(30)
AS
BEGIN
    RETURN @zona + '-' + CASE WHEN @numero < 10 THEN '0' ELSE '' END + CAST(@numero AS VARCHAR(5));
END;
GO

/* 1 si el usuario existe, está activo y es ADMIN. */
CREATE OR ALTER FUNCTION dbo.fn_es_admin (@usuario_id INT)
RETURNS BIT
AS
BEGIN
    IF EXISTS (SELECT 1 FROM dbo.USUARIO u JOIN dbo.ROL r ON r.rol_id = u.rol_id
               WHERE u.usuario_id = @usuario_id AND u.activo = 1 AND r.nombre = 'ADMIN')
        RETURN 1;
    RETURN 0;
END;
GO

/* Limpia una placa: mayúsculas, sin guiones ni espacios (igual que Placa.normalizar en Java). */
CREATE OR ALTER FUNCTION dbo.fn_normalizar_placa (@placa VARCHAR(20))
RETURNS VARCHAR(20)
AS
BEGIN
    RETURN REPLACE(REPLACE(UPPER(LTRIM(RTRIM(ISNULL(@placa, '')))), '-', ''), ' ', '');
END;
GO


/* =====================================================================
   2. VISTAS
   ===================================================================== */

/* Ocupación de cada espacio: LIBRE, OCUPADO o INACTIVO. */
CREATE OR ALTER VIEW dbo.v_ocupacion_espacios AS
SELECT e.espacio_id, s.sede_id, s.nombre AS sede, z.zona_id, z.nombre AS zona, e.numero,
       dbo.fn_codigo_espacio(z.nombre, e.numero) AS codigo_espacio,
       tv.tipo_vehiculo_id, tv.nombre AS tipo_vehiculo,
       CAST(CASE WHEN e.activo = 1 AND z.activo = 1 AND s.activo = 1 THEN 1 ELSE 0 END AS BIT) AS activo,
       CASE
           WHEN t.ticket_id IS NOT NULL THEN 'OCUPADO'
           WHEN e.activo = 0 OR z.activo = 0 OR s.activo = 0 THEN 'INACTIVO'
           ELSE 'LIBRE'
       END AS estado,
       t.ticket_id, t.codigo_ticket, t.placa, t.tipo_alquiler
FROM dbo.ESPACIO e
JOIN dbo.ZONA z ON z.zona_id = e.zona_id
JOIN dbo.SEDE s ON s.sede_id = z.sede_id
JOIN dbo.TIPO_VEHICULO tv ON tv.tipo_vehiculo_id = e.tipo_vehiculo_id
LEFT JOIN dbo.TICKET t ON t.espacio_id = e.espacio_id AND t.estado = 'EN_CURSO';
GO

CREATE OR ALTER VIEW dbo.v_espacios_libres AS
SELECT espacio_id, sede_id, sede, zona_id, zona, numero, codigo_espacio, tipo_vehiculo_id, tipo_vehiculo
FROM dbo.v_ocupacion_espacios
WHERE estado = 'LIBRE';
GO

/* Vehículos dentro con su alerta y lo que pagarían ahora (pantalla "Autos dentro"). */
CREATE OR ALTER VIEW dbo.v_vehiculos_dentro AS
SELECT t.ticket_id, t.codigo_ticket, t.placa, tv.nombre AS tipo_vehiculo, ma.nombre AS marca, mo.nombre AS modelo,
       td.codigo AS tipo_documento, c.numero_documento, c.nombre_completo AS cliente,
       z.nombre AS zona, e.numero AS numero_espacio, dbo.fn_codigo_espacio(z.nombre, e.numero) AS codigo_espacio,
       t.tipo_alquiler, t.fecha_entrada,
       CASE WHEN am.ticket_id IS NOT NULL
            THEN DATEADD(DAY, 30 * am.meses_contratados, t.fecha_entrada) END AS fecha_fin,
       DATEDIFF_BIG(SECOND, t.fecha_entrada, SYSDATETIME()) / 60 AS minutos_dentro,
       CASE
           WHEN t.tipo_alquiler = 'MENSUAL' AND SYSDATETIME() > DATEADD(DAY, 30 * am.meses_contratados, t.fecha_entrada)
               THEN 'ABONADO VENCIDO'
           WHEN t.tipo_alquiler = 'MENSUAL' AND DATEADD(DAY, 3, SYSDATETIME()) >= DATEADD(DAY, 30 * am.meses_contratados, t.fecha_entrada)
               THEN 'ABONADO POR VENCER'
           WHEN t.tipo_alquiler = 'MENSUAL' THEN 'ABONADO'
           WHEN DATEDIFF_BIG(SECOND, t.fecha_entrada, SYSDATETIME()) / 60 >= 720 THEN '+12H'
           WHEN DATEDIFF_BIG(SECOND, t.fecha_entrada, SYSDATETIME()) / 60 >= 600 THEN 'POR VENCER'
           ELSE 'OK'
       END AS alerta,
       dbo.fn_calcular_monto(t.ticket_id, SYSDATETIME()) AS monto_actual,
       u.nombre_completo AS registrado_por
FROM dbo.TICKET t
JOIN dbo.VEHICULO v ON v.placa = t.placa
JOIN dbo.MODELO mo ON mo.modelo_id = v.modelo_id
JOIN dbo.MARCA ma ON ma.marca_id = mo.marca_id
JOIN dbo.TIPO_VEHICULO tv ON tv.tipo_vehiculo_id = mo.tipo_vehiculo_id
JOIN dbo.CLIENTE c ON c.cliente_id = t.cliente_id
JOIN dbo.TIPO_DOCUMENTO td ON td.tipo_documento_id = c.tipo_documento_id
JOIN dbo.ESPACIO e ON e.espacio_id = t.espacio_id
JOIN dbo.ZONA z ON z.zona_id = e.zona_id
JOIN dbo.TURNO_CAJA tc ON tc.turno_id = t.turno_entrada_id
JOIN dbo.USUARIO u ON u.usuario_id = tc.usuario_id
LEFT JOIN dbo.ALQUILER_MENSUAL am ON am.ticket_id = t.ticket_id
WHERE t.estado = 'EN_CURSO';
GO

/* Ventas por cliente (reemplaza a la antigua tabla VENTA). */
CREATE OR ALTER VIEW dbo.v_ventas_cliente AS
SELECT c.cliente_id, td.codigo AS tipo_documento, c.numero_documento, c.nombre_completo AS cliente,
       p.pago_id, p.numero_comprobante, p.fecha_pago AS fecha,
       t.ticket_id, t.codigo_ticket, t.placa, t.tipo_alquiler, t.estado AS estado_ticket,
       m.nombre AS metodo_pago,
       CAST(CASE WHEN t.tipo_alquiler = 'MENSUAL' THEN dbo.fn_calcular_subtotal(t.ticket_id, p.fecha_pago)
                 ELSE p.monto_total END AS DECIMAL(10, 2)) AS subtotal,
       CAST(CASE WHEN t.tipo_alquiler = 'MENSUAL' THEN dbo.fn_calcular_subtotal(t.ticket_id, p.fecha_pago) - p.monto_total
                 ELSE 0 END AS DECIMAL(10, 2)) AS descuento,
       p.monto_total AS total
FROM dbo.PAGO p
JOIN dbo.TICKET t ON t.ticket_id = p.ticket_id
JOIN dbo.CLIENTE c ON c.cliente_id = t.cliente_id
JOIN dbo.TIPO_DOCUMENTO td ON td.tipo_documento_id = c.tipo_documento_id
JOIN dbo.METODO_PAGO m ON m.metodo_pago_id = p.metodo_pago_id;
GO

/* Alquileres mensuales con su fecha de fin y situación. */
CREATE OR ALTER VIEW dbo.v_alquileres_mensuales AS
SELECT t.ticket_id, t.codigo_ticket, t.placa, c.cliente_id, c.numero_documento, c.nombre_completo AS cliente,
       dbo.fn_codigo_espacio(z.nombre, e.numero) AS codigo_espacio,
       t.fecha_entrada AS fecha_inicio, am.meses_contratados,
       DATEADD(DAY, 30 * am.meses_contratados, t.fecha_entrada) AS fecha_fin,
       am.precio_mensual, am.porcentaje_descuento,
       CAST(am.precio_mensual * am.meses_contratados AS DECIMAL(10, 2)) AS subtotal_contratado,
       CAST(ROUND(am.precio_mensual * am.meses_contratados * (100 - am.porcentaje_descuento) / 100, 2) AS DECIMAL(10, 2))
           AS total_contratado,
       t.estado,
       CASE
           WHEN t.estado = 'ANULADO' THEN 'ANULADO'
           WHEN t.estado = 'PAGADO' THEN 'FINALIZADO'
           WHEN SYSDATETIME() > DATEADD(DAY, 30 * am.meses_contratados, t.fecha_entrada) THEN 'VENCIDO'
           WHEN DATEADD(DAY, 3, SYSDATETIME()) >= DATEADD(DAY, 30 * am.meses_contratados, t.fecha_entrada) THEN 'POR VENCER'
           ELSE 'VIGENTE'
       END AS situacion,
       p.monto_total AS monto_pagado, p.fecha_pago
FROM dbo.ALQUILER_MENSUAL am
JOIN dbo.TICKET t ON t.ticket_id = am.ticket_id
JOIN dbo.CLIENTE c ON c.cliente_id = t.cliente_id
JOIN dbo.ESPACIO e ON e.espacio_id = t.espacio_id
JOIN dbo.ZONA z ON z.zona_id = e.zona_id
LEFT JOIN dbo.PAGO p ON p.ticket_id = t.ticket_id;
GO

/* Cliente con dirección completa (distrito → provincia → departamento) y teléfono principal. */
CREATE OR ALTER VIEW dbo.v_cliente_detalle AS
SELECT c.cliente_id, td.codigo AS tipo_documento, c.numero_documento, c.nombres, c.apellido_paterno,
       c.apellido_materno, c.nombre_completo, c.direccion,
       d.distrito_id, d.nombre AS distrito, pr.nombre AS provincia, de.nombre AS departamento,
       tp.numero AS telefono_principal,
       (SELECT COUNT(*) FROM dbo.TELEFONO_CLIENTE x WHERE x.cliente_id = c.cliente_id) AS cantidad_telefonos,
       (SELECT COUNT(*) FROM dbo.VEHICULO x WHERE x.cliente_id = c.cliente_id) AS vehiculos_propios,
       c.fecha_registro
FROM dbo.CLIENTE c
JOIN dbo.TIPO_DOCUMENTO td ON td.tipo_documento_id = c.tipo_documento_id
LEFT JOIN dbo.DISTRITO d ON d.distrito_id = c.distrito_id
LEFT JOIN dbo.PROVINCIA pr ON pr.provincia_id = d.provincia_id
LEFT JOIN dbo.DEPARTAMENTO de ON de.departamento_id = pr.departamento_id
LEFT JOIN dbo.TELEFONO_CLIENTE tp ON tp.cliente_id = c.cliente_id AND tp.es_principal = 1;
GO

/* Arqueo de cada turno: lo cobrado por método y la comparación con lo declarado. */
CREATE OR ALTER VIEW dbo.v_arqueo_turno AS
SELECT tc.turno_id, u.usuario_id, u.dni, u.nombre_completo AS cajero, tc.fecha_apertura, tc.fecha_cierre, tc.estado,
       COUNT(p.pago_id) AS cobros,
       CAST(SUM(CASE WHEN m.es_efectivo = 1 THEN p.monto_total ELSE 0 END) AS DECIMAL(10, 2)) AS cobrado_efectivo,
       CAST(SUM(CASE WHEN m.es_efectivo = 0 THEN p.monto_total ELSE 0 END) AS DECIMAL(10, 2)) AS cobrado_digital,
       CAST(ISNULL(SUM(p.monto_total), 0) AS DECIMAL(10, 2)) AS cobrado_total,
       tc.efectivo_sistema, tc.efectivo_declarado, tc.diferencia
FROM dbo.TURNO_CAJA tc
JOIN dbo.USUARIO u ON u.usuario_id = tc.usuario_id
LEFT JOIN dbo.PAGO p ON p.turno_id = tc.turno_id
LEFT JOIN dbo.METODO_PAGO m ON m.metodo_pago_id = p.metodo_pago_id
GROUP BY tc.turno_id, u.usuario_id, u.dni, u.nombre_completo, tc.fecha_apertura, tc.fecha_cierre, tc.estado,
         tc.efectivo_sistema, tc.efectivo_declarado, tc.diferencia;
GO

/* Tarifario vigente. */
CREATE OR ALTER VIEW dbo.v_tarifario AS
SELECT tv.tipo_vehiculo_id, tv.nombre AS tipo_vehiculo, tv.activo, f.tarifa_id,
       f.costo_base_12h, f.sobrecargo_hora, f.tarifa_mensual,
       CAST(CASE WHEN f.tarifa_mensual > 0 THEN 1 ELSE 0 END AS BIT) AS ofrece_mensual
FROM dbo.TIPO_VEHICULO tv
JOIN dbo.TARIFA f ON f.tipo_vehiculo_id = tv.tipo_vehiculo_id;
GO


/* =====================================================================
   3. TRIGGERS
   ===================================================================== */

/* Cada cambio de precios queda en AUDITORIA_TARIFA (quién: SESSION_CONTEXT 'usuario_id'). */
CREATE OR ALTER TRIGGER dbo.TR_TARIFA_auditoria ON dbo.TARIFA AFTER UPDATE AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO dbo.AUDITORIA_TARIFA (tarifa_id, costo_base_anterior, costo_base_nuevo, sobrecargo_anterior,
                                      sobrecargo_nuevo, tarifa_mensual_anterior, tarifa_mensual_nuevo, usuario_id)
    SELECT i.tarifa_id, d.costo_base_12h, i.costo_base_12h, d.sobrecargo_hora, i.sobrecargo_hora,
           d.tarifa_mensual, i.tarifa_mensual, CAST(SESSION_CONTEXT(N'usuario_id') AS INT)
    FROM inserted i
    JOIN deleted d ON d.tarifa_id = i.tarifa_id
    WHERE i.costo_base_12h <> d.costo_base_12h OR i.sobrecargo_hora <> d.sobrecargo_hora
       OR i.tarifa_mensual <> d.tarifa_mensual;
END;
GO

/* Cada corrección del método de pago queda en AUDITORIA_METODO_PAGO. */
CREATE OR ALTER TRIGGER dbo.TR_PAGO_auditoria_metodo ON dbo.PAGO AFTER UPDATE AS
BEGIN
    SET NOCOUNT ON;
    INSERT INTO dbo.AUDITORIA_METODO_PAGO (pago_id, metodo_anterior_id, metodo_nuevo_id, motivo, usuario_id)
    SELECT i.pago_id, d.metodo_pago_id, i.metodo_pago_id,
           CAST(SESSION_CONTEXT(N'motivo') AS VARCHAR(200)), CAST(SESSION_CONTEXT(N'usuario_id') AS INT)
    FROM inserted i
    JOIN deleted d ON d.pago_id = i.pago_id
    WHERE i.metodo_pago_id <> d.metodo_pago_id;
END;
GO

/* Los pagos nunca se borran (son registro contable); para revertir se anula el ticket. */
CREATE OR ALTER TRIGGER dbo.TR_PAGO_no_borrar ON dbo.PAGO INSTEAD OF DELETE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM deleted)
        THROW 50150, N'Los pagos no se pueden eliminar. Si hubo un error, anula el ticket.', 1;
END;
GO

/* El espacio debe ser del mismo tipo que el vehículo y estar activo al ingresar. */
CREATE OR ALTER TRIGGER dbo.TR_TICKET_validar_espacio ON dbo.TICKET AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF NOT (UPDATE(espacio_id) OR UPDATE(placa) OR UPDATE(estado)) RETURN;

    IF EXISTS (SELECT 1
               FROM inserted i
               JOIN dbo.ESPACIO e ON e.espacio_id = i.espacio_id
               JOIN dbo.VEHICULO v ON v.placa = i.placa
               JOIN dbo.MODELO mo ON mo.modelo_id = v.modelo_id
               WHERE i.estado = 'EN_CURSO' AND e.tipo_vehiculo_id <> mo.tipo_vehiculo_id)
        THROW 50120, N'El espacio elegido es para otro tipo de vehículo.', 1;

    IF EXISTS (SELECT 1
               FROM inserted i
               JOIN dbo.ESPACIO e ON e.espacio_id = i.espacio_id
               JOIN dbo.ZONA z ON z.zona_id = e.zona_id
               JOIN dbo.SEDE s ON s.sede_id = z.sede_id
               WHERE i.estado = 'EN_CURSO' AND (e.activo = 0 OR z.activo = 0 OR s.activo = 0))
        THROW 50121, N'El espacio elegido está desactivado.', 1;
END;
GO

/* ALQUILER_MENSUAL solo puede colgar de un ticket MENSUAL. */
CREATE OR ALTER TRIGGER dbo.TR_ALQUILER_MENSUAL_validar ON dbo.ALQUILER_MENSUAL AFTER INSERT, UPDATE AS
BEGIN
    SET NOCOUNT ON;
    IF EXISTS (SELECT 1 FROM inserted i JOIN dbo.TICKET t ON t.ticket_id = i.ticket_id
               WHERE t.tipo_alquiler <> 'MENSUAL')
        THROW 50122, N'Solo un ticket MENSUAL puede tener datos de alquiler mensual.', 1;
END;
GO


/* =====================================================================
   4. PROCEDIMIENTOS — patrón de transacción
   Cada procedimiento que escribe en varias tablas usa:
     - BEGIN TRANSACTION si nadie abrió una, o SAVE TRANSACTION si ya hay una abierta
       (así se puede probar dentro de una transacción que luego se deshace).
     - En el CATCH deshace solo lo suyo y vuelve a lanzar el error (THROW).
   ===================================================================== */


/* ---------- 4.1 Turnos de caja ---------- */

CREATE OR ALTER PROCEDURE dbo.sp_turno_abrir
    @usuario_id     INT,
    @fecha_apertura DATETIME2(0) = NULL,          -- NULL = ahora (Java envía su reloj)
    @turno_id       INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.USUARIO WHERE usuario_id = @usuario_id AND activo = 1)
        THROW 50101, N'El usuario no existe o está inactivo.', 1;
    IF EXISTS (SELECT 1 FROM dbo.TURNO_CAJA WHERE usuario_id = @usuario_id AND fecha_cierre IS NULL)
        THROW 50102, N'El usuario ya tiene un turno abierto.', 1;

    INSERT INTO dbo.TURNO_CAJA (usuario_id, fecha_apertura)
    VALUES (@usuario_id, ISNULL(@fecha_apertura, SYSDATETIME()));
    SET @turno_id = SCOPE_IDENTITY();
END;
GO

/* Cierra el turno: el efectivo del sistema lo calcula la base (pagos en efectivo del turno). */
CREATE OR ALTER PROCEDURE dbo.sp_turno_cerrar
    @turno_id           INT,
    @efectivo_declarado DECIMAL(10, 2),
    @fecha_cierre       DATETIME2(0) = NULL,
    @efectivo_sistema   DECIMAL(10, 2) = NULL OUTPUT,
    @diferencia         DECIMAL(10, 2) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION sp_turno_cerrar;

        DECLARE @apertura DATETIME2(0);
        SELECT @apertura = fecha_apertura
        FROM dbo.TURNO_CAJA WITH (UPDLOCK, HOLDLOCK)
        WHERE turno_id = @turno_id AND fecha_cierre IS NULL;

        IF @apertura IS NULL
            THROW 50103, N'El turno no existe o ya está cerrado.', 1;
        IF @efectivo_declarado IS NULL OR @efectivo_declarado < 0
            THROW 50001, N'El efectivo declarado no puede ser negativo.', 1;

        SET @fecha_cierre = ISNULL(@fecha_cierre, SYSDATETIME());
        IF @fecha_cierre < @apertura SET @fecha_cierre = @apertura;

        SELECT @efectivo_sistema = CAST(ISNULL(SUM(p.monto_total), 0) AS DECIMAL(10, 2))
        FROM dbo.PAGO p
        JOIN dbo.METODO_PAGO m ON m.metodo_pago_id = p.metodo_pago_id
        WHERE p.turno_id = @turno_id AND m.es_efectivo = 1;

        UPDATE dbo.TURNO_CAJA
        SET fecha_cierre = @fecha_cierre, efectivo_sistema = @efectivo_sistema,
            efectivo_declarado = @efectivo_declarado
        WHERE turno_id = @turno_id;

        SET @diferencia = @efectivo_declarado - @efectivo_sistema;

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1 OR (@tc = 0 AND XACT_STATE() = 1) ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 ROLLBACK TRANSACTION sp_turno_cerrar;
        THROW;
    END CATCH;
END;
GO


/* ---------- 4.2 Clientes y teléfonos ---------- */

/* Agrega un teléfono. El primero queda como principal; si se marca principal, los demás dejan de serlo. */
CREATE OR ALTER PROCEDURE dbo.sp_telefono_agregar
    @cliente_id   INT,
    @numero       VARCHAR(12),
    @tipo         VARCHAR(10) = NULL,              -- NULL = se deduce (9 dígitos empezando en 9 = CELULAR)
    @es_principal BIT = 0,
    @telefono_id  INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION sp_telefono_agregar;

        SET @numero = REPLACE(REPLACE(LTRIM(RTRIM(ISNULL(@numero, ''))), ' ', ''), '-', '');
        IF NOT EXISTS (SELECT 1 FROM dbo.CLIENTE WHERE cliente_id = @cliente_id)
            THROW 50010, N'El cliente no existe.', 1;
        IF @numero = '' OR @numero LIKE '%[^0-9]%'
            THROW 50011, N'El teléfono solo debe tener números.', 1;
        IF EXISTS (SELECT 1 FROM dbo.TELEFONO_CLIENTE WHERE cliente_id = @cliente_id AND numero = @numero)
            THROW 50012, N'El cliente ya tiene registrado ese teléfono.', 1;

        IF @tipo IS NULL
            SET @tipo = CASE WHEN LEN(@numero) = 9 AND LEFT(@numero, 1) = '9' THEN 'CELULAR' ELSE 'FIJO' END;
        IF NOT EXISTS (SELECT 1 FROM dbo.TELEFONO_CLIENTE WHERE cliente_id = @cliente_id)
            SET @es_principal = 1;
        IF @es_principal = 1
            UPDATE dbo.TELEFONO_CLIENTE SET es_principal = 0 WHERE cliente_id = @cliente_id AND es_principal = 1;

        INSERT INTO dbo.TELEFONO_CLIENTE (cliente_id, numero, tipo, es_principal)
        VALUES (@cliente_id, @numero, @tipo, @es_principal);
        SET @telefono_id = SCOPE_IDENTITY();

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1 OR (@tc = 0 AND XACT_STATE() = 1) ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 ROLLBACK TRANSACTION sp_telefono_agregar;
        IF ERROR_NUMBER() = 547
            THROW 50013, N'Teléfono no válido: celular de 9 dígitos que empieza en 9, o fijo de 6 a 9 dígitos.', 1;
        THROW;
    END CATCH;
END;
GO

/* Quita un teléfono; si era el principal, el más antiguo que quede pasa a ser principal. */
CREATE OR ALTER PROCEDURE dbo.sp_telefono_eliminar
    @telefono_id INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION sp_telefono_eliminar;

        DECLARE @cliente_id INT, @era_principal BIT;
        SELECT @cliente_id = cliente_id, @era_principal = es_principal
        FROM dbo.TELEFONO_CLIENTE WHERE telefono_id = @telefono_id;
        IF @cliente_id IS NULL
            THROW 50014, N'El teléfono no existe.', 1;

        DELETE FROM dbo.TELEFONO_CLIENTE WHERE telefono_id = @telefono_id;

        IF @era_principal = 1
            UPDATE dbo.TELEFONO_CLIENTE SET es_principal = 1
            WHERE telefono_id = (SELECT MIN(telefono_id) FROM dbo.TELEFONO_CLIENTE WHERE cliente_id = @cliente_id);

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1 OR (@tc = 0 AND XACT_STATE() = 1) ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 ROLLBACK TRANSACTION sp_telefono_eliminar;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_telefono_marcar_principal
    @telefono_id INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION sp_telefono_principal;

        DECLARE @cliente_id INT = (SELECT cliente_id FROM dbo.TELEFONO_CLIENTE WHERE telefono_id = @telefono_id);
        IF @cliente_id IS NULL
            THROW 50014, N'El teléfono no existe.', 1;

        UPDATE dbo.TELEFONO_CLIENTE SET es_principal = 0 WHERE cliente_id = @cliente_id AND es_principal = 1;
        UPDATE dbo.TELEFONO_CLIENTE SET es_principal = 1 WHERE telefono_id = @telefono_id;

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1 OR (@tc = 0 AND XACT_STATE() = 1) ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 ROLLBACK TRANSACTION sp_telefono_principal;
        THROW;
    END CATCH;
END;
GO

/* Registra un cliente (y opcionalmente su primer teléfono). */
CREATE OR ALTER PROCEDURE dbo.sp_cliente_registrar
    @tipo_documento   VARCHAR(10),                 -- código: DNI, CE, PAS
    @numero_documento VARCHAR(12),
    @nombres          VARCHAR(60),
    @apellido_paterno VARCHAR(40),
    @apellido_materno VARCHAR(40) = NULL,
    @direccion        VARCHAR(150) = NULL,
    @distrito_id      CHAR(6) = NULL,
    @telefono         VARCHAR(12) = NULL,
    @fecha_registro   DATETIME2(0) = NULL,
    @cliente_id       INT OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION sp_cliente_registrar;

        DECLARE @tipo_id INT = (SELECT tipo_documento_id FROM dbo.TIPO_DOCUMENTO
                                WHERE codigo = UPPER(LTRIM(RTRIM(@tipo_documento))));
        SET @numero_documento = UPPER(REPLACE(LTRIM(RTRIM(ISNULL(@numero_documento, ''))), ' ', ''));
        SET @nombres = LTRIM(RTRIM(ISNULL(@nombres, '')));
        SET @apellido_paterno = LTRIM(RTRIM(ISNULL(@apellido_paterno, '')));
        SET @apellido_materno = NULLIF(LTRIM(RTRIM(@apellido_materno)), '');
        SET @direccion = NULLIF(LTRIM(RTRIM(@direccion)), '');

        IF @tipo_id IS NULL
            THROW 50020, N'Tipo de documento no válido (use DNI, CE o PAS).', 1;
        IF dbo.fn_documento_valido(@tipo_id, @numero_documento) = 0
            THROW 50021, N'El número de documento no tiene el formato correcto para su tipo.', 1;
        IF EXISTS (SELECT 1 FROM dbo.CLIENTE WHERE tipo_documento_id = @tipo_id AND numero_documento = @numero_documento)
            THROW 50022, N'Ya existe un cliente con ese documento.', 1;
        IF @nombres = '' OR @apellido_paterno = ''
            THROW 50023, N'Ingresa los nombres y el apellido paterno del cliente.', 1;
        IF @direccion IS NOT NULL AND @distrito_id IS NULL
            THROW 50024, N'Si registras una dirección, elige también el distrito.', 1;
        IF @distrito_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.DISTRITO WHERE distrito_id = @distrito_id)
            THROW 50025, N'El distrito no existe.', 1;

        INSERT INTO dbo.CLIENTE (tipo_documento_id, numero_documento, nombres, apellido_paterno, apellido_materno,
                                 direccion, distrito_id, fecha_registro)
        VALUES (@tipo_id, @numero_documento, @nombres, @apellido_paterno, @apellido_materno,
                @direccion, @distrito_id, ISNULL(@fecha_registro, SYSDATETIME()));
        SET @cliente_id = SCOPE_IDENTITY();

        IF NULLIF(LTRIM(RTRIM(@telefono)), '') IS NOT NULL
            EXEC dbo.sp_telefono_agregar @cliente_id = @cliente_id, @numero = @telefono, @es_principal = 1;

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1 OR (@tc = 0 AND XACT_STATE() = 1) ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 ROLLBACK TRANSACTION sp_cliente_registrar;
        THROW;
    END CATCH;
END;
GO

/* Actualiza nombres y dirección (el documento no cambia: identifica al cliente). */
CREATE OR ALTER PROCEDURE dbo.sp_cliente_actualizar
    @cliente_id       INT,
    @nombres          VARCHAR(60),
    @apellido_paterno VARCHAR(40),
    @apellido_materno VARCHAR(40) = NULL,
    @direccion        VARCHAR(150) = NULL,
    @distrito_id      CHAR(6) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET @nombres = LTRIM(RTRIM(ISNULL(@nombres, '')));
    SET @apellido_paterno = LTRIM(RTRIM(ISNULL(@apellido_paterno, '')));
    SET @apellido_materno = NULLIF(LTRIM(RTRIM(@apellido_materno)), '');
    SET @direccion = NULLIF(LTRIM(RTRIM(@direccion)), '');

    IF NOT EXISTS (SELECT 1 FROM dbo.CLIENTE WHERE cliente_id = @cliente_id)
        THROW 50010, N'El cliente no existe.', 1;
    IF @nombres = '' OR @apellido_paterno = ''
        THROW 50023, N'Ingresa los nombres y el apellido paterno del cliente.', 1;
    IF @direccion IS NOT NULL AND @distrito_id IS NULL
        THROW 50024, N'Si registras una dirección, elige también el distrito.', 1;

    UPDATE dbo.CLIENTE
    SET nombres = @nombres, apellido_paterno = @apellido_paterno, apellido_materno = @apellido_materno,
        direccion = @direccion, distrito_id = @distrito_id
    WHERE cliente_id = @cliente_id;
END;
GO

/* Solo se elimina un cliente sin historial (tickets) ni vehículos a su nombre. */
CREATE OR ALTER PROCEDURE dbo.sp_cliente_eliminar
    @cliente_id INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.CLIENTE WHERE cliente_id = @cliente_id)
        THROW 50010, N'El cliente no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.TICKET WHERE cliente_id = @cliente_id)
        THROW 50026, N'No se puede eliminar: el cliente tiene alquileres registrados.', 1;
    IF EXISTS (SELECT 1 FROM dbo.VEHICULO WHERE cliente_id = @cliente_id)
        THROW 50027, N'No se puede eliminar: el cliente es propietario de vehículos registrados.', 1;

    DELETE FROM dbo.CLIENTE WHERE cliente_id = @cliente_id;   -- sus teléfonos se borran en cascada
END;
GO


/* ---------- 4.3 Vehículos ---------- */

/* Registra el vehículo o corrige su modelo. El propietario solo se asigna si no tenía. */
CREATE OR ALTER PROCEDURE dbo.sp_vehiculo_registrar
    @placa      VARCHAR(20),
    @modelo_id  INT,
    @cliente_id INT = NULL,
    @fecha      DATETIME2(0) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET @placa = dbo.fn_normalizar_placa(@placa);
    IF LEN(@placa) < 3 OR LEN(@placa) > 10 OR @placa LIKE '%[^0-9A-Z]%'
        THROW 50030, N'La placa no es válida (de 3 a 10 letras o números).', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.MODELO WHERE modelo_id = @modelo_id)
        THROW 50031, N'El modelo de vehículo no existe.', 1;
    IF @cliente_id IS NOT NULL AND NOT EXISTS (SELECT 1 FROM dbo.CLIENTE WHERE cliente_id = @cliente_id)
        THROW 50010, N'El cliente no existe.', 1;

    IF EXISTS (SELECT 1 FROM dbo.VEHICULO WHERE placa = @placa)
    BEGIN
        IF EXISTS (SELECT 1 FROM dbo.TICKET WHERE placa = @placa AND estado = 'EN_CURSO')
           AND EXISTS (SELECT 1 FROM dbo.VEHICULO v JOIN dbo.MODELO a ON a.modelo_id = v.modelo_id
                       JOIN dbo.MODELO b ON b.modelo_id = @modelo_id
                       WHERE v.placa = @placa AND a.tipo_vehiculo_id <> b.tipo_vehiculo_id)
            THROW 50032, N'No se puede cambiar el tipo del vehículo mientras está dentro de la cochera.', 1;

        UPDATE dbo.VEHICULO
        SET modelo_id = @modelo_id, cliente_id = ISNULL(cliente_id, @cliente_id)
        WHERE placa = @placa;
    END
    ELSE
        INSERT INTO dbo.VEHICULO (placa, modelo_id, cliente_id, fecha_registro)
        VALUES (@placa, @modelo_id, @cliente_id, ISNULL(@fecha, SYSDATETIME()));
END;
GO


/* ---------- 4.4 Operación: entrada, cobro, anulación y corrección ---------- */

/* ENTRADA: registra (o corrige) el vehículo, crea el ticket con su espacio y, si es mensual,
   el alquiler mensual con el precio y el descuento pactados. Todo o nada. */
CREATE OR ALTER PROCEDURE dbo.sp_checkin
    @placa                VARCHAR(20),
    @modelo_id            INT,
    @cliente_id           INT,
    @espacio_id           INT,
    @turno_id             INT,
    @tipo_alquiler        VARCHAR(10) = 'POR_HORA',
    @meses                TINYINT = 1,
    @porcentaje_descuento DECIMAL(5, 2) = 10,
    @observacion          VARCHAR(200) = NULL,
    @fecha_entrada        DATETIME2(0) = NULL,
    @ticket_id            INT = NULL OUTPUT,
    @codigo_ticket        CHAR(14) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION sp_checkin;

        SET @placa = dbo.fn_normalizar_placa(@placa);
        SET @tipo_alquiler = UPPER(ISNULL(@tipo_alquiler, 'POR_HORA'));
        SET @fecha_entrada = ISNULL(@fecha_entrada, SYSDATETIME());

        IF NOT EXISTS (SELECT 1 FROM dbo.TURNO_CAJA WHERE turno_id = @turno_id AND fecha_cierre IS NULL)
            THROW 50104, N'No tienes un turno abierto. Abre tu turno antes de registrar entradas.', 1;
        IF NOT EXISTS (SELECT 1 FROM dbo.CLIENTE WHERE cliente_id = @cliente_id)
            THROW 50010, N'El cliente no existe.', 1;
        IF @tipo_alquiler NOT IN ('POR_HORA', 'MENSUAL')
            THROW 50040, N'Tipo de alquiler no válido (POR_HORA o MENSUAL).', 1;
        IF EXISTS (SELECT 1 FROM dbo.TICKET WITH (UPDLOCK, HOLDLOCK) WHERE placa = @placa AND estado = 'EN_CURSO')
            THROW 50105, N'Esta placa ya tiene un alquiler activo. Realiza la salida primero.', 1;

        DECLARE @estado_espacio VARCHAR(10), @tipo_espacio INT;
        SELECT @estado_espacio = estado, @tipo_espacio = tipo_vehiculo_id
        FROM dbo.v_ocupacion_espacios WHERE espacio_id = @espacio_id;
        IF @estado_espacio IS NULL
            THROW 50106, N'El espacio no existe.', 1;
        IF @estado_espacio = 'OCUPADO'
            THROW 50107, N'El espacio ya está ocupado. Elige otro.', 1;
        IF @estado_espacio = 'INACTIVO'
            THROW 50121, N'El espacio elegido está desactivado.', 1;

        DECLARE @tipo_modelo INT = (SELECT tipo_vehiculo_id FROM dbo.MODELO WHERE modelo_id = @modelo_id);
        IF @tipo_modelo IS NULL
            THROW 50031, N'El modelo de vehículo no existe.', 1;
        IF @tipo_modelo <> @tipo_espacio
            THROW 50120, N'El espacio elegido es para otro tipo de vehículo.', 1;

        DECLARE @tarifa_mensual DECIMAL(10, 2) = (SELECT tarifa_mensual FROM dbo.TARIFA WHERE tipo_vehiculo_id = @tipo_modelo);
        IF @tipo_alquiler = 'MENSUAL' AND ISNULL(@tarifa_mensual, 0) <= 0
            THROW 50108, N'Este tipo de vehículo no tiene tarifa mensual.', 1;
        IF @tipo_alquiler = 'MENSUAL' AND (@meses IS NULL OR @meses < 1 OR @meses > 12)
            THROW 50041, N'Los meses contratados deben estar entre 1 y 12.', 1;

        -- Vehículo: se registra o se corrige su modelo (el que lo trae queda como propietario si no tenía).
        EXEC dbo.sp_vehiculo_registrar @placa = @placa, @modelo_id = @modelo_id, @cliente_id = @cliente_id,
                                       @fecha = @fecha_entrada;

        -- Correlativo TK-AAAA-NNNNNN sin duplicados aunque cobren dos cajeros a la vez.
        EXEC sp_getapplock @Resource = 'correlativo_ticket', @LockMode = 'Exclusive',
                           @LockOwner = 'Transaction', @LockTimeout = 10000;
        DECLARE @anio CHAR(4) = CAST(YEAR(@fecha_entrada) AS CHAR(4));
        DECLARE @n INT = ISNULL((SELECT MAX(CAST(RIGHT(codigo_ticket, 6) AS INT)) FROM dbo.TICKET
                                 WHERE codigo_ticket LIKE 'TK-' + @anio + '-%'), 0) + 1;
        SET @codigo_ticket = 'TK-' + @anio + '-' + RIGHT('000000' + CAST(@n AS VARCHAR(6)), 6);

        INSERT INTO dbo.TICKET (codigo_ticket, placa, cliente_id, espacio_id, turno_entrada_id, tipo_alquiler,
                                fecha_entrada, observacion, estado)
        VALUES (@codigo_ticket, @placa, @cliente_id, @espacio_id, @turno_id, @tipo_alquiler,
                @fecha_entrada, NULLIF(LTRIM(RTRIM(@observacion)), ''), 'EN_CURSO');
        SET @ticket_id = SCOPE_IDENTITY();

        IF @tipo_alquiler = 'MENSUAL'
            INSERT INTO dbo.ALQUILER_MENSUAL (ticket_id, meses_contratados, precio_mensual, porcentaje_descuento)
            VALUES (@ticket_id, @meses, @tarifa_mensual, ISNULL(@porcentaje_descuento, 10));

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1 OR (@tc = 0 AND XACT_STATE() = 1) ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 ROLLBACK TRANSACTION sp_checkin;
        THROW;
    END CATCH;
END;
GO

/* SALIDA Y COBRO: la base calcula el monto (fn_calcular_monto). Si Java envía su cálculo
   (@monto_esperado) y no coincide, se rechaza para evitar cobros distintos. */
CREATE OR ALTER PROCEDURE dbo.sp_cobrar
    @ticket_id          INT,
    @turno_id           INT,
    @metodo_pago_id     INT,
    @monto_recibido     DECIMAL(10, 2) = NULL,     -- solo efectivo; NULL = paga exacto
    @monto_esperado     DECIMAL(10, 2) = NULL,     -- monto que calculó Java (control)
    @fecha_pago         DATETIME2(0) = NULL,
    @pago_id            INT = NULL OUTPUT,
    @numero_comprobante CHAR(11) = NULL OUTPUT,
    @monto_total        DECIMAL(10, 2) = NULL OUTPUT,
    @vuelto             DECIMAL(10, 2) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION sp_cobrar;

        DECLARE @estado VARCHAR(10), @entrada DATETIME2(0);
        SELECT @estado = estado, @entrada = fecha_entrada
        FROM dbo.TICKET WITH (UPDLOCK, HOLDLOCK)
        WHERE ticket_id = @ticket_id;

        IF @estado IS NULL
            THROW 50110, N'El ticket no existe.', 1;
        IF @estado <> 'EN_CURSO'
            THROW 50111, N'El ticket ya no está EN_CURSO (ya fue cobrado o anulado).', 1;
        IF NOT EXISTS (SELECT 1 FROM dbo.TURNO_CAJA WHERE turno_id = @turno_id AND fecha_cierre IS NULL)
            THROW 50104, N'No tienes un turno abierto. Abre tu turno antes de cobrar.', 1;

        DECLARE @es_efectivo BIT = (SELECT es_efectivo FROM dbo.METODO_PAGO WHERE metodo_pago_id = @metodo_pago_id);
        IF @es_efectivo IS NULL
            THROW 50050, N'Método de pago no válido.', 1;

        SET @fecha_pago = ISNULL(@fecha_pago, SYSDATETIME());
        IF @fecha_pago < @entrada
            THROW 50112, N'La fecha de salida no puede ser anterior a la de entrada.', 1;

        SET @monto_total = dbo.fn_calcular_monto(@ticket_id, @fecha_pago);
        IF @monto_esperado IS NOT NULL AND ABS(@monto_esperado - @monto_total) > 0.01
        BEGIN
            DECLARE @msg NVARCHAR(200) = N'El monto calculado por la aplicación (S/ ' + CAST(@monto_esperado AS NVARCHAR(20))
                + N') no coincide con el de la base (S/ ' + CAST(@monto_total AS NVARCHAR(20)) + N').';
            THROW 50113, @msg, 1;
        END;

        IF @es_efectivo = 0 OR @monto_recibido IS NULL SET @monto_recibido = @monto_total;
        IF @monto_recibido < @monto_total
            THROW 50114, N'El monto recibido es menor que el total a pagar.', 1;

        -- Código interno de cobro NV01-NNNNNN (no es comprobante SUNAT).
        EXEC sp_getapplock @Resource = 'correlativo_pago', @LockMode = 'Exclusive',
                           @LockOwner = 'Transaction', @LockTimeout = 10000;
        DECLARE @n INT = ISNULL((SELECT MAX(CAST(RIGHT(numero_comprobante, 6) AS INT)) FROM dbo.PAGO), 0) + 1;
        SET @numero_comprobante = 'NV01-' + RIGHT('000000' + CAST(@n AS VARCHAR(6)), 6);

        INSERT INTO dbo.PAGO (ticket_id, turno_id, metodo_pago_id, numero_comprobante, monto_total,
                              monto_recibido, fecha_pago)
        VALUES (@ticket_id, @turno_id, @metodo_pago_id, @numero_comprobante, @monto_total,
                @monto_recibido, @fecha_pago);
        SET @pago_id = SCOPE_IDENTITY();
        SET @vuelto = @monto_recibido - @monto_total;

        UPDATE dbo.TICKET SET estado = 'PAGADO' WHERE ticket_id = @ticket_id;

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1 OR (@tc = 0 AND XACT_STATE() = 1) ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 ROLLBACK TRANSACTION sp_cobrar;
        THROW;
    END CATCH;
END;
GO

/* Anulación (solo administrador): el ticket pasa a ANULADO y queda quién y por qué.
   Si ya estaba pagado, el pago se conserva como registro histórico. */
CREATE OR ALTER PROCEDURE dbo.sp_anular_ticket
    @ticket_id  INT,
    @usuario_id INT,
    @motivo     VARCHAR(200),
    @fecha      DATETIME2(0) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION sp_anular_ticket;

        IF dbo.fn_es_admin(@usuario_id) = 0
            THROW 50130, N'Solo un administrador activo puede anular tickets.', 1;
        SET @motivo = LTRIM(RTRIM(ISNULL(@motivo, '')));
        IF LEN(@motivo) < 5
            THROW 50131, N'Escribe el motivo de la anulación (mínimo 5 caracteres).', 1;

        DECLARE @estado VARCHAR(10) = (SELECT estado FROM dbo.TICKET WITH (UPDLOCK, HOLDLOCK) WHERE ticket_id = @ticket_id);
        IF @estado IS NULL
            THROW 50110, N'El ticket no existe.', 1;
        IF @estado = 'ANULADO'
            THROW 50132, N'El ticket ya está anulado.', 1;

        UPDATE dbo.TICKET SET estado = 'ANULADO' WHERE ticket_id = @ticket_id;
        INSERT INTO dbo.ANULACION (ticket_id, usuario_id, motivo, fecha)
        VALUES (@ticket_id, @usuario_id, @motivo, ISNULL(@fecha, SYSDATETIME()));

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1 OR (@tc = 0 AND XACT_STATE() = 1) ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 ROLLBACK TRANSACTION sp_anular_ticket;
        THROW;
    END CATCH;
END;
GO

/* Corrección del método de pago, auditada por el trigger. La puede hacer un administrador
   o el cajero dueño del turno en el que se cobró, mientras ese turno siga abierto. */
CREATE OR ALTER PROCEDURE dbo.sp_pago_cambiar_metodo
    @pago_id        INT,
    @metodo_pago_id INT,
    @usuario_id     INT,
    @motivo         VARCHAR(200) = N'Corrección del método de pago'
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION sp_pago_cambiar_metodo;

        IF NOT EXISTS (SELECT 1 FROM dbo.PAGO WHERE pago_id = @pago_id)
            THROW 50051, N'El pago no existe.', 1;
        IF dbo.fn_es_admin(@usuario_id) = 0
           AND NOT EXISTS (SELECT 1 FROM dbo.PAGO p JOIN dbo.TURNO_CAJA tc ON tc.turno_id = p.turno_id
                           WHERE p.pago_id = @pago_id AND tc.usuario_id = @usuario_id AND tc.fecha_cierre IS NULL)
            THROW 50133, N'Solo un administrador, o el cajero con su turno aún abierto, puede corregir el método de pago.', 1;
        DECLARE @es_efectivo BIT = (SELECT es_efectivo FROM dbo.METODO_PAGO WHERE metodo_pago_id = @metodo_pago_id);
        IF @es_efectivo IS NULL
            THROW 50050, N'Método de pago no válido.', 1;

        EXEC sp_set_session_context @key = N'usuario_id', @value = @usuario_id;
        EXEC sp_set_session_context @key = N'motivo', @value = @motivo;

        UPDATE dbo.PAGO
        SET metodo_pago_id = @metodo_pago_id,
            monto_recibido = CASE WHEN @es_efectivo = 0 THEN monto_total ELSE monto_recibido END
        WHERE pago_id = @pago_id;

        EXEC sp_set_session_context @key = N'usuario_id', @value = NULL;
        EXEC sp_set_session_context @key = N'motivo', @value = NULL;

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        EXEC sp_set_session_context @key = N'usuario_id', @value = NULL;
        EXEC sp_set_session_context @key = N'motivo', @value = NULL;
        IF XACT_STATE() = -1 OR (@tc = 0 AND XACT_STATE() = 1) ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 ROLLBACK TRANSACTION sp_pago_cambiar_metodo;
        THROW;
    END CATCH;
END;
GO


/* ---------- 4.5 Catálogos: tipos de vehículo, tarifas, marcas y modelos ---------- */

/* Nuevo tipo de vehículo con su tarifa y su modelo "Genérico" (marca Desconocido). */
CREATE OR ALTER PROCEDURE dbo.sp_tipo_vehiculo_agregar
    @nombre           VARCHAR(60),
    @costo_base_12h   DECIMAL(10, 2),
    @sobrecargo_hora  DECIMAL(10, 2),
    @tarifa_mensual   DECIMAL(10, 2) = 0,
    @tipo_vehiculo_id INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION sp_tipo_vehiculo_agregar;

        SET @nombre = LTRIM(RTRIM(ISNULL(@nombre, '')));
        IF @nombre = ''
            THROW 50060, N'Escribe el nombre del tipo de vehículo.', 1;
        IF EXISTS (SELECT 1 FROM dbo.TIPO_VEHICULO WHERE nombre = @nombre)
            THROW 50061, N'Ya existe un tipo de vehículo con ese nombre.', 1;
        IF @costo_base_12h < 0 OR @sobrecargo_hora < 0 OR ISNULL(@tarifa_mensual, 0) < 0
            THROW 50062, N'Las tarifas no pueden ser negativas.', 1;

        INSERT INTO dbo.TIPO_VEHICULO (nombre) VALUES (@nombre);
        SET @tipo_vehiculo_id = SCOPE_IDENTITY();

        INSERT INTO dbo.TARIFA (tipo_vehiculo_id, costo_base_12h, sobrecargo_hora, tarifa_mensual)
        VALUES (@tipo_vehiculo_id, @costo_base_12h, @sobrecargo_hora, ISNULL(@tarifa_mensual, 0));

        DECLARE @marca_id INT = (SELECT marca_id FROM dbo.MARCA WHERE nombre = 'Desconocido');
        IF @marca_id IS NULL
        BEGIN
            INSERT INTO dbo.MARCA (nombre) VALUES ('Desconocido');
            SET @marca_id = SCOPE_IDENTITY();
        END;
        INSERT INTO dbo.MODELO (marca_id, nombre, tipo_vehiculo_id)
        VALUES (@marca_id, LEFT('Genérico - ' + @nombre, 60), @tipo_vehiculo_id);

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1 OR (@tc = 0 AND XACT_STATE() = 1) ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 ROLLBACK TRANSACTION sp_tipo_vehiculo_agregar;
        THROW;
    END CATCH;
END;
GO

/* Cambio de precios (solo administrador); el trigger guarda la auditoría. */
CREATE OR ALTER PROCEDURE dbo.sp_tarifa_actualizar
    @tipo_vehiculo_id INT,
    @costo_base_12h   DECIMAL(10, 2),
    @sobrecargo_hora  DECIMAL(10, 2),
    @tarifa_mensual   DECIMAL(10, 2),
    @usuario_id       INT
AS
BEGIN
    SET NOCOUNT ON;
    IF dbo.fn_es_admin(@usuario_id) = 0
        THROW 50134, N'Solo un administrador activo puede cambiar las tarifas.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.TARIFA WHERE tipo_vehiculo_id = @tipo_vehiculo_id)
        THROW 50063, N'El tipo de vehículo no existe.', 1;
    IF @costo_base_12h < 0 OR @sobrecargo_hora < 0 OR @tarifa_mensual < 0
        THROW 50062, N'Las tarifas no pueden ser negativas.', 1;

    EXEC sp_set_session_context @key = N'usuario_id', @value = @usuario_id;
    UPDATE dbo.TARIFA
    SET costo_base_12h = @costo_base_12h, sobrecargo_hora = @sobrecargo_hora, tarifa_mensual = @tarifa_mensual
    WHERE tipo_vehiculo_id = @tipo_vehiculo_id;
    EXEC sp_set_session_context @key = N'usuario_id', @value = NULL;
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_marca_agregar
    @nombre   VARCHAR(60),
    @marca_id INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @nombre = LTRIM(RTRIM(ISNULL(@nombre, '')));
    IF @nombre = ''
        THROW 50064, N'Escribe el nombre de la marca.', 1;
    IF EXISTS (SELECT 1 FROM dbo.MARCA WHERE nombre = @nombre)
        THROW 50065, N'La marca ya existe.', 1;
    INSERT INTO dbo.MARCA (nombre) VALUES (@nombre);
    SET @marca_id = SCOPE_IDENTITY();
END;
GO

/* Borra la marca y sus modelos, solo si ningún vehículo los usa. */
CREATE OR ALTER PROCEDURE dbo.sp_marca_eliminar
    @marca_id INT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @tc INT = @@TRANCOUNT;
    BEGIN TRY
        IF @tc = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION sp_marca_eliminar;

        DECLARE @nombre VARCHAR(60) = (SELECT nombre FROM dbo.MARCA WHERE marca_id = @marca_id);
        IF @nombre IS NULL
            THROW 50066, N'La marca no existe.', 1;
        IF @nombre = 'Desconocido'
            THROW 50067, N'La marca "Desconocido" no se puede eliminar.', 1;
        IF EXISTS (SELECT 1 FROM dbo.VEHICULO v JOIN dbo.MODELO m ON m.modelo_id = v.modelo_id WHERE m.marca_id = @marca_id)
            THROW 50068, N'No se puede eliminar: hay vehículos registrados con modelos de esta marca.', 1;

        DELETE FROM dbo.MODELO WHERE marca_id = @marca_id;
        DELETE FROM dbo.MARCA WHERE marca_id = @marca_id;

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1 OR (@tc = 0 AND XACT_STATE() = 1) ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 ROLLBACK TRANSACTION sp_marca_eliminar;
        THROW;
    END CATCH;
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_modelo_agregar
    @marca_id         INT,
    @nombre           VARCHAR(60),
    @tipo_vehiculo_id INT,
    @modelo_id        INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @nombre = LTRIM(RTRIM(ISNULL(@nombre, '')));
    IF NOT EXISTS (SELECT 1 FROM dbo.MARCA WHERE marca_id = @marca_id)
        THROW 50066, N'La marca no existe.', 1;
    IF @nombre = ''
        THROW 50069, N'Escribe el nombre del modelo.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.TIPO_VEHICULO WHERE tipo_vehiculo_id = @tipo_vehiculo_id)
        THROW 50063, N'El tipo de vehículo no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.MODELO WHERE marca_id = @marca_id AND nombre = @nombre)
        THROW 50070, N'La marca ya tiene un modelo con ese nombre.', 1;

    INSERT INTO dbo.MODELO (marca_id, nombre, tipo_vehiculo_id) VALUES (@marca_id, @nombre, @tipo_vehiculo_id);
    SET @modelo_id = SCOPE_IDENTITY();
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_modelo_eliminar
    @modelo_id INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.MODELO WHERE modelo_id = @modelo_id)
        THROW 50071, N'El modelo no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.MODELO mo JOIN dbo.MARCA ma ON ma.marca_id = mo.marca_id
               WHERE mo.modelo_id = @modelo_id AND ma.nombre = 'Desconocido')
        THROW 50072, N'Los modelos "Genérico" no se pueden eliminar.', 1;
    IF EXISTS (SELECT 1 FROM dbo.VEHICULO WHERE modelo_id = @modelo_id)
        THROW 50073, N'No se puede eliminar: hay vehículos registrados con este modelo.', 1;
    DELETE FROM dbo.MODELO WHERE modelo_id = @modelo_id;
END;
GO


/* ---------- 4.6 Sedes, zonas y espacios (no son fijos: crecen o se reducen) ---------- */

CREATE OR ALTER PROCEDURE dbo.sp_sede_agregar
    @nombre      VARCHAR(80),
    @direccion   VARCHAR(150),
    @distrito_id CHAR(6),
    @sede_id     INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @nombre = LTRIM(RTRIM(ISNULL(@nombre, '')));
    SET @direccion = LTRIM(RTRIM(ISNULL(@direccion, '')));
    IF @nombre = '' OR @direccion = ''
        THROW 50080, N'Escribe el nombre y la dirección de la sede.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.DISTRITO WHERE distrito_id = @distrito_id)
        THROW 50025, N'El distrito no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.SEDE WHERE nombre = @nombre)
        THROW 50081, N'Ya existe una sede con ese nombre.', 1;
    INSERT INTO dbo.SEDE (nombre, direccion, distrito_id) VALUES (@nombre, @direccion, @distrito_id);
    SET @sede_id = SCOPE_IDENTITY();
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_zona_agregar
    @sede_id     INT,
    @nombre      VARCHAR(20),
    @descripcion VARCHAR(150) = NULL,
    @zona_id     INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @nombre = UPPER(LTRIM(RTRIM(ISNULL(@nombre, ''))));
    IF NOT EXISTS (SELECT 1 FROM dbo.SEDE WHERE sede_id = @sede_id)
        THROW 50082, N'La sede no existe.', 1;
    IF @nombre = ''
        THROW 50083, N'Escribe el nombre de la zona.', 1;
    IF EXISTS (SELECT 1 FROM dbo.ZONA WHERE sede_id = @sede_id AND nombre = @nombre)
        THROW 50084, N'Ya existe una zona con ese nombre en la sede.', 1;
    INSERT INTO dbo.ZONA (sede_id, nombre, descripcion) VALUES (@sede_id, @nombre, NULLIF(LTRIM(RTRIM(@descripcion)), ''));
    SET @zona_id = SCOPE_IDENTITY();
END;
GO

/* Renombra, describe o activa/desactiva una zona (no se desactiva con vehículos dentro). */
CREATE OR ALTER PROCEDURE dbo.sp_zona_actualizar
    @zona_id     INT,
    @nombre      VARCHAR(20),
    @descripcion VARCHAR(150) = NULL,
    @activo      BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET @nombre = UPPER(LTRIM(RTRIM(ISNULL(@nombre, ''))));
    DECLARE @sede_id INT = (SELECT sede_id FROM dbo.ZONA WHERE zona_id = @zona_id);
    IF @sede_id IS NULL
        THROW 50085, N'La zona no existe.', 1;
    IF @nombre = ''
        THROW 50083, N'Escribe el nombre de la zona.', 1;
    IF EXISTS (SELECT 1 FROM dbo.ZONA WHERE sede_id = @sede_id AND nombre = @nombre AND zona_id <> @zona_id)
        THROW 50084, N'Ya existe una zona con ese nombre en la sede.', 1;
    IF @activo = 0 AND EXISTS (SELECT 1 FROM dbo.TICKET t JOIN dbo.ESPACIO e ON e.espacio_id = t.espacio_id
                               WHERE e.zona_id = @zona_id AND t.estado = 'EN_CURSO')
        THROW 50086, N'No se puede desactivar la zona: tiene vehículos dentro.', 1;

    UPDATE dbo.ZONA
    SET nombre = @nombre, descripcion = NULLIF(LTRIM(RTRIM(@descripcion)), ''), activo = @activo
    WHERE zona_id = @zona_id;
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_espacio_agregar
    @zona_id          INT,
    @numero           SMALLINT,
    @tipo_vehiculo_id INT,
    @espacio_id       INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.ZONA WHERE zona_id = @zona_id)
        THROW 50085, N'La zona no existe.', 1;
    IF @numero IS NULL OR @numero <= 0
        THROW 50087, N'El número del espacio debe ser mayor que cero.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.TIPO_VEHICULO WHERE tipo_vehiculo_id = @tipo_vehiculo_id)
        THROW 50063, N'El tipo de vehículo no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.ESPACIO WHERE zona_id = @zona_id AND numero = @numero)
        THROW 50088, N'Ya existe ese número de espacio en la zona.', 1;

    INSERT INTO dbo.ESPACIO (zona_id, numero, tipo_vehiculo_id) VALUES (@zona_id, @numero, @tipo_vehiculo_id);
    SET @espacio_id = SCOPE_IDENTITY();
END;
GO

/* Crea varios espacios de una vez (ej. ampliación: números 21 al 30). Omite los que ya existen. */
CREATE OR ALTER PROCEDURE dbo.sp_espacios_generar
    @zona_id          INT,
    @desde            SMALLINT,
    @hasta            SMALLINT,
    @tipo_vehiculo_id INT,
    @creados          INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.ZONA WHERE zona_id = @zona_id)
        THROW 50085, N'La zona no existe.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.TIPO_VEHICULO WHERE tipo_vehiculo_id = @tipo_vehiculo_id)
        THROW 50063, N'El tipo de vehículo no existe.', 1;
    IF @desde IS NULL OR @hasta IS NULL OR @desde <= 0 OR @hasta < @desde OR @hasta - @desde > 499
        THROW 50089, N'Rango no válido (desde > 0, hasta >= desde, máximo 500 espacios).', 1;

    SET @creados = 0;
    DECLARE @n SMALLINT = @desde;
    WHILE @n <= @hasta
    BEGIN
        IF NOT EXISTS (SELECT 1 FROM dbo.ESPACIO WHERE zona_id = @zona_id AND numero = @n)
        BEGIN
            INSERT INTO dbo.ESPACIO (zona_id, numero, tipo_vehiculo_id) VALUES (@zona_id, @n, @tipo_vehiculo_id);
            SET @creados += 1;
        END;
        SET @n += 1;
    END;
END;
GO

/* Cambia el tipo o activa/desactiva un espacio (no si está ocupado). */
CREATE OR ALTER PROCEDURE dbo.sp_espacio_actualizar
    @espacio_id       INT,
    @tipo_vehiculo_id INT,
    @activo           BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @tipo_actual INT, @activo_actual BIT;
    SELECT @tipo_actual = tipo_vehiculo_id, @activo_actual = activo FROM dbo.ESPACIO WHERE espacio_id = @espacio_id;
    IF @tipo_actual IS NULL
        THROW 50106, N'El espacio no existe.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.TIPO_VEHICULO WHERE tipo_vehiculo_id = @tipo_vehiculo_id)
        THROW 50063, N'El tipo de vehículo no existe.', 1;
    IF (@activo = 0 OR @tipo_vehiculo_id <> @tipo_actual)
       AND EXISTS (SELECT 1 FROM dbo.TICKET WHERE espacio_id = @espacio_id AND estado = 'EN_CURSO')
        THROW 50090, N'No se puede desactivar ni cambiar el tipo de un espacio ocupado.', 1;

    UPDATE dbo.ESPACIO SET tipo_vehiculo_id = @tipo_vehiculo_id, activo = @activo WHERE espacio_id = @espacio_id;
END;
GO

/* Elimina un espacio que nunca se usó; si tiene historial, se debe desactivar. */
CREATE OR ALTER PROCEDURE dbo.sp_espacio_eliminar
    @espacio_id INT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.ESPACIO WHERE espacio_id = @espacio_id)
        THROW 50106, N'El espacio no existe.', 1;
    IF EXISTS (SELECT 1 FROM dbo.TICKET WHERE espacio_id = @espacio_id)
        THROW 50091, N'El espacio tiene historial de alquileres: desactívalo en lugar de eliminarlo.', 1;
    DELETE FROM dbo.ESPACIO WHERE espacio_id = @espacio_id;
END;
GO


/* ---------- 4.7 Usuarios ---------- */

CREATE OR ALTER PROCEDURE dbo.sp_usuario_registrar
    @rol              VARCHAR(20),               -- ADMIN o EMPLEADO
    @dni              CHAR(8),
    @password_hash    CHAR(64),                  -- SHA-256 en hexadecimal (lo calcula Java)
    @nombres          VARCHAR(60),
    @apellido_paterno VARCHAR(40),
    @apellido_materno VARCHAR(40) = NULL,
    @fecha_creacion   DATETIME2(0) = NULL,
    @usuario_id       INT = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @rol_id INT = (SELECT rol_id FROM dbo.ROL WHERE nombre = UPPER(LTRIM(RTRIM(@rol))));
    SET @nombres = LTRIM(RTRIM(ISNULL(@nombres, '')));
    SET @apellido_paterno = LTRIM(RTRIM(ISNULL(@apellido_paterno, '')));
    IF @rol_id IS NULL
        THROW 50098, N'Rol no válido (ADMIN o EMPLEADO).', 1;
    IF @dni IS NULL OR LEN(@dni) <> 8 OR @dni LIKE '%[^0-9]%'
        THROW 50092, N'El DNI del usuario debe tener 8 dígitos.', 1;
    IF EXISTS (SELECT 1 FROM dbo.USUARIO WHERE dni = @dni)
        THROW 50093, N'Ya existe un usuario con ese DNI.', 1;
    IF @password_hash IS NULL OR LEN(@password_hash) <> 64
        THROW 50094, N'La contraseña cifrada no es válida.', 1;
    IF @nombres = '' OR @apellido_paterno = ''
        THROW 50095, N'Ingresa los nombres y el apellido paterno del usuario.', 1;

    INSERT INTO dbo.USUARIO (rol_id, dni, password_hash, nombres, apellido_paterno, apellido_materno, fecha_creacion)
    VALUES (@rol_id, @dni, LOWER(@password_hash), @nombres, @apellido_paterno,
            NULLIF(LTRIM(RTRIM(@apellido_materno)), ''), ISNULL(@fecha_creacion, SYSDATETIME()));
    SET @usuario_id = SCOPE_IDENTITY();
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_usuario_actualizar
    @usuario_id       INT,
    @nombres          VARCHAR(60),
    @apellido_paterno VARCHAR(40),
    @apellido_materno VARCHAR(40) = NULL,
    @activo           BIT = 1
AS
BEGIN
    SET NOCOUNT ON;
    SET @nombres = LTRIM(RTRIM(ISNULL(@nombres, '')));
    SET @apellido_paterno = LTRIM(RTRIM(ISNULL(@apellido_paterno, '')));
    IF NOT EXISTS (SELECT 1 FROM dbo.USUARIO WHERE usuario_id = @usuario_id)
        THROW 50096, N'El usuario no existe.', 1;
    IF @nombres = '' OR @apellido_paterno = ''
        THROW 50095, N'Ingresa los nombres y el apellido paterno del usuario.', 1;
    IF @activo = 0 AND EXISTS (SELECT 1 FROM dbo.TURNO_CAJA WHERE usuario_id = @usuario_id AND fecha_cierre IS NULL)
        THROW 50097, N'No se puede desactivar un usuario con un turno abierto.', 1;

    UPDATE dbo.USUARIO
    SET nombres = @nombres, apellido_paterno = @apellido_paterno,
        apellido_materno = NULLIF(LTRIM(RTRIM(@apellido_materno)), ''), activo = @activo
    WHERE usuario_id = @usuario_id;
END;
GO

CREATE OR ALTER PROCEDURE dbo.sp_usuario_cambiar_password
    @usuario_id    INT,
    @password_hash CHAR(64)
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.USUARIO WHERE usuario_id = @usuario_id)
        THROW 50096, N'El usuario no existe.', 1;
    IF @password_hash IS NULL OR LEN(@password_hash) <> 64
        THROW 50094, N'La contraseña cifrada no es válida.', 1;
    UPDATE dbo.USUARIO SET password_hash = LOWER(@password_hash) WHERE usuario_id = @usuario_id;
END;
GO


/* ---------- 4.8 Reportes ---------- */

/* Cobros de un cajero (por DNI) entre dos fechas, ambas incluidas. */
CREATE OR ALTER PROCEDURE dbo.sp_consultar_transacciones
    @dni    CHAR(8),
    @fecha1 DATE,
    @fecha2 DATE
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.fecha_pago, p.numero_comprobante, t.codigo_ticket, t.placa, c.nombre_completo AS cliente,
           m.nombre AS metodo_pago, p.monto_total
    FROM dbo.PAGO p
    JOIN dbo.TURNO_CAJA tc ON tc.turno_id = p.turno_id
    JOIN dbo.USUARIO u ON u.usuario_id = tc.usuario_id
    JOIN dbo.TICKET t ON t.ticket_id = p.ticket_id
    JOIN dbo.CLIENTE c ON c.cliente_id = t.cliente_id
    JOIN dbo.METODO_PAGO m ON m.metodo_pago_id = p.metodo_pago_id
    WHERE u.dni = @dni
      AND p.fecha_pago >= @fecha1 AND p.fecha_pago < DATEADD(DAY, 1, @fecha2)
    ORDER BY p.fecha_pago;
END;
GO


/* =====================================================================
   Verificación
   ===================================================================== */
SELECT type_desc AS tipo, COUNT(*) AS cantidad
FROM sys.objects
WHERE is_ms_shipped = 0 AND type IN ('FN', 'V', 'P', 'TR')
GROUP BY type_desc
ORDER BY type_desc;

PRINT 'Programación creada: funciones, vistas, triggers y procedimientos. Siguiente paso: 03_datos_iniciales.sql';
GO
