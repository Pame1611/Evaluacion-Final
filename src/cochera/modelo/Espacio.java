package cochera.modelo;

/**
 * Espacio donde se estaciona un vehículo (tabla ESPACIO), por ejemplo A-07.
 * Cada espacio es para un tipo de vehículo y un ticket EN_CURSO ocupa un solo espacio.
 */
public class Espacio {

    private final int id;
    private final Zona zona;
    private final int numero;
    private Tarifa tipoVehiculo;
    private boolean activo;

    public Espacio(int id, Zona zona, int numero, Tarifa tipoVehiculo, boolean activo) {
        if (zona == null || tipoVehiculo == null) {
            throw new IllegalArgumentException("El espacio necesita su zona y su tipo de vehículo.");
        }
        this.id = id;
        this.zona = zona;
        this.numero = numero;
        this.tipoVehiculo = tipoVehiculo;
        this.activo = activo;
    }

    public void actualizar(Tarifa nuevoTipo, boolean nuevoActivo) {
        this.tipoVehiculo = nuevoTipo;
        this.activo = nuevoActivo;
    }

    public int getId() {
        return id;
    }

    public Zona getZona() {
        return zona;
    }

    public int getNumero() {
        return numero;
    }

    public Tarifa getTipoVehiculo() {
        return tipoVehiculo;
    }

    /** Activo si el espacio y su zona están activos. */
    public boolean estaActivo() {
        return activo && zona.estaActiva();
    }

    public boolean estaActivoPropio() {
        return activo;
    }

    /** Código visible: A-07 (igual que dbo.fn_codigo_espacio). */
    public String getCodigo() {
        return zona.getNombre() + "-" + (numero < 10 ? "0" : "") + numero;
    }

    @Override
    public String toString() {
        return getCodigo() + " (" + tipoVehiculo.getTipoVehiculo() + ")";
    }
}
