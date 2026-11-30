package cochera.modelo;

import cochera.util.Dinero;

/**
 * Fila del tarifario (tabla tarifa): tipo de vehículo, costo por bloque de 12 h, sobrecargo por
 * hora extra y tarifa mensual. La regla por horas está en Alquiler.calcularMonto(); el alquiler
 * por mes cobra la tarifa mensual con 10% de descuento (AlquilerMensual).
 */
public class Tarifa {

    private final int id;
    private final String tipoVehiculo;
    private double costoBase;
    private double sobrecargoHora;
    private double tarifaMensual;

    public Tarifa(int id, String tipoVehiculo, double costoBase, double sobrecargoHora) {
        this(id, tipoVehiculo, costoBase, sobrecargoHora, 0);
    }

    public Tarifa(int id, String tipoVehiculo, double costoBase, double sobrecargoHora, double tarifaMensual) {
        this.id = id;
        this.tipoVehiculo = tipoVehiculo;
        actualizarPrecios(costoBase, sobrecargoHora, tarifaMensual);
    }

    /** Cambia la tarifa base de 12 h y el sobrecargo por hora extra. No se aceptan precios negativos. */
    public final void actualizarPrecios(double nuevoCostoBase, double nuevoSobrecargo) {
        actualizarPrecios(nuevoCostoBase, nuevoSobrecargo, tarifaMensual);
    }

    /** Cambia la tarifa base, el sobrecargo y la tarifa mensual. No se aceptan precios negativos. */
    public final void actualizarPrecios(double nuevoCostoBase, double nuevoSobrecargo, double nuevaTarifaMensual) {
        if (nuevoCostoBase < 0 || nuevoSobrecargo < 0 || nuevaTarifaMensual < 0) {
            throw new IllegalArgumentException("Los precios no pueden ser negativos.");
        }
        this.costoBase = Dinero.redondear(nuevoCostoBase);
        this.sobrecargoHora = Dinero.redondear(nuevoSobrecargo);
        this.tarifaMensual = Dinero.redondear(nuevaTarifaMensual);
    }

    public int getId() {
        return id;
    }

    public String getTipoVehiculo() {
        return tipoVehiculo;
    }

    /** Tarifa base por cada bloque de 12 horas. */
    public double getCostoBase() {
        return costoBase;
    }

    /** Sobrecargo por cada hora extra (pasados los 30 min de gracia). */
    public double getSobrecargoHora() {
        return sobrecargoHora;
    }

    /** Tarifa mensual sin descuento (0 = el tipo no ofrece alquiler mensual). */
    public double getTarifaMensual() {
        return tarifaMensual;
    }

    public boolean ofreceMensual() {
        return tarifaMensual > 0;
    }

    @Override
    public String toString() {
        return tipoVehiculo + " (" + Dinero.soles(costoBase) + " / 12h, +" + Dinero.soles(sobrecargoHora) + " x h extra)";
    }
}
