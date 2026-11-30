/* =====================================================================
   Cochera Los Ángeles v2.0 - Consultas para comprobar la base
   Ejecutar después de 01_crear_base.sql y 02_datos_de_prueba.sql.
   Cada consulta dice qué debe salir.
   ===================================================================== */

USE CocheraLosAngeles;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
GO

/* 1. Login con DNI (PR #10): debe salir Carlos Ramírez con rol EMPLEADO.
      Java compara el SHA-256 de la clave escrita con password_hash. */
SELECT u.usuario_id, u.dni, u.nombre_completo, r.nombre AS rol, u.activo
FROM dbo.USUARIO u JOIN dbo.ROL r ON r.rol_id = u.rol_id
WHERE u.dni = '22222222'
  AND u.password_hash = CONVERT(CHAR(64), HASHBYTES('SHA2_256', 'cajero123'), 2) COLLATE Latin1_General_CI_AS;

/* 2. Regla de 12 h con fn_calcular_monto: un Auto (S/ 6.00 + S/ 1.00 por hora extra).
      Debe salir 6.00, 6.00, 6.00, 7.00, 9.00, 13.00. */
DECLARE @auto INT = (SELECT TOP 1 ticket_id FROM dbo.TICKET WHERE placa = 'ABC123');
DECLARE @e DATETIME2(0) = (SELECT fecha_entrada FROM dbo.TICKET WHERE ticket_id = @auto);
SELECT '11h59' AS tiempo, dbo.fn_calcular_monto(@auto, DATEADD(MINUTE, 719, @e)) AS monto UNION ALL
SELECT '12h00', dbo.fn_calcular_monto(@auto, DATEADD(MINUTE, 720, @e)) UNION ALL
SELECT '12h30', dbo.fn_calcular_monto(@auto, DATEADD(MINUTE, 750, @e)) UNION ALL
SELECT '12h31', dbo.fn_calcular_monto(@auto, DATEADD(MINUTE, 751, @e)) UNION ALL
SELECT '15h00', dbo.fn_calcular_monto(@auto, DATEADD(MINUTE, 900, @e)) UNION ALL
SELECT '25h00', dbo.fn_calcular_monto(@auto, DATEADD(MINUTE, 1500, @e));
GO

/* 3. Vehículos dentro (pantalla Autos dentro): ABC123 OK S/ 6.00, XYZ789 POR VENCER S/ 8.00,
      BUS321 +12H S/ 13.00, MTR456 +12H S/ 6.00, AMX111 y AMX222 MENSUAL S/ 180.00. */
SELECT codigo_ticket, placa, tipo_vehiculo, marca, modelo, cliente, tipo_alquiler, minutos_dentro, alerta, monto_actual
FROM dbo.v_vehiculos_dentro
ORDER BY ticket_id;

/* 4. RP-01: ventas de Juan (45678912). Deben salir 2 ventas: T7Y274 S/ 6.00 y T8R822 S/ 8.00 (total S/ 14.00). */
SELECT dni, cliente, fecha, codigo_ticket, placa, metodo_pago, numero_comprobante, subtotal, descuento, total
FROM dbo.v_ventas_cliente
WHERE dni = '45678912'
ORDER BY fecha;

/* 5. RP-01: no se puede borrar un cliente con ventas. Debe salir un error de llave foránea (el cliente tiene tickets y ventas). */
BEGIN TRY
    DELETE FROM dbo.CLIENTE WHERE numero_documento = '45678912';
END TRY
BEGIN CATCH
    SELECT 'Correcto: no se borra' AS resultado, ERROR_MESSAGE() AS mensaje;
END CATCH;

/* 6. RP-02: modelos de Toyota para el combo (Desconocido, Corolla, Hiace, Hilux, Yaris) con su tipo de vehículo. */
SELECT mo.nombre AS modelo, ISNULL(t.tipo_vehiculo, '(elegir tipo)') AS tipo_vehiculo
FROM dbo.MODELO mo
JOIN dbo.MARCA ma ON ma.marca_id = mo.marca_id
LEFT JOIN dbo.TARIFA t ON t.tarifa_id = mo.tarifa_id
WHERE ma.nombre = 'Toyota'
ORDER BY CASE WHEN mo.nombre = 'Desconocido' THEN 0 ELSE 1 END, mo.nombre;

/* 7. RP-03: alquileres mensuales de Pedro (46587912). 2 autos: subtotal S/ 400.00, descuento S/ 40.00, total S/ 360.00. */
SELECT c.nombre_completo AS cliente, COUNT(*) AS vehiculos, SUM(f.tarifa_mensual) AS subtotal,
       SUM(t.descuento) AS descuento, SUM(f.tarifa_mensual) - SUM(t.descuento) AS total
FROM dbo.TICKET t
JOIN dbo.CLIENTE c ON c.cliente_id = t.cliente_id
JOIN dbo.TARIFA f ON f.tarifa_id = t.tarifa_id
WHERE t.tipo_alquiler = 'MENSUAL' AND c.numero_documento = '46587912'
GROUP BY c.nombre_completo;

/* 8. Arqueo del turno cerrado de María: efectivo del sistema S/ 10.00, declarado S/ 9.00, diferencia -1.00. */
SELECT u.nombre_completo, tc.fecha_apertura, tc.fecha_cierre, tc.efectivo_sistema, tc.efectivo_declarado, tc.diferencia
FROM dbo.TURNO_CAJA tc JOIN dbo.USUARIO u ON u.usuario_id = tc.usuario_id
WHERE u.dni = '33333333';

/* 9. ConsultarTransacciones(dni, fecha1, fecha2): los 4 cobros de María (S/ 6.00, 18.00, 4.00 y 8.00). */
DECLARE @ayer DATE = DATEADD(DAY, -1, CAST(SYSDATETIME() AS DATE));
DECLARE @hoy DATE = CAST(SYSDATETIME() AS DATE);
EXEC dbo.sp_consultar_transacciones @dni = '33333333', @fecha1 = @ayer, @fecha2 = @hoy;

/* 10. Una placa no puede entrar dos veces (índice UX_TICKET_placa_en_curso). Debe salir el error de clave duplicada. */
BEGIN TRY
    INSERT INTO dbo.TICKET (codigo_ticket, placa, tarifa_id, turno_entrada_id, cliente_id, fecha_entrada)
    SELECT 'TK-2099-999999', 'ABC123', 6, turno_entrada_id, cliente_id, SYSDATETIME()
    FROM dbo.TICKET WHERE placa = 'ABC123';
END TRY
BEGIN CATCH
    SELECT 'Correcto: placa ya dentro' AS resultado, ERROR_MESSAGE() AS mensaje;
END CATCH;

/* 11. Auditoría de tarifas: cambiar el precio del Auto deja la fila en AUDITORIA_TARIFA (y se revierte). */
BEGIN TRANSACTION;
    EXEC sp_set_session_context N'usuario_id', 1;
    UPDATE dbo.TARIFA SET costo_base_12h = 7.00 WHERE tipo_vehiculo = 'Auto';
    SELECT a.tarifa_id, a.costo_base_anterior, a.costo_base_nuevo, u.nombre_completo AS cambiado_por, a.usuario_bd
    FROM dbo.AUDITORIA_TARIFA a LEFT JOIN dbo.USUARIO u ON u.usuario_id = a.usuario_id;
ROLLBACK TRANSACTION;
GO
