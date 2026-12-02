package cochera.datos;

import cochera.excepcion.ValidacionException;
import cochera.modelo.Administrador;
import cochera.modelo.Alquiler;
import cochera.modelo.AlquilerMensual;
import cochera.modelo.Cliente;
import cochera.modelo.Distrito;
import cochera.modelo.Empleado;
import cochera.modelo.Espacio;
import cochera.modelo.EstadoTicket;
import cochera.modelo.Marca;
import cochera.modelo.MetodoPago;
import cochera.modelo.Modelo;
import cochera.modelo.Pago;
import cochera.modelo.Rol;
import cochera.modelo.Tarifa;
import cochera.modelo.Telefono;
import cochera.modelo.TipoAlquiler;
import cochera.modelo.TurnoCaja;
import cochera.modelo.Usuario;
import cochera.modelo.Venta;
import cochera.modelo.Zona;
import java.math.BigDecimal;
import java.math.RoundingMode;
import java.sql.CallableStatement;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.sql.Timestamp;
import java.sql.Types;
import java.time.LocalDateTime;
import java.util.ArrayList;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/**
 * Capa JDBC con la base normalizada CocheraLosAngelesBD (scripts sql/01 a 03).
 *
 * BaseDatos sigue siendo la "memoria" de la app; esta clase:
 *  1) al arrancar, LEE todas las tablas y las pasa a BaseDatos (cargarEn), y
 *  2) cada vez que la app guarda o cambia algo, lo ESCRIBE en SQL Server llamando a los
 *     procedimientos almacenados (sp_*): la app nunca hace INSERT/UPDATE/DELETE directo.
 *     Así las reglas del negocio viven en la base y la cuenta de la app puede tener
 *     DENY INSERT/UPDATE/DELETE (sql/05_seguridad.sql).
 * Si SQL Server rechaza algo, se lanza ValidacionException con el mensaje del procedimiento y
 * la memoria no cambia.
 *
 * Los objetos de Java usan UUID o llaves naturales (DNI, código de ticket); los id de SQL Server
 * se guardan en mapas (DNI → usuario_id, documento → cliente_id, código → ticket_id, turno → turno_id).
 */
public class PersistenciaSQL {

    private final Connection con;
    private final Map<MetodoPago, Integer> idMetodo = new EnumMap<>(MetodoPago.class);
    private final Map<String, Integer> idTurno = new HashMap<>();
    private final Map<String, Integer> idUsuario = new HashMap<>();
    private final Map<String, Integer> idCliente = new HashMap<>();
    private final Map<String, Integer> idTicket = new HashMap<>();
    private int idSede;

    private interface Trabajo {
        void hacer() throws SQLException, ValidacionException;
    }

    /** Parámetro de salida de un procedimiento (OUTPUT). */
    private static final class Salida {
        final int tipo;

        Salida(int tipo) {
            this.tipo = tipo;
        }
    }

    private static final Salida SALIDA_ENTERO = new Salida(Types.INTEGER);
    private static final Salida SALIDA_TEXTO = new Salida(Types.VARCHAR);
    private static final Salida SALIDA_DINERO = new Salida(Types.DECIMAL);

    /** Valor nulo con su tipo SQL (setNull necesita saber el tipo). */
    private enum Nulo {
        ENTERO(Types.INTEGER), FECHA(Types.TIMESTAMP), TEXTO(Types.VARCHAR), DINERO(Types.DECIMAL);

        final int tipo;

        Nulo(int tipo) {
            this.tipo = tipo;
        }
    }

    public PersistenciaSQL(Connection con) throws SQLException {
        this.con = con;
        try (Statement st = con.createStatement();
             ResultSet rs = st.executeQuery("SELECT metodo_pago_id, nombre FROM dbo.METODO_PAGO")) {
            while (rs.next()) {
                try {
                    idMetodo.put(MetodoPago.valueOf(rs.getString(2).trim()), rs.getInt(1));
                } catch (IllegalArgumentException e) {
                    System.out.println("[Base de datos] Método de pago desconocido en la base: " + rs.getString(2));
                }
            }
        }
        if (idMetodo.size() < MetodoPago.values().length) {
            throw new SQLException("La base no tiene los métodos de pago. Ejecuta sql/03_datos_iniciales.sql.");
        }
    }

    // ───────────────────────────── CARGA INICIAL ─────────────────────────────

    /** Pasa todo lo que hay en SQL Server a la memoria de la app (se llama una vez, al arrancar). */
    public void cargarEn(BaseDatos bd) throws SQLException, ValidacionException {
        try (Statement st = con.createStatement()) {
            // Usuarios (el nombre completo es una columna calculada de nombres + apellidos)
            try (ResultSet rs = st.executeQuery("SELECT u.usuario_id, u.dni, u.password_hash, u.nombre_completo, "
                    + "u.fecha_creacion, r.nombre, u.activo FROM dbo.USUARIO u JOIN dbo.ROL r ON r.rol_id = u.rol_id "
                    + "ORDER BY u.usuario_id")) {
                while (rs.next()) {
                    String dni = rs.getString(2).trim();
                    Usuario u = Rol.ADMIN.name().equals(rs.getString(6).trim())
                            ? Administrador.desdeBase(dni, rs.getString(3).trim(), rs.getString(4), fecha(rs, 5))
                            : Empleado.desdeBase(dni, rs.getString(3).trim(), rs.getString(4), fecha(rs, 5));
                    u.setActivo(rs.getBoolean(7));
                    bd.insertarUsuario(u);
                    idUsuario.put(dni, rs.getInt(1));
                }
            }
            // Tipos de vehículo con su tarifa (en Java, Tarifa.id = tipo_vehiculo_id)
            try (ResultSet rs = st.executeQuery("SELECT tv.tipo_vehiculo_id, tv.nombre, f.costo_base_12h, "
                    + "f.sobrecargo_hora, f.tarifa_mensual FROM dbo.TIPO_VEHICULO tv "
                    + "JOIN dbo.TARIFA f ON f.tipo_vehiculo_id = tv.tipo_vehiculo_id ORDER BY tv.tipo_vehiculo_id")) {
                while (rs.next()) {
                    bd.insertarTarifa(new Tarifa(rs.getInt(1), rs.getString(2), rs.getDouble(3),
                            rs.getDouble(4), rs.getDouble(5)));
                }
            }
            try (ResultSet rs = st.executeQuery("SELECT marca_id, nombre FROM dbo.MARCA ORDER BY marca_id")) {
                while (rs.next()) {
                    bd.insertarMarca(new Marca(rs.getInt(1), rs.getString(2)));
                }
            }
            try (ResultSet rs = st.executeQuery("SELECT modelo_id, nombre, marca_id, tipo_vehiculo_id FROM dbo.MODELO "
                    + "ORDER BY modelo_id")) {
                while (rs.next()) {
                    bd.insertarModelo(new Modelo(rs.getInt(1), rs.getString(2), bd.buscarMarca(rs.getInt(3)),
                            bd.buscarTarifa(rs.getInt(4))));
                }
            }
            // Ubigeo (distrito → provincia → departamento)
            try (ResultSet rs = st.executeQuery("SELECT d.distrito_id, d.nombre, p.nombre, de.nombre FROM dbo.DISTRITO d "
                    + "JOIN dbo.PROVINCIA p ON p.provincia_id = d.provincia_id "
                    + "JOIN dbo.DEPARTAMENTO de ON de.departamento_id = p.departamento_id ORDER BY d.distrito_id")) {
                while (rs.next()) {
                    bd.insertarDistrito(new Distrito(rs.getString(1), rs.getString(2), rs.getString(3), rs.getString(4)));
                }
            }
            // Sede, zonas y espacios
            try (ResultSet rs = st.executeQuery("SELECT TOP 1 sede_id, nombre FROM dbo.SEDE WHERE activo = 1 ORDER BY sede_id")) {
                if (rs.next()) {
                    idSede = rs.getInt(1);
                    bd.setNombreSede(rs.getString(2));
                }
            }
            try (ResultSet rs = st.executeQuery("SELECT z.zona_id, s.nombre, z.nombre, z.descripcion, "
                    + "CAST(CASE WHEN z.activo = 1 AND s.activo = 1 THEN 1 ELSE 0 END AS BIT) "
                    + "FROM dbo.ZONA z JOIN dbo.SEDE s ON s.sede_id = z.sede_id ORDER BY z.nombre")) {
                while (rs.next()) {
                    bd.insertarZona(new Zona(rs.getInt(1), rs.getString(2), rs.getString(3), rs.getString(4),
                            rs.getBoolean(5)));
                }
            }
            try (ResultSet rs = st.executeQuery("SELECT espacio_id, zona_id, numero, tipo_vehiculo_id, activo "
                    + "FROM dbo.ESPACIO ORDER BY zona_id, numero")) {
                while (rs.next()) {
                    bd.insertarEspacio(new Espacio(rs.getInt(1), bd.buscarZona(rs.getInt(2)), rs.getInt(3),
                            bd.buscarTarifa(rs.getInt(4)), rs.getBoolean(5)));
                }
            }
            // Clientes y sus teléfonos (1:N)
            Map<Integer, Cliente> clientes = new HashMap<>();
            try (ResultSet rs = st.executeQuery("SELECT c.cliente_id, td.codigo, c.numero_documento, c.nombres, "
                    + "c.apellido_paterno, c.apellido_materno, c.direccion, c.distrito_id, c.fecha_registro "
                    + "FROM dbo.CLIENTE c JOIN dbo.TIPO_DOCUMENTO td ON td.tipo_documento_id = c.tipo_documento_id "
                    + "ORDER BY c.cliente_id")) {
                while (rs.next()) {
                    String distrito = rs.getString(8);
                    Cliente c = new Cliente(rs.getString(2), rs.getString(3), rs.getString(4), rs.getString(5),
                            rs.getString(6), rs.getString(7), distrito == null ? null : bd.buscarDistrito(distrito),
                            fecha(rs, 9));
                    bd.insertarCliente(c);
                    clientes.put(rs.getInt(1), c);
                    idCliente.put(c.getDni(), rs.getInt(1));
                }
            }
            Map<Integer, List<Telefono>> telefonos = new HashMap<>();
            try (ResultSet rs = st.executeQuery("SELECT telefono_id, cliente_id, numero, tipo, es_principal "
                    + "FROM dbo.TELEFONO_CLIENTE ORDER BY es_principal DESC, telefono_id")) {
                while (rs.next()) {
                    telefonos.computeIfAbsent(rs.getInt(2), k -> new ArrayList<>())
                            .add(new Telefono(rs.getInt(1), rs.getString(3), rs.getString(4), rs.getBoolean(5)));
                }
            }
            for (Map.Entry<Integer, List<Telefono>> e : telefonos.entrySet()) {
                Cliente c = clientes.get(e.getKey());
                if (c != null) {
                    c.setTelefonos(e.getValue());
                }
            }

            // Turnos de caja (estado y diferencia son columnas calculadas)
            Map<Integer, TurnoCaja> turnos = new HashMap<>();
            try (ResultSet rs = st.executeQuery("SELECT t.turno_id, u.dni, t.fecha_apertura, t.fecha_cierre, "
                    + "t.efectivo_sistema, t.efectivo_declarado FROM dbo.TURNO_CAJA t "
                    + "JOIN dbo.USUARIO u ON u.usuario_id = t.usuario_id ORDER BY t.turno_id")) {
                while (rs.next()) {
                    Usuario u = bd.buscarUsuarioPorDni(rs.getString(2).trim());
                    if (!(u instanceof Empleado)) {
                        System.out.println("[Base de datos] Se omite el turno " + rs.getInt(1)
                                + ": su usuario no es un empleado.");
                        continue;
                    }
                    TurnoCaja turno = new TurnoCaja((Empleado) u, fecha(rs, 3));
                    LocalDateTime cierre = fecha(rs, 4);
                    if (cierre != null) {
                        turno.cerrar(cierre, rs.getDouble(6), rs.getDouble(5));
                    }
                    bd.insertarTurno(turno);
                    turnos.put(rs.getInt(1), turno);
                    idTurno.put(turno.getId(), rs.getInt(1));
                }
            }

            // Tickets: la tarifa sale de placa → modelo → tipo (3FN); la salida es la fecha del pago
            Map<Integer, Alquiler> tickets = new HashMap<>();
            try (ResultSet rs = st.executeQuery("SELECT tk.ticket_id, tk.codigo_ticket, tk.placa, v.modelo_id, "
                    + "tk.turno_entrada_id, tk.cliente_id, tk.tipo_alquiler, tk.fecha_entrada, tk.estado, tk.espacio_id, "
                    + "am.meses_contratados, am.precio_mensual, am.porcentaje_descuento, p.fecha_pago "
                    + "FROM dbo.TICKET tk JOIN dbo.VEHICULO v ON v.placa = tk.placa "
                    + "LEFT JOIN dbo.ALQUILER_MENSUAL am ON am.ticket_id = tk.ticket_id "
                    + "LEFT JOIN dbo.PAGO p ON p.ticket_id = tk.ticket_id ORDER BY tk.ticket_id")) {
                while (rs.next()) {
                    String codigo = rs.getString(2).trim();
                    TurnoCaja turno = turnos.get(rs.getInt(5));
                    Modelo modelo = bd.buscarModelo(rs.getInt(4));
                    Cliente cliente = clientes.get(rs.getInt(6));
                    if (turno == null || modelo == null || cliente == null) {
                        System.out.println("[Base de datos] Se omite el ticket " + codigo + ": faltan sus datos.");
                        continue;
                    }
                    String placa = rs.getString(3).trim();
                    Espacio espacio = bd.buscarEspacio(rs.getInt(10));
                    LocalDateTime entrada = fecha(rs, 8);
                    Alquiler a;
                    if (TipoAlquiler.MENSUAL.name().equals(rs.getString(7).trim()) && rs.getObject(11) != null) {
                        a = new AlquilerMensual(placa, modelo.getTipoVehiculo(), entrada, codigo, cliente,
                                turno.getEmpleado(), modelo, espacio, rs.getInt(11), rs.getDouble(12), rs.getDouble(13));
                    } else {
                        a = new Alquiler(placa, modelo.getTipoVehiculo(), entrada, codigo, cliente,
                                turno.getEmpleado(), modelo, espacio);
                    }
                    String estado = rs.getString(9).trim();
                    LocalDateTime salida = fecha(rs, 14);
                    if (salida != null) {
                        a.registrarSalida(salida);
                    }
                    if (EstadoTicket.ANULADO.name().equals(estado)) {
                        a.anular();
                    }
                    bd.insertarTicket(a);
                    tickets.put(rs.getInt(1), a);
                    idTicket.put(codigo, rs.getInt(1));
                }
            }

            // Pagos; la "venta" ya no es tabla: se arma con el cliente del ticket (vista v_ventas_cliente)
            try (ResultSet rs = st.executeQuery("SELECT p.pago_id, p.ticket_id, p.turno_id, m.nombre, p.monto_total, "
                    + "p.fecha_pago, p.numero_comprobante FROM dbo.PAGO p "
                    + "JOIN dbo.METODO_PAGO m ON m.metodo_pago_id = p.metodo_pago_id ORDER BY p.pago_id")) {
                while (rs.next()) {
                    Alquiler ticket = tickets.get(rs.getInt(2));
                    TurnoCaja turno = turnos.get(rs.getInt(3));
                    if (ticket == null || turno == null) {
                        System.out.println("[Base de datos] Se omite el pago " + rs.getInt(1)
                                + ": falta su ticket o su turno.");
                        continue;
                    }
                    Pago pago = new Pago(ticket, turno, rs.getDouble(5), MetodoPago.valueOf(rs.getString(4).trim()),
                            fecha(rs, 6));
                    pago.setNumeroComprobante(rs.getString(7));
                    bd.insertarPago(pago);
                    bd.insertarVenta(new Venta(ticket.getCliente(), ticket, pago));
                }
            }
        }
    }

    // ───────────────────────────── USUARIOS ─────────────────────────────

    public synchronized void guardarUsuario(Usuario u) throws ValidacionException {
        String[] n = u.getNombrePartido();
        Object[] r = ejecutarSp("sp_usuario_registrar", u.getRol().name(), u.getDni(), u.getPasswordHash(),
                n[0], n[1], texto(n[2]), u.getCreadoEn(), SALIDA_ENTERO);
        idUsuario.put(u.getDni(), (Integer) r[7]);
    }

    // ───────────────────────────── TIPOS DE VEHÍCULO, TARIFAS, MARCAS Y MODELOS ─────────────────────────────

    /** Crea el tipo con su tarifa y su modelo "Genérico". Devuelve {tipo_vehiculo_id, modelo_id genérico}. */
    public synchronized int[] agregarTipoVehiculo(String nombre, double base, double sobrecargo, double mensual)
            throws ValidacionException {
        Object[] r = ejecutarSp("sp_tipo_vehiculo_agregar", nombre, dinero(base), dinero(sobrecargo), dinero(mensual),
                SALIDA_ENTERO);
        int tipoId = (Integer) r[4];
        try (PreparedStatement ps = con.prepareStatement("SELECT mo.modelo_id FROM dbo.MODELO mo "
                + "JOIN dbo.MARCA ma ON ma.marca_id = mo.marca_id WHERE ma.nombre = 'Desconocido' AND mo.tipo_vehiculo_id = ?")) {
            ps.setInt(1, tipoId);
            try (ResultSet rs = ps.executeQuery()) {
                return new int[] {tipoId, rs.next() ? rs.getInt(1) : 0};
            }
        } catch (SQLException e) {
            throw error(e);
        }
    }

    /** Cambia los precios; el trigger TR_TARIFA_auditoria guarda quién lo hizo. */
    public synchronized void actualizarTarifa(Tarifa t, Usuario quien) throws ValidacionException {
        ejecutarSp("sp_tarifa_actualizar", t.getId(), dinero(t.getCostoBase()), dinero(t.getSobrecargoHora()),
                dinero(t.getTarifaMensual()), usuarioId(quien));
    }

    public synchronized int agregarMarca(String nombre) throws ValidacionException {
        return (Integer) ejecutarSp("sp_marca_agregar", nombre, SALIDA_ENTERO)[1];
    }

    public synchronized void eliminarMarca(Marca m) throws ValidacionException {
        ejecutarSp("sp_marca_eliminar", m.getId());
    }

    public synchronized int agregarModelo(Marca marca, String nombre, Tarifa tipo) throws ValidacionException {
        return (Integer) ejecutarSp("sp_modelo_agregar", marca.getId(), nombre, tipo.getId(), SALIDA_ENTERO)[3];
    }

    public synchronized void eliminarModelo(Modelo m) throws ValidacionException {
        ejecutarSp("sp_modelo_eliminar", m.getId());
    }

    // ───────────────────────────── ZONAS Y ESPACIOS ─────────────────────────────

    public synchronized int agregarZona(String nombre, String descripcion) throws ValidacionException {
        if (idSede == 0) {
            throw new ValidacionException("La base no tiene una sede activa. Ejecuta sql/03_datos_iniciales.sql.");
        }
        return (Integer) ejecutarSp("sp_zona_agregar", idSede, nombre, texto(descripcion), SALIDA_ENTERO)[3];
    }

    public synchronized void actualizarZona(Zona z, String nombre, String descripcion, boolean activo)
            throws ValidacionException {
        ejecutarSp("sp_zona_actualizar", z.getId(), nombre, texto(descripcion), activo);
    }

    /** Crea los espacios del rango y devuelve los que quedaron en la zona {espacio_id, numero, tipo, activo}. */
    public synchronized List<int[]> generarEspacios(Zona z, int desde, int hasta, Tarifa tipo) throws ValidacionException {
        ejecutarSp("sp_espacios_generar", z.getId(), (short) desde, (short) hasta, tipo.getId(), SALIDA_ENTERO);
        List<int[]> filas = new ArrayList<>();
        try (PreparedStatement ps = con.prepareStatement("SELECT espacio_id, numero, tipo_vehiculo_id, "
                + "CAST(activo AS INT) FROM dbo.ESPACIO WHERE zona_id = ? ORDER BY numero")) {
            ps.setInt(1, z.getId());
            try (ResultSet rs = ps.executeQuery()) {
                while (rs.next()) {
                    filas.add(new int[] {rs.getInt(1), rs.getInt(2), rs.getInt(3), rs.getInt(4)});
                }
            }
        } catch (SQLException e) {
            throw error(e);
        }
        return filas;
    }

    public synchronized void actualizarEspacio(Espacio e, Tarifa tipo, boolean activo) throws ValidacionException {
        ejecutarSp("sp_espacio_actualizar", e.getId(), tipo.getId(), activo);
    }

    public synchronized void eliminarEspacio(Espacio e) throws ValidacionException {
        ejecutarSp("sp_espacio_eliminar", e.getId());
    }

    // ───────────────────────────── TURNOS DE CAJA ─────────────────────────────

    public synchronized void guardarTurno(TurnoCaja turno) throws ValidacionException {
        Object[] r = ejecutarSp("sp_turno_abrir", usuarioId(turno.getEmpleado()), turno.getFechaApertura(),
                SALIDA_ENTERO);
        idTurno.put(turno.getId(), (Integer) r[2]);
    }

    /** Cierra el turno; la base calcula el efectivo del sistema con los pagos en efectivo del turno. */
    public synchronized double cerrarTurno(TurnoCaja turno, LocalDateTime cierre, double declarado)
            throws ValidacionException {
        Object[] r = ejecutarSp("sp_turno_cerrar", turnoId(turno), dinero(declarado), cierre, SALIDA_DINERO,
                SALIDA_DINERO);
        return ((BigDecimal) r[3]).doubleValue();
    }

    // ───────────────────────────── CLIENTES Y TELÉFONOS ─────────────────────────────

    /** Registra el cliente con su primer teléfono y luego los demás (todo o nada). */
    public synchronized void guardarCliente(final Cliente c) throws ValidacionException {
        enTransaccion(() -> {
            List<Telefono> fonos = c.getTelefonos();
            Object[] r = llamar("sp_cliente_registrar", c.getTipoDocumento(), c.getDni(), c.getNombres(),
                    c.getApellidoPaterno(), texto(c.getApellidoMaterno()), texto(c.getDireccion()),
                    c.getDistrito() == null ? Nulo.TEXTO : c.getDistrito().getId(),
                    texto(c.getTelefono()), c.getCreadoEn(), SALIDA_ENTERO);
            int id = (Integer) r[9];
            for (Telefono t : fonos) {
                if (!t.getNumero().equals(c.getTelefono())) {
                    llamar("sp_telefono_agregar", id, t.getNumero(), Nulo.TEXTO, false, SALIDA_ENTERO);
                }
            }
            idCliente.put(c.getDni(), id);
        });
        recargarTelefonos(c);
    }

    /** Actualiza nombres y dirección y sincroniza los teléfonos (agrega, quita y marca el principal). */
    public synchronized void actualizarCliente(final Cliente c) throws ValidacionException {
        final int id = clienteId(c);
        enTransaccion(() -> {
            llamar("sp_cliente_actualizar", id, c.getNombres(), c.getApellidoPaterno(), texto(c.getApellidoMaterno()),
                    texto(c.getDireccion()), c.getDistrito() == null ? Nulo.TEXTO : c.getDistrito().getId());
            Map<String, Integer> actuales = new HashMap<>();
            try (PreparedStatement ps = con.prepareStatement(
                    "SELECT telefono_id, numero FROM dbo.TELEFONO_CLIENTE WHERE cliente_id = ?")) {
                ps.setInt(1, id);
                try (ResultSet rs = ps.executeQuery()) {
                    while (rs.next()) {
                        actuales.put(rs.getString(2).trim(), rs.getInt(1));
                    }
                }
            }
            List<String> deseados = new ArrayList<>();
            for (Telefono t : c.getTelefonos()) {
                deseados.add(t.getNumero());
            }
            for (Map.Entry<String, Integer> e : actuales.entrySet()) {
                if (!deseados.contains(e.getKey())) {
                    llamar("sp_telefono_eliminar", e.getValue());
                }
            }
            for (Telefono t : c.getTelefonos()) {
                if (!actuales.containsKey(t.getNumero())) {
                    llamar("sp_telefono_agregar", id, t.getNumero(), Nulo.TEXTO, t.esPrincipal(), SALIDA_ENTERO);
                } else if (t.esPrincipal()) {
                    llamar("sp_telefono_marcar_principal", actuales.get(t.getNumero()));
                }
            }
        });
        recargarTelefonos(c);
    }

    public synchronized void eliminarCliente(Cliente c) throws ValidacionException {
        ejecutarSp("sp_cliente_eliminar", clienteId(c));
        idCliente.remove(c.getDni());
    }

    /** Vuelve a leer los teléfonos del cliente (con sus id y cuál es el principal). */
    private void recargarTelefonos(Cliente c) throws ValidacionException {
        List<Telefono> lista = new ArrayList<>();
        try (PreparedStatement ps = con.prepareStatement("SELECT telefono_id, numero, tipo, es_principal "
                + "FROM dbo.TELEFONO_CLIENTE WHERE cliente_id = ? ORDER BY es_principal DESC, telefono_id")) {
            ps.setInt(1, clienteId(c));
            try (ResultSet rs = ps.executeQuery()) {
                while (rs.next()) {
                    lista.add(new Telefono(rs.getInt(1), rs.getString(2), rs.getString(3), rs.getBoolean(4)));
                }
            }
        } catch (SQLException e) {
            throw error(e);
        }
        c.setTelefonos(lista);
    }

    // ───────────────────────────── ENTRADA, COBRO, ANULACIÓN ─────────────────────────────

    /**
     * Entrada con sp_checkin: registra o corrige el vehículo, crea el ticket con su espacio y, si es mensual,
     * el alquiler mensual con el precio y el descuento pactados. Devuelve el código TK-AAAA-NNNNNN.
     */
    public synchronized String registrarEntrada(String placa, Modelo modelo, Cliente cliente, Espacio espacio,
                                                TurnoCaja turno, TipoAlquiler tipo, int meses, double porcentaje,
                                                LocalDateTime entrada) throws ValidacionException {
        if (espacio == null) {
            throw new ValidacionException("Elige el espacio donde se estacionará el vehículo.");
        }
        Object[] r = ejecutarSp("sp_checkin", placa, modelo.getId(), clienteId(cliente), espacio.getId(),
                turnoId(turno), tipo.name(), (short) meses, dinero(porcentaje), Nulo.TEXTO, entrada,
                SALIDA_ENTERO, SALIDA_TEXTO);
        String codigo = ((String) r[11]).trim();
        idTicket.put(codigo, (Integer) r[10]);
        return codigo;
    }

    /**
     * Cobro con sp_cobrar: la base vuelve a calcular el monto (fn_calcular_monto) y rechaza el cobro si
     * no coincide con el de Java. Devuelve el código interno de cobro NV01-NNNNNN.
     */
    public synchronized String registrarCobro(Pago pago, LocalDateTime salida, double recibido)
            throws ValidacionException {
        Object[] r = ejecutarSp("sp_cobrar", ticketId(pago.getTicket()), turnoId(pago.getTurno()),
                metodoId(pago.getMetodoPago()),
                pago.getMetodoPago() == MetodoPago.EFECTIVO ? dinero(recibido) : Nulo.DINERO,
                dinero(pago.getMontoTotal()), salida, SALIDA_ENTERO, SALIDA_TEXTO, SALIDA_DINERO, SALIDA_DINERO);
        return ((String) r[7]).trim();
    }

    /** Anulación con sp_anular_ticket (solo administrador): queda quién y por qué. */
    public synchronized void anularTicket(Alquiler a, Usuario admin, String motivo) throws ValidacionException {
        ejecutarSp("sp_anular_ticket", ticketId(a), usuarioId(admin), motivo, Nulo.FECHA);
    }

    /** Corrige el método de pago; el trigger TR_PAGO_auditoria_metodo guarda el cambio con quién y por qué. */
    public synchronized void cambiarMetodoPago(Pago p, MetodoPago nuevo, Usuario quien) throws ValidacionException {
        int pagoId;
        try (PreparedStatement ps = con.prepareStatement("SELECT pago_id FROM dbo.PAGO WHERE ticket_id = ?")) {
            ps.setInt(1, ticketId(p.getTicket()));
            try (ResultSet rs = ps.executeQuery()) {
                if (!rs.next()) {
                    throw new ValidacionException("El pago no existe en la base.");
                }
                pagoId = rs.getInt(1);
            }
        } catch (SQLException e) {
            throw error(e);
        }
        ejecutarSp("sp_pago_cambiar_metodo", pagoId, metodoId(nuevo), usuarioId(quien), "Corrección del método de pago");
    }

    // ───────────────────────────── AYUDANTES ─────────────────────────────

    /** Llama a un procedimiento fuera de una transacción de Java. */
    private Object[] ejecutarSp(String sp, Object... parametros) throws ValidacionException {
        try {
            return llamar(sp, parametros);
        } catch (SQLException e) {
            throw error(e);
        }
    }

    /**
     * {call dbo.sp(?, ?, ...)}: los parámetros {@link Salida} se registran como OUTPUT.
     * Devuelve un arreglo con los valores de salida en la misma posición (los de entrada quedan en null).
     */
    private Object[] llamar(String sp, Object... parametros) throws SQLException {
        StringBuilder sql = new StringBuilder("{call dbo.").append(sp).append("(");
        for (int i = 0; i < parametros.length; i++) {
            sql.append(i == 0 ? "?" : ", ?");
        }
        sql.append(")}");
        try (CallableStatement cs = con.prepareCall(sql.toString())) {
            for (int i = 0; i < parametros.length; i++) {
                Object p = parametros[i];
                if (p instanceof Salida) {
                    if (((Salida) p).tipo == Types.DECIMAL) {
                        cs.registerOutParameter(i + 1, Types.DECIMAL, 2);
                    } else {
                        cs.registerOutParameter(i + 1, ((Salida) p).tipo);
                    }
                } else {
                    poner(cs, i + 1, p);
                }
            }
            cs.execute();
            Object[] salida = new Object[parametros.length];
            for (int i = 0; i < parametros.length; i++) {
                if (parametros[i] instanceof Salida) {
                    salida[i] = cs.getObject(i + 1);
                }
            }
            return salida;
        }
    }

    private void enTransaccion(Trabajo trabajo) throws ValidacionException {
        try {
            con.setAutoCommit(false);
            try {
                trabajo.hacer();
                con.commit();
            } catch (SQLException | ValidacionException | RuntimeException e) {
                con.rollback();
                throw e;
            } finally {
                con.setAutoCommit(true);
            }
        } catch (SQLException e) {
            throw error(e);
        }
    }

    private static void poner(PreparedStatement ps, int i, Object p) throws SQLException {
        if (p instanceof Nulo) {
            ps.setNull(i, ((Nulo) p).tipo);
        } else if (p == null) {
            ps.setNull(i, Types.VARCHAR);
        } else if (p instanceof LocalDateTime) {
            ps.setTimestamp(i, Timestamp.valueOf((LocalDateTime) p));
        } else {
            ps.setObject(i, p);
        }
    }

    private int turnoId(TurnoCaja turno) throws ValidacionException {
        Integer id = idTurno.get(turno.getId());
        if (id == null) {
            throw new ValidacionException("No se pudo guardar en la base: el turno no está registrado en SQL Server.");
        }
        return id;
    }

    private int usuarioId(Usuario u) throws ValidacionException {
        Integer id = idUsuario.get(u.getDni());
        if (id == null) {
            throw new ValidacionException("No se pudo guardar en la base: el usuario " + u.getDni() + " no está en SQL Server.");
        }
        return id;
    }

    private int clienteId(Cliente c) throws ValidacionException {
        Integer id = idCliente.get(c.getDni());
        if (id == null) {
            throw new ValidacionException("No se pudo guardar en la base: el cliente " + c.getDni() + " no está en SQL Server.");
        }
        return id;
    }

    private int ticketId(Alquiler a) throws ValidacionException {
        Integer id = idTicket.get(a.getCodigoBarras());
        if (id == null) {
            throw new ValidacionException("No se pudo guardar en la base: el ticket " + a.getCodigoBarras()
                    + " no está en SQL Server.");
        }
        return id;
    }

    private Integer metodoId(MetodoPago m) throws ValidacionException {
        Integer id = idMetodo.get(m);
        if (id == null) {
            throw new ValidacionException("No se pudo guardar en la base: falta el método de pago " + m.name() + ".");
        }
        return id;
    }

    /** Texto vacío → NULL en la base. */
    private static Object texto(String t) {
        return t == null || t.trim().isEmpty() ? Nulo.TEXTO : t.trim();
    }

    private static BigDecimal dinero(double monto) {
        return BigDecimal.valueOf(monto).setScale(2, RoundingMode.HALF_UP);
    }

    private static LocalDateTime fecha(ResultSet rs, int columna) throws SQLException {
        Timestamp t = rs.getTimestamp(columna);
        return t == null ? null : t.toLocalDateTime();
    }

    /**
     * Los procedimientos lanzan sus reglas con THROW 50000-50999: ese mensaje ya está en español y se
     * muestra tal cual. Error 229 = permiso denegado. Cualquier otro error se muestra con su detalle.
     */
    private static ValidacionException error(SQLException e) {
        int n = e.getErrorCode();
        if (n >= 50000 && n <= 50999) {
            return new ValidacionException(e.getMessage());
        }
        if (n == 229) {
            return new ValidacionException("SQL Server negó el permiso para esta operación: " + e.getMessage());
        }
        return new ValidacionException("No se pudo guardar en la base: " + e.getMessage());
    }
}
