package cochera.modelo;

/**
 * Distrito del ubigeo INEI (tabla DISTRITO). La provincia y el departamento están en sus propias
 * tablas (3FN: distrito → provincia → departamento); aquí se guardan sus nombres solo para mostrar.
 */
public class Distrito {

    private final String id;
    private final String nombre;
    private final String provincia;
    private final String departamento;

    public Distrito(String id, String nombre, String provincia, String departamento) {
        this.id = id.trim();
        this.nombre = nombre;
        this.provincia = provincia;
        this.departamento = departamento;
    }

    public String getId() {
        return id;
    }

    public String getNombre() {
        return nombre;
    }

    public String getProvincia() {
        return provincia;
    }

    public String getDepartamento() {
        return departamento;
    }

    @Override
    public String toString() {
        return nombre + " - " + provincia + " - " + departamento;
    }
}
