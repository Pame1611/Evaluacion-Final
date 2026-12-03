package cochera.modelo;

/**
 * Zona de la cochera (tabla ZONA), por ejemplo "A: autos y camionetas". Pertenece a una sede y
 * agrupa espacios. Las zonas no son fijas: se agregan, renombran o desactivan desde la aplicación.
 */
public class Zona {

    private final int id;
    private final String sede;
    private String nombre;
    private String descripcion;
    private boolean activo;

    public Zona(int id, String sede, String nombre, String descripcion, boolean activo) {
        this.id = id;
        this.sede = sede;
        this.nombre = nombre.trim();
        this.descripcion = descripcion == null ? "" : descripcion.trim();
        this.activo = activo;
    }

    public void actualizar(String nuevoNombre, String nuevaDescripcion, boolean nuevoActivo) {
        this.nombre = nuevoNombre.trim().toUpperCase();
        this.descripcion = nuevaDescripcion == null ? "" : nuevaDescripcion.trim();
        this.activo = nuevoActivo;
    }

    public int getId() {
        return id;
    }

    public String getSede() {
        return sede;
    }

    public String getNombre() {
        return nombre;
    }

    public String getDescripcion() {
        return descripcion;
    }

    public boolean estaActiva() {
        return activo;
    }

    @Override
    public String toString() {
        return "Zona " + nombre + (descripcion.isEmpty() ? "" : " - " + descripcion) + (activo ? "" : " (inactiva)");
    }
}
