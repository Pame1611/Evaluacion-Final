package cochera.dto;

import cochera.modelo.TipoAlquiler;

/**
 * Detalle del monto de un alquiler al momento del cálculo: minutos, bloques de 12 h, horas extra,
 * subtotal, descuento y total. El total siempre sale de Alquiler.calcularMonto().
 */
public class ResultadoTarifa {

    private final long minutos;
    private final long bloques;
    private final double tarifaTotal;
    private final int horasExtra;
    private final double montoSobrecargo;
    private final double subtotal;
    private final double descuento;
    private final TipoAlquiler tipo;
    private final int meses;

    public ResultadoTarifa(long minutos, long bloques, double tarifaTotal, int horasExtra, double montoSobrecargo) {
        this(minutos, bloques, tarifaTotal, horasExtra, montoSobrecargo, tarifaTotal, 0, TipoAlquiler.POR_HORA, 0);
    }

    public ResultadoTarifa(long minutos, long bloques, double tarifaTotal, int horasExtra, double montoSobrecargo,
                           double subtotal, double descuento, TipoAlquiler tipo, int meses) {
        this.minutos = minutos;
        this.bloques = bloques;
        this.tarifaTotal = tarifaTotal;
        this.horasExtra = horasExtra;
        this.montoSobrecargo = montoSobrecargo;
        this.subtotal = subtotal;
        this.descuento = descuento;
        this.tipo = tipo;
        this.meses = meses;
    }

    /** Minutos totales de estadía (redondeado hacia abajo). */
    public long getMinutos() {
        return minutos;
    }

    /** Bloques de 12 h cobrados a tarifa base (mínimo 1). */
    public long getBloques() {
        return bloques;
    }

    /** Monto a cobrar. */
    public double getTarifaTotal() {
        return tarifaTotal;
    }

    /** Horas extra cobradas después de la gracia de 30 min. */
    public int getHorasExtra() {
        return horasExtra;
    }

    public double getMontoSobrecargo() {
        return montoSobrecargo;
    }

    /** Monto antes de descuentos. */
    public double getSubtotal() {
        return subtotal;
    }

    public double getDescuento() {
        return descuento;
    }

    public TipoAlquiler getTipo() {
        return tipo;
    }

    public boolean esMensual() {
        return tipo == TipoAlquiler.MENSUAL;
    }

    /** Meses cobrados (solo en el alquiler mensual). */
    public int getMeses() {
        return meses;
    }
}
