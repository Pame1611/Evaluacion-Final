package cochera.servicio;

import cochera.dto.ResultadoTarifa;
import cochera.modelo.Alquiler;
import cochera.modelo.AlquilerMensual;
import cochera.util.Dinero;
import cochera.util.FechaUtil;
import java.time.LocalDateTime;

/**
 * Arma el detalle del cobro (bloques, horas extra, descuento y total) para mostrarlo en pantalla y en el ticket.
 *
 * La regla de "bloques de 12 horas" vive en el modelo, en Alquiler.calcularMonto():
 *   k = bloques completos de 12 h. Si k == 0 se cobra la tarifa base (TB).
 *   Si k >= 1: horas extra pasados 30 min de gracia; cRem = min(horas extra x S, TB);
 *   total = TB x k + cRem. AlquilerMensual redefine calcularMonto() con la tarifa mensual - 10%.
 */
public class CalculadoraTarifa {

    public static final double HORAS_POR_BLOQUE = Alquiler.HORAS_POR_BLOQUE;
    public static final double HORAS_DE_GRACIA = Alquiler.HORAS_DE_GRACIA;

    /** Calcula entre dos instantes con una tarifa base y un sobrecargo dados (alquiler por hora). */
    public ResultadoTarifa calcular(LocalDateTime entrada, LocalDateTime ahora, double costoBase, double sobrecargoHora) {
        long minutos = Math.max(0, FechaUtil.minutosEntre(entrada, ahora));
        long k = Alquiler.bloquesCompletos(minutos);
        int horasExtra = Alquiler.horasExtra(minutos);
        double cRem = k == 0 ? 0 : Math.min(horasExtra * sobrecargoHora, costoBase);
        return new ResultadoTarifa(minutos, Math.max(1, k), Alquiler.montoPorBloques(minutos, costoBase, sobrecargoHora),
                horasExtra, Dinero.redondear(cRem));
    }

    /**
     * Calcula con la tarifa vigente del tipo de vehículo del alquiler.
     * POLIMORFISMO: calcularMonto(), calcularSubtotal() y calcularDescuento() se ejecutan
     * según el objeto real (Alquiler por hora o AlquilerMensual con 10% de descuento).
     */
    public ResultadoTarifa calcular(Alquiler alquiler, LocalDateTime ahora) {
        long minutos = alquiler.minutosHasta(ahora);
        boolean mensual = alquiler instanceof AlquilerMensual;
        long k = Alquiler.bloquesCompletos(minutos);
        int horasExtra = mensual ? 0 : Alquiler.horasExtra(minutos);
        double cRem = mensual || k == 0 ? 0
                : Math.min(horasExtra * alquiler.getTarifa().getSobrecargoHora(), alquiler.getTarifa().getCostoBase());
        int meses = mensual ? ((AlquilerMensual) alquiler).mesesHasta(ahora) : 0;
        return new ResultadoTarifa(minutos, Math.max(1, k), alquiler.calcularMonto(ahora), horasExtra,
                Dinero.redondear(cRem), alquiler.calcularSubtotal(ahora), alquiler.calcularDescuento(ahora),
                alquiler.getTipoAlquiler(), meses);
    }
}
