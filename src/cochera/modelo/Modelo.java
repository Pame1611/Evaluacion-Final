package cochera.modelo;

/**
 * Modelo de vehículo (tabla MODELO). Pertenece a una marca y SIEMPRE tiene su tipo de vehículo
 * (MODELO.tipo_vehiculo_id), del que sale la tarifa: placa → modelo → tipo → tarifa (3FN).
 *
 * Cuando no se conoce la marca se usa la marca "Desconocido", que tiene un modelo
 * "Genérico - &lt;tipo&gt;" por cada tipo de vehículo.
 */
public class Modelo {

    public static final String PREFIJO_GENERICO = "Genérico - ";

    private final int id;
    private final String nombre;
    private final Marca marca;
    private final Tarifa tipoVehiculo;

    public Modelo(int id, String nombre, Marca marca, Tarifa tipoVehiculo) {
        if (marca == null) {
            throw new IllegalArgumentException("Todo modelo pertenece a una marca.");
        }
        this.id = id;
        this.nombre = nombre.trim();
        this.marca = marca;
        this.tipoVehiculo = tipoVehiculo;
    }

    /** Nombre del modelo genérico de un tipo: "Genérico - Auto". */
    public static String nombreGenerico(Tarifa tipo) {
        String n = PREFIJO_GENERICO + tipo.getTipoVehiculo();
        return n.length() > 60 ? n.substring(0, 60) : n;
    }

    public int getId() {
        return id;
    }

    public String getNombre() {
        return nombre;
    }

    public Marca getMarca() {
        return marca;
    }

    /** Tipo de vehículo del modelo (obligatorio en la base normalizada). */
    public Tarifa getTipoVehiculo() {
        return tipoVehiculo;
    }

    /** Modelo "Genérico" de la marca "Desconocido". */
    public boolean esGenerico() {
        return marca.esDesconocida();
    }

    /** Se mantiene por compatibilidad: ahora significa "modelo genérico". */
    public boolean esDesconocido() {
        return esGenerico();
    }

    /** "Toyota Yaris", o "Desconocido" si no se conoce la marca. */
    public String getDescripcion() {
        return esGenerico() ? Marca.DESCONOCIDO : marca.getNombre() + " " + nombre;
    }

    @Override
    public String toString() {
        return esGenerico() && tipoVehiculo != null ? "Genérico (" + tipoVehiculo.getTipoVehiculo() + ")" : nombre;
    }
}
