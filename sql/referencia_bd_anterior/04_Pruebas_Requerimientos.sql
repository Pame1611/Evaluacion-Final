/* =============================================================================
   COCHERA LOS ÁNGELES - 04. PRUEBAS DE LOS REQUERIMIENTOS
   Cada bloque prueba un requerimiento del informe (RF01..RF11).
   Todo corre dentro de una transacción que se DESHACE al final: la base queda
   igual que antes de ejecutar el script.
   Requiere: 01_CocheraLosAngeles_BD.sql y 02_Seguridad.sql
   ============================================================================= */
USE CocheraLosAngeles;
GO
SET ANSI_NULLS ON;
SET QUOTED_IDENTIFIER ON;
SET NOCOUNT ON;
SET XACT_ABORT OFF;
GO

BEGIN TRANSACTION;

DECLARE @admin  UNIQUEIDENTIFIER = (SELECT usuario_id FROM dbo.USUARIO WHERE email = 'admin@cochera.pe');
DECLARE @carlos UNIQUEIDENTIFIER = (SELECT usuario_id FROM dbo.USUARIO WHERE email = 'cajero1@cochera.pe');
DECLARE @maria  UNIQUEIDENTIFIER = (SELECT usuario_id FROM dbo.USUARIO WHERE email = 'cajero2@cochera.pe');
DECLARE @turno_c UNIQUEIDENTIFIER, @turno_m UNIQUEIDENTIFIER, @ticket UNIQUEIDENTIFIER, @codigo CHAR(14),
        @monto DECIMAL(10,2), @pago UNIQUEIDENTIFIER;

/* RF01 - Autenticación por rol ------------------------------------------------ */
PRINT '== RF01: login correcto devuelve el usuario y su rol; clave errónea no devuelve nada';
EXEC dbo.usp_ValidarLogin 'ADMIN@cochera.pe ', '240be518fabd2724ddb6f04eeb1da5967448d7e831c08c8fa822809f74c720a9';
EXEC dbo.usp_ValidarLogin 'admin@cochera.pe', '0000000000000000000000000000000000000000000000000000000000000000';

/* RF02 - Turno de caja ---------------------------------------------------------- */
PRINT '== RF02: abrir turno; un segundo turno abierto se rechaza; el admin no abre turno';
EXEC dbo.usp_AbrirTurno @carlos, NULL, @turno_c OUTPUT;
EXEC dbo.usp_AbrirTurno @maria,  NULL, @turno_m OUTPUT;
BEGIN TRY EXEC dbo.usp_AbrirTurno @carlos; END TRY
BEGIN CATCH PRINT '   rechazado: ' + ERROR_MESSAGE(); END CATCH
BEGIN TRY EXEC dbo.usp_AbrirTurno @admin; END TRY
BEGIN CATCH PRINT '   rechazado: ' + ERROR_MESSAGE(); END CATCH

/* RF03 - Check-in ------------------------------------------------------------------ */
PRINT '== RF03: registrar entrada (normaliza la placa y genera TK-AAAA-NNNNNN)';
EXEC dbo.usp_RegistrarEntrada @turno_c, 'pqr-777', 6, N'A-10', N'Espejo rayado', NULL, @ticket OUTPUT, @codigo OUTPUT;
SELECT codigo_ticket, placa_formato, tipo_vehiculo, estado, cajero_entrada FROM dbo.vw_Tickets WHERE ticket_id = @ticket;
PRINT '   misma placa otra vez:';
BEGIN TRY EXEC dbo.usp_RegistrarEntrada @turno_m, 'PQR777', 6; END TRY
BEGIN CATCH PRINT '   rechazado: ' + ERROR_MESSAGE(); END CATCH
PRINT '   placa demasiado corta:';
BEGIN TRY EXEC dbo.usp_RegistrarEntrada @turno_m, 'A-1', 6; END TRY
BEGIN CATCH PRINT '   rechazado: ' + ERROR_MESSAGE(); END CATCH

/* RF04 - Monitoreo en vivo ---------------------------------------------------------- */
PRINT '== RF04: autos dentro con semáforo OK / POR VENCER / +12H';
SELECT placa, tipo_vehiculo, tiempo_dentro, alerta, monto_estimado FROM dbo.vw_AutosDentro ORDER BY fecha_entrada;

/* RF05 - Cálculo de tarifa (casos límite) -------------------------------------------- */
PRINT '== RF05: regla de bloques de 12 h con 30 min de tolerancia y tope (Auto S/6 + S/1/h)';
SELECT caso, dbo.fn_CalcularTarifa('2026-01-01 00:00', DATEADD(MINUTE, minutos, '2026-01-01 00:00'), 6, 1) AS cobro, esperado
FROM (VALUES ('2 h', 120, 6.00), ('11 h 59 m', 719, 6.00), ('12 h 00 m', 720, 6.00),
             ('12 h 30 m (tolerancia)', 750, 6.00), ('12 h 31 m', 751, 7.00), ('13 h 05 m', 785, 8.00),
             ('23 h 59 m (tope)', 1439, 12.00), ('25 h', 1500, 13.00)) v(caso, minutos, esperado);

/* RF06 - Check-out y cobro --------------------------------------------------------- */
PRINT '== RF06: María cobra el auto que registró Carlos -> el pago va al turno de María';
EXEC dbo.usp_RegistrarPago @ticket, @turno_m, 1, 20.00, 1, NULL, NULL, @monto OUTPUT, @pago OUTPUT;
SELECT codigo_ticket, monto_total, metodo_pago, monto_recibido, vuelto, serie_correlativo,
       cajero_entrada, cajero_cobro FROM dbo.vw_DetallePagos WHERE pago_id = @pago;
PRINT '   cobrar el mismo ticket otra vez:';
BEGIN TRY EXEC dbo.usp_RegistrarPago @ticket, @turno_c, 2; END TRY
BEGIN CATCH PRINT '   rechazado: ' + ERROR_MESSAGE(); END CATCH
PRINT '   factura sin RUC:';
DECLARE @t2 UNIQUEIDENTIFIER, @c2 CHAR(14);
EXEC dbo.usp_RegistrarEntrada @turno_c, 'FAC123', 12, NULL, NULL, NULL, @t2 OUTPUT, @c2 OUTPUT;
BEGIN TRY EXEC dbo.usp_RegistrarPago @t2, @turno_c, 2, NULL, 3, NULL; END TRY
BEGIN CATCH PRINT '   rechazado: ' + ERROR_MESSAGE(); END CATCH
PRINT '   efectivo insuficiente:';
BEGIN TRY EXEC dbo.usp_RegistrarPago @t2, @turno_c, 1, 5.00; END TRY
BEGIN CATCH PRINT '   rechazado: ' + ERROR_MESSAGE(); END CATCH

/* RF07 - Cambio de método de pago --------------------------------------------------- */
PRINT '== RF07: Carlos NO puede corregir el cobro de María; María sí (turno abierto)';
BEGIN TRY EXEC dbo.usp_CambiarMetodoPago @pago, 2, @carlos, N'prueba'; END TRY
BEGIN CATCH PRINT '   rechazado: ' + ERROR_MESSAGE(); END CATCH
EXEC dbo.usp_CambiarMetodoPago @pago, 2, @maria, N'El cliente pagó con Yape';
SELECT TOP (1) tipo, codigo_ticket, motivo, usuario, detalle FROM dbo.vw_Incidencias ORDER BY fecha DESC;

/* RF02 (cierre) - Arqueo ------------------------------------------------------------ */
PRINT '== RF02: cierre de turno de María con arqueo (el Yape no cuenta como efectivo)';
EXEC dbo.usp_CerrarTurno @turno_m, 0.00;
BEGIN TRY EXEC dbo.usp_CerrarTurno @turno_m, 0.00; END TRY
BEGIN CATCH PRINT '   cerrar dos veces -> rechazado: ' + ERROR_MESSAGE(); END CATCH

/* RF08 - Anulación ---------------------------------------------------------------- */
PRINT '== RF08: solo el administrador anula; el pago se conserva';
BEGIN TRY EXEC dbo.usp_AnularTicket @t2, @carlos, N'prueba'; END TRY
BEGIN CATCH PRINT '   cajero -> rechazado: ' + ERROR_MESSAGE(); END CATCH
EXEC dbo.usp_AnularTicket @t2, @admin, N'Cliente se retiró sin dejar el vehículo';
SELECT codigo_ticket, estado FROM dbo.TICKET WHERE ticket_id = @t2;
-- (la prueba de borrar un pago va al final, fuera de esta transacción, porque el
--  error de un trigger cancela toda la transacción en curso)

/* RF09 - Tarifario --------------------------------------------------------------- */
PRINT '== RF09: el admin cambia el precio del Auto; el trigger guarda el antes/después';
EXEC dbo.usp_ActualizarTarifa 6, 7.00, 1.00, @admin;
SELECT TOP (1) tarifa_id, costo_base_anterior, costo_base_nuevo, usuario_bd FROM dbo.AUDITORIA_TARIFA ORDER BY auditoria_id DESC;
BEGIN TRY EXEC dbo.usp_ActualizarTarifa 6, -1.00, 1.00, @admin; END TRY
BEGIN CATCH PRINT '   precio negativo -> rechazado: ' + ERROR_MESSAGE(); END CATCH
BEGIN TRY EXEC dbo.usp_ActualizarTarifa 6, 9.00, 1.00, @carlos; END TRY
BEGIN CATCH PRINT '   cajero -> rechazado: ' + ERROR_MESSAGE(); END CATCH

/* RF10 - Usuarios --------------------------------------------------------------- */
PRINT '== RF10: alta de cajero; correo repetido se rechaza; borrar = desactivar';
EXEC dbo.usp_RegistrarUsuario 'cajero9@cochera.pe', '1ed4353e845e2e537e017c0fac3a0d402d231809b7989e90da15191c1148a93f',
     N'Rosa', N'Díaz', 'EMPLEADO', N'MAÑANA';
BEGIN TRY EXEC dbo.usp_RegistrarUsuario 'cajero9@cochera.pe', '1ed4353e845e2e537e017c0fac3a0d402d231809b7989e90da15191c1148a93f', N'Otra'; END TRY
BEGIN CATCH PRINT '   rechazado: ' + ERROR_MESSAGE(); END CATCH
DELETE FROM dbo.USUARIO WHERE email = 'cajero9@cochera.pe';
SELECT email, nombre_completo, rol, activo FROM dbo.vw_Usuarios WHERE email = 'cajero9@cochera.pe';

/* RF11 - Reportes ---------------------------------------------------------------- */
PRINT '== RF11: ingresos por día, turnos, Cierre General 2 PM y reporte de ventas';
SELECT TOP (5) * FROM dbo.vw_IngresosDiarios ORDER BY fecha DESC;
SELECT TOP (5) cajero, estado, cobros, total_cobrado, efectivo, yape, plin, diferencia
FROM dbo.vw_ArqueoTurnos ORDER BY fecha_apertura DESC;
DECLARE @corte DATE = CAST(DATEADD(DAY, -2, SYSDATETIME()) AS DATE);
EXEC dbo.usp_CierreGeneral @corte;
EXEC dbo.usp_ReporteVentas @tipo_vehiculo = N'Auto';

/* Consultas de apoyo para la exposición ------------------------------------------- */
PRINT '== Extra: tipos de vehículo que más recaudan';
SELECT TOP (5) tipo_vehiculo, COUNT(*) AS cobros, SUM(monto_total) AS total
FROM dbo.vw_DetallePagos WHERE estado_ticket <> 'ANULADO'
GROUP BY tipo_vehiculo ORDER BY total DESC;

PRINT '== Extra: placas recurrentes (más de una visita)';
SELECT dbo.fn_FormatoPlaca(placa) AS placa, COUNT(*) AS visitas, MIN(fecha_entrada) AS primera, MAX(fecha_entrada) AS ultima
FROM dbo.TICKET GROUP BY placa HAVING COUNT(*) > 1;

PRINT '== Extra: permiso de la aplicación (escribe solo con procedimientos)';
EXECUTE AS USER = 'usr_app_demo';
    DECLARE @t3 UNIQUEIDENTIFIER, @c3 CHAR(14);
    EXEC dbo.usp_RegistrarEntrada @turno_c, 'APP001', 1, NULL, NULL, NULL, @t3 OUTPUT, @c3 OUTPUT;
    SELECT @c3 AS ticket_creado_por_la_app;
REVERT;

ROLLBACK TRANSACTION;   -- la base queda como estaba
GO

PRINT '== RF08: un pago no se puede borrar (trigger INSTEAD OF DELETE)';
BEGIN TRY
    DELETE FROM dbo.PAGO WHERE pago_id = (SELECT TOP (1) pago_id FROM dbo.PAGO);
END TRY
BEGIN CATCH
    PRINT '   rechazado: ' + ERROR_MESSAGE();
END CATCH
SELECT COUNT(*) AS pagos_siguen_completos FROM dbo.PAGO;
PRINT 'Pruebas terminadas. Cambios deshechos.';
GO
