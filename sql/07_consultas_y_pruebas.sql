/* =====================================================================
   COCHERA LOS ÁNGELES — Proyecto Final de Base de Datos (UPN 2026-2)
   Script 07: CONSULTAS DEL INFORME y PRUEBA DE REQUERIMIENTOS (sección 5.10)

   Requisito: 01, 02 y 03 ejecutados (usa los datos de demostración).
   Parte A: consultas (JOIN, GROUP BY, HAVING, subconsultas, funciones de ventana, vistas).
   Parte B: prueba de cada requerimiento dentro de UNA transacción que al final se
            DESHACE (ROLLBACK): la base queda exactamente igual que antes.
   ===================================================================== */

USE CocheraLosAngelesBD;
GO
SET NOCOUNT ON;
GO

/* =====================================================================
   PARTE A — CONSULTAS
   ===================================================================== */

/* A1. Ingresos por día y método de pago (JOIN + GROUP BY). */
SELECT CAST(p.fecha_pago AS DATE) AS dia, m.nombre AS metodo, COUNT(*) AS cobros,
       SUM(p.monto_total) AS total
FROM dbo.PAGO p
JOIN dbo.METODO_PAGO m ON m.metodo_pago_id = p.metodo_pago_id
JOIN dbo.TICKET t ON t.ticket_id = p.ticket_id
WHERE t.estado = 'PAGADO'
GROUP BY CAST(p.fecha_pago AS DATE), m.nombre
ORDER BY dia, metodo;

/* A2. Ingresos por tipo de vehículo (cadena placa → modelo → tipo, consecuencia de la 3FN). */
SELECT tv.nombre AS tipo_vehiculo, COUNT(*) AS cobros, SUM(p.monto_total) AS total,
       CAST(AVG(p.monto_total) AS DECIMAL(10, 2)) AS promedio
FROM dbo.PAGO p
JOIN dbo.TICKET t ON t.ticket_id = p.ticket_id
JOIN dbo.VEHICULO v ON v.placa = t.placa
JOIN dbo.MODELO mo ON mo.modelo_id = v.modelo_id
JOIN dbo.TIPO_VEHICULO tv ON tv.tipo_vehiculo_id = mo.tipo_vehiculo_id
GROUP BY tv.nombre
ORDER BY total DESC;

/* A3. Ocupación por zona en porcentaje (vista + agregados). */
SELECT zona,
       SUM(CASE WHEN estado = 'OCUPADO' THEN 1 ELSE 0 END) AS ocupados,
       SUM(CASE WHEN estado = 'LIBRE' THEN 1 ELSE 0 END) AS libres,
       SUM(CASE WHEN estado = 'INACTIVO' THEN 1 ELSE 0 END) AS inactivos,
       CAST(100.0 * SUM(CASE WHEN estado = 'OCUPADO' THEN 1 ELSE 0 END)
            / NULLIF(SUM(CASE WHEN estado <> 'INACTIVO' THEN 1 ELSE 0 END), 0) AS DECIMAL(5, 1)) AS porcentaje_ocupacion
FROM dbo.v_ocupacion_espacios
GROUP BY zona
ORDER BY zona;

/* A4. Clientes con más de un teléfono (HAVING). */
SELECT c.numero_documento, c.nombre_completo, COUNT(t.telefono_id) AS telefonos,
       STRING_AGG(t.numero + CASE WHEN t.es_principal = 1 THEN ' (principal)' ELSE '' END, ', ') AS numeros
FROM dbo.CLIENTE c
JOIN dbo.TELEFONO_CLIENTE t ON t.cliente_id = c.cliente_id
GROUP BY c.numero_documento, c.nombre_completo
HAVING COUNT(t.telefono_id) > 1;

/* A5. Ranking de clientes por gasto (función de ventana). */
SELECT RANK() OVER (ORDER BY SUM(total) DESC) AS puesto, cliente, numero_documento,
       COUNT(*) AS compras, SUM(total) AS gasto_total
FROM dbo.v_ventas_cliente
GROUP BY cliente, numero_documento;

/* A6. Alquileres mensuales vigentes o por vencer con su fecha de fin. */
SELECT codigo_ticket, placa, cliente, codigo_espacio, fecha_inicio, fecha_fin, meses_contratados,
       total_contratado, situacion
FROM dbo.v_alquileres_mensuales
WHERE situacion IN ('VIGENTE', 'POR VENCER', 'VENCIDO')
ORDER BY fecha_fin;

/* A7. Turnos con diferencia en el arqueo (faltante o sobrante). */
SELECT turno_id, cajero, fecha_apertura, fecha_cierre, efectivo_sistema, efectivo_declarado, diferencia
FROM dbo.v_arqueo_turno
WHERE diferencia <> 0;

/* A8. Tickets anulados con quién y por qué. */
SELECT t.codigo_ticket, t.placa, a.fecha, u.nombre_completo AS anulado_por, a.motivo
FROM dbo.ANULACION a
JOIN dbo.TICKET t ON t.ticket_id = a.ticket_id
JOIN dbo.USUARIO u ON u.usuario_id = a.usuario_id;

/* A9. Clientes por distrito (cadena distrito → provincia → departamento, 3FN). */
SELECT de.nombre AS departamento, pr.nombre AS provincia, d.nombre AS distrito, COUNT(c.cliente_id) AS clientes
FROM dbo.DISTRITO d
JOIN dbo.PROVINCIA pr ON pr.provincia_id = d.provincia_id
JOIN dbo.DEPARTAMENTO de ON de.departamento_id = pr.departamento_id
LEFT JOIN dbo.CLIENTE c ON c.distrito_id = d.distrito_id
GROUP BY de.nombre, pr.nombre, d.nombre
HAVING COUNT(c.cliente_id) > 0
ORDER BY clientes DESC;

/* A10. Vehículos que nunca pagaron (subconsulta NOT EXISTS). */
SELECT v.placa, ma.nombre AS marca, mo.nombre AS modelo
FROM dbo.VEHICULO v
JOIN dbo.MODELO mo ON mo.modelo_id = v.modelo_id
JOIN dbo.MARCA ma ON ma.marca_id = mo.marca_id
WHERE NOT EXISTS (SELECT 1 FROM dbo.TICKET t JOIN dbo.PAGO p ON p.ticket_id = t.ticket_id WHERE t.placa = v.placa);

/* A11. Cobros de un cajero entre dos fechas (procedimiento de reporte). */
DECLARE @desde DATE = DATEADD(DAY, -30, CAST(SYSDATETIME() AS DATE)), @hasta DATE = CAST(SYSDATETIME() AS DATE);
EXEC dbo.sp_consultar_transacciones '22222222', @desde, @hasta;
GO


/* =====================================================================
   PARTE B — PRUEBA DE REQUERIMIENTOS (todo se deshace al final)
   ===================================================================== */
DECLARE @r TABLE (n INT IDENTITY, codigo VARCHAR(6), requerimiento NVARCHAR(120), resultado VARCHAR(10), detalle NVARCHAR(300));
DECLARE @ok BIT, @det NVARCHAR(300), @x INT;
DECLARE @admin INT = (SELECT usuario_id FROM dbo.USUARIO WHERE dni = '11111111');
DECLARE @cajera INT = (SELECT usuario_id FROM dbo.USUARIO WHERE dni = '33333333');
DECLARE @turno INT, @cliente INT, @tk INT, @tk2 INT, @codigo CHAR(14), @pago INT, @nv CHAR(11),
        @monto DECIMAL(10, 2), @vuelto DECIMAL(10, 2), @zona INT, @creados INT, @esp INT;

BEGIN TRANSACTION;

/* RF01 Inicio de sesión por DNI y contraseña cifrada */
SET @ok = CASE WHEN EXISTS (SELECT 1 FROM dbo.USUARIO WHERE dni = '33333333' AND activo = 1
                            AND password_hash = LOWER(CONVERT(CHAR(64), HASHBYTES('SHA2_256', CAST('cajero123' AS VARCHAR(20))), 2)))
               THEN 1 ELSE 0 END;
INSERT INTO @r VALUES ('RF01', N'Login por DNI y SHA-256', IIF(@ok = 1, 'OK', 'FALLA'), NULL);

/* RF02 Abrir turno (y no permitir dos abiertos) */
BEGIN TRY
    EXEC dbo.sp_turno_abrir @cajera, NULL, @turno OUTPUT;
    BEGIN TRY EXEC dbo.sp_turno_abrir @cajera, NULL, @x OUTPUT; SET @ok = 0; END TRY BEGIN CATCH SET @ok = 1; END CATCH
    INSERT INTO @r VALUES ('RF02', N'Abrir turno; segundo turno abierto rechazado', IIF(@ok = 1, 'OK', 'FALLA'), NULL);
END TRY BEGIN CATCH INSERT INTO @r VALUES ('RF02', N'Abrir turno', 'FALLA', ERROR_MESSAGE()); END CATCH

/* RF06 Cliente con varios teléfonos y dirección */
BEGIN TRY
    EXEC dbo.sp_cliente_registrar 'DNI', '60606060', 'Rocío', 'Prueba', 'Requisito', 'Av. Prueba 100', '130105',
                                  '911111111', NULL, @cliente OUTPUT;
    EXEC dbo.sp_telefono_agregar @cliente, '922222222';
    EXEC dbo.sp_telefono_agregar @cliente, '044200300', 'FIJO', 1;
    SELECT @x = COUNT(*) FROM dbo.TELEFONO_CLIENTE WHERE cliente_id = @cliente;
    SET @det = (SELECT telefono_principal + N' / ' + distrito + N', ' + provincia FROM dbo.v_cliente_detalle WHERE cliente_id = @cliente);
    INSERT INTO @r VALUES ('RF06', N'Cliente con 3 teléfonos, principal y dirección con ubigeo', IIF(@x = 3, 'OK', 'FALLA'), @det);
END TRY BEGIN CATCH INSERT INTO @r VALUES ('RF06', N'Cliente con teléfonos', 'FALLA', ERROR_MESSAGE()); END CATCH

/* RF07 Vehículos, marcas y modelos (modelo nuevo con su tipo) */
DECLARE @modelo INT, @marca INT = (SELECT marca_id FROM dbo.MARCA WHERE nombre = 'Toyota');
DECLARE @tipo_auto INT = (SELECT tipo_vehiculo_id FROM dbo.TIPO_VEHICULO WHERE nombre = 'Auto');
BEGIN TRY
    EXEC dbo.sp_modelo_agregar @marca, 'Etios', @tipo_auto, @modelo OUTPUT;
    INSERT INTO @r VALUES ('RF07', N'Agregar modelo con tipo de vehículo', 'OK', N'Toyota Etios');
END TRY BEGIN CATCH INSERT INTO @r VALUES ('RF07', N'Agregar modelo', 'FALLA', ERROR_MESSAGE()); END CATCH

/* RF09 Zonas y espacios configurables (ampliación) */
DECLARE @sede INT = (SELECT TOP 1 sede_id FROM dbo.SEDE);
BEGIN TRY
    EXEC dbo.sp_zona_agregar @sede, 'D', 'Ampliación de prueba', @zona OUTPUT;
    EXEC dbo.sp_espacios_generar @zona, 1, 5, @tipo_auto, @creados OUTPUT;
    INSERT INTO @r VALUES ('RF09', N'Crear zona nueva con 5 espacios', IIF(@creados = 5, 'OK', 'FALLA'), NULL);
END TRY BEGIN CATCH INSERT INTO @r VALUES ('RF09', N'Crear zona y espacios', 'FALLA', ERROR_MESSAGE()); END CATCH

/* RF03 Entrada con espacio; espacio ocupado o de otro tipo rechazado */
SET @esp = (SELECT espacio_id FROM dbo.ESPACIO WHERE zona_id = @zona AND numero = 1);
BEGIN TRY
    EXEC dbo.sp_checkin 'PRB001', @modelo, @cliente, @esp, @turno, 'POR_HORA', 1, 10, NULL, NULL, @tk OUTPUT, @codigo OUTPUT;
    SET @ok = 0;
    BEGIN TRY EXEC dbo.sp_checkin 'PRB002', @modelo, @cliente, @esp, @turno; END TRY BEGIN CATCH SET @ok = 1; END CATCH
    INSERT INTO @r VALUES ('RF03', N'Entrada en espacio libre; mismo espacio rechazado', IIF(@ok = 1, 'OK', 'FALLA'), @codigo);
END TRY BEGIN CATCH INSERT INTO @r VALUES ('RF03', N'Entrada con espacio', 'FALLA', ERROR_MESSAGE()); END CATCH

/* RF04 Salida y cobro (base calcula el monto y el vuelto) */
BEGIN TRY
    DECLARE @salida DATETIME2(0) = DATEADD(MINUTE, 13 * 60 + 5, (SELECT fecha_entrada FROM dbo.TICKET WHERE ticket_id = @tk));
    EXEC dbo.sp_cobrar @tk, @turno, 1, 20.00, NULL, @salida, @pago OUTPUT, @nv OUTPUT, @monto OUTPUT, @vuelto OUTPUT;
    -- Auto: 13 h 05 min = 6.00 base + 2 h extra x 1.00 = 8.00; paga con 20 → vuelto 12
    INSERT INTO @r VALUES ('RF04', N'Cobro 13 h 05 min de auto = S/ 8.00, vuelto S/ 12.00',
                           IIF(@monto = 8.00 AND @vuelto = 12.00, 'OK', 'FALLA'), @nv);
END TRY BEGIN CATCH INSERT INTO @r VALUES ('RF04', N'Cobro', 'FALLA', ERROR_MESSAGE()); END CATCH

/* RF05 Alquiler mensual con precio y descuento pactados (3 meses) */
SET @esp = (SELECT espacio_id FROM dbo.ESPACIO WHERE zona_id = @zona AND numero = 2);
BEGIN TRY
    EXEC dbo.sp_checkin 'PRB003', @modelo, @cliente, @esp, @turno, 'MENSUAL', 3, 10, NULL, NULL, @tk2 OUTPUT;
    SET @monto = dbo.fn_calcular_monto(@tk2, SYSDATETIME());   -- 200 x 3 x 0.90 = 540
    INSERT INTO @r VALUES ('RF05', N'Mensual 3 meses: 200 x 3 - 10% = S/ 540.00', IIF(@monto = 540.00, 'OK', 'FALLA'),
                           CAST(@monto AS NVARCHAR(20)));
END TRY BEGIN CATCH INSERT INTO @r VALUES ('RF05', N'Alquiler mensual', 'FALLA', ERROR_MESSAGE()); END CATCH

/* RF08 Cambio de tarifa auditado (el contrato mensual ya firmado no cambia) */
BEGIN TRY
    SELECT @x = COUNT(*) FROM dbo.AUDITORIA_TARIFA;
    EXEC dbo.sp_tarifa_actualizar @tipo_auto, 7.00, 1.00, 250.00, @admin;
    SET @ok = IIF((SELECT COUNT(*) FROM dbo.AUDITORIA_TARIFA) = @x + 1
                  AND dbo.fn_calcular_monto(@tk2, SYSDATETIME()) = 540.00, 1, 0);
    INSERT INTO @r VALUES ('RF08', N'Tarifa cambiada y auditada; mensual pactado sigue en S/ 540', IIF(@ok = 1, 'OK', 'FALLA'), NULL);
END TRY BEGIN CATCH INSERT INTO @r VALUES ('RF08', N'Cambio de tarifa', 'FALLA', ERROR_MESSAGE()); END CATCH

/* RF10 Anulación y corrección de método de pago (solo administrador, auditadas) */
BEGIN TRY
    SET @ok = 0;
    BEGIN TRY EXEC dbo.sp_anular_ticket @tk2, @cajera, 'Intento sin permiso'; END TRY BEGIN CATCH SET @ok = 1; END CATCH
    EXEC dbo.sp_anular_ticket @tk2, @admin, 'Prueba de anulación del requerimiento';
    EXEC dbo.sp_pago_cambiar_metodo @pago, 2, @admin, 'Prueba: pagó con Yape';
    SET @ok = IIF(@ok = 1 AND (SELECT estado FROM dbo.TICKET WHERE ticket_id = @tk2) = 'ANULADO'
                  AND EXISTS (SELECT 1 FROM dbo.AUDITORIA_METODO_PAGO WHERE pago_id = @pago), 1, 0);
    INSERT INTO @r VALUES ('RF10', N'Cajero no anula; admin anula y corrige método (auditado)', IIF(@ok = 1, 'OK', 'FALLA'), NULL);
END TRY BEGIN CATCH INSERT INTO @r VALUES ('RF10', N'Anulación y corrección', 'FALLA', ERROR_MESSAGE()); END CATCH

/* RF11 Reportes: la venta del cobro aparece en la vista por cliente */
SET @ok = IIF(EXISTS (SELECT 1 FROM dbo.v_ventas_cliente WHERE cliente_id = @cliente AND pago_id = @pago), 1, 0);
INSERT INTO @r VALUES ('RF11', N'Venta visible en v_ventas_cliente', IIF(@ok = 1, 'OK', 'FALLA'), NULL);

/* RF12 Cierre de turno: el sistema calcula el efectivo y la diferencia */
BEGIN TRY
    DECLARE @sistema DECIMAL(10, 2), @dif DECIMAL(10, 2);
    EXEC dbo.sp_turno_cerrar @turno, 5.00, NULL, @sistema OUTPUT, @dif OUTPUT;
    -- el pago se corrigió a Yape: el efectivo del sistema es 0 y declaró 5 → sobrante 5
    INSERT INTO @r VALUES ('RF12', N'Cierre de turno con arqueo calculado por la base',
                           IIF(@sistema = 0 AND @dif = 5.00, 'OK', 'FALLA'),
                           N'sistema ' + CAST(@sistema AS NVARCHAR(20)) + N', diferencia ' + CAST(@dif AS NVARCHAR(20)));
END TRY BEGIN CATCH INSERT INTO @r VALUES ('RF12', N'Cierre de turno', 'FALLA', ERROR_MESSAGE()); END CATCH

/* RNF02 Integridad: reglas que la base no deja romper */
SET @ok = 1;
BEGIN TRY INSERT INTO dbo.TELEFONO_CLIENTE (cliente_id, numero) VALUES (@cliente, '12'); SET @ok = 0; END TRY BEGIN CATCH END CATCH
BEGIN TRY EXEC dbo.sp_cliente_registrar 'DNI', '123', 'X', 'Y', NULL, NULL, NULL, NULL, NULL, @x OUTPUT; SET @ok = 0; END TRY BEGIN CATCH END CATCH
BEGIN TRY EXEC dbo.sp_cobrar @tk, @turno, 1; SET @ok = 0; END TRY BEGIN CATCH END CATCH
INSERT INTO @r VALUES ('RNF02', N'Teléfono inválido, DNI inválido y doble cobro rechazados', IIF(@ok = 1, 'OK', 'FALLA'), NULL);

ROLLBACK TRANSACTION;     -- la base queda como estaba

/* RNF02 (fuera de la transacción porque el trigger cancela la transacción en curso) */
BEGIN TRY DELETE FROM dbo.PAGO WHERE pago_id = (SELECT MIN(pago_id) FROM dbo.PAGO); SET @ok = 0; END TRY BEGIN CATCH SET @ok = 1; END CATCH
INSERT INTO @r VALUES ('RNF02', N'Borrar un pago está prohibido (trigger)', IIF(@ok = 1, 'OK', 'FALLA'), NULL);

/* RNF04 Rendimiento: índices sobre las llaves foráneas y búsquedas frecuentes */
SELECT @x = COUNT(*) FROM sys.indexes i JOIN sys.tables t ON t.object_id = i.object_id
WHERE t.is_ms_shipped = 0 AND i.type > 0 AND i.is_primary_key = 0;
INSERT INTO @r VALUES ('RNF04', N'Índices secundarios creados', IIF(@x >= 20, 'OK', 'FALLA'), CAST(@x AS NVARCHAR(10)) + N' índices');

SELECT codigo, requerimiento, resultado, detalle FROM @r ORDER BY codigo, n;
SELECT SUM(IIF(resultado = 'OK', 1, 0)) AS aprobados, COUNT(*) AS total FROM @r;
GO
