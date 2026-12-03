/* =============================================================================
   SISTEMA DE GESTIÓN - COCHERA LOS ÁNGELES
   Base de datos relacional normalizada (3FN) para Microsoft SQL Server
   -----------------------------------------------------------------------------
   Curso      : Base de Datos (ISOF1201) - UPN Trujillo, 2026-2
   Equipo     : Grupo 3
   Motor      : SQL Server 2019 o superior (probado en SQL Server 2025)
   Ejecución  : abrir en SSMS y pulsar F5. El script se puede volver a ejecutar:
                borra y recrea la base CocheraLosAngeles.
   Contenido  :
     1. Base de datos
     2. Tablas, claves y restricciones (DDL)
     3. Índices
     4. Funciones
     5. Vistas
     6. Procedimientos almacenados (reglas del negocio)
     7. Disparadores (auditoría y trazabilidad)
     8. Datos iniciales (catálogos, usuarios y movimientos de demostración)
   Seguridad (roles y permisos) : 02_Seguridad.sql
   Backup y restauración        : 03_Backup_Restauracion.sql
   Consultas de prueba          : 04_Pruebas_Requerimientos.sql
   ============================================================================= */

/* ============================================================================
   1. BASE DE DATOS
   ============================================================================ */
USE master;
GO
IF DB_ID(N'CocheraLosAngeles') IS NOT NULL
BEGIN
    ALTER DATABASE CocheraLosAngeles SET SINGLE_USER WITH ROLLBACK IMMEDIATE;
    DROP DATABASE CocheraLosAngeles;
END
GO
CREATE DATABASE CocheraLosAngeles COLLATE Modern_Spanish_CI_AS;
GO
-- Modelo de recuperación FULL: permite backups del registro de transacciones
-- y restaurar a un punto en el tiempo (ver 03_Backup_Restauracion.sql).
ALTER DATABASE CocheraLosAngeles SET RECOVERY FULL;
GO
USE CocheraLosAngeles;
GO
-- Necesarios para los índices filtrados (SSMS ya los trae activos; sqlcmd usa -I).
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* ============================================================================
   2. TABLAS (DDL)
   Convención: tablas en MAYÚSCULAS, columnas en snake_case.
   Catálogos con clave INT/TINYINT; tablas transaccionales con UNIQUEIDENTIFIER
   secuencial (NEWSEQUENTIALID) para que la aplicación Java pueda generar o
   recibir el identificador sin chocar entre cajeros.
   ============================================================================ */

-- 2.1 ROL: catálogo de perfiles de acceso -----------------------------------
CREATE TABLE dbo.ROL (
    rol_id       TINYINT       NOT NULL,
    nombre       VARCHAR(20)   NOT NULL,
    descripcion  NVARCHAR(150) NULL,
    CONSTRAINT PK_ROL PRIMARY KEY (rol_id),
    CONSTRAINT UQ_ROL_nombre UNIQUE (nombre)
);
GO

-- 2.2 USUARIO: personal autorizado (administradores y cajeros) ---------------
CREATE TABLE dbo.USUARIO (
    usuario_id      UNIQUEIDENTIFIER NOT NULL CONSTRAINT DF_USUARIO_id DEFAULT NEWSEQUENTIALID(),
    rol_id          TINYINT          NOT NULL,
    email           VARCHAR(120)     NOT NULL,
    password_hash   CHAR(64)         NOT NULL,            -- SHA-256 en hexadecimal (nunca la clave)
    nombres         NVARCHAR(60)     NOT NULL,
    apellidos       NVARCHAR(60)     NOT NULL CONSTRAINT DF_USUARIO_apellidos DEFAULT N'',
    turno_asignado  NVARCHAR(10)     NULL,                -- MAÑANA / NOCHE (solo cajeros)
    activo          BIT              NOT NULL CONSTRAINT DF_USUARIO_activo DEFAULT 1,
    fecha_creacion  DATETIME2(0)     NOT NULL CONSTRAINT DF_USUARIO_fecha DEFAULT SYSDATETIME(),
    -- Columna calculada: no se almacena, se deriva de nombres y apellidos (evita redundancia).
    nombre_completo AS (LTRIM(RTRIM(nombres + N' ' + apellidos))),
    CONSTRAINT PK_USUARIO PRIMARY KEY (usuario_id),
    CONSTRAINT UQ_USUARIO_email UNIQUE (email),
    CONSTRAINT FK_USUARIO_ROL FOREIGN KEY (rol_id) REFERENCES dbo.ROL (rol_id),
    CONSTRAINT CK_USUARIO_email CHECK (email LIKE '%_@_%._%' AND email NOT LIKE '% %'),
    CONSTRAINT CK_USUARIO_hash CHECK (LEN(password_hash) = 64 AND password_hash NOT LIKE '%[^0-9a-f]%'),
    CONSTRAINT CK_USUARIO_turno CHECK (turno_asignado IN (N'MAÑANA', N'NOCHE'))
);
GO

-- 2.3 TARIFA: categorías vehiculares y precios vigentes -----------------------
-- No se guarda la "clase" (liviano/pesado): el sobrecargo dependería de ella
-- (dependencia transitiva tarifa_id -> clase -> sobrecargo). Cada fila guarda
-- directamente su sobrecargo.
CREATE TABLE dbo.TARIFA (
    tarifa_id        INT IDENTITY(1,1) NOT NULL,
    tipo_vehiculo    NVARCHAR(40)  NOT NULL,
    costo_base_12h   DECIMAL(8,2)  NOT NULL,
    sobrecargo_hora  DECIMAL(8,2)  NOT NULL,
    activo           BIT           NOT NULL CONSTRAINT DF_TARIFA_activo DEFAULT 1,
    CONSTRAINT PK_TARIFA PRIMARY KEY (tarifa_id),
    CONSTRAINT UQ_TARIFA_tipo UNIQUE (tipo_vehiculo),
    CONSTRAINT CK_TARIFA_costo CHECK (costo_base_12h >= 0),
    CONSTRAINT CK_TARIFA_sobrecargo CHECK (sobrecargo_hora >= 0)
);
GO

-- 2.4 VEHICULO: placas que han ingresado alguna vez (clientes recurrentes) ----
CREATE TABLE dbo.VEHICULO (
    placa           VARCHAR(6)   NOT NULL,                -- se guarda sin guion: ABC123
    fecha_registro  DATETIME2(0) NOT NULL CONSTRAINT DF_VEHICULO_fecha DEFAULT SYSDATETIME(),
    CONSTRAINT PK_VEHICULO PRIMARY KEY (placa),
    CONSTRAINT CK_VEHICULO_placa CHECK (LEN(placa) >= 3 AND placa COLLATE Latin1_General_BIN NOT LIKE '%[^A-Z0-9]%')
);
GO

-- 2.5 TURNO_CAJA: sesión de caja de un cajero --------------------------------
-- estado y diferencia son COLUMNAS CALCULADAS: dependen de fecha_cierre y de los
-- montos, así que guardarlas aparte sería redundante (3FN).
CREATE TABLE dbo.TURNO_CAJA (
    turno_id            UNIQUEIDENTIFIER NOT NULL CONSTRAINT DF_TURNO_id DEFAULT NEWSEQUENTIALID(),
    usuario_id          UNIQUEIDENTIFIER NOT NULL,
    fecha_apertura      DATETIME2(0)     NOT NULL CONSTRAINT DF_TURNO_apertura DEFAULT SYSDATETIME(),
    fecha_cierre        DATETIME2(0)     NULL,
    efectivo_sistema    DECIMAL(10,2)    NULL,   -- efectivo que el sistema calculó AL CERRAR (foto histórica)
    efectivo_declarado  DECIMAL(10,2)    NULL,   -- efectivo físico contado por el cajero
    estado     AS (CASE WHEN fecha_cierre IS NULL THEN 'ABIERTO' ELSE 'CERRADO' END),
    diferencia AS (efectivo_declarado - efectivo_sistema),
    CONSTRAINT PK_TURNO_CAJA PRIMARY KEY (turno_id),
    CONSTRAINT FK_TURNO_USUARIO FOREIGN KEY (usuario_id) REFERENCES dbo.USUARIO (usuario_id),
    CONSTRAINT CK_TURNO_cierre CHECK (
        (fecha_cierre IS NULL AND efectivo_sistema IS NULL AND efectivo_declarado IS NULL)
        OR (fecha_cierre IS NOT NULL AND fecha_cierre >= fecha_apertura
            AND efectivo_sistema IS NOT NULL AND efectivo_declarado >= 0)
    )
);
GO

-- 2.6 TICKET: estadía de un vehículo desde su ingreso -------------------------
-- tarifa_id va en el ticket (no en VEHICULO): la categoría se elige en cada
-- ingreso y debe quedar fija para el historial aunque la placa vuelva con otra.
-- La hora de salida NO se guarda aquí: es la fecha del PAGO (relación 1:1),
-- guardarla dos veces sería redundante. La vista vw_Tickets la muestra.
CREATE TABLE dbo.TICKET (
    ticket_id         UNIQUEIDENTIFIER NOT NULL CONSTRAINT DF_TICKET_id DEFAULT NEWSEQUENTIALID(),
    codigo_ticket     CHAR(14)         NOT NULL,          -- TK-AAAA-NNNNNN
    placa             VARCHAR(6)       NOT NULL,
    tarifa_id         INT              NOT NULL,
    turno_entrada_id  UNIQUEIDENTIFIER NOT NULL,          -- turno del cajero que registró el ingreso
    fecha_entrada     DATETIME2(0)     NOT NULL CONSTRAINT DF_TICKET_entrada DEFAULT SYSDATETIME(),
    ubicacion         NVARCHAR(20)     NULL,
    observacion       NVARCHAR(200)    NULL,
    estado            VARCHAR(8)       NOT NULL CONSTRAINT DF_TICKET_estado DEFAULT 'EN_CURSO',
    CONSTRAINT PK_TICKET PRIMARY KEY (ticket_id),
    CONSTRAINT UQ_TICKET_codigo UNIQUE (codigo_ticket),
    CONSTRAINT FK_TICKET_VEHICULO FOREIGN KEY (placa) REFERENCES dbo.VEHICULO (placa),
    CONSTRAINT FK_TICKET_TARIFA FOREIGN KEY (tarifa_id) REFERENCES dbo.TARIFA (tarifa_id),
    CONSTRAINT FK_TICKET_TURNO FOREIGN KEY (turno_entrada_id) REFERENCES dbo.TURNO_CAJA (turno_id),
    CONSTRAINT CK_TICKET_codigo CHECK (codigo_ticket LIKE 'TK-[0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9]'),
    CONSTRAINT CK_TICKET_estado CHECK (estado IN ('EN_CURSO', 'PAGADO', 'ANULADO'))
);
GO

-- 2.7 METODO_PAGO: catálogo ---------------------------------------------------
CREATE TABLE dbo.METODO_PAGO (
    metodo_pago_id  TINYINT     NOT NULL,
    nombre          VARCHAR(10) NOT NULL,
    es_efectivo     BIT         NOT NULL,   -- solo el efectivo entra al arqueo físico
    CONSTRAINT PK_METODO_PAGO PRIMARY KEY (metodo_pago_id),
    CONSTRAINT UQ_METODO_PAGO_nombre UNIQUE (nombre)
);
GO

-- 2.8 TIPO_COMPROBANTE: catálogo con su serie --------------------------------
CREATE TABLE dbo.TIPO_COMPROBANTE (
    tipo_comprobante_id  TINYINT     NOT NULL,
    nombre               VARCHAR(10) NOT NULL,   -- TICKET / BOLETA / FACTURA
    serie                CHAR(4)     NOT NULL,   -- T001 / B001 / F001
    codigo_sunat         CHAR(2)     NULL,       -- 03 boleta, 01 factura (simulado)
    requiere_ruc         BIT         NOT NULL,
    CONSTRAINT PK_TIPO_COMPROBANTE PRIMARY KEY (tipo_comprobante_id),
    CONSTRAINT UQ_TIPO_COMPROBANTE_nombre UNIQUE (nombre),
    CONSTRAINT UQ_TIPO_COMPROBANTE_serie UNIQUE (serie)
);
GO

-- 2.9 CLIENTE: solo para boletas con DNI o facturas con RUC (dato mínimo, Ley 29733)
CREATE TABLE dbo.CLIENTE (
    cliente_id           INT IDENTITY(1,1) NOT NULL,
    tipo_documento       VARCHAR(3)    NOT NULL,
    numero_documento     VARCHAR(11)   NOT NULL,
    nombre_razon_social  NVARCHAR(150) NOT NULL,
    CONSTRAINT PK_CLIENTE PRIMARY KEY (cliente_id),
    CONSTRAINT UQ_CLIENTE_documento UNIQUE (numero_documento),
    CONSTRAINT CK_CLIENTE_tipo CHECK (tipo_documento IN ('DNI', 'RUC')),
    CONSTRAINT CK_CLIENTE_numero CHECK (
        (tipo_documento = 'DNI' AND numero_documento LIKE '[0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]')
        OR (tipo_documento = 'RUC' AND numero_documento LIKE '[12][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9][0-9]')
    )
);
GO

-- 2.10 PAGO: liquida un ticket y lo ata al turno de QUIEN COBRA ----------------
-- vuelto es calculado (monto_recibido - monto_total). La serie del comprobante
-- sale de TIPO_COMPROBANTE; aquí solo va el número correlativo.
CREATE TABLE dbo.PAGO (
    pago_id              UNIQUEIDENTIFIER NOT NULL CONSTRAINT DF_PAGO_id DEFAULT NEWSEQUENTIALID(),
    ticket_id            UNIQUEIDENTIFIER NOT NULL,
    turno_id             UNIQUEIDENTIFIER NOT NULL,
    metodo_pago_id       TINYINT          NOT NULL,
    tipo_comprobante_id  TINYINT          NOT NULL CONSTRAINT DF_PAGO_comprobante DEFAULT 1,
    numero_comprobante   INT              NOT NULL,
    cliente_id           INT              NULL,
    monto_total          DECIMAL(10,2)    NOT NULL,
    monto_recibido       DECIMAL(10,2)    NULL,       -- solo efectivo
    fecha_pago           DATETIME2(0)     NOT NULL CONSTRAINT DF_PAGO_fecha DEFAULT SYSDATETIME(),
    vuelto AS (monto_recibido - monto_total),
    CONSTRAINT PK_PAGO PRIMARY KEY (pago_id),
    CONSTRAINT UQ_PAGO_ticket UNIQUE (ticket_id),                     -- relación 1:1 con TICKET
    CONSTRAINT UQ_PAGO_comprobante UNIQUE (tipo_comprobante_id, numero_comprobante),
    CONSTRAINT FK_PAGO_TICKET FOREIGN KEY (ticket_id) REFERENCES dbo.TICKET (ticket_id),
    CONSTRAINT FK_PAGO_TURNO FOREIGN KEY (turno_id) REFERENCES dbo.TURNO_CAJA (turno_id),
    CONSTRAINT FK_PAGO_METODO FOREIGN KEY (metodo_pago_id) REFERENCES dbo.METODO_PAGO (metodo_pago_id),
    CONSTRAINT FK_PAGO_COMPROBANTE FOREIGN KEY (tipo_comprobante_id) REFERENCES dbo.TIPO_COMPROBANTE (tipo_comprobante_id),
    CONSTRAINT FK_PAGO_CLIENTE FOREIGN KEY (cliente_id) REFERENCES dbo.CLIENTE (cliente_id),
    CONSTRAINT CK_PAGO_monto CHECK (monto_total >= 0),
    CONSTRAINT CK_PAGO_recibido CHECK (monto_recibido IS NULL OR monto_recibido >= monto_total),
    CONSTRAINT CK_PAGO_numero CHECK (numero_comprobante > 0)
);
GO

-- 2.11 ANULACION: quién anuló un ticket, cuándo y por qué ----------------------
CREATE TABLE dbo.ANULACION (
    ticket_id   UNIQUEIDENTIFIER NOT NULL,
    usuario_id  UNIQUEIDENTIFIER NOT NULL,
    motivo      NVARCHAR(200)    NOT NULL,
    fecha       DATETIME2(0)     NOT NULL CONSTRAINT DF_ANULACION_fecha DEFAULT SYSDATETIME(),
    CONSTRAINT PK_ANULACION PRIMARY KEY (ticket_id),
    CONSTRAINT FK_ANULACION_TICKET FOREIGN KEY (ticket_id) REFERENCES dbo.TICKET (ticket_id),
    CONSTRAINT FK_ANULACION_USUARIO FOREIGN KEY (usuario_id) REFERENCES dbo.USUARIO (usuario_id),
    CONSTRAINT CK_ANULACION_motivo CHECK (LEN(motivo) >= 3)
);
GO

-- 2.12 AUDITORIA_TARIFA: historial de cambios de precio (lo llena un trigger) --
CREATE TABLE dbo.AUDITORIA_TARIFA (
    auditoria_id          INT IDENTITY(1,1) NOT NULL,
    tarifa_id             INT              NOT NULL,
    costo_base_anterior   DECIMAL(8,2)     NOT NULL,
    costo_base_nuevo      DECIMAL(8,2)     NOT NULL,
    sobrecargo_anterior   DECIMAL(8,2)     NOT NULL,
    sobrecargo_nuevo      DECIMAL(8,2)     NOT NULL,
    usuario_id            UNIQUEIDENTIFIER NULL,     -- usuario de la aplicación (si se conoce)
    usuario_bd            SYSNAME          NOT NULL CONSTRAINT DF_AUD_TARIFA_bd DEFAULT ORIGINAL_LOGIN(),
    fecha                 DATETIME2(0)     NOT NULL CONSTRAINT DF_AUD_TARIFA_fecha DEFAULT SYSDATETIME(),
    CONSTRAINT PK_AUDITORIA_TARIFA PRIMARY KEY (auditoria_id),
    CONSTRAINT FK_AUD_TARIFA_TARIFA FOREIGN KEY (tarifa_id) REFERENCES dbo.TARIFA (tarifa_id),
    CONSTRAINT FK_AUD_TARIFA_USUARIO FOREIGN KEY (usuario_id) REFERENCES dbo.USUARIO (usuario_id)
);
GO

-- 2.13 AUDITORIA_METODO_PAGO: todo cambio de método de pago (trigger) ----------
CREATE TABLE dbo.AUDITORIA_METODO_PAGO (
    auditoria_id        INT IDENTITY(1,1) NOT NULL,
    pago_id             UNIQUEIDENTIFIER NOT NULL,
    metodo_anterior_id  TINYINT          NOT NULL,
    metodo_nuevo_id     TINYINT          NOT NULL,
    motivo              NVARCHAR(200)    NOT NULL,
    usuario_id          UNIQUEIDENTIFIER NULL,
    usuario_bd          SYSNAME          NOT NULL CONSTRAINT DF_AUD_METODO_bd DEFAULT ORIGINAL_LOGIN(),
    fecha               DATETIME2(0)     NOT NULL CONSTRAINT DF_AUD_METODO_fecha DEFAULT SYSDATETIME(),
    CONSTRAINT PK_AUDITORIA_METODO_PAGO PRIMARY KEY (auditoria_id),
    CONSTRAINT FK_AUD_METODO_PAGO FOREIGN KEY (pago_id) REFERENCES dbo.PAGO (pago_id),
    CONSTRAINT FK_AUD_METODO_ANT FOREIGN KEY (metodo_anterior_id) REFERENCES dbo.METODO_PAGO (metodo_pago_id),
    CONSTRAINT FK_AUD_METODO_NUE FOREIGN KEY (metodo_nuevo_id) REFERENCES dbo.METODO_PAGO (metodo_pago_id),
    CONSTRAINT FK_AUD_METODO_USUARIO FOREIGN KEY (usuario_id) REFERENCES dbo.USUARIO (usuario_id)
);
GO

/* ============================================================================
   3. ÍNDICES
   Las PK ya crean un índice agrupado (clustered). Estos son no agrupados y
   responden a las búsquedas más frecuentes de la operación diaria.
   ============================================================================ */

-- Regla de negocio como índice: un cajero no puede tener dos turnos abiertos.
CREATE UNIQUE NONCLUSTERED INDEX UX_TURNO_un_abierto_por_usuario
    ON dbo.TURNO_CAJA (usuario_id) WHERE fecha_cierre IS NULL;

-- Regla de negocio como índice: una placa no puede estar dos veces dentro.
CREATE UNIQUE NONCLUSTERED INDEX UX_TICKET_placa_en_curso
    ON dbo.TICKET (placa) WHERE estado = 'EN_CURSO';

-- "Autos dentro": filtra por estado y ordena por hora de ingreso.
CREATE NONCLUSTERED INDEX IX_TICKET_en_curso
    ON dbo.TICKET (fecha_entrada DESC) INCLUDE (placa, tarifa_id, codigo_ticket)
    WHERE estado = 'EN_CURSO';

-- Historial por placa (ticket perdido, cliente recurrente).
CREATE NONCLUSTERED INDEX IX_TICKET_placa ON dbo.TICKET (placa, fecha_entrada DESC);

-- Arqueo: suma de los pagos de un turno.
CREATE NONCLUSTERED INDEX IX_PAGO_turno
    ON dbo.PAGO (turno_id) INCLUDE (monto_total, metodo_pago_id);

-- Reportes por rango de fechas y Cierre General de 2 PM.
CREATE NONCLUSTERED INDEX IX_PAGO_fecha
    ON dbo.PAGO (fecha_pago) INCLUDE (monto_total, metodo_pago_id, turno_id);

-- Auditoría de turnos cerrados por fecha.
CREATE NONCLUSTERED INDEX IX_TURNO_cierre ON dbo.TURNO_CAJA (fecha_cierre DESC) WHERE fecha_cierre IS NOT NULL;
GO

/* ============================================================================
   4. FUNCIONES
   ============================================================================ */

-- 4.1 Tarifa por bloques de 12 horas (misma regla que CalculadoraTarifa.java)
--   k = bloques completos de 12 h.  k = 0 -> tarifa base.
--   k >= 1: minutos restantes <= 30 (tolerancia) -> sin recargo;
--           si no, cada hora o fracción se cobra, con tope = tarifa base.
--   total = base * k + recargo
CREATE OR ALTER FUNCTION dbo.fn_CalcularTarifa
(
    @entrada         DATETIME2(0),
    @salida          DATETIME2(0),
    @costo_base      DECIMAL(8,2),
    @sobrecargo_hora DECIMAL(8,2)
)
RETURNS DECIMAL(10,2)
AS
BEGIN
    DECLARE @minutos BIGINT = DATEDIFF_BIG(SECOND, @entrada, @salida) / 60;
    IF @minutos < 0 SET @minutos = 0;

    DECLARE @k BIGINT = @minutos / 720;                 -- bloques completos de 12 h
    IF @k = 0 RETURN @costo_base;

    DECLARE @resto BIGINT = @minutos - @k * 720;        -- minutos del bloque en curso
    DECLARE @recargo DECIMAL(10,2) = 0;
    IF @resto > 30
    BEGIN
        SET @recargo = ((@resto + 59) / 60) * @sobrecargo_hora;   -- horas o fracción
        IF @recargo > @costo_base SET @recargo = @costo_base;     -- tope
    END
    RETURN @costo_base * @k + @recargo;
END;
GO

-- 4.2 Semáforo de permanencia: OK (< 10 h), POR VENCER (10 h a < 12 h), +12H
CREATE OR ALTER FUNCTION dbo.fn_NivelAlerta (@minutos INT)
RETURNS VARCHAR(10)
AS
BEGIN
    RETURN CASE WHEN @minutos >= 720 THEN '+12H'
                WHEN @minutos >= 600 THEN 'POR VENCER'
                ELSE 'OK' END;
END;
GO

-- 4.3 Duración legible: 785 -> '13h 05m'
CREATE OR ALTER FUNCTION dbo.fn_FormatoDuracion (@minutos INT)
RETURNS VARCHAR(12)
AS
BEGIN
    RETURN CONCAT(@minutos / 60, 'h ', RIGHT('0' + CAST(@minutos % 60 AS VARCHAR(2)), 2), 'm');
END;
GO

-- 4.4 Efectivo que el sistema espera en caja para un turno (arqueo).
--     No cuenta los pagos de tickets ANULADOS ni Yape/Plin.
CREATE OR ALTER FUNCTION dbo.fn_EfectivoTurno (@turno_id UNIQUEIDENTIFIER)
RETURNS DECIMAL(10,2)
AS
BEGIN
    RETURN (
        SELECT ISNULL(SUM(p.monto_total), 0)
        FROM dbo.PAGO p
        JOIN dbo.METODO_PAGO m ON m.metodo_pago_id = p.metodo_pago_id
        JOIN dbo.TICKET t      ON t.ticket_id = p.ticket_id
        WHERE p.turno_id = @turno_id AND m.es_efectivo = 1 AND t.estado <> 'ANULADO'
    );
END;
GO

-- 4.5 Normaliza una placa: 'abc-123 ' -> 'ABC123' (máx. 6 caracteres)
CREATE OR ALTER FUNCTION dbo.fn_NormalizarPlaca (@texto VARCHAR(20))
RETURNS VARCHAR(6)
AS
BEGIN
    DECLARE @r VARCHAR(20) = '', @i INT = 1, @c CHAR(1);
    SET @texto = UPPER(ISNULL(@texto, ''));
    WHILE @i <= LEN(@texto)
    BEGIN
        SET @c = SUBSTRING(@texto, @i, 1);
        IF @c COLLATE Latin1_General_BIN LIKE '[A-Z0-9]' SET @r += @c;
        SET @i += 1;
    END
    RETURN LEFT(@r, 6);
END;
GO

-- 4.6 Placa con guion para mostrar: 'ABC123' -> 'ABC-123'
CREATE OR ALTER FUNCTION dbo.fn_FormatoPlaca (@placa VARCHAR(6))
RETURNS VARCHAR(7)
AS
BEGIN
    RETURN CASE WHEN LEN(@placa) <= 3 THEN @placa
                ELSE LEFT(@placa, 3) + '-' + SUBSTRING(@placa, 4, 3) END;
END;
GO

/* ============================================================================
   5. VISTAS
   ============================================================================ */

-- 5.1 Tickets con su salida (fecha del pago) y datos legibles
CREATE OR ALTER VIEW dbo.vw_Tickets
AS
SELECT
    t.ticket_id,
    t.codigo_ticket,
    t.placa,
    dbo.fn_FormatoPlaca(t.placa)      AS placa_formato,
    ta.tipo_vehiculo,
    t.fecha_entrada,
    p.fecha_pago                      AS fecha_salida,
    t.ubicacion,
    t.observacion,
    t.estado,
    ue.nombre_completo                AS cajero_entrada,
    p.monto_total
FROM dbo.TICKET t
JOIN dbo.TARIFA ta      ON ta.tarifa_id = t.tarifa_id
JOIN dbo.TURNO_CAJA te  ON te.turno_id = t.turno_entrada_id
JOIN dbo.USUARIO ue     ON ue.usuario_id = te.usuario_id
LEFT JOIN dbo.PAGO p    ON p.ticket_id = t.ticket_id;
GO

-- 5.2 Monitoreo en vivo: vehículos dentro con alerta y monto estimado
CREATE OR ALTER VIEW dbo.vw_AutosDentro
AS
SELECT
    t.ticket_id,
    t.codigo_ticket,
    dbo.fn_FormatoPlaca(t.placa)                                    AS placa,
    ta.tipo_vehiculo,
    t.fecha_entrada,
    x.minutos,
    dbo.fn_FormatoDuracion(x.minutos)                               AS tiempo_dentro,
    dbo.fn_NivelAlerta(x.minutos)                                   AS alerta,
    dbo.fn_CalcularTarifa(t.fecha_entrada, SYSDATETIME(), ta.costo_base_12h, ta.sobrecargo_hora) AS monto_estimado,
    t.ubicacion,
    u.nombre_completo                                               AS cajero_entrada
FROM dbo.TICKET t
JOIN dbo.TARIFA ta     ON ta.tarifa_id = t.tarifa_id
JOIN dbo.TURNO_CAJA tc ON tc.turno_id = t.turno_entrada_id
JOIN dbo.USUARIO u     ON u.usuario_id = tc.usuario_id
CROSS APPLY (SELECT CAST(DATEDIFF_BIG(SECOND, t.fecha_entrada, SYSDATETIME()) / 60 AS INT) AS minutos) x
WHERE t.estado = 'EN_CURSO';
GO

-- 5.3 Detalle de pagos (base de reportes, historial y Excel)
CREATE OR ALTER VIEW dbo.vw_DetallePagos
AS
SELECT
    p.pago_id,
    p.fecha_pago,
    CAST(p.fecha_pago AS DATE)                                       AS fecha,
    t.codigo_ticket,
    dbo.fn_FormatoPlaca(t.placa)                                     AS placa,
    ta.tipo_vehiculo,
    t.fecha_entrada,
    p.fecha_pago                                                     AS fecha_salida,
    x.minutos,
    dbo.fn_FormatoDuracion(x.minutos)                                AS duracion,
    ta.costo_base_12h                                                AS tarifa_base,
    CASE WHEN p.monto_total > ta.costo_base_12h
         THEN p.monto_total - ta.costo_base_12h ELSE 0 END           AS monto_extra,
    p.monto_total,
    m.nombre                                                         AS metodo_pago,
    p.monto_recibido,
    p.vuelto,
    tc.nombre                                                        AS comprobante,
    CONCAT(tc.serie, '-', RIGHT('0000000' + CAST(p.numero_comprobante AS VARCHAR(8)), 8)) AS serie_correlativo,
    c.numero_documento                                               AS documento_cliente,
    t.estado                                                         AS estado_ticket,
    uc.nombre_completo                                               AS cajero_cobro,
    ue.nombre_completo                                               AS cajero_entrada,
    p.turno_id
FROM dbo.PAGO p
JOIN dbo.TICKET t             ON t.ticket_id = p.ticket_id
JOIN dbo.TARIFA ta            ON ta.tarifa_id = t.tarifa_id
JOIN dbo.METODO_PAGO m        ON m.metodo_pago_id = p.metodo_pago_id
JOIN dbo.TIPO_COMPROBANTE tc  ON tc.tipo_comprobante_id = p.tipo_comprobante_id
JOIN dbo.TURNO_CAJA tco       ON tco.turno_id = p.turno_id
JOIN dbo.USUARIO uc           ON uc.usuario_id = tco.usuario_id
JOIN dbo.TURNO_CAJA tent      ON tent.turno_id = t.turno_entrada_id
JOIN dbo.USUARIO ue           ON ue.usuario_id = tent.usuario_id
LEFT JOIN dbo.CLIENTE c       ON c.cliente_id = p.cliente_id
CROSS APPLY (SELECT CAST(DATEDIFF_BIG(SECOND, t.fecha_entrada, p.fecha_pago) / 60 AS INT) AS minutos) x;
GO

-- 5.4 Reporte de ventas de 14 columnas (mismo formato que el CSV de la app)
CREATE OR ALTER VIEW dbo.vw_ReporteVentas
AS
SELECT
    codigo_ticket     AS [Código],
    fecha             AS [Fecha],
    placa             AS [Placa],
    tipo_vehiculo     AS [Tipo de vehículo],
    fecha_entrada     AS [Entrada],
    fecha_salida      AS [Salida],
    duracion          AS [Duración],
    minutos           AS [Minutos],
    tarifa_base       AS [Tarifa base],
    monto_extra       AS [Horas extra S/],
    monto_total       AS [Total S/],
    metodo_pago       AS [Método],
    estado_ticket     AS [Estado],
    cajero_cobro      AS [Empleado]
FROM dbo.vw_DetallePagos;
GO

-- 5.5 Arqueo por turno: totales por método y diferencia de caja
CREATE OR ALTER VIEW dbo.vw_ArqueoTurnos
AS
SELECT
    tc.turno_id,
    u.nombre_completo                                                         AS cajero,
    tc.fecha_apertura,
    tc.fecha_cierre,
    tc.estado,
    COUNT(p.pago_id)                                                          AS cobros,
    ISNULL(SUM(CASE WHEN t.estado <> 'ANULADO' THEN p.monto_total END), 0)   AS total_cobrado,
    ISNULL(SUM(CASE WHEN t.estado <> 'ANULADO' AND m.nombre = 'EFECTIVO' THEN p.monto_total END), 0) AS efectivo,
    ISNULL(SUM(CASE WHEN t.estado <> 'ANULADO' AND m.nombre = 'YAPE'     THEN p.monto_total END), 0) AS yape,
    ISNULL(SUM(CASE WHEN t.estado <> 'ANULADO' AND m.nombre = 'PLIN'     THEN p.monto_total END), 0) AS plin,
    tc.efectivo_sistema,
    tc.efectivo_declarado,
    tc.diferencia
FROM dbo.TURNO_CAJA tc
JOIN dbo.USUARIO u          ON u.usuario_id = tc.usuario_id
LEFT JOIN dbo.PAGO p        ON p.turno_id = tc.turno_id
LEFT JOIN dbo.TICKET t      ON t.ticket_id = p.ticket_id
LEFT JOIN dbo.METODO_PAGO m ON m.metodo_pago_id = p.metodo_pago_id
GROUP BY tc.turno_id, u.nombre_completo, tc.fecha_apertura, tc.fecha_cierre, tc.estado,
         tc.efectivo_sistema, tc.efectivo_declarado, tc.diferencia;
GO

-- 5.6 Ingresos por día (resumen del administrador)
CREATE OR ALTER VIEW dbo.vw_IngresosDiarios
AS
SELECT
    CAST(p.fecha_pago AS DATE)                                     AS fecha,
    COUNT(*)                                                       AS vehiculos_cobrados,
    SUM(p.monto_total)                                             AS total,
    SUM(CASE WHEN m.nombre = 'EFECTIVO' THEN p.monto_total ELSE 0 END) AS efectivo,
    SUM(CASE WHEN m.nombre = 'YAPE'     THEN p.monto_total ELSE 0 END) AS yape,
    SUM(CASE WHEN m.nombre = 'PLIN'     THEN p.monto_total ELSE 0 END) AS plin
FROM dbo.PAGO p
JOIN dbo.METODO_PAGO m ON m.metodo_pago_id = p.metodo_pago_id
JOIN dbo.TICKET t      ON t.ticket_id = p.ticket_id
WHERE t.estado <> 'ANULADO'
GROUP BY CAST(p.fecha_pago AS DATE);
GO

-- 5.7 Incidencias: anulaciones y cambios de método en una sola lista
CREATE OR ALTER VIEW dbo.vw_Incidencias
AS
SELECT 'ANULACION' AS tipo, a.fecha, t.codigo_ticket, dbo.fn_FormatoPlaca(t.placa) AS placa,
       a.motivo, u.nombre_completo AS usuario, CAST(NULL AS VARCHAR(25)) AS detalle
FROM dbo.ANULACION a
JOIN dbo.TICKET t  ON t.ticket_id = a.ticket_id
JOIN dbo.USUARIO u ON u.usuario_id = a.usuario_id
UNION ALL
SELECT 'CAMBIO_METODO', am.fecha, t.codigo_ticket, dbo.fn_FormatoPlaca(t.placa),
       am.motivo, ISNULL(u.nombre_completo, am.usuario_bd), CONCAT(ma.nombre, ' -> ', mn.nombre)
FROM dbo.AUDITORIA_METODO_PAGO am
JOIN dbo.PAGO p         ON p.pago_id = am.pago_id
JOIN dbo.TICKET t       ON t.ticket_id = p.ticket_id
JOIN dbo.METODO_PAGO ma ON ma.metodo_pago_id = am.metodo_anterior_id
JOIN dbo.METODO_PAGO mn ON mn.metodo_pago_id = am.metodo_nuevo_id
LEFT JOIN dbo.USUARIO u ON u.usuario_id = am.usuario_id;
GO

-- 5.8 Usuarios SIN el hash de la contraseña (la que consultan los reportes)
CREATE OR ALTER VIEW dbo.vw_Usuarios
AS
SELECT u.usuario_id, u.email, u.nombre_completo, r.nombre AS rol, u.turno_asignado,
       u.activo, u.fecha_creacion
FROM dbo.USUARIO u
JOIN dbo.ROL r ON r.rol_id = u.rol_id;
GO

/* ============================================================================
   6. PROCEDIMIENTOS ALMACENADOS
   Las reglas del negocio viven en la base: aunque alguien escriba en SSMS,
   no puede cobrar sin turno, duplicar una placa o cobrar dos veces.
   Todos los procedimientos aceptan @fecha opcional (NULL = ahora) para que
   la aplicación pueda usar su propio reloj de demostración.
   ============================================================================ */

-- 6.1 Inicio de sesión: devuelve el usuario si el correo y el hash coinciden
CREATE OR ALTER PROCEDURE dbo.usp_ValidarLogin
    @email          VARCHAR(120),
    @password_hash  CHAR(64)
AS
BEGIN
    SET NOCOUNT ON;
    SELECT u.usuario_id, u.email, u.nombre_completo, r.nombre AS rol
    FROM dbo.USUARIO u
    JOIN dbo.ROL r ON r.rol_id = u.rol_id
    WHERE u.email = LOWER(LTRIM(RTRIM(@email)))
      AND u.password_hash = LOWER(@password_hash)
      AND u.activo = 1;
END;
GO

-- 6.2 Alta de usuario (por defecto cajero)
CREATE OR ALTER PROCEDURE dbo.usp_RegistrarUsuario
    @email           VARCHAR(120),
    @password_hash   CHAR(64),
    @nombres         NVARCHAR(60),
    @apellidos       NVARCHAR(60) = N'',
    @rol             VARCHAR(20)  = 'EMPLEADO',
    @turno_asignado  NVARCHAR(10) = NULL,
    @usuario_id      UNIQUEIDENTIFIER = NULL,     -- la app puede enviar su propio id
    @fecha           DATETIME2(0) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET @email = LOWER(LTRIM(RTRIM(@email)));
    IF EXISTS (SELECT 1 FROM dbo.USUARIO WHERE email = @email)
        THROW 50001, 'Ya existe un usuario con ese correo.', 1;

    DECLARE @rol_id TINYINT = (SELECT rol_id FROM dbo.ROL WHERE nombre = @rol);
    IF @rol_id IS NULL THROW 50002, 'Rol no válido.', 1;

    SET @usuario_id = ISNULL(@usuario_id, NEWID());
    INSERT dbo.USUARIO (usuario_id, rol_id, email, password_hash, nombres, apellidos, turno_asignado, fecha_creacion)
    VALUES (@usuario_id, @rol_id, @email, LOWER(@password_hash), LTRIM(RTRIM(@nombres)),
            LTRIM(RTRIM(ISNULL(@apellidos, N''))), @turno_asignado, ISNULL(@fecha, SYSDATETIME()));

    SELECT @usuario_id AS usuario_id;
END;
GO

-- 6.3 Apertura de turno (solo cajeros activos, uno abierto a la vez)
CREATE OR ALTER PROCEDURE dbo.usp_AbrirTurno
    @usuario_id  UNIQUEIDENTIFIER,
    @fecha       DATETIME2(0) = NULL,
    @turno_id    UNIQUEIDENTIFIER = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.USUARIO u JOIN dbo.ROL r ON r.rol_id = u.rol_id
                   WHERE u.usuario_id = @usuario_id AND r.nombre = 'EMPLEADO' AND u.activo = 1)
        THROW 50010, 'Solo los empleados activos pueden abrir un turno de caja.', 1;
    IF EXISTS (SELECT 1 FROM dbo.TURNO_CAJA WHERE usuario_id = @usuario_id AND fecha_cierre IS NULL)
        THROW 50011, 'Ya tienes un turno abierto.', 1;

    SET @turno_id = ISNULL(@turno_id, NEWID());
    INSERT dbo.TURNO_CAJA (turno_id, usuario_id, fecha_apertura)
    VALUES (@turno_id, @usuario_id, ISNULL(@fecha, SYSDATETIME()));
END;
GO

-- 6.4 Check-in: registra la entrada y genera el código TK-AAAA-NNNNNN
CREATE OR ALTER PROCEDURE dbo.usp_RegistrarEntrada
    @turno_id       UNIQUEIDENTIFIER,
    @placa          VARCHAR(20),
    @tarifa_id      INT,
    @ubicacion      NVARCHAR(20)  = NULL,
    @observacion    NVARCHAR(200) = NULL,
    @fecha          DATETIME2(0)  = NULL,
    @ticket_id      UNIQUEIDENTIFIER = NULL OUTPUT,
    @codigo_ticket  CHAR(14) = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @fecha = ISNULL(@fecha, SYSDATETIME());
    DECLARE @placa_n VARCHAR(6) = dbo.fn_NormalizarPlaca(@placa);

    IF NOT EXISTS (SELECT 1 FROM dbo.TURNO_CAJA WHERE turno_id = @turno_id AND fecha_cierre IS NULL)
        THROW 50020, 'No tienes un turno abierto. Abre tu turno antes de registrar entradas.', 1;
    IF LEN(@placa_n) < 3
        THROW 50021, 'La placa ingresada es demasiado corta.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.TARIFA WHERE tarifa_id = @tarifa_id AND activo = 1)
        THROW 50022, 'Tipo de vehículo no válido.', 1;

    -- Transacción "anidable": si ya hay una abierta (p. ej. en las pruebas) usa un
    -- punto de guardado, así un error deshace solo este registro.
    DECLARE @tc INT = @@TRANCOUNT;
    IF @tc = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION sp_entrada;
    BEGIN TRY
        -- Candado de aplicación: serializa la generación del correlativo
        -- (equivale a pg_advisory_xact_lock de la versión web).
        EXEC sp_getapplock @Resource = 'correlativo_ticket', @LockMode = 'Exclusive', @LockOwner = 'Transaction';

        DECLARE @dup CHAR(14) = (SELECT codigo_ticket FROM dbo.TICKET WITH (UPDLOCK, HOLDLOCK)
                                 WHERE placa = @placa_n AND estado = 'EN_CURSO');
        IF @dup IS NOT NULL
        BEGIN
            DECLARE @msg NVARCHAR(200) = CONCAT(N'Esta placa ya tiene un ticket activo (', @dup, N'). Realiza el check-out primero.');
            THROW 50023, @msg, 1;
        END

        IF NOT EXISTS (SELECT 1 FROM dbo.VEHICULO WHERE placa = @placa_n)
            INSERT dbo.VEHICULO (placa, fecha_registro) VALUES (@placa_n, @fecha);

        DECLARE @prefijo CHAR(8) = CONCAT('TK-', YEAR(@fecha), '-');
        DECLARE @siguiente INT = ISNULL((SELECT MAX(CAST(RIGHT(codigo_ticket, 6) AS INT))
                                         FROM dbo.TICKET WHERE codigo_ticket LIKE @prefijo + '%'), 0) + 1;
        SET @codigo_ticket = CONCAT(@prefijo, RIGHT('000000' + CAST(@siguiente AS VARCHAR(6)), 6));
        SET @ticket_id = ISNULL(@ticket_id, NEWID());

        INSERT dbo.TICKET (ticket_id, codigo_ticket, placa, tarifa_id, turno_entrada_id, fecha_entrada, ubicacion, observacion)
        VALUES (@ticket_id, @codigo_ticket, @placa_n, @tarifa_id, @turno_id, @fecha, @ubicacion, @observacion);

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1 ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 AND @tc = 0 ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 ROLLBACK TRANSACTION sp_entrada;
        THROW;
    END CATCH
END;
GO

-- 6.5 Check-out: cobra el ticket y lo asocia al turno de QUIEN COBRA
CREATE OR ALTER PROCEDURE dbo.usp_RegistrarPago
    @ticket_id            UNIQUEIDENTIFIER,
    @turno_id             UNIQUEIDENTIFIER,
    @metodo_pago_id       TINYINT,
    @monto_recibido       DECIMAL(10,2) = NULL,  -- solo efectivo (NULL = pago exacto)
    @tipo_comprobante_id  TINYINT = 1,           -- 1 ticket interno, 2 boleta, 3 factura
    @cliente_id           INT = NULL,
    @fecha                DATETIME2(0) = NULL,
    @monto_total          DECIMAL(10,2) = NULL OUTPUT,  -- NULL = lo calcula la base
    @pago_id              UNIQUEIDENTIFIER = NULL OUTPUT
AS
BEGIN
    SET NOCOUNT ON;
    SET @fecha = ISNULL(@fecha, SYSDATETIME());

    IF NOT EXISTS (SELECT 1 FROM dbo.TURNO_CAJA WHERE turno_id = @turno_id AND fecha_cierre IS NULL)
        THROW 50030, 'No tienes un turno abierto. No puedes registrar pagos.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.METODO_PAGO WHERE metodo_pago_id = @metodo_pago_id)
        THROW 50031, 'Selecciona un método de pago válido.', 1;

    DECLARE @requiere_ruc BIT = (SELECT requiere_ruc FROM dbo.TIPO_COMPROBANTE WHERE tipo_comprobante_id = @tipo_comprobante_id);
    IF @requiere_ruc IS NULL THROW 50032, 'Tipo de comprobante no válido.', 1;
    IF @requiere_ruc = 1 AND NOT EXISTS (SELECT 1 FROM dbo.CLIENTE WHERE cliente_id = @cliente_id AND tipo_documento = 'RUC')
        THROW 50033, 'La factura requiere un cliente con RUC.', 1;

    DECLARE @tc INT = @@TRANCOUNT;
    IF @tc = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION sp_pago;
    BEGIN TRY
        -- Bloquea la fila del ticket: si dos cajeros cobran el mismo auto, solo uno pasa.
        DECLARE @estado VARCHAR(8), @entrada DATETIME2(0), @base DECIMAL(8,2), @sobre DECIMAL(8,2), @codigo CHAR(14);
        SELECT @estado = t.estado, @entrada = t.fecha_entrada, @base = ta.costo_base_12h,
               @sobre = ta.sobrecargo_hora, @codigo = t.codigo_ticket
        FROM dbo.TICKET t WITH (UPDLOCK, ROWLOCK)
        JOIN dbo.TARIFA ta ON ta.tarifa_id = t.tarifa_id
        WHERE t.ticket_id = @ticket_id;

        IF @estado IS NULL THROW 50034, 'No se encontró el ticket.', 1;
        IF @estado <> 'EN_CURSO'
        BEGIN
            DECLARE @msg NVARCHAR(200) = CONCAT(N'El ticket ', @codigo, N' ya fue ',
                                                CASE @estado WHEN 'PAGADO' THEN N'cobrado.' ELSE N'anulado.' END);
            THROW 50035, @msg, 1;
        END

        SET @monto_total = ISNULL(@monto_total, dbo.fn_CalcularTarifa(@entrada, @fecha, @base, @sobre));

        IF (SELECT es_efectivo FROM dbo.METODO_PAGO WHERE metodo_pago_id = @metodo_pago_id) = 0
            SET @monto_recibido = NULL;                 -- Yape/Plin no generan vuelto
        IF @monto_recibido IS NOT NULL AND @monto_recibido < @monto_total
            THROW 50036, 'El monto recibido es menor al total a cobrar.', 1;

        DECLARE @numero INT = ISNULL((SELECT MAX(numero_comprobante) FROM dbo.PAGO WITH (UPDLOCK, HOLDLOCK)
                                      WHERE tipo_comprobante_id = @tipo_comprobante_id), 0) + 1;
        SET @pago_id = ISNULL(@pago_id, NEWID());

        INSERT dbo.PAGO (pago_id, ticket_id, turno_id, metodo_pago_id, tipo_comprobante_id, numero_comprobante,
                         cliente_id, monto_total, monto_recibido, fecha_pago)
        VALUES (@pago_id, @ticket_id, @turno_id, @metodo_pago_id, @tipo_comprobante_id, @numero,
                @cliente_id, @monto_total, @monto_recibido, @fecha);

        UPDATE dbo.TICKET SET estado = 'PAGADO' WHERE ticket_id = @ticket_id;

        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1 ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 AND @tc = 0 ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 ROLLBACK TRANSACTION sp_pago;
        THROW;
    END CATCH
END;
GO

-- 6.6 Cierre de turno con arqueo (solo cuenta el efectivo no anulado)
CREATE OR ALTER PROCEDURE dbo.usp_CerrarTurno
    @turno_id            UNIQUEIDENTIFIER,
    @efectivo_declarado  DECIMAL(10,2),
    @fecha               DATETIME2(0) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF @efectivo_declarado IS NULL OR @efectivo_declarado < 0
        THROW 50040, 'Monto de efectivo inválido.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.TURNO_CAJA WHERE turno_id = @turno_id AND fecha_cierre IS NULL)
        THROW 50041, 'El turno no existe o ya está cerrado.', 1;

    UPDATE dbo.TURNO_CAJA
    SET fecha_cierre       = ISNULL(@fecha, SYSDATETIME()),
        efectivo_sistema   = dbo.fn_EfectivoTurno(@turno_id),
        efectivo_declarado = @efectivo_declarado
    WHERE turno_id = @turno_id;

    SELECT turno_id, efectivo_sistema, efectivo_declarado, diferencia
    FROM dbo.TURNO_CAJA WHERE turno_id = @turno_id;
END;
GO

-- 6.7 Anulación de ticket (solo administrador). El pago se conserva.
CREATE OR ALTER PROCEDURE dbo.usp_AnularTicket
    @ticket_id   UNIQUEIDENTIFIER,
    @usuario_id  UNIQUEIDENTIFIER,
    @motivo      NVARCHAR(200),
    @fecha       DATETIME2(0) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.USUARIO u JOIN dbo.ROL r ON r.rol_id = u.rol_id
                   WHERE u.usuario_id = @usuario_id AND r.nombre = 'ADMIN')
        THROW 50050, 'Acceso denegado. Solo administradores.', 1;

    DECLARE @estado VARCHAR(8) = (SELECT estado FROM dbo.TICKET WHERE ticket_id = @ticket_id);
    IF @estado IS NULL THROW 50051, 'Ticket no encontrado.', 1;
    IF @estado = 'ANULADO' THROW 50052, 'El ticket ya estaba anulado.', 1;

    DECLARE @tc INT = @@TRANCOUNT;
    IF @tc = 0 BEGIN TRANSACTION; ELSE SAVE TRANSACTION sp_anular;
    BEGIN TRY
        INSERT dbo.ANULACION (ticket_id, usuario_id, motivo, fecha)
        VALUES (@ticket_id, @usuario_id, ISNULL(NULLIF(LTRIM(RTRIM(@motivo)), N''), N'Anulado por el administrador'),
                ISNULL(@fecha, SYSDATETIME()));
        UPDATE dbo.TICKET SET estado = 'ANULADO' WHERE ticket_id = @ticket_id;
        IF @tc = 0 COMMIT TRANSACTION;
    END TRY
    BEGIN CATCH
        IF XACT_STATE() = -1 ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 AND @tc = 0 ROLLBACK TRANSACTION;
        ELSE IF XACT_STATE() = 1 ROLLBACK TRANSACTION sp_anular;
        THROW;
    END CATCH
END;
GO

-- 6.8 Corrección del método de pago: ADMIN, o el cajero dueño con su turno abierto
CREATE OR ALTER PROCEDURE dbo.usp_CambiarMetodoPago
    @pago_id         UNIQUEIDENTIFIER,
    @metodo_nuevo_id TINYINT,
    @usuario_id      UNIQUEIDENTIFIER,
    @motivo          NVARCHAR(200) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    DECLARE @es_admin BIT = CASE WHEN EXISTS (SELECT 1 FROM dbo.USUARIO u JOIN dbo.ROL r ON r.rol_id = u.rol_id
                                              WHERE u.usuario_id = @usuario_id AND r.nombre = 'ADMIN') THEN 1 ELSE 0 END;
    DECLARE @metodo_actual TINYINT, @dueno UNIQUEIDENTIFIER, @abierto BIT;
    SELECT @metodo_actual = p.metodo_pago_id, @dueno = tc.usuario_id,
           @abierto = CASE WHEN tc.fecha_cierre IS NULL THEN 1 ELSE 0 END
    FROM dbo.PAGO p JOIN dbo.TURNO_CAJA tc ON tc.turno_id = p.turno_id
    WHERE p.pago_id = @pago_id;

    IF @metodo_actual IS NULL THROW 50060, 'Pago no encontrado.', 1;
    IF @es_admin = 0 AND NOT (@dueno = @usuario_id AND @abierto = 1)
        THROW 50061, 'No se pudo cambiar el método de pago. Asegúrate de tener permisos o que el turno siga abierto.', 1;
    IF @metodo_actual = @metodo_nuevo_id
        THROW 50062, 'El pago ya está registrado con ese método.', 1;

    -- El trigger de auditoría lee quién y por qué desde el contexto de sesión.
    EXEC sp_set_session_context @key = N'usuario_id', @value = @usuario_id;
    EXEC sp_set_session_context @key = N'motivo', @value = @motivo;

    UPDATE dbo.PAGO
    SET metodo_pago_id = @metodo_nuevo_id,
        monto_recibido = CASE WHEN (SELECT es_efectivo FROM dbo.METODO_PAGO WHERE metodo_pago_id = @metodo_nuevo_id) = 1
                              THEN monto_recibido ELSE NULL END
    WHERE pago_id = @pago_id;

    EXEC sp_set_session_context @key = N'motivo', @value = NULL;
END;
GO

-- 6.9 Actualización de precios del tarifario (solo ADMIN, nunca negativos)
CREATE OR ALTER PROCEDURE dbo.usp_ActualizarTarifa
    @tarifa_id        INT,
    @costo_base_12h   DECIMAL(8,2),
    @sobrecargo_hora  DECIMAL(8,2),
    @usuario_id       UNIQUEIDENTIFIER
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT EXISTS (SELECT 1 FROM dbo.USUARIO u JOIN dbo.ROL r ON r.rol_id = u.rol_id
                   WHERE u.usuario_id = @usuario_id AND r.nombre = 'ADMIN')
        THROW 50070, 'Acceso denegado. Solo administradores.', 1;
    IF NOT EXISTS (SELECT 1 FROM dbo.TARIFA WHERE tarifa_id = @tarifa_id)
        THROW 50071, 'Tarifa no encontrada.', 1;
    IF @costo_base_12h < 0 OR @sobrecargo_hora < 0
        THROW 50072, 'Los valores deben ser mayores o iguales a 0.', 1;

    EXEC sp_set_session_context @key = N'usuario_id', @value = @usuario_id;
    UPDATE dbo.TARIFA SET costo_base_12h = @costo_base_12h, sobrecargo_hora = @sobrecargo_hora
    WHERE tarifa_id = @tarifa_id;
END;
GO

-- 6.10 Cierre General de 2 PM: de las 14:00 del día anterior a las 13:59:59
CREATE OR ALTER PROCEDURE dbo.usp_CierreGeneral
    @fecha_corte DATE = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SET @fecha_corte = ISNULL(@fecha_corte, CAST(SYSDATETIME() AS DATE));
    DECLARE @desde DATETIME2(0) = DATEADD(HOUR, 14, CAST(DATEADD(DAY, -1, @fecha_corte) AS DATETIME2(0)));
    DECLARE @hasta DATETIME2(0) = DATEADD(SECOND, -1, DATEADD(HOUR, 14, CAST(@fecha_corte AS DATETIME2(0))));

    -- Resultado 1: resumen del corte
    SELECT @fecha_corte AS fecha_corte, @desde AS desde, @hasta AS hasta,
           COUNT(*) AS cobros,
           ISNULL(SUM(monto_total), 0) AS total,
           ISNULL(SUM(CASE WHEN metodo_pago = 'EFECTIVO' THEN monto_total END), 0) AS efectivo,
           ISNULL(SUM(CASE WHEN metodo_pago = 'YAPE' THEN monto_total END), 0) AS yape,
           ISNULL(SUM(CASE WHEN metodo_pago = 'PLIN' THEN monto_total END), 0) AS plin
    FROM dbo.vw_DetallePagos
    WHERE fecha_pago BETWEEN @desde AND @hasta AND estado_ticket <> 'ANULADO';

    -- Resultado 2: turnos que abrieron, cerraron o cobraron dentro del corte
    SELECT tc.turno_id, u.nombre_completo AS cajero, tc.fecha_apertura, tc.fecha_cierre, tc.estado,
           ISNULL(SUM(CASE WHEN t.estado <> 'ANULADO' AND p.fecha_pago BETWEEN @desde AND @hasta
                           THEN p.monto_total END), 0) AS recaudado_en_corte,
           tc.diferencia
    FROM dbo.TURNO_CAJA tc
    JOIN dbo.USUARIO u     ON u.usuario_id = tc.usuario_id
    LEFT JOIN dbo.PAGO p   ON p.turno_id = tc.turno_id
    LEFT JOIN dbo.TICKET t ON t.ticket_id = p.ticket_id
    WHERE tc.fecha_apertura BETWEEN @desde AND @hasta
       OR tc.fecha_cierre BETWEEN @desde AND @hasta
       OR EXISTS (SELECT 1 FROM dbo.PAGO p2 WHERE p2.turno_id = tc.turno_id AND p2.fecha_pago BETWEEN @desde AND @hasta)
    GROUP BY tc.turno_id, u.nombre_completo, tc.fecha_apertura, tc.fecha_cierre, tc.estado, tc.diferencia
    ORDER BY tc.fecha_apertura;
END;
GO

-- 6.11 Reporte de ventas con filtros opcionales (NULL = sin filtro)
CREATE OR ALTER PROCEDURE dbo.usp_ReporteVentas
    @desde          DATE = NULL,
    @hasta          DATE = NULL,
    @tipo_vehiculo  NVARCHAR(40) = NULL,
    @empleado       NVARCHAR(121) = NULL
AS
BEGIN
    SET NOCOUNT ON;
    SELECT *
    FROM dbo.vw_ReporteVentas
    WHERE (@desde IS NULL OR [Fecha] >= @desde)
      AND (@hasta IS NULL OR [Fecha] <= @hasta)
      AND (@tipo_vehiculo IS NULL OR [Tipo de vehículo] = @tipo_vehiculo)
      AND (@empleado IS NULL OR [Empleado] = @empleado)
    ORDER BY [Salida] DESC;
END;
GO

/* ============================================================================
   7. DISPARADORES (TRIGGERS)
   ============================================================================ */

-- 7.1 Auditoría de precios: guarda el antes y el después de cada cambio
CREATE OR ALTER TRIGGER dbo.tr_TARIFA_Auditoria
ON dbo.TARIFA
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    INSERT dbo.AUDITORIA_TARIFA (tarifa_id, costo_base_anterior, costo_base_nuevo,
                                 sobrecargo_anterior, sobrecargo_nuevo, usuario_id)
    SELECT d.tarifa_id, d.costo_base_12h, i.costo_base_12h, d.sobrecargo_hora, i.sobrecargo_hora,
           TRY_CAST(SESSION_CONTEXT(N'usuario_id') AS UNIQUEIDENTIFIER)
    FROM inserted i
    JOIN deleted d ON d.tarifa_id = i.tarifa_id
    WHERE i.costo_base_12h <> d.costo_base_12h OR i.sobrecargo_hora <> d.sobrecargo_hora;
END;
GO

-- 7.2 Auditoría de método de pago: registra TODO cambio, incluso uno directo en SSMS
CREATE OR ALTER TRIGGER dbo.tr_PAGO_AuditoriaMetodo
ON dbo.PAGO
AFTER UPDATE
AS
BEGIN
    SET NOCOUNT ON;
    IF NOT UPDATE(metodo_pago_id) RETURN;
    INSERT dbo.AUDITORIA_METODO_PAGO (pago_id, metodo_anterior_id, metodo_nuevo_id, motivo, usuario_id)
    SELECT i.pago_id, d.metodo_pago_id, i.metodo_pago_id,
           ISNULL(CAST(SESSION_CONTEXT(N'motivo') AS NVARCHAR(200)), N'Sin motivo (cambio directo)'),
           TRY_CAST(SESSION_CONTEXT(N'usuario_id') AS UNIQUEIDENTIFIER)
    FROM inserted i
    JOIN deleted d ON d.pago_id = i.pago_id
    WHERE i.metodo_pago_id <> d.metodo_pago_id;
END;
GO

-- 7.3 Los pagos no se borran: la trazabilidad se conserva anulando el ticket
CREATE OR ALTER TRIGGER dbo.tr_PAGO_NoEliminar
ON dbo.PAGO
INSTEAD OF DELETE
AS
BEGIN
    THROW 50080, 'Los pagos no se eliminan. Anula el ticket para conservar la trazabilidad.', 1;
END;
GO

-- 7.4 Los usuarios no se borran: se desactivan (conservan su historial de turnos)
CREATE OR ALTER TRIGGER dbo.tr_USUARIO_Desactivar
ON dbo.USUARIO
INSTEAD OF DELETE
AS
BEGIN
    SET NOCOUNT ON;
    UPDATE u SET activo = 0
    FROM dbo.USUARIO u JOIN deleted d ON d.usuario_id = u.usuario_id;
END;
GO

/* ============================================================================
   8. DATOS INICIALES
   ============================================================================ */

-- 8.1 Catálogos -------------------------------------------------------------
INSERT dbo.ROL (rol_id, nombre, descripcion) VALUES
    (1, 'ADMIN',    N'Dueño o administrador: reportes, tarifario, usuarios y correcciones'),
    (2, 'EMPLEADO', N'Cajero: abre turno, registra entradas y cobra salidas');

INSERT dbo.METODO_PAGO (metodo_pago_id, nombre, es_efectivo) VALUES
    (1, 'EFECTIVO', 1), (2, 'YAPE', 0), (3, 'PLIN', 0);

INSERT dbo.TIPO_COMPROBANTE (tipo_comprobante_id, nombre, serie, codigo_sunat, requiere_ruc) VALUES
    (1, 'TICKET',  'T001', NULL, 0),
    (2, 'BOLETA',  'B001', '03', 0),
    (3, 'FACTURA', 'F001', '01', 1);

-- Tarifario real de la cochera (el orden fija los id 1..22 que usa la aplicación)
INSERT dbo.TARIFA (tipo_vehiculo, costo_base_12h, sobrecargo_hora) VALUES
    (N'Bicicleta', 3.00, 1.00),            (N'Triciclo', 4.00, 1.00),
    (N'Moto Lineal', 4.00, 1.00),          (N'Carretilla', 5.00, 1.00),
    (N'Mototaxi', 5.00, 1.00),             (N'Auto', 6.00, 1.00),
    (N'Furgo Pequeño', 8.00, 1.00),        (N'Camioneta Cerrada y Abierta', 8.00, 1.50),
    (N'Minivan Pequeña', 9.00, 1.50),      (N'Furgon Grande', 10.00, 1.50),
    (N'Minivan Grande', 10.00, 1.50),      (N'Camion 1 Eje', 12.00, 1.50),
    (N'Micro', 12.00, 1.50),               (N'Maquinaria Pequeña', 12.00, 1.50),
    (N'Omnibus', 13.00, 1.50),             (N'Mini Bus', 13.00, 1.50),
    (N'Camion 2 Ejes', 15.00, 1.50),       (N'Maquinaria Grande', 15.00, 1.50),
    (N'Volquete', 15.00, 1.50),            (N'Omnibus 2 Pisos', 20.00, 1.50),
    (N'Trailer Sin Carreta', 20.00, 1.50), (N'Trailer Con Carreta', 30.00, 1.50);

INSERT dbo.CLIENTE (tipo_documento, numero_documento, nombre_razon_social) VALUES
    ('RUC', '20438720872', N'REPRESENTACIONES E INVERSIONES LOS ANGELES S.A.C.'),
    ('RUC', '20100070970', N'TRANSPORTES DEL NORTE S.A.C.'),
    ('DNI', '45879632',    N'JUAN PÉREZ CASTILLO');
GO

-- 8.2 Usuarios de prueba ------------------------------------------------------
-- Las claves de prueba están documentadas en el README del programa; aquí solo
-- se guarda su hash SHA-256 (el mismo que calcula Usuario.java).
DECLARE @hash_admin  CHAR(64) = '240be518fabd2724ddb6f04eeb1da5967448d7e831c08c8fa822809f74c720a9';
DECLARE @hash_cajero CHAR(64) = '1ed4353e845e2e537e017c0fac3a0d402d231809b7989e90da15191c1148a93f';
EXEC dbo.usp_RegistrarUsuario 'admin@cochera.pe',   @hash_admin,  N'Administrador', N'General', 'ADMIN';
EXEC dbo.usp_RegistrarUsuario 'cajero1@cochera.pe', @hash_cajero, N'Carlos', N'Ramírez', 'EMPLEADO', N'MAÑANA';
EXEC dbo.usp_RegistrarUsuario 'cajero2@cochera.pe', @hash_cajero, N'Maria',  N'Torres',  'EMPLEADO', N'NOCHE';
EXEC dbo.usp_RegistrarUsuario 'cajero3@cochera.pe', @hash_cajero, N'Luis',   N'Vega',    'EMPLEADO', N'NOCHE';
GO

-- 8.3 Movimientos de demostración (relativos a la fecha actual) ---------------
-- Se cargan llamando a los MISMOS procedimientos que usa la aplicación, así el
-- script también prueba las reglas del negocio.
SET NOCOUNT ON;
DECLARE @maria  UNIQUEIDENTIFIER = (SELECT usuario_id FROM dbo.USUARIO WHERE email = 'cajero2@cochera.pe');
DECLARE @carlos UNIQUEIDENTIFIER = (SELECT usuario_id FROM dbo.USUARIO WHERE email = 'cajero1@cochera.pe');
DECLARE @luis   UNIQUEIDENTIFIER = (SELECT usuario_id FROM dbo.USUARIO WHERE email = 'cajero3@cochera.pe');
DECLARE @hoy    DATETIME2(0)     = CAST(CAST(SYSDATETIME() AS DATE) AS DATETIME2(0));
DECLARE @turno UNIQUEIDENTIFIER, @ticket UNIQUEIDENTIFIER, @codigo CHAR(14), @monto DECIMAL(10,2), @pago UNIQUEIDENTIFIER;

-- Historial de 3 días (hace 4, 3 y 2 días): un turno de mañana (Carlos, 07:00-19:00)
-- y uno de noche (María, 19:00-07:00). Todo queda en el pasado sin importar la hora.
DECLARE @dia INT = 4;
WHILE @dia >= 2
BEGIN
    DECLARE @base DATETIME2(0) = DATEADD(DAY, -@dia, @hoy);
    DECLARE @n INT = 0;
    DECLARE @cajero UNIQUEIDENTIFIER;
    DECLARE @apertura DATETIME2(0);
    DECLARE @k INT = 0;
    WHILE @k < 2
    BEGIN
        SET @cajero   = IIF(@k = 0, @carlos, @maria);
        SET @apertura = DATEADD(HOUR, IIF(@k = 0, 7, 19), @base);
        SET @turno = NULL;
        EXEC dbo.usp_AbrirTurno @cajero, @apertura, @turno OUTPUT;

        SET @n = 0;
        WHILE @n < 4
        BEGIN
            DECLARE @placa VARCHAR(6) = CONCAT(CHAR(65 + (@dia * 7 + @k * 3 + @n) % 26),
                                               CHAR(65 + (@dia * 3 + @n * 5) % 26),
                                               CHAR(65 + (@k * 11 + @n) % 26),
                                               100 + (@dia * 97 + @k * 31 + @n * 13) % 900);
            IF @n = 0 SET @placa = 'T8R822';      -- cliente recurrente: vuelve en cada turno
            DECLARE @tarifa INT = 1 + (@dia * 5 + @k * 7 + @n * 3) % 22;
            DECLARE @entra DATETIME2(0) = DATEADD(MINUTE, 20 + @n * 95, @apertura);
            DECLARE @sale  DATETIME2(0) = DATEADD(MINUTE, 60 + (@n * 173 + @dia * 41) % 600, @entra);
            DECLARE @metodo TINYINT = 1 + (@dia + @k + @n) % 3;

            SELECT @ticket = NULL, @codigo = NULL, @monto = NULL, @pago = NULL;
            EXEC dbo.usp_RegistrarEntrada @turno, @placa, @tarifa, NULL, NULL, @entra, @ticket OUTPUT, @codigo OUTPUT;
            EXEC dbo.usp_RegistrarPago @ticket, @turno, @metodo, NULL, 1, NULL, @sale, @monto OUTPUT, @pago OUTPUT;
            SET @n += 1;
        END

        DECLARE @efectivo DECIMAL(10,2) = dbo.fn_EfectivoTurno(@turno);
        DECLARE @cierre DATETIME2(0) = DATEADD(HOUR, 12, @apertura);
        DECLARE @declarado DECIMAL(10,2) = @efectivo - IIF(@dia = 3 AND @k = 1, 1.00, 0);   -- un faltante de S/ 1
        EXEC dbo.usp_CerrarTurno @turno, @declarado, @cierre;
        SET @k += 1;
    END
    SET @dia -= 1;
END

-- Turno ABIERTO de Luis desde hace 14 horas: los autos dentro son de su turno.
-- Carlos y María quedan libres para abrir turno desde la aplicación y cobrarlos
-- (el pago irá al turno de quien cobra, no al de quien registró la entrada).
DECLARE @admin UNIQUEIDENTIFIER = (SELECT usuario_id FROM dbo.USUARIO WHERE email = 'admin@cochera.pe');
DECLARE @apertura_luis DATETIME2(0) = DATEADD(MINUTE, -840, SYSDATETIME());
SET @turno = NULL;
EXEC dbo.usp_AbrirTurno @luis, @apertura_luis, @turno OUTPUT;

-- Una boleta y una factura de ejemplo

SELECT @ticket = NULL, @codigo = NULL, @monto = NULL, @pago = NULL;
DECLARE @t0 DATETIME2(0) = DATEADD(HOUR, -3, SYSDATETIME());
EXEC dbo.usp_RegistrarEntrada @turno, 'T7Y274', 6, N'A-01', NULL, @t0, @ticket OUTPUT, @codigo OUTPUT;
EXEC dbo.usp_RegistrarPago @ticket, @turno, 1, 10.00, 2, 3, NULL, @monto OUTPUT, @pago OUTPUT;     -- boleta, paga con S/ 10

SELECT @ticket = NULL, @codigo = NULL, @monto = NULL, @pago = NULL;
SET @t0 = DATEADD(MINUTE, -790, SYSDATETIME());
EXEC dbo.usp_RegistrarEntrada @turno, 'AJH908', 17, N'B-03', N'Camión con carga', @t0, @ticket OUTPUT, @codigo OUTPUT;
EXEC dbo.usp_RegistrarPago @ticket, @turno, 2, NULL, 3, 2, NULL, @monto OUTPUT, @pago OUTPUT;      -- factura por Yape

-- Una corrección de método y una anulación (quedan en vw_Incidencias)
EXEC dbo.usp_CambiarMetodoPago @pago, 3, @luis, N'El cliente pagó con Plin, no con Yape';
SELECT TOP (1) @ticket = ticket_id FROM dbo.TICKET WHERE estado = 'PAGADO' ORDER BY fecha_entrada;
EXEC dbo.usp_AnularTicket @ticket, @admin, N'Ticket de prueba registrado por error';

-- Vehículos que siguen dentro (mismos casos que la demo del programa Java)
SELECT @ticket = NULL, @codigo = NULL;
SET @t0 = DATEADD(MINUTE, -120, SYSDATETIME());
EXEC dbo.usp_RegistrarEntrada @turno, 'ABC123', 6, N'A-02', NULL, @t0, @ticket OUTPUT, @codigo OUTPUT;   -- 2 h: OK
SELECT @ticket = NULL, @codigo = NULL;
SET @t0 = DATEADD(MINUTE, -710, SYSDATETIME());
EXEC dbo.usp_RegistrarEntrada @turno, 'XYZ789', 8, N'A-05', NULL, @t0, @ticket OUTPUT, @codigo OUTPUT;   -- 11 h 50: POR VENCER
SELECT @ticket = NULL, @codigo = NULL;
SET @t0 = DATEADD(MINUTE, -740, SYSDATETIME());
EXEC dbo.usp_RegistrarEntrada @turno, 'BUS321', 15, N'C-01', NULL, @t0, @ticket OUTPUT, @codigo OUTPUT;  -- 12 h 20: tolerancia
SELECT @ticket = NULL, @codigo = NULL;
SET @t0 = DATEADD(MINUTE, -785, SYSDATETIME());
EXEC dbo.usp_RegistrarEntrada @turno, 'MTR456', 3, N'M-01', NULL, @t0, @ticket OUTPUT, @codigo OUTPUT;   -- 13 h 05: horas extra
GO

PRINT 'Base de datos CocheraLosAngeles creada correctamente.';
GO
