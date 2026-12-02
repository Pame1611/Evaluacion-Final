/* =====================================================================
   COCHERA LOS ÁNGELES — Proyecto Final de Base de Datos (UPN 2026-2)
   Script 03: datos iniciales (catálogos) y datos de demostración

   Requisito: haber ejecutado 01_crear_base.sql y 02_programacion.sql.
   ⚠ Ejecutarlo UNA sola vez sobre la base recién creada por el 01
     (si se repite, fallará por datos duplicados: vuelve a correr 01 → 02 → 03).

   Las operaciones (turnos, entradas, cobros, anulación) se registran con los MISMOS
   procedimientos que usa la aplicación, así los datos de prueba cumplen todas las reglas.
   Las fechas son relativas al momento de ejecución, para que las alertas se vean siempre.

   Usuarios para entrar a la aplicación (DNI / contraseña):
     11111111 / admin123   Administrador
     22222222 / cajero123  Carlos Ramírez Soto (empleado)
     33333333 / cajero123  María Torres Vega (empleada)
     44444444 / cajero123  Lucía Mendoza Ríos (empleada)
     55555555 / cajero123  Jorge Vargas León (empleado, inactivo)
   ===================================================================== */

USE CocheraLosAngelesBD;
GO
SET NOCOUNT ON;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO


/* =====================================================================
   1. SEGURIDAD: roles y usuarios
   La contraseña se guarda como SHA-256 en hexadecimal minúscula (igual que Java).
   ===================================================================== */
INSERT INTO dbo.ROL (nombre, descripcion) VALUES
    ('ADMIN',    'Administrador: tarifas, usuarios, espacios, anulaciones y reportes'),
    ('EMPLEADO', 'Cajero: turno de caja, entradas, salidas y cobros');

DECLARE @hash_admin  CHAR(64) = LOWER(CONVERT(CHAR(64), HASHBYTES('SHA2_256', CAST('admin123' AS VARCHAR(20))), 2));
DECLARE @hash_cajero CHAR(64) = LOWER(CONVERT(CHAR(64), HASHBYTES('SHA2_256', CAST('cajero123' AS VARCHAR(20))), 2));
DECLARE @id INT;

EXEC dbo.sp_usuario_registrar 'ADMIN',    '11111111', @hash_admin,  'Administrador', 'General', NULL,  NULL, @id OUTPUT;
EXEC dbo.sp_usuario_registrar 'EMPLEADO', '22222222', @hash_cajero, 'Carlos', 'Ramírez', 'Soto',      NULL, @id OUTPUT;
EXEC dbo.sp_usuario_registrar 'EMPLEADO', '33333333', @hash_cajero, 'María',  'Torres',  'Vega',      NULL, @id OUTPUT;
EXEC dbo.sp_usuario_registrar 'EMPLEADO', '44444444', @hash_cajero, 'Lucía',  'Mendoza', 'Ríos',      NULL, @id OUTPUT;
EXEC dbo.sp_usuario_registrar 'EMPLEADO', '55555555', @hash_cajero, 'Jorge',  'Vargas',  'León',      NULL, @id OUTPUT;
EXEC dbo.sp_usuario_actualizar @id, 'Jorge', 'Vargas', 'León', 0;     -- ejemplo de usuario inactivo
GO


/* =====================================================================
   2. CATÁLOGOS BÁSICOS
   ===================================================================== */
INSERT INTO dbo.METODO_PAGO (nombre, es_efectivo) VALUES ('EFECTIVO', 1), ('YAPE', 0), ('PLIN', 0);

INSERT INTO dbo.TIPO_DOCUMENTO (codigo, nombre, longitud_min, longitud_max, solo_digitos) VALUES
    ('DNI', 'Documento Nacional de Identidad', 8, 8, 1),
    ('CE',  'Carné de Extranjería',            9, 12, 0),
    ('PAS', 'Pasaporte',                       6, 12, 0);
GO


/* =====================================================================
   3. UBIGEO (códigos INEI) Y SEDE
   Se cargan los distritos de la provincia de Trujillo y algunos de referencia.
   Se pueden agregar más con INSERT sin cambiar la estructura.
   ===================================================================== */
INSERT INTO dbo.DEPARTAMENTO (departamento_id, nombre) VALUES
    ('13', 'La Libertad'), ('14', 'Lambayeque'), ('15', 'Lima');

INSERT INTO dbo.PROVINCIA (provincia_id, departamento_id, nombre) VALUES
    ('1301', '13', 'Trujillo'), ('1401', '14', 'Chiclayo'), ('1501', '15', 'Lima');

INSERT INTO dbo.DISTRITO (distrito_id, provincia_id, nombre) VALUES
    ('130101', '1301', 'Trujillo'),
    ('130102', '1301', 'El Porvenir'),
    ('130103', '1301', 'Florencia de Mora'),
    ('130104', '1301', 'Huanchaco'),
    ('130105', '1301', 'La Esperanza'),
    ('130106', '1301', 'Laredo'),
    ('130107', '1301', 'Moche'),
    ('130108', '1301', 'Poroto'),
    ('130109', '1301', 'Salaverry'),
    ('130110', '1301', 'Simbal'),
    ('130111', '1301', 'Víctor Larco Herrera'),
    ('140101', '1401', 'Chiclayo'),
    ('150101', '1501', 'Lima');

DECLARE @sede INT;
EXEC dbo.sp_sede_agregar 'Cochera Los Ángeles', 'Av. José Gabriel Condorcanqui 1413', '130105', @sede OUTPUT;
GO


/* =====================================================================
   4. TIPOS DE VEHÍCULO Y TARIFAS
   sp_tipo_vehiculo_agregar crea el tipo, su tarifa y su modelo "Genérico".
   (nombre, costo por bloque de 12 h, sobrecargo por hora extra, tarifa mensual)
   ===================================================================== */
EXEC dbo.sp_tipo_vehiculo_agregar 'Bicicleta',                   3.00, 1.00,  40.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Triciclo',                    4.00, 1.00,  60.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Moto Lineal',                 4.00, 1.00,  60.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Carretilla',                  5.00, 1.00,  60.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Mototaxi',                    5.00, 1.00,  80.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Auto',                        6.00, 1.00, 200.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Furgo Pequeño',               8.00, 1.00, 250.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Camioneta Cerrada y Abierta', 8.00, 1.50, 300.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Minivan Pequeña',             9.00, 1.50, 300.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Furgon Grande',              10.00, 1.50, 350.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Minivan Grande',             10.00, 1.50, 350.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Camion 1 Eje',               12.00, 1.50, 400.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Micro',                      12.00, 1.50, 400.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Maquinaria Pequeña',         12.00, 1.50, 400.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Omnibus',                    13.00, 1.50, 450.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Mini Bus',                   13.00, 1.50, 450.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Camion 2 Ejes',              15.00, 1.50, 500.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Maquinaria Grande',          15.00, 1.50, 500.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Volquete',                   15.00, 1.50, 500.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Omnibus 2 Pisos',            20.00, 1.50, 650.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Trailer Sin Carreta',        20.00, 1.50, 650.00;
EXEC dbo.sp_tipo_vehiculo_agregar 'Trailer Con Carreta',        30.00, 1.50, 800.00;
GO


/* =====================================================================
   5. MARCAS Y MODELOS (cada modelo con su tipo de vehículo)
   ===================================================================== */
DECLARE @catalogo TABLE (marca VARCHAR(60), modelo VARCHAR(60), tipo VARCHAR(60));
INSERT INTO @catalogo VALUES
    ('Toyota', 'Yaris', 'Auto'), ('Toyota', 'Corolla', 'Auto'),
    ('Toyota', 'Hilux', 'Camioneta Cerrada y Abierta'), ('Toyota', 'Hiace', 'Minivan Grande'),
    ('Nissan', 'Sentra', 'Auto'), ('Nissan', 'Versa', 'Auto'), ('Nissan', 'Frontier', 'Camioneta Cerrada y Abierta'),
    ('Hyundai', 'Accent', 'Auto'), ('Hyundai', 'Tucson', 'Camioneta Cerrada y Abierta'), ('Hyundai', 'H-1', 'Minivan Pequeña'),
    ('Kia', 'Rio', 'Auto'), ('Kia', 'Picanto', 'Auto'), ('Kia', 'Sportage', 'Camioneta Cerrada y Abierta'),
    ('Chevrolet', 'Sail', 'Auto'), ('Chevrolet', 'N300', 'Furgo Pequeño'),
    ('Honda', 'CB190R', 'Moto Lineal'), ('Honda', 'Wave 110', 'Moto Lineal'),
    ('Bajaj', 'Torito', 'Mototaxi'), ('Bajaj', 'Pulsar NS200', 'Moto Lineal'),
    ('Mercedes-Benz', 'Sprinter', 'Furgon Grande'), ('Mercedes-Benz', 'Actros', 'Camion 2 Ejes'),
    ('Volvo', 'B12M', 'Omnibus'), ('Volvo', 'FH', 'Trailer Con Carreta');

INSERT INTO dbo.MARCA (nombre)
SELECT DISTINCT marca FROM @catalogo WHERE marca NOT IN (SELECT nombre FROM dbo.MARCA);

INSERT INTO dbo.MODELO (marca_id, nombre, tipo_vehiculo_id)
SELECT ma.marca_id, c.modelo, tv.tipo_vehiculo_id
FROM @catalogo c
JOIN dbo.MARCA ma ON ma.nombre = c.marca
JOIN dbo.TIPO_VEHICULO tv ON tv.nombre = c.tipo;
GO


/* =====================================================================
   6. ZONAS Y ESPACIOS (ejemplo; se amplían o reducen desde la aplicación)
   ===================================================================== */
DECLARE @sede INT = (SELECT sede_id FROM dbo.SEDE WHERE nombre = 'Cochera Los Ángeles');
DECLARE @zA INT, @zB INT, @zC INT, @n INT;
DECLARE @auto INT    = (SELECT tipo_vehiculo_id FROM dbo.TIPO_VEHICULO WHERE nombre = 'Auto');
DECLARE @cmta INT    = (SELECT tipo_vehiculo_id FROM dbo.TIPO_VEHICULO WHERE nombre = 'Camioneta Cerrada y Abierta');
DECLARE @mvan INT    = (SELECT tipo_vehiculo_id FROM dbo.TIPO_VEHICULO WHERE nombre = 'Minivan Grande');
DECLARE @moto INT    = (SELECT tipo_vehiculo_id FROM dbo.TIPO_VEHICULO WHERE nombre = 'Moto Lineal');
DECLARE @mtaxi INT   = (SELECT tipo_vehiculo_id FROM dbo.TIPO_VEHICULO WHERE nombre = 'Mototaxi');
DECLARE @bici INT    = (SELECT tipo_vehiculo_id FROM dbo.TIPO_VEHICULO WHERE nombre = 'Bicicleta');
DECLARE @bus INT     = (SELECT tipo_vehiculo_id FROM dbo.TIPO_VEHICULO WHERE nombre = 'Omnibus');
DECLARE @camion INT  = (SELECT tipo_vehiculo_id FROM dbo.TIPO_VEHICULO WHERE nombre = 'Camion 2 Ejes');
DECLARE @furgon INT  = (SELECT tipo_vehiculo_id FROM dbo.TIPO_VEHICULO WHERE nombre = 'Furgon Grande');
DECLARE @trailer INT = (SELECT tipo_vehiculo_id FROM dbo.TIPO_VEHICULO WHERE nombre = 'Trailer Con Carreta');

EXEC dbo.sp_zona_agregar @sede, 'A', 'Autos y camionetas (techada)', @zA OUTPUT;
EXEC dbo.sp_zona_agregar @sede, 'B', 'Motos, mototaxis y bicicletas', @zB OUTPUT;
EXEC dbo.sp_zona_agregar @sede, 'C', 'Vehículos pesados (patio)',     @zC OUTPUT;

EXEC dbo.sp_espacios_generar @zA,  1, 16, @auto,    @n OUTPUT;   -- A-01 a A-16 autos
EXEC dbo.sp_espacios_generar @zA, 17, 22, @cmta,    @n OUTPUT;   -- A-17 a A-22 camionetas
EXEC dbo.sp_espacios_generar @zA, 23, 24, @mvan,    @n OUTPUT;   -- A-23 a A-24 minivan grande
EXEC dbo.sp_espacios_generar @zB,  1, 10, @moto,    @n OUTPUT;   -- B-01 a B-10 motos
EXEC dbo.sp_espacios_generar @zB, 11, 13, @mtaxi,   @n OUTPUT;   -- B-11 a B-13 mototaxis
EXEC dbo.sp_espacios_generar @zB, 14, 16, @bici,    @n OUTPUT;   -- B-14 a B-16 bicicletas
EXEC dbo.sp_espacios_generar @zC,  1,  2, @bus,     @n OUTPUT;   -- C-01 a C-02 ómnibus
EXEC dbo.sp_espacios_generar @zC,  3,  4, @camion,  @n OUTPUT;   -- C-03 a C-04 camión 2 ejes
EXEC dbo.sp_espacios_generar @zC,  5,  5, @furgon,  @n OUTPUT;   -- C-05 furgón grande
EXEC dbo.sp_espacios_generar @zC,  6,  6, @trailer, @n OUTPUT;   -- C-06 tráiler

/* Un espacio en mantenimiento (desactivado) para mostrar el estado INACTIVO. */
DECLARE @esp INT = (SELECT espacio_id FROM dbo.ESPACIO WHERE zona_id = @zA AND numero = 16);
EXEC dbo.sp_espacio_actualizar @esp, @auto, 0;
GO


/* =====================================================================
   7. CLIENTES (con 1 a 3 teléfonos y dirección opcional)
   ===================================================================== */
DECLARE @c INT, @t INT;

EXEC dbo.sp_cliente_registrar 'DNI', '45678912', 'Juan', 'Pérez', 'Rojas', 'Jr. Los Cedros 245', '130105', '949123456', NULL, @c OUTPUT;
EXEC dbo.sp_telefono_agregar @c, '044281734';                         -- segundo teléfono (fijo)
EXEC dbo.sp_cliente_registrar 'DNI', '47851236', 'Rosa', 'Díaz', 'Vega', NULL, NULL, NULL, NULL, @c OUTPUT;
EXEC dbo.sp_cliente_registrar 'DNI', '41236987', 'Luis', 'Gómez', 'Paredes', 'Av. Perú 1020', '130101', '961457823', NULL, @c OUTPUT;
EXEC dbo.sp_cliente_registrar 'DNI', '48521473', 'Ana', 'Castillo', 'León', NULL, NULL, '978451236', NULL, @c OUTPUT;
EXEC dbo.sp_cliente_registrar 'DNI', '46587912', 'Pedro', 'Salazar', 'Ruiz', 'Calle Las Gardenias 88', '130105', '987654321', NULL, @c OUTPUT;
EXEC dbo.sp_telefono_agregar @c, '956321478';                         -- Pedro: 3 teléfonos
EXEC dbo.sp_telefono_agregar @c, '044295510', 'FIJO';
EXEC dbo.sp_cliente_registrar 'DNI', '70123456', 'Carmen Rosa', 'Quispe', 'Huamán', 'Mz. B Lt. 12 Wichanzao', '130105', '912345678', NULL, @c OUTPUT;
EXEC dbo.sp_cliente_registrar 'DNI', '72345678', 'Diego Alonso', 'Rodríguez', 'Alva', NULL, NULL, '934567812', NULL, @c OUTPUT;
EXEC dbo.sp_cliente_registrar 'DNI', '43219876', 'Miguel Ángel', 'Sánchez', 'Cruz', 'Av. España 1456', '130101', '945612378', NULL, @c OUTPUT;
EXEC dbo.sp_telefono_agregar @c, '923456781', NULL, 1;                -- nuevo principal
EXEC dbo.sp_cliente_registrar 'DNI', '40987654', 'Patricia', 'Flores', 'Reyes', 'Calle Bolognesi 330', '130102', '967812345', NULL, @c OUTPUT;
EXEC dbo.sp_cliente_registrar 'DNI', '71654321', 'Jhonatan', 'Vásquez', 'Lozano', NULL, NULL, '951753456', NULL, @c OUTPUT;
EXEC dbo.sp_cliente_registrar 'DNI', '44556677', 'Gloria', 'Ramos', 'Chávez', 'Av. Larco 789', '130111', '988776655', NULL, @c OUTPUT;
EXEC dbo.sp_cliente_registrar 'DNI', '42424242', 'Transportes', 'Norte', 'Express', 'Panamericana Norte Km 561', '130104', '944332211', NULL, @c OUTPUT;
EXEC dbo.sp_cliente_registrar 'CE',  '001234567', 'Andrés', 'Herrera', NULL, NULL, NULL, '932145698', NULL, @c OUTPUT;   -- extranjero, sin apellido materno
EXEC dbo.sp_cliente_registrar 'PAS', 'AB123456', 'Lucas', 'Moreau', NULL, NULL, NULL, NULL, NULL, @c OUTPUT;
EXEC dbo.sp_cliente_registrar 'DNI', '75395128', 'Valeria', 'Gutiérrez', 'Paz', 'Jr. Unión 512', '130105', '976543210', NULL, @c OUTPUT;
GO


/* =====================================================================
   8. OPERACIONES DE DEMOSTRACIÓN
   Procedimientos temporales de ayuda (#): buscan el modelo, el cliente y un espacio
   libre del tipo correcto y llaman a sp_checkin / sp_cobrar. Desaparecen al cerrar
   la conexión.
   Como EXEC no acepta expresiones como parámetro, las fechas se pasan como
   @base (inicio del turno) + @min (minutos desde ese inicio).
   ===================================================================== */
CREATE OR ALTER PROCEDURE #ingreso
    @placa VARCHAR(10), @marca VARCHAR(60), @modelo VARCHAR(60), @documento VARCHAR(12),
    @turno_id INT, @base DATETIME2(0), @min INT, @tipo VARCHAR(10) = 'POR_HORA', @meses TINYINT = 1,
    @ticket_id INT = NULL OUTPUT
AS
BEGIN
    DECLARE @fecha DATETIME2(0) = DATEADD(MINUTE, @min, @base);
    DECLARE @modelo_id INT = (SELECT mo.modelo_id FROM dbo.MODELO mo JOIN dbo.MARCA ma ON ma.marca_id = mo.marca_id
                              WHERE ma.nombre = @marca AND mo.nombre = @modelo);
    DECLARE @cliente_id INT = (SELECT cliente_id FROM dbo.CLIENTE WHERE numero_documento = @documento);
    DECLARE @tipo_id INT = (SELECT tipo_vehiculo_id FROM dbo.MODELO WHERE modelo_id = @modelo_id);
    DECLARE @espacio_id INT = (SELECT TOP 1 espacio_id FROM dbo.v_espacios_libres
                               WHERE tipo_vehiculo_id = @tipo_id ORDER BY zona, numero);
    EXEC dbo.sp_checkin @placa = @placa, @modelo_id = @modelo_id, @cliente_id = @cliente_id,
                        @espacio_id = @espacio_id, @turno_id = @turno_id, @tipo_alquiler = @tipo,
                        @meses = @meses, @fecha_entrada = @fecha, @ticket_id = @ticket_id OUTPUT;
END;
GO

CREATE OR ALTER PROCEDURE #salida
    @ticket_id INT, @turno_id INT, @metodo VARCHAR(20), @base DATETIME2(0), @min INT
AS
BEGIN
    DECLARE @fecha DATETIME2(0) = DATEADD(MINUTE, @min, @base);
    DECLARE @metodo_id INT = (SELECT metodo_pago_id FROM dbo.METODO_PAGO WHERE nombre = @metodo);
    DECLARE @monto DECIMAL(10, 2) = dbo.fn_calcular_monto(@ticket_id, @fecha);
    DECLARE @recibido DECIMAL(10, 2) = CASE WHEN @metodo = 'EFECTIVO' THEN CEILING(@monto / 10) * 10 END;  -- paga con billete
    EXEC dbo.sp_cobrar @ticket_id = @ticket_id, @turno_id = @turno_id, @metodo_pago_id = @metodo_id,
                       @monto_recibido = @recibido, @monto_esperado = @monto, @fecha_pago = @fecha;
END;
GO

CREATE OR ALTER PROCEDURE #cerrar_turno
    @turno_id INT, @base DATETIME2(0), @min INT, @ajuste DECIMAL(10, 2) = 0   -- ajuste: faltante (-) o sobrante (+)
AS
BEGIN
    DECLARE @fecha DATETIME2(0) = DATEADD(MINUTE, @min, @base);
    DECLARE @sistema DECIMAL(10, 2) = (SELECT cobrado_efectivo FROM dbo.v_arqueo_turno WHERE turno_id = @turno_id);
    DECLARE @declarado DECIMAL(10, 2) = @sistema + @ajuste;
    EXEC dbo.sp_turno_cerrar @turno_id = @turno_id, @efectivo_declarado = @declarado, @fecha_cierre = @fecha;
END;
GO

DECLARE @hoy DATETIME2(0) = CAST(CAST(SYSDATETIME() AS DATE) AS DATETIME2(0));   -- hoy a las 00:00
DECLARE @ahora DATETIME2(0) = SYSDATETIME();
DECLARE @admin INT  = (SELECT usuario_id FROM dbo.USUARIO WHERE dni = '11111111');
DECLARE @carlos INT = (SELECT usuario_id FROM dbo.USUARIO WHERE dni = '22222222');
DECLARE @maria INT  = (SELECT usuario_id FROM dbo.USUARIO WHERE dni = '33333333');
DECLARE @lucia INT  = (SELECT usuario_id FROM dbo.USUARIO WHERE dni = '44444444');
DECLARE @turno INT, @tk INT, @b DATETIME2(0), @f DATETIME2(0);

/* ---- Hace 28 días, turno de Lucía 08:00–20:00: alquiler mensual de una moto → hoy "POR VENCER" ---- */
SET @b = DATEADD(HOUR, 8, DATEADD(DAY, -28, @hoy));
EXEC dbo.sp_turno_abrir @lucia, @b, @turno OUTPUT;
EXEC #ingreso 'M4K321', 'Honda', 'Wave 110', '45678912', @turno, @b, 10, 'MENSUAL', 1;
EXEC #ingreso 'T9P100', 'Toyota', 'Yaris', '70123456', @turno, @b, 60, 'POR_HORA', 1, @tk OUTPUT;
EXEC #salida @tk, @turno, 'EFECTIVO', @b, 260;                       -- 3 h 20 min → tarifa base
EXEC #cerrar_turno @turno, @b, 720;

/* ---- Hace 3 días, turno de Carlos 08:00–20:00: 2 autos por mes de Pedro (S/ 200 - 10% = S/ 180 c/u) ---- */
SET @b = DATEADD(HOUR, 8, DATEADD(DAY, -3, @hoy));
EXEC dbo.sp_turno_abrir @carlos, @b, @turno OUTPUT;
EXEC #ingreso 'AMX111', 'Toyota', 'Corolla', '46587912', @turno, @b, 30, 'MENSUAL', 1;
EXEC #ingreso 'AMX222', 'Kia', 'Picanto', '46587912', @turno, @b, 35, 'MENSUAL', 2;   -- contrató 2 meses
EXEC #ingreso 'H2J555', 'Hyundai', 'Tucson', '43219876', @turno, @b, 120, 'POR_HORA', 1, @tk OUTPUT;
EXEC #salida @tk, @turno, 'YAPE', @b, 420;                           -- 5 h → base
EXEC #ingreso 'B7Q808', 'Nissan', 'Versa', '72345678', @turno, @b, 140, 'POR_HORA', 1, @tk OUTPUT;
EXEC #salida @tk, @turno, 'EFECTIVO', @b, 620;                       -- 8 h → base
EXEC #cerrar_turno @turno, @b, 720;

/* ---- Hace 2 días, turno de Carlos 07:00–21:00: cobros variados y una anulación del administrador ---- */
SET @b = DATEADD(HOUR, 7, DATEADD(DAY, -2, @hoy));
EXEC dbo.sp_turno_abrir @carlos, @b, @turno OUTPUT;
EXEC #ingreso 'MTX900', 'Bajaj', 'Torito', '71654321', @turno, @b, 15, 'POR_HORA', 1, @tk OUTPUT;
EXEC #salida @tk, @turno, 'EFECTIVO', @b, 775;                       -- 12 h 40 min → base + 1 h extra
EXEC #ingreso 'SPR404', 'Mercedes-Benz', 'Sprinter', '42424242', @turno, @b, 45, 'POR_HORA', 1, @tk OUTPUT;
EXEC #salida @tk, @turno, 'PLIN', @b, 445;
EXEC #ingreso 'ERR001', 'Kia', 'Rio', '40987654', @turno, @b, 90, 'POR_HORA', 1, @tk OUTPUT;
SET @f = DATEADD(MINUTE, 92, @b);
EXEC dbo.sp_anular_ticket @tk, @admin, 'Placa mal registrada por el cajero', @f;   -- libera el espacio
EXEC #ingreso 'ERR010', 'Kia', 'Rio', '40987654', @turno, @b, 95, 'POR_HORA', 1, @tk OUTPUT;
EXEC #salida @tk, @turno, 'EFECTIVO', @b, 275;
EXEC #cerrar_turno @turno, @b, 840;

/* ---- Ayer, turno de María 07:00–21:00: 4 cobros; al cerrar faltó S/ 1.00 ---- */
SET @b = DATEADD(HOUR, 7, DATEADD(DAY, -1, @hoy));
EXEC dbo.sp_turno_abrir @maria, @b, @turno OUTPUT;
EXEC #ingreso 'T7Y274', 'Kia', 'Rio', '45678912', @turno, @b, 50, 'POR_HORA', 1, @tk OUTPUT;
EXEC #salida @tk, @turno, 'EFECTIVO', @b, 240;                       -- Auto 3 h 10 → base
EXEC #ingreso 'AJH908', 'Mercedes-Benz', 'Actros', '41236987', @turno, @b, 20, 'POR_HORA', 1, @tk OUTPUT;
EXEC #salida @tk, @turno, 'YAPE', @b, 810;                           -- Camión 13 h 10 → base + 2 h extra
EXEC #ingreso 'Z1I490', 'Bajaj', 'Pulsar NS200', '47851236', @turno, @b, 350, 'POR_HORA', 1, @tk OUTPUT;
EXEC #salida @tk, @turno, 'EFECTIVO', @b, 480;                       -- Moto 2 h 10 → base
EXEC #ingreso 'T8R822', 'Nissan', 'Frontier', '45678912', @turno, @b, 50, 'POR_HORA', 1, @tk OUTPUT;
EXEC #salida @tk, @turno, 'PLIN', @b, 600;                           -- Camioneta 9 h 10 → base
EXEC #cerrar_turno @turno, @b, 840, -1.00;

/* ---- Hoy, turno de Carlos abierto hace 14 h: vehículos dentro con distintas alertas ---- */
SET @b = DATEADD(MINUTE, -840, @ahora);
EXEC dbo.sp_turno_abrir @carlos, @b, @turno OUTPUT;
EXEC #ingreso 'MTR456', 'Honda',  'CB190R',  '45678912',  @turno, @b, 55;    -- dentro 13 h 05 → +12H
EXEC #ingreso 'BUS321', 'Volvo',  'B12M',    '41236987',  @turno, @b, 100;   -- dentro 12 h 20 → +12H
EXEC #ingreso 'XYZ789', 'Toyota', 'Hilux',   '47851236',  @turno, @b, 130;   -- dentro 11 h 50 → POR VENCER
EXEC #ingreso 'ABC123', 'Toyota', 'Yaris',   '48521473',  @turno, @b, 720;   -- dentro 2 h → OK
EXEC #ingreso 'CE7788', 'Nissan', 'Sentra',  '001234567', @turno, @b, 795;   -- dentro 45 min, cliente extranjero
GO


/* =====================================================================
   Verificación: cantidad de filas por tabla y resumen de ocupación.
   ===================================================================== */
SELECT t.name AS tabla, SUM(p.rows) AS filas
FROM sys.tables t
JOIN sys.partitions p ON p.object_id = t.object_id AND p.index_id IN (0, 1)
WHERE t.is_ms_shipped = 0
GROUP BY t.name
ORDER BY t.name;

SELECT zona, estado, COUNT(*) AS espacios
FROM dbo.v_ocupacion_espacios
GROUP BY zona, estado
ORDER BY zona, estado;

SELECT codigo_ticket, placa, codigo_espacio, tipo_alquiler, alerta, monto_actual
FROM dbo.v_vehiculos_dentro
ORDER BY fecha_entrada;

PRINT 'Datos iniciales y de demostración cargados. Siguiente paso: 05_seguridad.sql (o 04 si se migra la base POO).';
GO
