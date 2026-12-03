/* =====================================================================
   COCHERA LOS ÁNGELES — Proyecto Final de Base de Datos (UPN 2026-2)
   Script 01: creación de la base y de sus 24 tablas normalizadas (3FN)

   Motor: SQL Server 2019 o superior (probado en SQL Server 2025 Express).
   Base nueva: CocheraLosAngelesBD. La base anterior (CocheraLosAngeles, versión POO)
   NO se toca: sus datos se pasan con 04_migracion.sql.

   Orden de ejecución: 01 → 02 → 03 → (04 migración opcional) → 05 → 06 → 07

   ⚠ ESTE SCRIPT BORRA Y VUELVE A CREAR CocheraLosAngelesBD si ya existe.
     Sirve para empezar de cero; no lo ejecutes si ya cargaste datos reales.

   Bloques:
     A. Seguridad ............ ROL, USUARIO
     B. Ubigeo y sede ........ DEPARTAMENTO, PROVINCIA, DISTRITO, SEDE
     C. Espacios ............. ZONA, ESPACIO
     D. Catálogos ............ TIPO_DOCUMENTO, TIPO_VEHICULO, TARIFA, MARCA, MODELO, METODO_PAGO
     E. Clientes y vehículos . CLIENTE, TELEFONO_CLIENTE, VEHICULO
     F. Operación ............ TURNO_CAJA, TICKET, ALQUILER_MENSUAL, PAGO, ANULACION
     G. Auditoría ............ AUDITORIA_TARIFA, AUDITORIA_METODO_PAGO
   ===================================================================== */

SET NOCOUNT ON;
SET ANSI_NULLS ON;            -- necesarios para índices filtrados y columnas calculadas
SET QUOTED_IDENTIFIER ON;
GO

USE master;
GO

IF DB_ID(N'CocheraLosAngelesBD') IS NOT NULL
BEGIN
    ALTER DATABASE CocheraLosAngelesBD SET SINGLE_USER WITH ROLLBACK IMMEDIATE;  -- cierra conexiones abiertas
    DROP DATABASE CocheraLosAngelesBD;
END;
GO

CREATE DATABASE CocheraLosAngelesBD;
GO

ALTER DATABASE CocheraLosAngelesBD SET RECOVERY FULL;   -- requisito del plan de backups (LOG cada 30 min)
GO

USE CocheraLosAngelesBD;
GO


/* =====================================================================
   A. SEGURIDAD
   ===================================================================== */

CREATE TABLE dbo.ROL (
    rol_id      INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_ROL PRIMARY KEY,
    nombre      VARCHAR(20)  NOT NULL CONSTRAINT UQ_ROL_nombre UNIQUE,          -- ADMIN, EMPLEADO
    descripcion VARCHAR(150) NULL
);

CREATE TABLE dbo.USUARIO (
    usuario_id       INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_USUARIO PRIMARY KEY,
    rol_id           INT          NOT NULL CONSTRAINT FK_USUARIO_ROL REFERENCES dbo.ROL (rol_id),
    dni              CHAR(8)      NOT NULL CONSTRAINT UQ_USUARIO_dni UNIQUE
                                  CONSTRAINT CK_USUARIO_dni CHECK (dni NOT LIKE '%[^0-9]%' AND LEN(dni) = 8),
    password_hash    CHAR(64)     NOT NULL,                                     -- SHA-256 en hexadecimal
    nombres          VARCHAR(60)  NOT NULL,                                     -- 1FN: nombre atómico
    apellido_paterno VARCHAR(40)  NOT NULL,
    apellido_materno VARCHAR(40)  NULL,
    nombre_completo  AS (nombres + ' ' + apellido_paterno + ISNULL(' ' + apellido_materno, '')),  -- calculado, no se guarda
    activo           BIT          NOT NULL CONSTRAINT DF_USUARIO_activo DEFAULT 1,
    fecha_creacion   DATETIME2(0) NOT NULL CONSTRAINT DF_USUARIO_fecha DEFAULT SYSDATETIME()
);
CREATE INDEX IX_USUARIO_rol ON dbo.USUARIO (rol_id);


/* =====================================================================
   B. UBIGEO (INEI) Y SEDE
   3FN: distrito → provincia → departamento en tablas separadas
   (si se guardaran en CLIENTE habría dependencia transitiva).
   ===================================================================== */

CREATE TABLE dbo.DEPARTAMENTO (
    departamento_id CHAR(2)     NOT NULL CONSTRAINT PK_DEPARTAMENTO PRIMARY KEY  -- código INEI, ej. 13
                                CONSTRAINT CK_DEPARTAMENTO_id CHECK (departamento_id NOT LIKE '%[^0-9]%'),
    nombre          VARCHAR(40) NOT NULL CONSTRAINT UQ_DEPARTAMENTO_nombre UNIQUE
);

CREATE TABLE dbo.PROVINCIA (
    provincia_id    CHAR(4)     NOT NULL CONSTRAINT PK_PROVINCIA PRIMARY KEY     -- ej. 1301
                                CONSTRAINT CK_PROVINCIA_id CHECK (provincia_id NOT LIKE '%[^0-9]%'),
    departamento_id CHAR(2)     NOT NULL CONSTRAINT FK_PROVINCIA_DEPARTAMENTO REFERENCES dbo.DEPARTAMENTO (departamento_id),
    nombre          VARCHAR(40) NOT NULL,
    CONSTRAINT UQ_PROVINCIA_nombre UNIQUE (departamento_id, nombre),
    CONSTRAINT CK_PROVINCIA_prefijo CHECK (LEFT(provincia_id, 2) = departamento_id)
);

CREATE TABLE dbo.DISTRITO (
    distrito_id  CHAR(6)     NOT NULL CONSTRAINT PK_DISTRITO PRIMARY KEY         -- ubigeo, ej. 130105
                             CONSTRAINT CK_DISTRITO_id CHECK (distrito_id NOT LIKE '%[^0-9]%'),
    provincia_id CHAR(4)     NOT NULL CONSTRAINT FK_DISTRITO_PROVINCIA REFERENCES dbo.PROVINCIA (provincia_id),
    nombre       VARCHAR(60) NOT NULL,
    CONSTRAINT UQ_DISTRITO_nombre UNIQUE (provincia_id, nombre),
    CONSTRAINT CK_DISTRITO_prefijo CHECK (LEFT(distrito_id, 4) = provincia_id)
);

/* Local físico de la cochera. Permite crecer a más sedes sin cambiar la estructura. */
CREATE TABLE dbo.SEDE (
    sede_id     INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_SEDE PRIMARY KEY,
    nombre      VARCHAR(80)  NOT NULL CONSTRAINT UQ_SEDE_nombre UNIQUE,
    direccion   VARCHAR(150) NOT NULL,                                           -- calle y número
    distrito_id CHAR(6)      NOT NULL CONSTRAINT FK_SEDE_DISTRITO REFERENCES dbo.DISTRITO (distrito_id),
    activo      BIT          NOT NULL CONSTRAINT DF_SEDE_activo DEFAULT 1
);


/* =====================================================================
   D. CATÁLOGOS (se crean antes que ESPACIO porque éste usa TIPO_VEHICULO)
   ===================================================================== */

CREATE TABLE dbo.TIPO_DOCUMENTO (
    tipo_documento_id INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_TIPO_DOCUMENTO PRIMARY KEY,
    codigo            VARCHAR(10) NOT NULL CONSTRAINT UQ_TIPO_DOCUMENTO_codigo UNIQUE,   -- DNI, CE, PAS
    nombre            VARCHAR(40) NOT NULL,
    longitud_min      TINYINT     NOT NULL,
    longitud_max      TINYINT     NOT NULL,
    solo_digitos      BIT         NOT NULL,
    CONSTRAINT CK_TIPO_DOCUMENTO_longitud CHECK (longitud_min >= 1 AND longitud_max >= longitud_min
                                                 AND longitud_max <= 12)
);

CREATE TABLE dbo.TIPO_VEHICULO (
    tipo_vehiculo_id INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_TIPO_VEHICULO PRIMARY KEY,
    nombre           VARCHAR(60) NOT NULL CONSTRAINT UQ_TIPO_VEHICULO_nombre UNIQUE,      -- Auto, Moto, Camioneta…
    activo           BIT         NOT NULL CONSTRAINT DF_TIPO_VEHICULO_activo DEFAULT 1
);

/* Precios vigentes de cada tipo (1:1). Los cambios quedan en AUDITORIA_TARIFA. */
CREATE TABLE dbo.TARIFA (
    tarifa_id        INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_TARIFA PRIMARY KEY,
    tipo_vehiculo_id INT            NOT NULL CONSTRAINT UQ_TARIFA_tipo UNIQUE
                                    CONSTRAINT FK_TARIFA_TIPO_VEHICULO REFERENCES dbo.TIPO_VEHICULO (tipo_vehiculo_id),
    costo_base_12h   DECIMAL(10, 2) NOT NULL CONSTRAINT CK_TARIFA_base CHECK (costo_base_12h >= 0),
    sobrecargo_hora  DECIMAL(10, 2) NOT NULL CONSTRAINT CK_TARIFA_sobrecargo CHECK (sobrecargo_hora >= 0),
    tarifa_mensual   DECIMAL(10, 2) NOT NULL CONSTRAINT DF_TARIFA_mensual DEFAULT 0      -- 0 = no se alquila por mes
                                    CONSTRAINT CK_TARIFA_mensual CHECK (tarifa_mensual >= 0)
);

CREATE TABLE dbo.MARCA (
    marca_id INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_MARCA PRIMARY KEY,
    nombre   VARCHAR(60) NOT NULL CONSTRAINT UQ_MARCA_nombre UNIQUE                     -- incluye "Desconocido"
);

/* Todo modelo tiene tipo (obligatorio). La marca "Desconocido" tiene un modelo "Genérico" por tipo. */
CREATE TABLE dbo.MODELO (
    modelo_id        INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_MODELO PRIMARY KEY,
    marca_id         INT         NOT NULL CONSTRAINT FK_MODELO_MARCA REFERENCES dbo.MARCA (marca_id),
    nombre           VARCHAR(60) NOT NULL,
    tipo_vehiculo_id INT         NOT NULL CONSTRAINT FK_MODELO_TIPO_VEHICULO REFERENCES dbo.TIPO_VEHICULO (tipo_vehiculo_id),
    CONSTRAINT UQ_MODELO_marca_nombre UNIQUE (marca_id, nombre)
);
CREATE INDEX IX_MODELO_tipo ON dbo.MODELO (tipo_vehiculo_id);

CREATE TABLE dbo.METODO_PAGO (
    metodo_pago_id INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_METODO_PAGO PRIMARY KEY,
    nombre         VARCHAR(20) NOT NULL CONSTRAINT UQ_METODO_PAGO_nombre UNIQUE,            -- EFECTIVO, YAPE, PLIN
    es_efectivo    BIT         NOT NULL                                                     -- solo el efectivo entra al arqueo
);
GO


/* =====================================================================
   C. ESPACIOS (ubicación dentro de la cochera)
   No son fijos: se agregan, modifican o desactivan desde la aplicación.
   ===================================================================== */

CREATE TABLE dbo.ZONA (
    zona_id     INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_ZONA PRIMARY KEY,
    sede_id     INT          NOT NULL CONSTRAINT FK_ZONA_SEDE REFERENCES dbo.SEDE (sede_id),
    nombre      VARCHAR(20)  NOT NULL,                                              -- A, B, Techada…
    descripcion VARCHAR(150) NULL,
    activo      BIT          NOT NULL CONSTRAINT DF_ZONA_activo DEFAULT 1,
    CONSTRAINT UQ_ZONA_sede_nombre UNIQUE (sede_id, nombre)
);

CREATE TABLE dbo.ESPACIO (
    espacio_id       INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_ESPACIO PRIMARY KEY,
    zona_id          INT      NOT NULL CONSTRAINT FK_ESPACIO_ZONA REFERENCES dbo.ZONA (zona_id),
    numero           SMALLINT NOT NULL CONSTRAINT CK_ESPACIO_numero CHECK (numero > 0),
    tipo_vehiculo_id INT      NOT NULL CONSTRAINT FK_ESPACIO_TIPO_VEHICULO REFERENCES dbo.TIPO_VEHICULO (tipo_vehiculo_id),
    activo           BIT      NOT NULL CONSTRAINT DF_ESPACIO_activo DEFAULT 1,
    CONSTRAINT UQ_ESPACIO_zona_numero UNIQUE (zona_id, numero)
);
CREATE INDEX IX_ESPACIO_tipo ON dbo.ESPACIO (tipo_vehiculo_id);
GO


/* =====================================================================
   E. CLIENTES Y VEHÍCULOS
   ===================================================================== */

/* Valida el número según su tipo de documento (se usa en el CHECK de CLIENTE). */
CREATE FUNCTION dbo.fn_documento_valido (@tipo_documento_id INT, @numero VARCHAR(12))
RETURNS BIT
AS
BEGIN
    DECLARE @min TINYINT, @max TINYINT, @digitos BIT;
    SELECT @min = longitud_min, @max = longitud_max, @digitos = solo_digitos
    FROM dbo.TIPO_DOCUMENTO
    WHERE tipo_documento_id = @tipo_documento_id;

    IF @min IS NULL OR @numero IS NULL RETURN 0;
    IF LEN(@numero) < @min OR LEN(@numero) > @max RETURN 0;
    IF @digitos = 1 AND @numero LIKE '%[^0-9]%' RETURN 0;
    IF @numero LIKE '%[^0-9A-Z]%' RETURN 0;               -- sin espacios ni símbolos
    RETURN 1;
END;
GO

/* Ley 29733: solo los datos necesarios. Dirección opcional. */
CREATE TABLE dbo.CLIENTE (
    cliente_id        INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_CLIENTE PRIMARY KEY,
    tipo_documento_id INT          NOT NULL CONSTRAINT FK_CLIENTE_TIPO_DOCUMENTO REFERENCES dbo.TIPO_DOCUMENTO (tipo_documento_id),
    numero_documento  VARCHAR(12)  NOT NULL,
    nombres           VARCHAR(60)  NOT NULL,                                       -- 1FN: nombre atómico
    apellido_paterno  VARCHAR(40)  NOT NULL,
    apellido_materno  VARCHAR(40)  NULL,                                           -- extranjeros pueden no tenerlo
    nombre_completo   AS (nombres + ' ' + apellido_paterno + ISNULL(' ' + apellido_materno, '')),
    direccion         VARCHAR(150) NULL,                                           -- calle y número
    distrito_id       CHAR(6)      NULL CONSTRAINT FK_CLIENTE_DISTRITO REFERENCES dbo.DISTRITO (distrito_id),
    fecha_registro    DATETIME2(0) NOT NULL CONSTRAINT DF_CLIENTE_fecha DEFAULT SYSDATETIME(),
    CONSTRAINT UQ_CLIENTE_documento UNIQUE (tipo_documento_id, numero_documento),
    CONSTRAINT CK_CLIENTE_documento CHECK (dbo.fn_documento_valido(tipo_documento_id, numero_documento) = 1),
    CONSTRAINT CK_CLIENTE_direccion CHECK (direccion IS NULL OR distrito_id IS NOT NULL)
);
CREATE INDEX IX_CLIENTE_distrito ON dbo.CLIENTE (distrito_id);
CREATE INDEX IX_CLIENTE_apellidos ON dbo.CLIENTE (apellido_paterno, apellido_materno);

/* 1FN: un cliente puede tener uno o más teléfonos (1:N). */
CREATE TABLE dbo.TELEFONO_CLIENTE (
    telefono_id  INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_TELEFONO_CLIENTE PRIMARY KEY,
    cliente_id   INT         NOT NULL CONSTRAINT FK_TELEFONO_CLIENTE REFERENCES dbo.CLIENTE (cliente_id)
                             ON DELETE CASCADE,                                    -- si se borra el cliente se van sus teléfonos
    numero       VARCHAR(12) NOT NULL,
    tipo         VARCHAR(10) NOT NULL CONSTRAINT DF_TELEFONO_tipo DEFAULT 'CELULAR'
                             CONSTRAINT CK_TELEFONO_tipo CHECK (tipo IN ('CELULAR', 'FIJO')),
    es_principal BIT         NOT NULL CONSTRAINT DF_TELEFONO_principal DEFAULT 0,
    CONSTRAINT UQ_TELEFONO_cliente_numero UNIQUE (cliente_id, numero),
    CONSTRAINT CK_TELEFONO_numero CHECK (numero NOT LIKE '%[^0-9]%' AND (
        (tipo = 'CELULAR' AND LEN(numero) = 9 AND LEFT(numero, 1) = '9')
        OR (tipo = 'FIJO' AND LEN(numero) BETWEEN 6 AND 9)))
);
/* Un solo teléfono principal por cliente. */
CREATE UNIQUE INDEX UX_TELEFONO_principal ON dbo.TELEFONO_CLIENTE (cliente_id) WHERE es_principal = 1;

/* 3FN: el modelo (y por él la marca y el tipo) depende de la placa, no del ticket. */
CREATE TABLE dbo.VEHICULO (
    placa          VARCHAR(10)  NOT NULL CONSTRAINT PK_VEHICULO PRIMARY KEY           -- sin guion, ej. ABC123
                                CONSTRAINT CK_VEHICULO_placa CHECK (LEN(placa) >= 3 AND placa NOT LIKE '%[^0-9A-Z]%'),
    modelo_id      INT          NOT NULL CONSTRAINT FK_VEHICULO_MODELO REFERENCES dbo.MODELO (modelo_id),
    cliente_id     INT          NULL CONSTRAINT FK_VEHICULO_CLIENTE REFERENCES dbo.CLIENTE (cliente_id),  -- propietario
    fecha_registro DATETIME2(0) NOT NULL CONSTRAINT DF_VEHICULO_fecha DEFAULT SYSDATETIME()
);
CREATE INDEX IX_VEHICULO_modelo ON dbo.VEHICULO (modelo_id);
CREATE INDEX IX_VEHICULO_cliente ON dbo.VEHICULO (cliente_id);
GO


/* =====================================================================
   F. OPERACIÓN
   ===================================================================== */

/* estado y diferencia son calculados (no se guardan dos veces). efectivo_sistema se guarda
   a propósito: es la foto del arqueo al cerrar el turno. */
CREATE TABLE dbo.TURNO_CAJA (
    turno_id           INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_TURNO_CAJA PRIMARY KEY,
    usuario_id         INT            NOT NULL CONSTRAINT FK_TURNO_USUARIO REFERENCES dbo.USUARIO (usuario_id),
    fecha_apertura     DATETIME2(0)   NOT NULL CONSTRAINT DF_TURNO_apertura DEFAULT SYSDATETIME(),
    fecha_cierre       DATETIME2(0)   NULL,
    efectivo_sistema   DECIMAL(10, 2) NULL,
    efectivo_declarado DECIMAL(10, 2) NULL,
    diferencia         AS (efectivo_declarado - efectivo_sistema),
    estado             AS (CAST(CASE WHEN fecha_cierre IS NULL THEN 'ABIERTO' ELSE 'CERRADO' END AS VARCHAR(10))),
    CONSTRAINT CK_TURNO_cierre CHECK (
        (fecha_cierre IS NULL AND efectivo_sistema IS NULL AND efectivo_declarado IS NULL)
        OR (fecha_cierre IS NOT NULL AND fecha_cierre >= fecha_apertura
            AND efectivo_sistema IS NOT NULL AND efectivo_declarado IS NOT NULL AND efectivo_declarado >= 0))
);
/* Un empleado solo puede tener un turno abierto a la vez. */
CREATE UNIQUE INDEX UX_TURNO_abierto ON dbo.TURNO_CAJA (usuario_id) WHERE fecha_cierre IS NULL;

/* Ticket = alquiler (en Java: Alquiler). Sin tarifa, modelo, ubicación de texto ni fechas
   del mes: la tarifa sale de vehículo → modelo → tipo; el mes está en ALQUILER_MENSUAL;
   la salida es la fecha del PAGO. */
CREATE TABLE dbo.TICKET (
    ticket_id        INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_TICKET PRIMARY KEY,
    codigo_ticket    CHAR(14)     NOT NULL CONSTRAINT UQ_TICKET_codigo UNIQUE            -- TK-AAAA-NNNNNN
                                  CONSTRAINT CK_TICKET_codigo CHECK (codigo_ticket LIKE 'TK-[0-9][0-9][0-9][0-9]-[0-9][0-9][0-9][0-9][0-9][0-9]'),
    placa            VARCHAR(10)  NOT NULL CONSTRAINT FK_TICKET_VEHICULO REFERENCES dbo.VEHICULO (placa),
    cliente_id       INT          NOT NULL CONSTRAINT FK_TICKET_CLIENTE REFERENCES dbo.CLIENTE (cliente_id), -- quien contrata
    espacio_id       INT          NOT NULL CONSTRAINT FK_TICKET_ESPACIO REFERENCES dbo.ESPACIO (espacio_id),
    turno_entrada_id INT          NOT NULL CONSTRAINT FK_TICKET_TURNO REFERENCES dbo.TURNO_CAJA (turno_id),
    tipo_alquiler    VARCHAR(10)  NOT NULL CONSTRAINT DF_TICKET_tipo DEFAULT 'POR_HORA'
                                  CONSTRAINT CK_TICKET_tipo CHECK (tipo_alquiler IN ('POR_HORA', 'MENSUAL')),
    fecha_entrada    DATETIME2(0) NOT NULL CONSTRAINT DF_TICKET_entrada DEFAULT SYSDATETIME(),
    observacion      VARCHAR(200) NULL,
    estado           VARCHAR(10)  NOT NULL CONSTRAINT DF_TICKET_estado DEFAULT 'EN_CURSO'
                                  CONSTRAINT CK_TICKET_estado CHECK (estado IN ('EN_CURSO', 'PAGADO', 'ANULADO'))
);
/* Una placa no puede estar dos veces dentro y un espacio no puede tener dos vehículos. */
CREATE UNIQUE INDEX UX_TICKET_placa_en_curso   ON dbo.TICKET (placa)      WHERE estado = 'EN_CURSO';
CREATE UNIQUE INDEX UX_TICKET_espacio_en_curso ON dbo.TICKET (espacio_id) WHERE estado = 'EN_CURSO';
CREATE INDEX IX_TICKET_cliente ON dbo.TICKET (cliente_id);
CREATE INDEX IX_TICKET_turno   ON dbo.TICKET (turno_entrada_id);
CREATE INDEX IX_TICKET_fecha   ON dbo.TICKET (fecha_entrada);

/* Subtipo 1:1 del ticket MENSUAL: datos pactados al contratar (no derivados).
   Inicio = TICKET.fecha_entrada; fin = inicio + 30 días x meses (se calcula en vistas). */
CREATE TABLE dbo.ALQUILER_MENSUAL (
    ticket_id            INT            NOT NULL CONSTRAINT PK_ALQUILER_MENSUAL PRIMARY KEY
                                        CONSTRAINT FK_ALQUILER_MENSUAL_TICKET REFERENCES dbo.TICKET (ticket_id),
    meses_contratados    TINYINT        NOT NULL CONSTRAINT DF_AM_meses DEFAULT 1
                                        CONSTRAINT CK_AM_meses CHECK (meses_contratados BETWEEN 1 AND 12),
    precio_mensual       DECIMAL(10, 2) NOT NULL CONSTRAINT CK_AM_precio CHECK (precio_mensual > 0),   -- precio pactado
    porcentaje_descuento DECIMAL(5, 2)  NOT NULL CONSTRAINT DF_AM_descuento DEFAULT 10
                                        CONSTRAINT CK_AM_descuento CHECK (porcentaje_descuento BETWEEN 0 AND 100)
);

/* Cobro del ticket. Sin cliente (sale del ticket) y sin tabla VENTA (era 1:1 sin datos propios).
   numero_comprobante es un código INTERNO (nota de venta NV01-…), no un comprobante SUNAT. */
CREATE TABLE dbo.PAGO (
    pago_id            INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_PAGO PRIMARY KEY,
    ticket_id          INT            NOT NULL CONSTRAINT UQ_PAGO_ticket UNIQUE          -- un ticket se paga una vez
                                      CONSTRAINT FK_PAGO_TICKET REFERENCES dbo.TICKET (ticket_id),
    turno_id           INT            NOT NULL CONSTRAINT FK_PAGO_TURNO REFERENCES dbo.TURNO_CAJA (turno_id),
    metodo_pago_id     INT            NOT NULL CONSTRAINT FK_PAGO_METODO REFERENCES dbo.METODO_PAGO (metodo_pago_id),
    numero_comprobante CHAR(11)       NOT NULL CONSTRAINT UQ_PAGO_comprobante UNIQUE
                                      CONSTRAINT CK_PAGO_comprobante CHECK (numero_comprobante LIKE 'NV01-[0-9][0-9][0-9][0-9][0-9][0-9]'),
    monto_total        DECIMAL(10, 2) NOT NULL CONSTRAINT CK_PAGO_monto CHECK (monto_total >= 0),  -- precio cobrado en ese momento
    monto_recibido     DECIMAL(10, 2) NOT NULL,
    vuelto             AS (monto_recibido - monto_total) PERSISTED,
    fecha_pago         DATETIME2(0)   NOT NULL CONSTRAINT DF_PAGO_fecha DEFAULT SYSDATETIME(),   -- = salida del vehículo
    CONSTRAINT CK_PAGO_recibido CHECK (monto_recibido >= monto_total)
);
CREATE INDEX IX_PAGO_turno  ON dbo.PAGO (turno_id);
CREATE INDEX IX_PAGO_metodo ON dbo.PAGO (metodo_pago_id);
CREATE INDEX IX_PAGO_fecha  ON dbo.PAGO (fecha_pago);

CREATE TABLE dbo.ANULACION (
    ticket_id  INT           NOT NULL CONSTRAINT PK_ANULACION PRIMARY KEY
                             CONSTRAINT FK_ANULACION_TICKET REFERENCES dbo.TICKET (ticket_id),
    usuario_id INT           NOT NULL CONSTRAINT FK_ANULACION_USUARIO REFERENCES dbo.USUARIO (usuario_id),
    motivo     VARCHAR(200)  NOT NULL CONSTRAINT CK_ANULACION_motivo CHECK (LEN(motivo) >= 5),
    fecha      DATETIME2(0)  NOT NULL CONSTRAINT DF_ANULACION_fecha DEFAULT SYSDATETIME(),
    usuario_bd NVARCHAR(128) NOT NULL CONSTRAINT DF_ANULACION_usuario_bd DEFAULT SUSER_SNAME()
);
GO


/* =====================================================================
   G. AUDITORÍA (los triggers que las llenan están en 02_programacion.sql)
   ===================================================================== */

CREATE TABLE dbo.AUDITORIA_TARIFA (
    auditoria_id            INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_AUDITORIA_TARIFA PRIMARY KEY,
    tarifa_id               INT            NOT NULL CONSTRAINT FK_AUD_TARIFA_TARIFA REFERENCES dbo.TARIFA (tarifa_id),
    costo_base_anterior     DECIMAL(10, 2) NOT NULL,
    costo_base_nuevo        DECIMAL(10, 2) NOT NULL,
    sobrecargo_anterior     DECIMAL(10, 2) NOT NULL,
    sobrecargo_nuevo        DECIMAL(10, 2) NOT NULL,
    tarifa_mensual_anterior DECIMAL(10, 2) NOT NULL,
    tarifa_mensual_nuevo    DECIMAL(10, 2) NOT NULL,
    usuario_id              INT            NULL CONSTRAINT FK_AUD_TARIFA_USUARIO REFERENCES dbo.USUARIO (usuario_id),
    usuario_bd              NVARCHAR(128)  NOT NULL CONSTRAINT DF_AUD_TARIFA_usuario_bd DEFAULT SUSER_SNAME(),
    fecha                   DATETIME2(0)   NOT NULL CONSTRAINT DF_AUD_TARIFA_fecha DEFAULT SYSDATETIME()
);

CREATE TABLE dbo.AUDITORIA_METODO_PAGO (
    auditoria_id       INT IDENTITY(1, 1) NOT NULL CONSTRAINT PK_AUDITORIA_METODO_PAGO PRIMARY KEY,
    pago_id            INT           NOT NULL CONSTRAINT FK_AUD_MP_PAGO REFERENCES dbo.PAGO (pago_id),
    metodo_anterior_id INT           NOT NULL CONSTRAINT FK_AUD_MP_ANTERIOR REFERENCES dbo.METODO_PAGO (metodo_pago_id),
    metodo_nuevo_id    INT           NOT NULL CONSTRAINT FK_AUD_MP_NUEVO REFERENCES dbo.METODO_PAGO (metodo_pago_id),
    motivo             VARCHAR(200)  NULL,
    usuario_id         INT           NULL CONSTRAINT FK_AUD_MP_USUARIO REFERENCES dbo.USUARIO (usuario_id),
    usuario_bd         NVARCHAR(128) NOT NULL CONSTRAINT DF_AUD_MP_usuario_bd DEFAULT SUSER_SNAME(),
    fecha              DATETIME2(0)  NOT NULL CONSTRAINT DF_AUD_MP_fecha DEFAULT SYSDATETIME()
);
GO


/* =====================================================================
   Verificación: debe listar 24 tablas.
   ===================================================================== */
SELECT COUNT(*) AS tablas_creadas
FROM sys.tables
WHERE is_ms_shipped = 0;

SELECT s.name + '.' + t.name AS tabla
FROM sys.tables t
JOIN sys.schemas s ON s.schema_id = t.schema_id
WHERE t.is_ms_shipped = 0
ORDER BY t.name;

PRINT 'CocheraLosAngelesBD creada: 24 tablas en 3FN. Siguiente paso: 02_programacion.sql';
GO
