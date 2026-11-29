package cochera.servicio;

import cochera.dto.ResultadoTarifa;
import cochera.modelo.Alquiler;
import cochera.util.Dinero;
import cochera.util.FechaUtil;
import java.time.LocalDateTime;

/**
 * Arma el detalle del cobro (bloques, horas extra y total) para mostrarlo en pantalla y en el ticket.
 *
 * La regla de "bloques de 12 horas" vive en el modelo, en Alquiler.calcularMonto():
 *   k = bloques completos de 12 h. Si k == 0 se cobra la tarifa base (TB).
 *   Si k >= 1: horas extra pasados 30 min de gracia; cRem = min(horas extra x S, TB);
 *   total = TB x k + cRem.
 */
public class CalculadoraTarifa {

    public static final double HORAS_POR_BLOQUE = Alquiler.HORAS_POR_BLOQUE;
    public static final double HORAS_DE_GRACIA = Alquiler.HORAS_DE_GRACIA;

    /** Calcula entre dos instantes con una tarifa base y un sobrecargo dados. */
    public ResultadoTarifa calcular(LocalDateTime entrada, LocalDateTime ahora, double costoBase, double sobrecargoHora) {
        long minutos = Math.max(0, FechaUtil.minutosEntre(entrada, ahora));
        return detalle(minutos, costoBase, sobrecargoHora, Alquiler.montoPorBloques(minutos, costoBase, sobrecargoHora));
    }

    /** Calcula con la tarifa vigente del tipo de vehículo del alquiler (usa alquiler.calcularMonto()). */
    public ResultadoTarifa calcular(Alquiler alquiler, LocalDateTime ahora) {
        return detalle(alquiler.minutosHasta(ahora), alquiler.getTarifa().getCostoBase(),
                alquiler.getTarifa().getSobrecargoHora(), alquiler.calcularMonto(ahora));
    }

    private static ResultadoTarifa detalle(long minutos, double costoBase, double sobrecargoHora, double total) {
        long k = Alquiler.bloquesCompletos(minutos);
        int horasExtra = Alquiler.horasExtra(minutos);
        double cRem = k == 0 ? 0 : Math.min(horasExtra * sobrecargoHora, costoBase);
        return new ResultadoTarifa(minutos, Math.max(1, k), total, horasExtra, Dinero.redondear(cRem));
    }
}
