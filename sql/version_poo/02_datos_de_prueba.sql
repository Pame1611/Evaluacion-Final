/* =====================================================================
   Cochera Los Ángeles v2.0 - Datos de prueba
   Los mismos datos que carga la aplicación (DatosIniciales.java): roles, usuarios,
   tarifario de 12 h con tarifa mensual, marcas y modelos, clientes, un turno
   cerrado con 4 ventas, 4 vehículos por hora dentro y 2 alquileres mensuales.
   Las fechas se calculan desde la hora actual, así las alertas salen igual que en la app.

   Ejecutar DESPUÉS de 01_crear_base.sql.
     SSMS: abrir este archivo > Execute (F5).
     Consola: sqlcmd -S localhost -E -i 02_datos_de_prueba.sql
   Usuarios: 11111111 / admin123 (ADMIN), 22222222 y 33333333 / cajero123 (EMPLEADO).
   ===================================================================== */

USE CocheraLosAngeles;
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET NOCOUNT ON;


/* ---------- Roles y usuarios (contraseñas en SHA-256, igual que Usuario.java) ---------- */
INSERT INTO dbo.ROL (nombre, descripcion) VALUES
    ('ADMIN', 'Administrador: tarifario, usuarios, clientes, marcas y modelos, reportes'),
    ('EMPLEADO', 'Cajero: turnos de caja, entradas y cobros');

INSERT INTO dbo.USUARIO (rol_id, dni, password_hash, nombre_completo) VALUES
    (1, '11111111', '240be518fabd2724ddb6f04eeb1da5967448d7e831c08c8fa822809f74c720a9', 'Administrador General'), -- admin123
    (2, '22222222', '1ed4353e845e2e537e017c0fac3a0d402d231809b7989e90da15191c1148a93f', 'Carlos Ramírez'),        -- cajero123
    (2, '33333333', '1ed4353e845e2e537e017c0fac3a0d402d231809b7989e90da15191c1148a93f', 'Maria Torres');          -- cajero123

/* ---------- Tarifario: base por 12 h, sobrecargo por hora extra y tarifa mensual ---------- */
INSERT INTO dbo.TARIFA (tipo_vehiculo, costo_base_12h, sobrecargo_hora, tarifa_mensual) VALUES
    ('Bicicleta', 3.00, 1.00, 40.00),                 -- 1
    ('Triciclo', 4.00, 1.00, 60.00),                  -- 2
    ('Moto Lineal', 4.00, 1.00, 60.00),               -- 3
    ('Carretilla', 5.00, 1.00, 60.00),                -- 4
    ('Mototaxi', 5.00, 1.00, 80.00),                  -- 5
    ('Auto', 6.00, 1.00, 200.00),                     -- 6
    ('Furgo Pequeño', 8.00, 1.00, 250.00),            -- 7
    ('Camioneta Cerrada y Abierta', 8.00, 1.50, 300.00), -- 8
    ('Minivan Pequeña', 9.00, 1.50, 300.00),          -- 9
    ('Furgon Grande', 10.00, 1.50, 350.00),           -- 10
    ('Minivan Grande', 10.00, 1.50, 350.00),          -- 11
    ('Camion 1 Eje', 12.00, 1.50, 400.00),            -- 12
    ('Micro', 12.00, 1.50, 400.00),                   -- 13
    ('Maquinaria Pequeña', 12.00, 1.50, 400.00),      -- 14
    ('Omnibus', 13.00, 1.50, 450.00),                 -- 15
    ('Mini Bus', 13.00, 1.50, 450.00),                -- 16
    ('Camion 2 Ejes', 15.00, 1.50, 500.00),           -- 17
    ('Maquinaria Grande', 15.00, 1.50, 500.00),       -- 18
    ('Volquete', 15.00, 1.50, 500.00),                -- 19
    ('Omnibus 2 Pisos', 20.00, 1.50, 650.00),         -- 20
    ('Trailer Sin Carreta', 20.00, 1.50, 650.00),     -- 21
    ('Trailer Con Carreta', 30.00, 1.50, 800.00);     -- 22

/* ---------- Marcas y modelos (cada marca tiene "Desconocido", sin tipo) ---------- */
INSERT INTO dbo.MARCA (nombre) VALUES
    ('Desconocido'), ('Toyota'), ('Nissan'), ('Hyundai'), ('Kia'), ('Chevrolet'), ('Honda'), ('Bajaj'),
    ('Mercedes-Benz'), ('Volvo');

INSERT INTO dbo.MODELO (marca_id, nombre, tarifa_id)
SELECT marca_id, 'Desconocido', NULL FROM dbo.MARCA;

INSERT INTO dbo.MODELO (marca_id, nombre, tarifa_id)
SELECT ma.marca_id, v.modelo, v.tarifa_id
FROM (VALUES
    ('Toyota', 'Yaris', 6), ('Toyota', 'Corolla', 6), ('Toyota', 'Hilux', 8), ('Toyota', 'Hiace', 11),
    ('Nissan', 'Sentra', 6), ('Nissan', 'Versa', 6), ('Nissan', 'Frontier', 8),
    ('Hyundai', 'Accent', 6), ('Hyundai', 'Tucson', 8), ('Hyundai', 'H-1', 9),
    ('Kia', 'Rio', 6), ('Kia', 'Picanto', 6), ('Kia', 'Sportage', 8),
    ('Chevrolet', 'Sail', 6), ('Chevrolet', 'N300', 7),
    ('Honda', 'CB190R', 3), ('Honda', 'Wave 110', 3),
    ('Bajaj', 'Torito', 5), ('Bajaj', 'Pulsar NS200', 3),
    ('Mercedes-Benz', 'Sprinter', 10), ('Mercedes-Benz', 'Actros', 17),
    ('Volvo', 'B12M', 15), ('Volvo', 'FH', 22)
) AS v (marca, modelo, tarifa_id)
JOIN dbo.MARCA ma ON ma.nombre = v.marca;

/* ---------- Pagos ---------- */
INSERT INTO dbo.METODO_PAGO (nombre, es_efectivo) VALUES ('EFECTIVO', 1), ('YAPE', 0), ('PLIN', 0);

/* ---------- Clientes ---------- */
INSERT INTO dbo.CLIENTE (numero_documento, nombre_completo, telefono, fecha_registro) VALUES
    ('45678912', 'Juan Pérez Rojas', '949123456', DATEADD(DAY, -3, SYSDATETIME())),   -- 1
    ('47851236', 'Rosa Díaz Vega', NULL, DATEADD(DAY, -3, SYSDATETIME())),            -- 2
    ('41236987', 'Luis Gómez Paredes', '961457823', DATEADD(DAY, -2, SYSDATETIME())), -- 3
    ('48521473', 'Ana Castillo León', NULL, DATEADD(DAY, -1, SYSDATETIME())),         -- 4
    ('46587912', 'Pedro Salazar Ruiz', '987654321', DATEADD(DAY, -1, SYSDATETIME())); -- 5

/* ---------- Movimientos de demostración ---------- */
DECLARE @ahora DATETIME2(0) = SYSDATETIME();
DECLARE @anio CHAR(4) = CAST(YEAR(@ahora) AS CHAR(4));
DECLARE @maria INT = (SELECT usuario_id FROM dbo.USUARIO WHERE dni = '33333333');
DECLARE @carlos INT = (SELECT usuario_id FROM dbo.USUARIO WHERE dni = '22222222');

/* Turno cerrado de ayer (María) de 07:00 a 19:00, con 4 cobros. */
DECLARE @apertura DATETIME2(0) = DATEADD(HOUR, 7, CAST(CAST(DATEADD(DAY, -1, @ahora) AS DATE) AS DATETIME2(0)));
INSERT INTO dbo.TURNO_CAJA (usuario_id, fecha_apertura, estado) VALUES (@maria, @apertura, 'ABIERTO');
DECLARE @turno_ayer INT = SCOPE_IDENTITY();

/* Turno de Carlos (entró hace 14 h y ya cerró): en él se registraron los vehículos que siguen dentro. */
INSERT INTO dbo.TURNO_CAJA (usuario_id, fecha_apertura, fecha_cierre, efectivo_sistema, efectivo_declarado,
                            diferencia, estado)
VALUES (@carlos, DATEADD(HOUR, -14, @ahora), DATEADD(MINUTE, -30, @ahora), 0, 0, 0, 'CERRADO');
DECLARE @turno_carlos INT = SCOPE_IDENTITY();

/* {placa, tarifa, minutos de estadía, hora de salida desde la apertura, método, cliente, marca, modelo} */
DECLARE @historicos TABLE (n INT, placa VARCHAR(10), tarifa_id INT, minutos INT, horas_salida INT, metodo VARCHAR(20),
                           cliente_id INT, marca VARCHAR(60), modelo VARCHAR(60));
INSERT INTO @historicos VALUES
    (1, 'T7Y274', 6, 190, 4, 'EFECTIVO', 1, 'Kia', 'Rio'),               -- Auto 3h10: tarifa base S/ 6.00
    (2, 'AJH908', 17, 790, 6, 'YAPE', 3, 'Mercedes-Benz', 'Actros'),     -- Camion 2 ejes 13h10: 15 + 2 h extra = S/ 18.00
    (3, 'Z1I490', 3, 130, 8, 'EFECTIVO', 2, 'Bajaj', 'Pulsar NS200'),    -- Moto lineal 2h10: S/ 4.00
    (4, 'T8R822', 8, 550, 10, 'PLIN', 1, 'Nissan', 'Frontier');          -- Camioneta 9h10: S/ 8.00

INSERT INTO dbo.VEHICULO (placa, fecha_registro)
SELECT placa, DATEADD(MINUTE, -minutos, DATEADD(HOUR, horas_salida, @apertura)) FROM @historicos;

INSERT INTO dbo.TICKET (codigo_ticket, placa, tarifa_id, turno_entrada_id, cliente_id, modelo_id, tipo_alquiler,
                        fecha_entrada, fecha_salida, estado)
SELECT 'TK-' + @anio + '-' + RIGHT('000000' + CAST(h.n AS VARCHAR(6)), 6), h.placa, h.tarifa_id, @turno_ayer,
       h.cliente_id, mo.modelo_id, 'POR_HORA',
       DATEADD(MINUTE, -h.minutos, DATEADD(HOUR, h.horas_salida, @apertura)), DATEADD(HOUR, h.horas_salida, @apertura),
       'PAGADO'
FROM @historicos h
JOIN dbo.MARCA ma ON ma.nombre = h.marca
JOIN dbo.MODELO mo ON mo.marca_id = ma.marca_id AND mo.nombre = h.modelo;

/* El monto sale de fn_calcular_monto (la misma regla que Alquiler.calcularMonto()). */
INSERT INTO dbo.PAGO (ticket_id, turno_id, metodo_pago_id, numero_comprobante, cliente_id,
                      monto_total, monto_recibido, vuelto, fecha_pago)
SELECT t.ticket_id, @turno_ayer, mp.metodo_pago_id, 'NV01-' + RIGHT('000000' + CAST(h.n AS VARCHAR(6)), 6),
       t.cliente_id, dbo.fn_calcular_monto(t.ticket_id, t.fecha_salida), dbo.fn_calcular_monto(t.ticket_id, t.fecha_salida),
       0, t.fecha_salida
FROM @historicos h
JOIN dbo.TICKET t ON t.placa = h.placa
JOIN dbo.METODO_PAGO mp ON mp.nombre = h.metodo;

/* RP-01: cada cobro genera la venta del cliente. */
INSERT INTO dbo.VENTA (cliente_id, ticket_id, pago_id, fecha, subtotal, descuento, total)
SELECT p.cliente_id, p.ticket_id, p.pago_id, p.fecha_pago, p.monto_total, 0, p.monto_total
FROM dbo.PAGO p;

/* Cierre del turno de ayer: el sistema esperaba el efectivo cobrado y María declaró S/ 1.00 menos. */
DECLARE @efectivo DECIMAL(10, 2) = (SELECT SUM(p.monto_total) FROM dbo.PAGO p
                                    JOIN dbo.METODO_PAGO m ON m.metodo_pago_id = p.metodo_pago_id
                                    WHERE p.turno_id = @turno_ayer AND m.es_efectivo = 1);
UPDATE dbo.TURNO_CAJA
SET fecha_cierre = DATEADD(HOUR, 12, @apertura), efectivo_sistema = @efectivo, efectivo_declarado = @efectivo - 1,
    diferencia = -1, estado = 'CERRADO'
WHERE turno_id = @turno_ayer;

/* Vehículos por hora que siguen dentro (alertas OK, POR VENCER y +12H). */
DECLARE @dentro TABLE (n INT, placa VARCHAR(10), tarifa_id INT, minutos INT, cliente_id INT, marca VARCHAR(60),
                       modelo VARCHAR(60));
INSERT INTO @dentro VALUES
    (5, 'ABC123', 6, 120, 4, 'Toyota', 'Yaris'),     -- Auto 2 h: tarifa base, OK
    (6, 'XYZ789', 8, 710, 2, 'Toyota', 'Hilux'),     -- Camioneta 11h50: tarifa base, POR VENCER
    (7, 'BUS321', 15, 740, 3, 'Volvo', 'B12M'),      -- Omnibus 12h20: dentro de los 30 min de tolerancia, +12H
    (8, 'MTR456', 3, 785, 1, 'Honda', 'CB190R');     -- Moto lineal 13h05: base + 2 h extra, +12H

INSERT INTO dbo.VEHICULO (placa, fecha_registro) SELECT placa, DATEADD(MINUTE, -minutos, @ahora) FROM @dentro;

INSERT INTO dbo.TICKET (codigo_ticket, placa, tarifa_id, turno_entrada_id, cliente_id, modelo_id, tipo_alquiler,
                        fecha_entrada, estado)
SELECT 'TK-' + @anio + '-' + RIGHT('000000' + CAST(d.n AS VARCHAR(6)), 6), d.placa, d.tarifa_id, @turno_carlos,
       d.cliente_id, mo.modelo_id, 'POR_HORA', DATEADD(MINUTE, -d.minutos, @ahora), 'EN_CURSO'
FROM @dentro d
JOIN dbo.MARCA ma ON ma.nombre = d.marca
JOIN dbo.MODELO mo ON mo.marca_id = ma.marca_id AND mo.nombre = d.modelo;

/* RP-03: Pedro guarda 2 autos por mes (S/ 200.00 - 10% = S/ 180.00 cada uno, S/ 360.00 en total). */
DECLARE @inicio_mes DATETIME2(0) = DATEADD(MINUTE, 30, DATEADD(HOUR, 8, CAST(CAST(DATEADD(DAY, -3, @ahora) AS DATE) AS DATETIME2(0))));
INSERT INTO dbo.VEHICULO (placa, fecha_registro) VALUES ('AMX111', @inicio_mes), ('AMX222', DATEADD(MINUTE, 5, @inicio_mes));

INSERT INTO dbo.TICKET (codigo_ticket, placa, tarifa_id, turno_entrada_id, cliente_id, modelo_id, tipo_alquiler,
                        fecha_entrada, fecha_inicio, fecha_fin, descuento, estado)
SELECT 'TK-' + @anio + '-' + RIGHT('000000' + CAST(v.n AS VARCHAR(6)), 6), v.placa, 6, @turno_carlos, 5,
       mo.modelo_id, 'MENSUAL', v.inicio, v.inicio, DATEADD(DAY, 30, v.inicio), 20.00, 'EN_CURSO'
FROM (VALUES (9, 'AMX111', 'Toyota', 'Corolla', @inicio_mes),
             (10, 'AMX222', 'Kia', 'Picanto', DATEADD(MINUTE, 5, @inicio_mes))) AS v (n, placa, marca, modelo, inicio)
JOIN dbo.MARCA ma ON ma.nombre = v.marca
JOIN dbo.MODELO mo ON mo.marca_id = ma.marca_id AND mo.nombre = v.modelo;

PRINT 'Datos de prueba cargados.';
SELECT 'USUARIO' AS tabla, COUNT(*) AS filas FROM dbo.USUARIO UNION ALL
SELECT 'TARIFA', COUNT(*) FROM dbo.TARIFA UNION ALL
SELECT 'MARCA', COUNT(*) FROM dbo.MARCA UNION ALL
SELECT 'MODELO', COUNT(*) FROM dbo.MODELO UNION ALL
SELECT 'CLIENTE', COUNT(*) FROM dbo.CLIENTE UNION ALL
SELECT 'TICKET', COUNT(*) FROM dbo.TICKET UNION ALL
SELECT 'PAGO', COUNT(*) FROM dbo.PAGO UNION ALL
SELECT 'VENTA', COUNT(*) FROM dbo.VENTA;
