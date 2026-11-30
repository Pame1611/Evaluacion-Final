package cochera.dto;

/**
 * Detalle del monto de un alquiler al momento del cálculo (regla de bloques de 12 h):
 * minutos, bloques, horas extra, subtotal, descuento y total.
 * El total siempre sale de Alquiler.calcularMonto().
 */
public class ResultadoTarifa {

    private final long minutos;
    private final long bloques;
    private final double tarifaTotal;
    private final int horasExtra;
    private final double montoSobrecargo;
    private final double subtotal;
    private final double descuento;

    public ResultadoTarifa(long minutos, long bloques, double tarifaTotal, int horasExtra, double montoSobrecargo) {
        this(minutos, bloques, tarifaTotal, horasExtra, montoSobrecargo, tarifaTotal, 0);
    }

    public ResultadoTarifa(long minutos, long bloques, double tarifaTotal, int horasExtra, double montoSobrecargo,
                           double subtotal, double descuento) {
        this.minutos = minutos;
        this.bloques = bloques;
        this.tarifaTotal = tarifaTotal;
        this.horasExtra = horasExtra;
        this.montoSobrecargo = montoSobrecargo;
        this.subtotal = subtotal;
        this.descuento = descuento;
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
}
