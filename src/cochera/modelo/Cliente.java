package cochera.modelo;

import cochera.util.Documento;
import cochera.util.Texto;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.Collections;
import java.util.List;

/**
 * Cliente de la cochera (tabla CLIENTE), normalizado en 1FN:
 *  - se identifica por su tipo y número de documento (DNI, CE o pasaporte);
 *  - el nombre está separado en nombres, apellido paterno y apellido materno;
 *  - puede tener uno o más teléfonos (tabla TELEFONO_CLIENTE), uno de ellos el principal;
 *  - la dirección es opcional y su distrito sale del ubigeo (3FN).
 *
 * Por la Ley 29733 de datos personales solo se guarda lo necesario para identificar su alquiler.
 * En la app el número de documento se sigue llamando "dni" porque es la llave de búsqueda.
 */
public class Cliente {

    /** Valores que se usan cuando el cliente se registra rápido en la entrada sin dar su nombre. */
    public static final String SIN_NOMBRE = "(SIN NOMBRE)";
    public static final String SIN_APELLIDO = "(SIN APELLIDO)";

    private final String tipoDocumento;
    private final String dni;
    private final LocalDateTime creadoEn;
    private String nombres;
    private String apellidoPaterno;
    private String apellidoMaterno;
    private String direccion;
    private Distrito distrito;
    private final List<Telefono> telefonos = new ArrayList<>();

    /** Constructor completo (formularios y carga desde SQL Server). */
    public Cliente(String tipoDocumento, String numeroDocumento, String nombres, String apellidoPaterno,
                   String apellidoMaterno, String direccion, Distrito distrito, LocalDateTime creadoEn) {
        this.tipoDocumento = Documento.normalizarTipo(tipoDocumento);
        this.dni = Documento.normalizar(numeroDocumento);
        this.creadoEn = creadoEn;
        actualizarDatos(nombres, apellidoPaterno, apellidoMaterno, direccion, distrito);
    }

    /**
     * Constructor rápido (consola, pruebas y registro en la entrada): DNI, nombre completo y un teléfono.
     * El nombre completo se parte en nombres y apellidos con {@link Texto#partirNombre(String)}.
     */
    public Cliente(String dni, String nombreCompleto, String telefono, LocalDateTime creadoEn) {
        this(Documento.DNI, dni, null, null, null, null, null, creadoEn);
        actualizar(nombreCompleto, telefono);
    }

    /** Corrige nombres, apellidos y dirección (el documento no cambia: es la llave). */
    public final void actualizarDatos(String nuevosNombres, String nuevoPaterno, String nuevoMaterno,
                                      String nuevaDireccion, Distrito nuevoDistrito) {
        this.nombres = Texto.vacio(nuevosNombres) ? SIN_NOMBRE : nuevosNombres.trim();
        this.apellidoPaterno = Texto.vacio(nuevoPaterno) ? SIN_APELLIDO : nuevoPaterno.trim();
        this.apellidoMaterno = Texto.vacio(nuevoMaterno) ? "" : nuevoMaterno.trim();
        this.direccion = Texto.vacio(nuevaDireccion) ? "" : nuevaDireccion.trim();
        this.distrito = nuevoDistrito;
    }

    /** Compatibilidad: nombre completo en un solo texto y un teléfono (que queda como principal). */
    public final void actualizar(String nuevoNombreCompleto, String nuevoTelefono) {
        String[] partes = Texto.partirNombre(nuevoNombreCompleto);
        actualizarDatos(partes[0], partes[1], partes[2], direccion, distrito);
        telefonos.clear();
        if (!Texto.vacio(nuevoTelefono)) {
            telefonos.add(new Telefono(0, nuevoTelefono.trim(), null, true));
        }
    }

    /** Reemplaza la lista de teléfonos (el primero de la lista es el principal si ninguno lo es). */
    public void setTelefonos(List<Telefono> nuevos) {
        telefonos.clear();
        telefonos.addAll(nuevos);
        boolean hayPrincipal = false;
        for (Telefono t : telefonos) {
            hayPrincipal |= t.esPrincipal();
        }
        if (!hayPrincipal && !telefonos.isEmpty()) {
            telefonos.get(0).setPrincipal(true);
        }
    }

    public String getTipoDocumento() {
        return tipoDocumento;
    }

    /** Número de documento (DNI, CE o pasaporte). */
    public String getDni() {
        return dni;
    }

    public String getNombres() {
        return nombres;
    }

    public String getApellidoPaterno() {
        return apellidoPaterno;
    }

    public String getApellidoMaterno() {
        return apellidoMaterno;
    }

    /** ¿Se registró sin nombre (registro rápido en la entrada)? */
    public boolean sinNombre() {
        return SIN_NOMBRE.equals(nombres) && SIN_APELLIDO.equals(apellidoPaterno);
    }

    public String getNombreCompleto() {
        return sinNombre() ? "Cliente " + dni : Texto.unir(nombres, apellidoPaterno, apellidoMaterno);
    }

    public String getDireccion() {
        return direccion;
    }

    public Distrito getDistrito() {
        return distrito;
    }

    /** "Jr. Los Cedros 245, La Esperanza - Trujillo - La Libertad" o "" si no la dio. */
    public String getDireccionCompleta() {
        if (direccion.isEmpty()) {
            return "";
        }
        return direccion + (distrito == null ? "" : ", " + distrito);
    }

    public List<Telefono> getTelefonos() {
        return Collections.unmodifiableList(telefonos);
    }

    /** Teléfono principal o "" si no tiene. */
    public String getTelefono() {
        for (Telefono t : telefonos) {
            if (t.esPrincipal()) {
                return t.getNumero();
            }
        }
        return telefonos.isEmpty() ? "" : telefonos.get(0).getNumero();
    }

    /** Todos los teléfonos separados por coma, el principal primero. */
    public String getTelefonosTexto() {
        StringBuilder sb = new StringBuilder(getTelefono());
        for (Telefono t : telefonos) {
            if (!t.getNumero().equals(getTelefono())) {
                sb.append(sb.length() == 0 ? "" : ", ").append(t.getNumero());
            }
        }
        return sb.toString();
    }

    public LocalDateTime getCreadoEn() {
        return creadoEn;
    }

    @Override
    public String toString() {
        return (Documento.DNI.equals(tipoDocumento) ? "" : tipoDocumento + " ") + dni + " - " + getNombreCompleto();
    }
}
