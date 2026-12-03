package cochera.modelo;

import cochera.util.Dinero;
import cochera.util.FechaUtil;
import cochera.util.Placa;
import java.time.LocalDateTime;
import java.util.UUID;

/**
 * Alquiler de un espacio de la cochera (tabla alquiler). Antes se llamaba TicketCochera.
 *
 * Nace EN_CURSO en la entrada y pasa a PAGADO en la salida (o ANULADO por el admin).
 * Guarda el DNI del cliente, el del empleado que registró la entrada y el modelo del
 * vehículo (de él salen la marca y el tipo); la fecha y hora
 * de salida quedan en null hasta que el vehículo sale.
 *
 * El monto lo calcula {@link #calcularMonto(LocalDateTime)} con la regla de bloques de 12 h:
 *   k = bloques completos de 12 h. Si k == 0 se cobra la tarifa base.
 *   Si k >= 1: total = base x k + horas extra (pasados 30 min de gracia, cada fracción
 *   de hora cuenta completa) x sobrecargo, sin que las horas extra superen la tarifa base.
 */
public class Alquiler {

    public static final double HORAS_POR_BLOQUE = 12.0;
    public static final double HORAS_DE_GRACIA = 0.5;

    private final String id;
    private final String placa;
    private final Tarifa tarifa;
    private final LocalDateTime horaEntrada;
    private final String codigoBarras;
    private final Cliente cliente;
    private final Usuario empleado;
    private final Modelo modelo;
    private final Espacio espacio;
    private LocalDateTime horaSalida;
    private EstadoTicket estado;

    public Alquiler(String placa, Tarifa tarifa, LocalDateTime horaEntrada, String codigoBarras,
                    Cliente cliente, Usuario empleado, Modelo modelo) {
        this(placa, tarifa, horaEntrada, codigoBarras, cliente, empleado, modelo, null);
    }

    /** Con el espacio que ocupa el vehículo (TICKET.espacio_id). */
    public Alquiler(String placa, Tarifa tarifa, LocalDateTime horaEntrada, String codigoBarras,
                    Cliente cliente, Usuario empleado, Modelo modelo, Espacio espacio) {
        this.espacio = espacio;
        this.id = UUID.randomUUID().toString();
        this.placa = placa;
        this.tarifa = tarifa;
        this.horaEntrada = horaEntrada;
        this.codigoBarras = codigoBarras;
        this.cliente = cliente;
        this.empleado = empleado;
        this.modelo = modelo;
        this.estado = EstadoTicket.EN_CURSO;
    }

    /** Minutos completos de permanencia desde la entrada hasta {@code hasta} (nunca negativo). */
    public long minutosHasta(LocalDateTime hasta) {
        return Math.max(0, FechaUtil.minutosEntre(horaEntrada, hasta));
    }

    /**
     * CalcularMonto(): lo que paga el alquiler si sale en {@code hasta}, con la regla de 12 h.
     * Ej.: Auto (S/ 6.00 cada 12 h, S/ 1.00 la hora extra) con 13 h paga 6 + 1 = S/ 7.00.
     */
    public double calcularMonto(LocalDateTime hasta) {
        return montoPorBloques(minutosHasta(hasta), tarifa.getCostoBase(), tarifa.getSobrecargoHora());
    }

    /** Bloques completos de 12 h en esos minutos. */
    public static long bloquesCompletos(long minutos) {
        return (long) Math.floor(Math.max(0, minutos) / 60.0 / HORAS_POR_BLOQUE);
    }

    /** Horas extra cobradas: pasados 30 min del último bloque, cada fracción cuenta como hora completa. */
    public static int horasExtra(long minutos) {
        long k = bloquesCompletos(minutos);
        if (k == 0) {
            return 0;
        }
        double hExt = Math.max(0, minutos) / 60.0 - k * HORAS_POR_BLOQUE;
        return hExt > HORAS_DE_GRACIA ? (int) Math.ceil(hExt) : 0;
    }

    /** Monto por bloques de 12 h: base x bloques + min(horas extra x sobrecargo, base). Menos de 12 h = base. */
    public static double montoPorBloques(long minutos, double costoBase, double sobrecargoHora) {
        long k = bloquesCompletos(minutos);
        if (k == 0) {
            return Dinero.redondear(costoBase);
        }
        double extra = Math.min(horasExtra(minutos) * sobrecargoHora, costoBase);
        return Dinero.redondear(costoBase * k + extra);
    }

    /** Monto antes de descuentos. En el alquiler por hora es igual a calcularMonto(). */
    public double calcularSubtotal(LocalDateTime hasta) {
        return calcularMonto(hasta);
    }

    /** Descuento aplicado = subtotal - monto (0 en el alquiler por hora). */
    public double calcularDescuento(LocalDateTime hasta) {
        return Dinero.redondear(calcularSubtotal(hasta) - calcularMonto(hasta));
    }

    /** Modalidad del alquiler; AlquilerMensual la redefine. */
    public TipoAlquiler getTipoAlquiler() {
        return TipoAlquiler.POR_HORA;
    }

    /** Salida: registra la hora y marca el alquiler como PAGADO. */
    public void registrarSalida(LocalDateTime salida) {
        if (!estaEnCurso()) {
            throw new IllegalStateException("El alquiler " + codigoBarras + " no esta EN_CURSO.");
        }
        this.horaSalida = salida;
        this.estado = EstadoTicket.PAGADO;
    }

    /** Anulación administrativa: el pago queda como registro histórico. */
    public void anular() {
        this.estado = EstadoTicket.ANULADO;
    }

    public boolean estaEnCurso() {
        return estado == EstadoTicket.EN_CURSO;
    }

    public String getId() {
        return id;
    }

    public String getPlaca() {
        return placa;
    }

    public String getPlacaFormateada() {
        return Placa.formatear(placa);
    }

    public Tarifa getTarifa() {
        return tarifa;
    }

    public LocalDateTime getHoraEntrada() {
        return horaEntrada;
    }

    public LocalDateTime getHoraSalida() {
        return horaSalida;
    }

    public String getCodigoBarras() {
        return codigoBarras;
    }

    public EstadoTicket getEstado() {
        return estado;
    }

    /** Cliente dueño del alquiler (llave foránea cliente_dni). */
    public Cliente getCliente() {
        return cliente;
    }

    /** Empleado que registró la entrada (llave foránea empleado_dni). */
    public Usuario getEmpleado() {
        return empleado;
    }

    /** Modelo del vehículo (llave foránea modelo_id); el alquiler guarda un solo ModeloID y la placa. */
    public Modelo getModelo() {
        return modelo;
    }

    /** Espacio que ocupa (puede ser null en alquileres antiguos o pruebas en memoria). */
    public Espacio getEspacio() {
        return espacio;
    }

    /** "A-07" o "-" si no tiene espacio. */
    public String getCodigoEspacio() {
        return espacio == null ? "-" : espacio.getCodigo();
    }

    /** "Toyota Yaris" o "Desconocido". */
    public String getDescripcionVehiculo() {
        return modelo == null ? Marca.DESCONOCIDO : modelo.getDescripcion();
    }
}
