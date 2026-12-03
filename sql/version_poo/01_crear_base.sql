/* =====================================================================
   Cochera Los Ángeles v2.0 - Creación de la base de datos (SQL Server 2019 o superior)

   Parte del diseño del equipo (ROL, USUARIO, TARIFA, AUDITORIA_TARIFA, VEHICULO,
   TICKET, ANULACION, TURNO_CAJA, CLIENTE, PAGO, METODO_PAGO y AUDITORIA_METODO_PAGO)
   y le agrega lo que necesita el código de la v2.0.
   Todo lo agregado está marcado con "NUEVO" y el PR que lo pide:
     PR #10 (RP-01): USUARIO.dni (login con DNI), CLIENTE.telefono y fecha_registro,
                    TICKET.cliente_id y la tabla VENTA.
     PR #12 (RP-02): tablas MARCA y MODELO y TICKET.modelo_id.
     PR #14 (RP-03): TARIFA.tarifa_mensual y en TICKET tipo_alquiler, fecha_inicio,
                    fecha_fin y descuento.

   Regla de cobro (igual que Alquiler.calcularMonto() en Java): bloques de 12 h,
   30 min de tolerancia, horas extra con tope = tarifa base. Ver fn_calcular_monto.

   Cómo ejecutarlo:
     SSMS: File > Open > File... > este archivo > Execute (F5).
     Consola: sqlcmd -S localhost -E -i 01_crear_base.sql
   Ejecutar sobre una base nueva.
   ===================================================================== */

IF DB_ID(N'CocheraLosAngeles') IS NULL
    CREATE DATABASE CocheraLosAngeles;
GO

USE CocheraLosAngeles;
GO

/* Opciones necesarias para los índices filtrados (SSMS ya las usa; sqlcmd no). */
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;


/* ---------- Seguridad ---------- */
CREATE TABLE dbo.ROL (
    rol_id      INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_ROL PRIMARY KEY,
    nombre      VARCHAR(20)  NOT NULL CONSTRAINT UQ_ROL_nombre UNIQUE,      -- ADMIN, EMPLEADO (enum Rol)
    descripcion VARCHAR(150) NULL
);

CREATE TABLE dbo.USUARIO (
    usuario_id      INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_USUARIO PRIMARY KEY,
    rol_id          INT          NOT NULL CONSTRAINT FK_USUARIO_ROL REFERENCES dbo.ROL (rol_id),
    dni             CHAR(8)      NOT NULL CONSTRAINT UQ_USUARIO_dni UNIQUE         -- NUEVO PR #10: login con DNI
                                 CONSTRAINT CK_USUARIO_dni CHECK (dni NOT LIKE '%[^0-9]%' AND LEN(dni) = 8),
    password_hash   CHAR(64)     NOT NULL,                                           -- SHA-256 en hexadecimal
    nombre_completo VARCHAR(120) NOT NULL,
    activo          BIT          NOT NULL CONSTRAINT DF_USUARIO_activo DEFAULT 1,
    fecha_creacion  DATETIME2(0) NOT NULL CONSTRAINT DF_USUARIO_fecha DEFAULT SYSDATETIME()
);

/* ---------- Tarifario ---------- */
CREATE TABLE dbo.TARIFA (
    tarifa_id       INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_TARIFA PRIMARY KEY,
    tipo_vehiculo   VARCHAR(60)   NOT NULL CONSTRAINT UQ_TARIFA_tipo UNIQUE,
    costo_base_12h  DECIMAL(10, 2) NOT NULL CONSTRAINT CK_TARIFA_base CHECK (costo_base_12h >= 0),
    sobrecargo_hora DECIMAL(10, 2) NOT NULL CONSTRAINT CK_TARIFA_sobrecargo CHECK (sobrecargo_hora >= 0),
    tarifa_mensual  DECIMAL(10, 2) NOT NULL CONSTRAINT DF_TARIFA_mensual DEFAULT 0   -- NUEVO PR #14 (0 = no se alquila por mes)
                                   CONSTRAINT CK_TARIFA_mensual CHECK (tarifa_mensual >= 0),
    activo          BIT           NOT NULL CONSTRAINT DF_TARIFA_activo DEFAULT 1
);

CREATE TABLE dbo.AUDITORIA_TARIFA (
    auditoria_id            INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_AUDITORIA_TARIFA PRIMARY KEY,
    tarifa_id               INT            NOT NULL CONSTRAINT FK_AUD_TARIFA_TARIFA REFERENCES dbo.TARIFA (tarifa_id),
    costo_base_anterior     DECIMAL(10, 2) NOT NULL,
    costo_base_nuevo        DECIMAL(10, 2) NOT NULL,
    sobrecargo_anterior     DECIMAL(10, 2) NOT NULL,
    sobrecargo_nuevo        DECIMAL(10, 2) NOT NULL,
    tarifa_mensual_anterior DECIMAL(10, 2) NOT NULL,                                  -- NUEVO PR #14
    tarifa_mensual_nuevo    DECIMAL(10, 2) NOT NULL,                                  -- NUEVO PR #14
    usuario_id              INT            NULL CONSTRAINT FK_AUD_TARIFA_USUARIO REFERENCES dbo.USUARIO (usuario_id),
    usuario_bd              NVARCHAR(128)  NOT NULL CONSTRAINT DF_AUD_TARIFA_usuario_bd DEFAULT SUSER_SNAME(),
    fecha                   DATETIME2(0)   NOT NULL CONSTRAINT DF_AUD_TARIFA_fecha DEFAULT SYSDATETIME()
);
GO

/* Cada cambio de precios queda en AUDITORIA_TARIFA. Java indica quién lo hizo con:
   EXEC sp_set_session_context N'usuario_id', <id del administrador>; */
CREATE TRIGGER dbo.TR_TARIFA_auditoria ON dbo.TARIFA AFTER UPDATE AS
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

/* ---------- Catálogos de vehículos: NUEVO PR #12 (RP-02) ---------- */
CREATE TABLE dbo.MARCA (
    marca_id INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_MARCA PRIMARY KEY,
    nombre   VARCHAR(60) NOT NULL CONSTRAINT UQ_MARCA_nombre UNIQUE
);

CREATE TABLE dbo.MODELO (
    modelo_id INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_MODELO PRIMARY KEY,
    marca_id  INT         NOT NULL CONSTRAINT FK_MODELO_MARCA REFERENCES dbo.MARCA (marca_id),
    nombre    VARCHAR(60) NOT NULL,
    tarifa_id INT         NULL CONSTRAINT FK_MODELO_TARIFA REFERENCES dbo.TARIFA (tarifa_id), -- tipo de vehículo; NULL en "Desconocido"
    CONSTRAINT UQ_MODELO_marca_nombre UNIQUE (marca_id, nombre)
);

CREATE TABLE dbo.VEHICULO (
    placa          VARCHAR(10)  NOT NULL CONSTRAINT PK_VEHICULO PRIMARY KEY,           -- sin guion, ej. ABC123
    fecha_registro DATETIME2(0) NOT NULL CONSTRAINT DF_VEHICULO_fecha DEFAULT SYSDATETIME()
);

/* ---------- Clientes ---------- */
CREATE TABLE dbo.CLIENTE (
    cliente_id          INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_CLIENTE PRIMARY KEY,
    numero_documento    CHAR(8)      NOT NULL CONSTRAINT UQ_CLIENTE_dni UNIQUE           -- DNI de 8 dígitos, no se repite
                                     CONSTRAINT CK_CLIENTE_dni CHECK (numero_documento NOT LIKE '%[^0-9]%'
                                                                      AND LEN(numero_documento) = 8),
    nombre_completo     VARCHAR(150) NOT NULL,
    telefono            VARCHAR(15)  NULL,                                              -- NUEVO PR #10
    fecha_registro      DATETIME2(0) NOT NULL CONSTRAINT DF_CLIENTE_fecha DEFAULT SYSDATETIME()  -- NUEVO PR #10
);

/* ---------- Caja ---------- */
CREATE TABLE dbo.TURNO_CAJA (
    turno_id           INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_TURNO_CAJA PRIMARY KEY,
    usuario_id         INT            NOT NULL CONSTRAINT FK_TURNO_USUARIO REFERENCES dbo.USUARIO (usuario_id),
    fecha_apertura     DATETIME2(0)   NOT NULL,
    fecha_cierre       DATETIME2(0)   NULL,
    efectivo_sistema   DECIMAL(10, 2) NULL,
    efectivo_declarado DECIMAL(10, 2) NULL,
    diferencia         DECIMAL(10, 2) NULL,                                             -- declarado - sistema
    estado             VARCHAR(10)    NOT NULL CONSTRAINT DF_TURNO_estado DEFAULT 'ABIERTO'
                                      CONSTRAINT CK_TURNO_estado CHECK (estado IN ('ABIERTO', 'CERRADO'))
);
/* Un empleado solo puede tener un turno ABIERTO a la vez. */
CREATE UNIQUE INDEX UX_TURNO_abierto ON dbo.TURNO_CAJA (usuario_id) WHERE estado = 'ABIERTO';

/* ---------- Ticket (Alquiler en Java) ---------- */
CREATE TABLE dbo.TICKET (
    ticket_id        INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_TICKET PRIMARY KEY,
    codigo_ticket    CHAR(14)       NOT NULL CONSTRAINT UQ_TICKET_codigo UNIQUE,         -- TK-AAAA-NNNNNN
    placa            VARCHAR(10)    NOT NULL CONSTRAINT FK_TICKET_VEHICULO REFERENCES dbo.VEHICULO (placa),
    tarifa_id        INT            NOT NULL CONSTRAINT FK_TICKET_TARIFA REFERENCES dbo.TARIFA (tarifa_id),
    turno_entrada_id INT            NOT NULL CONSTRAINT FK_TICKET_TURNO REFERENCES dbo.TURNO_CAJA (turno_id),
    cliente_id       INT            NOT NULL CONSTRAINT FK_TICKET_CLIENTE REFERENCES dbo.CLIENTE (cliente_id), -- NUEVO PR #10
    modelo_id        INT            NULL CONSTRAINT FK_TICKET_MODELO REFERENCES dbo.MODELO (modelo_id),       -- NUEVO PR #12
    tipo_alquiler    VARCHAR(10)    NOT NULL CONSTRAINT DF_TICKET_tipo DEFAULT 'POR_HORA'                    -- NUEVO PR #14
                                    CONSTRAINT CK_TICKET_tipo CHECK (tipo_alquiler IN ('POR_HORA', 'MENSUAL')),
    fecha_entrada    DATETIME2(0)   NOT NULL,
    fecha_salida     DATETIME2(0)   NULL,
    fecha_inicio     DATETIME2(0)   NULL,                                                -- NUEVO PR #14 (solo MENSUAL)
    fecha_fin        DATETIME2(0)   NULL,                                                -- NUEVO PR #14 (inicio + 30 días)
    descuento        DECIMAL(10, 2) NOT NULL CONSTRAINT DF_TICKET_descuento DEFAULT 0    -- NUEVO PR #14 (10% en MENSUAL)
                                    CONSTRAINT CK_TICKET_descuento CHECK (descuento >= 0),
    ubicacion        VARCHAR(30)    NULL,
    observacion      VARCHAR(200)   NULL,
    estado           VARCHAR(10)    NOT NULL CONSTRAINT DF_TICKET_estado DEFAULT 'EN_CURSO'
                                    CONSTRAINT CK_TICKET_estado CHECK (estado IN ('EN_CURSO', 'PAGADO', 'ANULADO')),
    CONSTRAINT CK_TICKET_mensual CHECK (tipo_alquiler = 'POR_HORA'
                                        OR (fecha_inicio IS NOT NULL AND fecha_fin IS NOT NULL AND fecha_fin > fecha_inicio)),
    CONSTRAINT CK_TICKET_salida CHECK (fecha_salida IS NULL OR fecha_salida >= fecha_entrada)
);
/* Una placa no puede estar dos veces dentro de la cochera. */
CREATE UNIQUE INDEX UX_TICKET_placa_en_curso ON dbo.TICKET (placa) WHERE estado = 'EN_CURSO';
CREATE INDEX IX_TICKET_cliente ON dbo.TICKET (cliente_id);

CREATE TABLE dbo.ANULACION (
    ticket_id  INT           NOT NULL CONSTRAINT PK_ANULACION PRIMARY KEY
                             CONSTRAINT FK_ANULACION_TICKET REFERENCES dbo.TICKET (ticket_id),
    usuario_id INT           NOT NULL CONSTRAINT FK_ANULACION_USUARIO REFERENCES dbo.USUARIO (usuario_id),
    motivo     VARCHAR(200)  NOT NULL,
    fecha      DATETIME2(0)  NOT NULL CONSTRAINT DF_ANULACION_fecha DEFAULT SYSDATETIME(),
    usuario_bd NVARCHAR(128) NOT NULL CONSTRAINT DF_ANULACION_usuario_bd DEFAULT SUSER_SNAME()
);

/* ---------- Pagos ---------- */
CREATE TABLE dbo.METODO_PAGO (
    metodo_pago_id INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_METODO_PAGO PRIMARY KEY,
    nombre         VARCHAR(20) NOT NULL CONSTRAINT UQ_METODO_PAGO_nombre UNIQUE,         -- EFECTIVO, YAPE, PLIN
    es_efectivo    BIT         NOT NULL                                                  -- solo el efectivo entra al arqueo
);

CREATE TABLE dbo.PAGO (
    pago_id             INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_PAGO PRIMARY KEY,
    ticket_id           INT            NOT NULL CONSTRAINT UQ_PAGO_ticket UNIQUE          -- un ticket se paga una sola vez
                                       CONSTRAINT FK_PAGO_TICKET REFERENCES dbo.TICKET (ticket_id),
    turno_id            INT            NOT NULL CONSTRAINT FK_PAGO_TURNO REFERENCES dbo.TURNO_CAJA (turno_id), -- turno de quien cobra
    metodo_pago_id      INT            NOT NULL CONSTRAINT FK_PAGO_METODO REFERENCES dbo.METODO_PAGO (metodo_pago_id),
    numero_comprobante  CHAR(11)       NOT NULL CONSTRAINT UQ_PAGO_comprobante UNIQUE,   -- nota de venta NV01-000001
    cliente_id          INT            NOT NULL CONSTRAINT FK_PAGO_CLIENTE REFERENCES dbo.CLIENTE (cliente_id),
    monto_total         DECIMAL(10, 2) NOT NULL CONSTRAINT CK_PAGO_monto CHECK (monto_total >= 0),
    monto_recibido      DECIMAL(10, 2) NOT NULL,
    vuelto              DECIMAL(10, 2) NOT NULL CONSTRAINT DF_PAGO_vuelto DEFAULT 0,
    fecha_pago          DATETIME2(0)   NOT NULL CONSTRAINT DF_PAGO_fecha DEFAULT SYSDATETIME(),
    CONSTRAINT CK_PAGO_recibido CHECK (monto_recibido >= monto_total AND vuelto = monto_recibido - monto_total)
);

/* NUEVO PR #10 (RP-01): cada cobro genera una venta del cliente (cliente 1 - N venta).
   No existe venta sin cliente y no se puede borrar un cliente con ventas (llave foránea). */
CREATE TABLE dbo.VENTA (
    venta_id   INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_VENTA PRIMARY KEY,
    cliente_id INT            NOT NULL CONSTRAINT FK_VENTA_CLIENTE REFERENCES dbo.CLIENTE (cliente_id),
    ticket_id  INT            NOT NULL CONSTRAINT UQ_VENTA_ticket UNIQUE
                              CONSTRAINT FK_VENTA_TICKET REFERENCES dbo.TICKET (ticket_id),
    pago_id    INT            NOT NULL CONSTRAINT UQ_VENTA_pago UNIQUE
                              CONSTRAINT FK_VENTA_PAGO REFERENCES dbo.PAGO (pago_id),
    fecha      DATETIME2(0)   NOT NULL,
    subtotal   DECIMAL(10, 2) NOT NULL,
    descuento  DECIMAL(10, 2) NOT NULL CONSTRAINT DF_VENTA_descuento DEFAULT 0,
    total      DECIMAL(10, 2) NOT NULL,
    CONSTRAINT CK_VENTA_total CHECK (total = subtotal - descuento AND total >= 0)
);
CREATE INDEX IX_VENTA_cliente ON dbo.VENTA (cliente_id);

CREATE TABLE dbo.AUDITORIA_METODO_PAGO (
    auditoria_id      INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_AUDITORIA_METODO_PAGO PRIMARY KEY,
    pago_id           INT           NOT NULL CONSTRAINT FK_AUD_MP_PAGO REFERENCES dbo.PAGO (pago_id),
    metodo_anterior_id INT          NOT NULL CONSTRAINT FK_AUD_MP_ANTERIOR REFERENCES dbo.METODO_PAGO (metodo_pago_id),
    metodo_nuevo_id   INT           NOT NULL CONSTRAINT FK_AUD_MP_NUEVO REFERENCES dbo.METODO_PAGO (metodo_pago_id),
    motivo            VARCHAR(200)  NULL,
    usuario_id        INT           NULL CONSTRAINT FK_AUD_MP_USUARIO REFERENCES dbo.USUARIO (usuario_id),
    usuario_bd        NVARCHAR(128) NOT NULL CONSTRAINT DF_AUD_MP_usuario_bd DEFAULT SUSER_SNAME(),
    fecha             DATETIME2(0)  NOT NULL CONSTRAINT DF_AUD_MP_fecha DEFAULT SYSDATETIME()
);
GO

/* Cada corrección del método de pago queda en AUDITORIA_METODO_PAGO. Java indica quién y por qué con:
   EXEC sp_set_session_context N'usuario_id', <id>; EXEC sp_set_session_context N'motivo', N'...'; */
CREATE TRIGGER dbo.TR_PAGO_auditoria_metodo ON dbo.PAGO AFTER UPDATE AS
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

/* =====================================================================
   Regla de cobro en SQL (la misma de Alquiler.calcularMonto() y AlquilerMensual):
   POR_HORA: k = bloques completos de 12 h; si k = 0 se cobra la tarifa base.
             Si k >= 1: horas extra = horas pasadas el último bloque, solo si pasan 30 min
             (fracción = hora completa); extra = MIN(horas extra x sobrecargo, tarifa base).
             Total = tarifa base x k + extra.
   MENSUAL:  meses = cada periodo de 30 días empezado (mínimo 1);
             total = tarifa mensual x meses x 0.90 (10% de descuento por vehículo).
   ===================================================================== */
CREATE FUNCTION dbo.fn_calcular_monto (@ticket_id INT, @hasta DATETIME2(0))
RETURNS DECIMAL(10, 2)
AS
BEGIN
    DECLARE @tipo VARCHAR(10), @entrada DATETIME2(0), @base DECIMAL(10, 2), @sobrecargo DECIMAL(10, 2),
            @mensual DECIMAL(10, 2);
    SELECT @tipo = t.tipo_alquiler, @entrada = t.fecha_entrada, @base = f.costo_base_12h,
           @sobrecargo = f.sobrecargo_hora, @mensual = f.tarifa_mensual
    FROM dbo.TICKET t
    JOIN dbo.TARIFA f ON f.tarifa_id = t.tarifa_id
    WHERE t.ticket_id = @ticket_id;

    DECLARE @minutos INT = DATEDIFF(SECOND, @entrada, @hasta) / 60;   -- minutos completos, como Java
    IF @minutos < 0 SET @minutos = 0;

    IF @tipo = 'MENSUAL'
    BEGIN
        DECLARE @meses INT = CASE WHEN @minutos = 0 THEN 1 ELSE (@minutos + 43199) / 43200 END; -- 43200 min = 30 días
        RETURN ROUND(@mensual * @meses * 0.90, 2);
    END;

    DECLARE @k INT = @minutos / 720;                                                   -- 720 min = 12 h
    IF @k = 0 RETURN @base;
    DECLARE @resto INT = @minutos - @k * 720;
    DECLARE @horas INT = CASE WHEN @resto > 30 THEN (@resto + 59) / 60 ELSE 0 END;
    DECLARE @extra DECIMAL(10, 2) = @horas * @sobrecargo;
    IF @extra > @base SET @extra = @base;
    RETURN @base * @k + @extra;
END;
GO

/* Vehículos dentro con su alerta y lo que pagarían ahora (pantalla "Autos dentro"). */
CREATE VIEW dbo.v_vehiculos_dentro AS
SELECT t.ticket_id, t.codigo_ticket, t.placa, f.tipo_vehiculo, ma.nombre AS marca, mo.nombre AS modelo,
       c.numero_documento AS dni_cliente, c.nombre_completo AS cliente, t.tipo_alquiler,
       t.fecha_entrada, t.fecha_fin, DATEDIFF(SECOND, t.fecha_entrada, SYSDATETIME()) / 60 AS minutos_dentro,
       CASE
           WHEN t.tipo_alquiler = 'MENSUAL' AND SYSDATETIME() > t.fecha_fin THEN '+MES VENCIDO'
           WHEN t.tipo_alquiler = 'MENSUAL' AND DATEADD(DAY, 3, SYSDATETIME()) >= t.fecha_fin THEN 'POR VENCER (MES)'
           WHEN t.tipo_alquiler = 'MENSUAL' THEN 'MENSUAL'
           WHEN DATEDIFF(SECOND, t.fecha_entrada, SYSDATETIME()) / 60 >= 720 THEN '+12H'
           WHEN DATEDIFF(SECOND, t.fecha_entrada, SYSDATETIME()) / 60 >= 600 THEN 'POR VENCER'
           ELSE 'OK'
       END AS alerta,
       dbo.fn_calcular_monto(t.ticket_id, SYSDATETIME()) AS monto_actual
FROM dbo.TICKET t
JOIN dbo.TARIFA f ON f.tarifa_id = t.tarifa_id
JOIN dbo.CLIENTE c ON c.cliente_id = t.cliente_id
LEFT JOIN dbo.MODELO mo ON mo.modelo_id = t.modelo_id
LEFT JOIN dbo.MARCA ma ON ma.marca_id = mo.marca_id
WHERE t.estado = 'EN_CURSO';
GO

/* RP-01: ventas de cada cliente (JOIN cliente - venta - ticket - pago). */
CREATE VIEW dbo.v_ventas_cliente AS
SELECT c.cliente_id, c.numero_documento AS dni, c.nombre_completo AS cliente, v.venta_id, v.fecha,
       t.codigo_ticket, t.placa, t.tipo_alquiler, m.nombre AS metodo_pago, p.numero_comprobante,
       v.subtotal, v.descuento, v.total
FROM dbo.VENTA v
JOIN dbo.CLIENTE c ON c.cliente_id = v.cliente_id
JOIN dbo.TICKET t ON t.ticket_id = v.ticket_id
JOIN dbo.PAGO p ON p.pago_id = v.pago_id
JOIN dbo.METODO_PAGO m ON m.metodo_pago_id = p.metodo_pago_id;
GO

/* ConsultarTransacciones(dni, fecha1, fecha2): cobros que hizo un empleado en un rango de fechas. */
CREATE PROCEDURE dbo.sp_consultar_transacciones
    @dni CHAR(8), @fecha1 DATE, @fecha2 DATE
AS
BEGIN
    SET NOCOUNT ON;
    SELECT p.fecha_pago, p.numero_comprobante, t.codigo_ticket, t.placa, c.nombre_completo AS cliente,
           m.nombre AS metodo_pago, p.monto_total
    FROM dbo.PAGO p
    JOIN dbo.TURNO_CAJA tc ON tc.turno_id = p.turno_id
    JOIN dbo.USUARIO u ON u.usuario_id = tc.usuario_id
    JOIN dbo.TICKET t ON t.ticket_id = p.ticket_id
    JOIN dbo.CLIENTE c ON c.cliente_id = p.cliente_id
    JOIN dbo.METODO_PAGO m ON m.metodo_pago_id = p.metodo_pago_id
    WHERE u.dni = @dni
      AND p.fecha_pago >= @fecha1 AND p.fecha_pago < DATEADD(DAY, 1, @fecha2)
    ORDER BY p.fecha_pago;
END;
GO

PRINT 'Base CocheraLosAngeles creada: 12 tablas del diseño del equipo + MARCA, MODELO y VENTA (15 en total).';
