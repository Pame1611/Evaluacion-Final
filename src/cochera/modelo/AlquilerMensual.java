package cochera.modelo;

import cochera.util.Dinero;
import java.time.LocalDateTime;

/**
 * Alquiler por MES (subtabla ALQUILER_MENSUAL, 1:1 con TICKET).
 *
 *            Alquiler                calcularMonto() = bloques de 12 h + horas extra
 *               ▲
 *        AlquilerMensual             calcularMonto() = precio pactado x meses x (1 - % descuento)  (REDEFINIDO)
 *
 * Datos PACTADOS al contratar (no se recalculan aunque el administrador cambie la tarifa):
 *   meses contratados, precio mensual y porcentaje de descuento (10 % por defecto).
 * La fecha de fin NO se guarda: es inicio + 30 días x meses (dato derivado).
 * Si el cliente se queda más tiempo, se cobra cada periodo de 30 días iniciado.
 *
 * HERENCIA: reutiliza todo lo del alquiler (placa, cliente, modelo, espacio, estado, salida).
 * POLIMORFISMO: quien cobra solo llama a alquiler.calcularMonto().
 * La misma regla está en SQL Server (dbo.fn_calcular_monto).
 */
public class AlquilerMensual extends Alquiler {

    public static final double DESCUENTO = 0.10;
    public static final int DIAS_POR_MES = 30;

    private final int mesesContratados;
    private final double precioMensual;
    private final double porcentajeDescuento;

    /** Un mes, con la tarifa mensual vigente y 10 % de descuento. */
    public AlquilerMensual(String placa, Tarifa tarifa, LocalDateTime fechaInicio, String codigoBarras,
                           Cliente cliente, Usuario empleado, Modelo modelo) {
        this(placa, tarifa, fechaInicio, codigoBarras, cliente, empleado, modelo, null, 1,
                tarifa.getTarifaMensual(), DESCUENTO * 100);
    }

    public AlquilerMensual(String placa, Tarifa tarifa, LocalDateTime fechaInicio, String codigoBarras,
                           Cliente cliente, Usuario empleado, Modelo modelo, Espacio espacio,
                           int mesesContratados, double precioMensual, double porcentajeDescuento) {
        super(placa, tarifa, fechaInicio, codigoBarras, cliente, empleado, modelo, espacio);
        if (mesesContratados < 1 || mesesContratados > 12) {
            throw new IllegalArgumentException("Los meses contratados deben estar entre 1 y 12.");
        }
        this.mesesContratados = mesesContratados;
        this.precioMensual = Dinero.redondear(precioMensual);
        this.porcentajeDescuento = porcentajeDescuento;
    }

    /** Meses iniciados: cada periodo de 30 días empezado cuenta como un mes (mínimo 1). */
    public int mesesHasta(LocalDateTime hasta) {
        long minutosPorMes = DIAS_POR_MES * 24L * 60L;
        long minutos = minutosHasta(hasta);
        return (int) Math.max(1, (minutos + minutosPorMes - 1) / minutosPorMes);
    }

    /** Meses que se cobran: los contratados o, si se pasó, los iniciados. */
    public int mesesCobrados(LocalDateTime hasta) {
        return Math.max(mesesContratados, mesesHasta(hasta));
    }

    /** Subtotal sin descuento: precio pactado x meses cobrados. */
    @Override
    public double calcularSubtotal(LocalDateTime hasta) {
        return Dinero.redondear(precioMensual * mesesCobrados(hasta));
    }

    /** REDEFINE CalcularMonto(): subtotal menos el descuento pactado. Ej.: S/ 200.00 -> S/ 180.00. */
    @Override
    public double calcularMonto(LocalDateTime hasta) {
        return Dinero.redondear(calcularSubtotal(hasta) * (100 - porcentajeDescuento) / 100);
    }

    @Override
    public TipoAlquiler getTipoAlquiler() {
        return TipoAlquiler.MENSUAL;
    }

    public LocalDateTime getFechaInicio() {
        return getHoraEntrada();
    }

    /** Fin del periodo contratado: inicio + 30 días x meses. */
    public LocalDateTime getFechaFin() {
        return getHoraEntrada().plusDays((long) DIAS_POR_MES * mesesContratados);
    }

    public int getMesesContratados() {
        return mesesContratados;
    }

    public double getPrecioMensual() {
        return precioMensual;
    }

    public double getPorcentajeDescuento() {
        return porcentajeDescuento;
    }
}
