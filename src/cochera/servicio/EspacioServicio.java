package cochera.servicio;

import cochera.datos.BaseDatos;
import cochera.excepcion.CocheraException;
import cochera.excepcion.ValidacionException;
import cochera.modelo.Alquiler;
import cochera.modelo.Espacio;
import cochera.modelo.Tarifa;
import cochera.modelo.Zona;
import cochera.util.Texto;
import java.util.List;

/**
 * Ubicaciones dentro de la cochera: zonas y espacios (tablas ZONA y ESPACIO).
 * No son fijos: el administrador agrega zonas, amplía espacios, cambia su tipo o los desactiva
 * (mantenimiento) sin tocar el código. No se desactiva ni se cambia un espacio ocupado.
 * Con SQL Server cada cambio lo hace un procedimiento (sp_zona_*, sp_espacio*).
 */
public class EspacioServicio {

    private final BaseDatos bd;
    private final AutenticacionServicio auth;

    public EspacioServicio(BaseDatos bd, AutenticacionServicio auth) {
        this.bd = bd;
        this.auth = auth;
    }

    public List<Zona> listarZonas() {
        return bd.listarZonas();
    }

    /** Espacios de la zona (null = todos). */
    public List<Espacio> listarEspacios(Zona zona) {
        return bd.listarEspacios(zona);
    }

    /** Vehículo que ocupa el espacio, o null si está libre. */
    public Alquiler ocupante(Espacio e) {
        return bd.ticketEnEspacio(e);
    }

    /** LIBRE, OCUPADO o INACTIVO (igual que la vista v_ocupacion_espacios). */
    public String estado(Espacio e) {
        if (bd.ticketEnEspacio(e) != null) {
            return "OCUPADO";
        }
        return e.estaActivo() ? "LIBRE" : "INACTIVO";
    }

    public Zona agregarZona(String nombre, String descripcion) throws CocheraException {
        auth.requerirAdmin();
        String n = nombre == null ? "" : nombre.trim().toUpperCase();
        if (n.isEmpty()) {
            throw new ValidacionException("Escribe el nombre de la zona (por ejemplo A, B o Techada).");
        }
        for (Zona z : bd.listarZonas()) {
            if (z.getNombre().equalsIgnoreCase(n)) {
                throw new ValidacionException("Ya existe la zona " + n + ".");
            }
        }
        int id = bd.getSql() != null ? bd.getSql().agregarZona(n, descripcion) : bd.siguienteIdZona();
        Zona zona = new Zona(id, bd.getNombreSede(), n, descripcion, true);
        bd.insertarZona(zona);
        return zona;
    }

    public void actualizarZona(Zona zona, String nombre, String descripcion, boolean activa) throws CocheraException {
        auth.requerirAdmin();
        if (zona == null) {
            throw new ValidacionException("Selecciona una zona.");
        }
        if (Texto.vacio(nombre)) {
            throw new ValidacionException("Escribe el nombre de la zona.");
        }
        if (!activa) {
            for (Espacio e : bd.listarEspacios(zona)) {
                if (bd.ticketEnEspacio(e) != null) {
                    throw new ValidacionException("No se puede desactivar la zona: tiene vehículos dentro.");
                }
            }
        }
        if (bd.getSql() != null) {
            bd.getSql().actualizarZona(zona, nombre.trim().toUpperCase(), descripcion, activa);
        }
        zona.actualizar(nombre, descripcion, activa);
    }

    /** Crea los espacios desde..hasta en la zona (ampliación). Devuelve cuántos se crearon. */
    public int generarEspacios(Zona zona, int desde, int hasta, Tarifa tipo) throws CocheraException {
        auth.requerirAdmin();
        if (zona == null || tipo == null) {
            throw new ValidacionException("Selecciona la zona y el tipo de vehículo.");
        }
        if (desde <= 0 || hasta < desde || hasta - desde > 499) {
            throw new ValidacionException("Rango no válido (desde > 0, hasta >= desde, máximo 500 espacios).");
        }
        int antes = bd.listarEspacios(zona).size();
        if (bd.getSql() != null) {
            List<int[]> filas = bd.getSql().generarEspacios(zona, desde, hasta, tipo);
            for (int[] f : filas) {
                if (bd.buscarEspacio(f[0]) == null) {
                    bd.insertarEspacio(new Espacio(f[0], zona, f[1], bd.buscarTarifa(f[2]), f[3] == 1));
                }
            }
        } else {
            for (int n = desde; n <= hasta; n++) {
                boolean existe = false;
                for (Espacio e : bd.listarEspacios(zona)) {
                    existe |= e.getNumero() == n;
                }
                if (!existe) {
                    bd.insertarEspacio(new Espacio(bd.siguienteIdEspacio(), zona, n, tipo, true));
                }
            }
        }
        return bd.listarEspacios(zona).size() - antes;
    }

    /** Cambia el tipo o activa/desactiva un espacio (no si está ocupado). */
    public void actualizarEspacio(Espacio e, Tarifa tipo, boolean activo) throws CocheraException {
        auth.requerirAdmin();
        if (e == null || tipo == null) {
            throw new ValidacionException("Selecciona el espacio y su tipo de vehículo.");
        }
        if ((!activo || tipo != e.getTipoVehiculo()) && bd.ticketEnEspacio(e) != null) {
            throw new ValidacionException("No se puede desactivar ni cambiar el tipo de un espacio ocupado.");
        }
        if (bd.getSql() != null) {
            bd.getSql().actualizarEspacio(e, tipo, activo);
        }
        e.actualizar(tipo, activo);
    }

    /** Elimina un espacio que nunca se usó; si tiene historial, hay que desactivarlo. */
    public void eliminarEspacio(Espacio e) throws CocheraException {
        auth.requerirAdmin();
        if (e == null) {
            throw new ValidacionException("Selecciona un espacio.");
        }
        for (Alquiler a : bd.listarTickets()) {
            if (a.getEspacio() == e) {
                throw new ValidacionException("El espacio tiene historial de alquileres: desactívalo en lugar de eliminarlo.");
            }
        }
        if (bd.getSql() != null) {
            bd.getSql().eliminarEspacio(e);
        }
        bd.quitarEspacio(e);
    }
}
