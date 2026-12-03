package cochera.servicio;

import cochera.datos.BaseDatos;
import cochera.excepcion.CocheraException;
import cochera.excepcion.ValidacionException;
import cochera.modelo.Cliente;
import cochera.modelo.Distrito;
import cochera.modelo.Telefono;
import cochera.util.Documento;
import cochera.util.Reloj;
import cochera.util.Texto;
import java.util.ArrayList;
import java.util.List;

/**
 * CRUD de clientes (crear, consultar, actualizar y eliminar) con los datos normalizados:
 * tipo y número de documento, nombres y apellidos por separado, uno o más teléfonos y
 * dirección con distrito (ubigeo).
 * Cualquier empleado con sesión puede registrar clientes al hacer una entrada;
 * actualizar y eliminar desde la pantalla Clientes es solo del administrador.
 */
public class ClienteServicio {

    private final BaseDatos bd;
    private final Reloj reloj;
    private final AutenticacionServicio auth;

    public ClienteServicio(BaseDatos bd, Reloj reloj, AutenticacionServicio auth) {
        this.bd = bd;
        this.reloj = reloj;
        this.auth = auth;
    }

    /** Consulta por número de documento (null si no existe). */
    public Cliente buscar(String numeroDocumento) throws CocheraException {
        auth.requerirSesion();
        return bd.buscarCliente(Documento.normalizar(numeroDocumento));
    }

    /** Lista todos los clientes, o los que coinciden con el texto en documento, nombre o teléfono. */
    public List<Cliente> listar(String filtro) throws CocheraException {
        auth.requerirSesion();
        String f = filtro == null ? "" : filtro.trim().toLowerCase();
        List<Cliente> lista = new ArrayList<>();
        for (Cliente c : bd.listarClientes()) {
            if (f.isEmpty() || c.getDni().toLowerCase().contains(f) || c.getNombreCompleto().toLowerCase().contains(f)
                    || c.getTelefonosTexto().contains(f)) {
                lista.add(c);
            }
        }
        return lista;
    }

    public List<Distrito> listarDistritos() {
        return bd.listarDistritos();
    }

    /** Crear (compatibilidad: DNI, nombre completo y un teléfono). */
    public Cliente registrar(String dni, String nombre, String telefono) throws CocheraException {
        String[] n = Texto.partirNombre(nombre);
        return registrar(Documento.DNI, dni, n[0], n[1], n[2], telefono, "", null);
    }

    /**
     * Crear con todos los datos. Los teléfonos van separados por coma; el primero es el principal.
     * El documento no se puede repetir y debe cumplir el formato de su tipo.
     */
    public Cliente registrar(String tipoDocumento, String numeroDocumento, String nombres, String apellidoPaterno,
                             String apellidoMaterno, String telefonos, String direccion, Distrito distrito)
            throws CocheraException {
        auth.requerirSesion();
        String numero = Documento.validar(tipoDocumento, numeroDocumento, "del cliente");
        if (bd.buscarCliente(numero) != null) {
            throw new ValidacionException("Ya existe un cliente con el documento " + numero + ".");
        }
        validarNombres(nombres, apellidoPaterno);
        validarDireccion(direccion, distrito);
        List<Telefono> fonos = leerTelefonos(telefonos);
        Cliente nuevo = new Cliente(tipoDocumento, numero, nombres, apellidoPaterno, apellidoMaterno, direccion,
                distrito, reloj.ahora());
        nuevo.setTelefonos(fonos);
        bd.insertarCliente(nuevo);
        return nuevo;
    }

    /** Usado en la entrada (compatibilidad): DNI y nombre completo opcional. */
    public Cliente obtenerORegistrar(String dni, String nombre) throws CocheraException {
        String[] n = Texto.partirNombre(nombre);
        return obtenerORegistrar(Documento.DNI, dni, n[0], n[1], n[2]);
    }

    /**
     * Usado en la entrada de vehículos: devuelve el cliente con ese documento y, si todavía no existe,
     * lo registra. Los nombres son opcionales para no demorar la atención (se completan después).
     */
    public Cliente obtenerORegistrar(String tipoDocumento, String numeroDocumento, String nombres,
                                     String apellidoPaterno, String apellidoMaterno) throws CocheraException {
        auth.requerirSesion();
        String numero = Documento.validar(tipoDocumento, numeroDocumento, "del cliente");
        Cliente existente = bd.buscarCliente(numero);
        if (existente != null) {
            return existente;
        }
        // Lo que falte queda como "(SIN NOMBRE)" / "(SIN APELLIDO)" y se completa luego en Clientes.
        Cliente nuevo = new Cliente(tipoDocumento, numero, nombres, apellidoPaterno, apellidoMaterno, "", null,
                reloj.ahora());
        bd.insertarCliente(nuevo);
        return nuevo;
    }

    /** Actualizar (compatibilidad): nombre completo y un teléfono. */
    public Cliente actualizar(String dni, String nombre, String telefono) throws CocheraException {
        Cliente c = bd.buscarCliente(Documento.normalizar(dni));
        String[] n = Texto.partirNombre(nombre);
        return actualizar(dni, n[0], n[1], n[2], telefono, c == null ? "" : c.getDireccion(),
                c == null ? null : c.getDistrito());
    }

    /** Actualizar: el documento es la llave y no cambia; se corrigen nombres, teléfonos y dirección. */
    public Cliente actualizar(String numeroDocumento, String nombres, String apellidoPaterno, String apellidoMaterno,
                              String telefonos, String direccion, Distrito distrito) throws CocheraException {
        auth.requerirAdmin();
        Cliente c = bd.buscarCliente(Documento.normalizar(numeroDocumento));
        if (c == null) {
            throw new ValidacionException("No existe un cliente con el documento " + Documento.normalizar(numeroDocumento) + ".");
        }
        validarNombres(nombres, apellidoPaterno);
        validarDireccion(direccion, distrito);
        List<Telefono> fonos = leerTelefonos(telefonos);

        // Copia por si la base rechaza el cambio
        String[] antes = {c.getNombres(), c.getApellidoPaterno(), c.getApellidoMaterno(), c.getDireccion()};
        Distrito distritoAntes = c.getDistrito();
        List<Telefono> fonosAntes = new ArrayList<>(c.getTelefonos());

        c.actualizarDatos(nombres, apellidoPaterno, apellidoMaterno, direccion, distrito);
        c.setTelefonos(fonos);
        if (bd.getSql() != null) {
            try {
                bd.getSql().actualizarCliente(c);
            } catch (ValidacionException e) {
                c.actualizarDatos(antes[0], antes[1], antes[2], antes[3], distritoAntes);   // la base no lo aceptó
                c.setTelefonos(fonosAntes);
                throw e;
            }
        }
        return c;
    }

    /** Eliminar: se rechaza si el cliente ya tiene ventas, alquileres o vehículos (llave foránea). */
    public void eliminar(String numeroDocumento) throws CocheraException {
        auth.requerirAdmin();
        Cliente c = bd.buscarCliente(Documento.normalizar(numeroDocumento));
        if (c == null) {
            throw new ValidacionException("No existe un cliente con el documento " + Documento.normalizar(numeroDocumento) + ".");
        }
        bd.eliminarCliente(c);
    }

    /** "949123456, 044281734" → teléfonos validados; el primero queda como principal. */
    public static List<Telefono> leerTelefonos(String texto) throws ValidacionException {
        List<Telefono> lista = new ArrayList<>();
        if (Texto.vacio(texto)) {
            return lista;
        }
        List<String> vistos = new ArrayList<>();
        for (String parte : texto.split("[,;/]")) {
            String numero = parte.replace(" ", "").replace("-", "").trim();
            if (numero.isEmpty() || vistos.contains(numero)) {
                continue;
            }
            if (!Telefono.esValido(numero)) {
                throw new ValidacionException("El teléfono " + numero + " no es válido: celular de 9 dígitos que "
                        + "empieza en 9, o fijo de 6 a 9 dígitos.");
            }
            vistos.add(numero);
            lista.add(new Telefono(0, numero, null, lista.isEmpty()));
        }
        return lista;
    }

    private static void validarNombres(String nombres, String apellidoPaterno) throws ValidacionException {
        if (Texto.vacio(nombres) || Texto.vacio(apellidoPaterno)) {
            throw new ValidacionException("Ingresa los nombres y el apellido paterno del cliente.");
        }
    }

    private static void validarDireccion(String direccion, Distrito distrito) throws ValidacionException {
        if (!Texto.vacio(direccion) && distrito == null) {
            throw new ValidacionException("Si registras una dirección, elige también el distrito.");
        }
    }
}
