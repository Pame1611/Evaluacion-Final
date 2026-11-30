package cochera.modelo;

import cochera.util.Dinero;

/**
 * Fila del tarifario (tabla tarifa): tipo de vehículo, costo por bloque de 12 h y
 * sobrecargo por hora extra. La regla de cobro está en Alquiler.calcularMonto().
 */
public class Tarifa {

    private final int id;
    private final String tipoVehiculo;
    private double costoBase;
    private double sobrecargoHora;

    public Tarifa(int id, String tipoVehiculo, double costoBase, double sobrecargoHora) {
        this.id = id;
        this.tipoVehiculo = tipoVehiculo;
        actualizarPrecios(costoBase, sobrecargoHora);
    }

    /** Cambia la tarifa base de 12 h y el sobrecargo por hora extra. No se aceptan precios negativos. */
    public final void actualizarPrecios(double nuevoCostoBase, double nuevoSobrecargo) {
        if (nuevoCostoBase < 0 || nuevoSobrecargo < 0) {
            throw new IllegalArgumentException("Los precios no pueden ser negativos.");
        }
        this.costoBase = Dinero.redondear(nuevoCostoBase);
        this.sobrecargoHora = Dinero.redondear(nuevoSobrecargo);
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

    @Override
    public String toString() {
        return tipoVehiculo + " (" + Dinero.soles(costoBase) + " / 12h, +" + Dinero.soles(sobrecargoHora) + " x h extra)";
    }
}
