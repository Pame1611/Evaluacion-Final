package cochera.datos;

import cochera.excepcion.ValidacionException;
import cochera.modelo.Administrador;
import cochera.modelo.Alquiler;
import cochera.modelo.AlquilerMensual;
import cochera.modelo.Cliente;
import cochera.modelo.Empleado;
import cochera.modelo.EstadoTicket;
import cochera.modelo.Marca;
import cochera.modelo.MetodoPago;
import cochera.modelo.Modelo;
import cochera.modelo.Pago;
import cochera.modelo.Rol;
import cochera.modelo.Tarifa;
import cochera.modelo.TipoAlquiler;
import cochera.modelo.TurnoCaja;
import cochera.modelo.Usuario;
import cochera.modelo.Venta;
import cochera.util.Dinero;
import java.math.BigDecimal;
import java.math.RoundingMode;
import java.sql.Connection;
import java.sql.PreparedStatement;
import java.sql.ResultSet;
import java.sql.SQLException;
import java.sql.Statement;
import java.sql.Timestamp;
import java.sql.Types;
import java.time.LocalDateTime;
import java.util.EnumMap;
import java.util.HashMap;
import java.util.Map;

/**
 * Capa JDBC: lee y escribe en SQL Server (base CocheraLosAngeles, script sql/01_crear_base.sql).
 *
 * BaseDatos sigue siendo la "memoria" de la app; esta clase solo:
 *  1) al arrancar, carga todas las tablas en BaseDatos (cargarEn), y
 *  2) cada vez que la app guarda o cambia algo, lo escribe primero en SQL Server.
 * Si SQL Server rechaza algo, se lanza ValidacionException y BaseDatos no cambia la memoria.
 *
 * Todas las consultas usan PreparedStatement (parámetros ?), nunca texto armado con datos del usuario.
 * Los ids de la app (UUID) no existen en SQL: se busca por las llaves naturales (DNI, código del
 * ticket). Solo los turnos necesitan un mapa (id de Java -> turno_id de SQL).
 */
public class PersistenciaSQL {

    private final Connection con;
    private final Map<MetodoPago, Integer> idMetodo = new EnumMap<>(MetodoPago.class);
    private final Map<String, Integer> idTurno = new HashMap<>();

    private interface Trabajo {
        void hacer() throws SQLException, ValidacionException;
    }

    public PersistenciaSQL(Connection con) throws SQLException {
        this.con = con;
        prepararCatalogos();
    }

    // ───────────────────────────── CATÁLOGOS (ROL y METODO_PAGO) ─────────────────────────────

    /** Crea los roles y métodos de pago si la base está vacía (por si no se corrió 02_datos_de_prueba.sql). */
    private void prepararCatalogos() throws SQLException {
        String rol = "IF NOT EXISTS (SELECT 1 FROM dbo.ROL WHERE nombre = ?) "
                + "INSERT INTO dbo.ROL (nombre, descripcion) VALUES (?, ?)";
        try (PreparedStatement ps = con.prepareStatement(rol)) {
            for (Rol r : Rol.values()) {
                ps.setString(1, r.name());
                ps.setString(2, r.name());
                ps.setString(3, r == Rol.ADMIN ? "Administrador" : "Cajero");
                ps.executeUpdate();
            }
        }
        String metodo = "IF NOT EXISTS (SELECT 1 FROM dbo.METODO_PAGO WHERE nombre = ?) "
                + "INSERT INTO dbo.METODO_PAGO (nombre, es_efectivo) VALUES (?, ?)";
        try (PreparedStatement ps = con.prepareStatement(metodo)) {
            for (MetodoPago m : MetodoPago.values()) {
                ps.setString(1, m.name());
                ps.setString(2, m.name());
                ps.setBoolean(3, m == MetodoPago.EFECTIVO);
                ps.executeUpdate();
            }
        }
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
    }

    // ───────────────────────────── CARGA INICIAL ─────────────────────────────

    /** Pasa todo lo que hay en SQL Server a la memoria de la app (se llama una vez, al arrancar). */
    public void cargarEn(BaseDatos bd) throws SQLException, ValidacionException {
        try (Statement st = con.createStatement()) {
            try (ResultSet rs = st.executeQuery("SELECT u.dni, u.password_hash, u.nombre_completo, u.fecha_creacion, r.nombre "
                    + "FROM dbo.USUARIO u JOIN dbo.ROL r ON r.rol_id = u.rol_id ORDER BY u.usuario_id")) {
                while (rs.next()) {
                    String dni = rs.getString(1).trim();
                    String hash = rs.getString(2).trim();
                    String nombre = rs.getString(3);
                    LocalDateTime creado = fecha(rs, 4);
                    bd.insertarUsuario(Rol.ADMIN.name().equals(rs.getString(5).trim())
                            ? Administrador.desdeBase(dni, hash, nombre, creado)
                            : Empleado.desdeBase(dni, hash, nombre, creado));
                }
            }
            try (ResultSet rs = st.executeQuery("SELECT tarifa_id, tipo_vehiculo, costo_base_12h, sobrecargo_hora, "
                    + "tarifa_mensual FROM dbo.TARIFA ORDER BY tarifa_id")) {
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
            try (ResultSet rs = st.executeQuery("SELECT modelo_id, nombre, marca_id, tarifa_id FROM dbo.MODELO "
                    + "ORDER BY modelo_id")) {
                while (rs.next()) {
                    int tarifaId = rs.getInt(4);
                    Tarifa tarifa = rs.wasNull() ? null : bd.buscarTarifa(tarifaId);
                    bd.insertarModelo(new Modelo(rs.getInt(1), rs.getString(2), bd.buscarMarca(rs.getInt(3)), tarifa));
                }
            }
            try (ResultSet rs = st.executeQuery("SELECT numero_documento, nombre_completo, telefono, fecha_registro "
                    + "FROM dbo.CLIENTE ORDER BY cliente_id")) {
                while (rs.next()) {
                    String telefono = rs.getString(3);
                    bd.insertarCliente(new Cliente(rs.getString(1).trim(), rs.getString(2),
                            telefono == null ? "" : telefono, fecha(rs, 4)));
                }
            }

            Map<Integer, TurnoCaja> turnos = new HashMap<>();
            try (ResultSet rs = st.executeQuery("SELECT t.turno_id, u.dni, t.fecha_apertura, t.fecha_cierre, "
                    + "t.efectivo_sistema, t.efectivo_declarado, t.estado "
                    + "FROM dbo.TURNO_CAJA t JOIN dbo.USUARIO u ON u.usuario_id = t.usuario_id ORDER BY t.turno_id")) {
                while (rs.next()) {
                    Usuario u = bd.buscarUsuarioPorDni(rs.getString(2).trim());
                    if (!(u instanceof Empleado)) {
                        System.out.println("[Base de datos] Se omite el turno " + rs.getInt(1)
                                + ": su usuario no es un empleado.");
                        continue;
                    }
                    TurnoCaja turno = new TurnoCaja((Empleado) u, fecha(rs, 3));
                    if ("CERRADO".equals(rs.getString(7).trim())) {
                        LocalDateTime cierre = fecha(rs, 4);
                        double sistema = rs.getDouble(5);
                        double declarado = rs.getDouble(6);
                        turno.cerrar(cierre == null ? turno.getFechaApertura() : cierre, declarado, sistema);
                    }
                    bd.insertarTurno(turno);
                    turnos.put(rs.getInt(1), turno);
                    idTurno.put(turno.getId(), rs.getInt(1));
                }
            }

            Map<Integer, Alquiler> tickets = new HashMap<>();
            try (ResultSet rs = st.executeQuery("SELECT tk.ticket_id, tk.codigo_ticket, tk.placa, tk.tarifa_id, "
                    + "tk.turno_entrada_id, c.numero_documento, tk.modelo_id, tk.tipo_alquiler, tk.fecha_entrada, "
                    + "tk.fecha_salida, tk.fecha_inicio, tk.estado "
                    + "FROM dbo.TICKET tk JOIN dbo.CLIENTE c ON c.cliente_id = tk.cliente_id ORDER BY tk.ticket_id")) {
                while (rs.next()) {
                    String codigo = rs.getString(2).trim();
                    TurnoCaja turno = turnos.get(rs.getInt(5));
                    if (turno == null) {
                        System.out.println("[Base de datos] Se omite el ticket " + codigo + ": su turno no se cargó.");
                        continue;
                    }
                    String placa = rs.getString(3).trim();
                    Tarifa tarifa = bd.buscarTarifa(rs.getInt(4));
                    Cliente cliente = bd.buscarCliente(rs.getString(6).trim());
                    int modeloId = rs.getInt(7);
                    Modelo modelo = rs.wasNull() ? null : bd.buscarModelo(modeloId);
                    LocalDateTime entrada = fecha(rs, 9);
                    LocalDateTime salida = fecha(rs, 10);
                    LocalDateTime inicio = fecha(rs, 11);
                    Alquiler a = TipoAlquiler.MENSUAL.name().equals(rs.getString(8).trim())
                            ? new AlquilerMensual(placa, tarifa, inicio == null ? entrada : inicio, codigo, cliente,
                                    turno.getEmpleado(), modelo)
                            : new Alquiler(placa, tarifa, entrada, codigo, cliente, turno.getEmpleado(), modelo);
                    String estado = rs.getString(12).trim();
                    if (!EstadoTicket.EN_CURSO.name().equals(estado)) {
                        if (salida != null || EstadoTicket.PAGADO.name().equals(estado)) {
                            a.registrarSalida(salida == null ? a.getHoraEntrada() : salida);
                        }
                        if (EstadoTicket.ANULADO.name().equals(estado)) {
                            a.anular();
                        }
                    }
                    bd.insertarTicket(a);
                    tickets.put(rs.getInt(1), a);
                }
            }

            Map<Integer, Pago> pagos = new HashMap<>();
            try (ResultSet rs = st.executeQuery("SELECT p.pago_id, p.ticket_id, p.turno_id, m.nombre, p.monto_total, "
                    + "p.fecha_pago FROM dbo.PAGO p JOIN dbo.METODO_PAGO m ON m.metodo_pago_id = p.metodo_pago_id "
                    + "ORDER BY p.pago_id")) {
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
                    bd.insertarPago(pago);
                    pagos.put(rs.getInt(1), pago);
                }
            }
            try (ResultSet rs = st.executeQuery("SELECT v.ticket_id, v.pago_id, c.numero_documento "
                    + "FROM dbo.VENTA v JOIN dbo.CLIENTE c ON c.cliente_id = v.cliente_id ORDER BY v.venta_id")) {
                while (rs.next()) {
                    Alquiler ticket = tickets.get(rs.getInt(1));
                    Pago pago = pagos.get(rs.getInt(2));
                    Cliente cliente = bd.buscarCliente(rs.getString(3).trim());
                    if (ticket != null && pago != null && cliente != null) {
                        bd.insertarVenta(new Venta(cliente, ticket, pago));
                    }
                }
            }
        }
    }

    // ───────────────────────────── USUARIOS ─────────────────────────────

    public synchronized void guardarUsuario(Usuario u) throws ValidacionException {
        ejecutar("INSERT INTO dbo.USUARIO (rol_id, dni, password_hash, nombre_completo, activo, fecha_creacion) "
                + "VALUES ((SELECT rol_id FROM dbo.ROL WHERE nombre = ?), ?, ?, ?, 1, ?)",
                u.getRol().name(), u.getDni(), u.getPasswordHash(), u.getNombreCompleto(), u.getCreadoEn());
    }

    // ───────────────────────────── TARIFAS, MARCAS Y MODELOS ─────────────────────────────

    public synchronized void guardarTarifa(Tarifa t) throws ValidacionException {
        conIdentidad("TARIFA", "INSERT INTO dbo.TARIFA (tarifa_id, tipo_vehiculo, costo_base_12h, sobrecargo_hora, "
                + "tarifa_mensual, activo) VALUES (?, ?, ?, ?, ?, 1)",
                t.getId(), t.getTipoVehiculo(), dinero(t.getCostoBase()), dinero(t.getSobrecargoHora()),
                dinero(t.getTarifaMensual()));
    }

    /** Cambia los precios y deja quién lo hizo para el trigger TR_TARIFA_auditoria. */
    public synchronized void actualizarTarifa(Tarifa t, Usuario quien) throws ValidacionException {
        ejecutar("SET NOCOUNT ON; "
                + "DECLARE @u INT = (SELECT usuario_id FROM dbo.USUARIO WHERE dni = ?); "
                + "EXEC sp_set_session_context N'usuario_id', @u; "
                + "UPDATE dbo.TARIFA SET costo_base_12h = ?, sobrecargo_hora = ?, tarifa_mensual = ? WHERE tarifa_id = ?; "
                + "EXEC sp_set_session_context N'usuario_id', NULL;",
                quien.getDni(), dinero(t.getCostoBase()), dinero(t.getSobrecargoHora()),
                dinero(t.getTarifaMensual()), t.getId());
    }

    public synchronized void guardarMarca(Marca m) throws ValidacionException {
        conIdentidad("MARCA", "INSERT INTO dbo.MARCA (marca_id, nombre) VALUES (?, ?)", m.getId(), m.getNombre());
    }

    public synchronized void guardarModelo(Modelo m) throws ValidacionException {
        conIdentidad("MODELO", "INSERT INTO dbo.MODELO (modelo_id, marca_id, nombre, tarifa_id) VALUES (?, ?, ?, ?)",
                m.getId(), m.getMarca().getId(), m.getNombre(),
                m.getTipoVehiculo() == null ? Nulo.ENTERO : m.getTipoVehiculo().getId());
    }

    public synchronized void eliminarModelo(Modelo m) throws ValidacionException {
        ejecutar("DELETE FROM dbo.MODELO WHERE modelo_id = ?", m.getId());
    }

    /** Borra la marca y sus modelos juntos (si algo falla, no se borra nada). */
    public synchronized void eliminarMarca(final Marca m) throws ValidacionException {
        enTransaccion(new Trabajo() {
            @Override
            public void hacer() throws SQLException {
                actualizar("DELETE FROM dbo.MODELO WHERE marca_id = ?", m.getId());
                actualizar("DELETE FROM dbo.MARCA WHERE marca_id = ?", m.getId());
            }
        });
    }

    // ───────────────────────────── TURNOS DE CAJA ─────────────────────────────

    public synchronized void guardarTurno(TurnoCaja turno) throws ValidacionException {
        String sql = "INSERT INTO dbo.TURNO_CAJA (usuario_id, fecha_apertura, estado) "
                + "VALUES ((SELECT usuario_id FROM dbo.USUARIO WHERE dni = ?), ?, 'ABIERTO')";
        try (PreparedStatement ps = con.prepareStatement(sql, Statement.RETURN_GENERATED_KEYS)) {
            poner(ps, turno.getEmpleado().getDni(), turno.getFechaApertura());
            ps.executeUpdate();
            try (ResultSet rs = ps.getGeneratedKeys()) {
                if (!rs.next()) {
                    throw new ValidacionException("No se pudo guardar en la base: SQL Server no devolvió el id del turno.");
                }
                idTurno.put(turno.getId(), rs.getInt(1));
            }
        } catch (SQLException e) {
            throw error(e);
        }
    }

    public synchronized void cerrarTurno(TurnoCaja turno, LocalDateTime cierre, double declarado, double sistema)
            throws ValidacionException {
        int filas = ejecutar("UPDATE dbo.TURNO_CAJA SET fecha_cierre = ?, efectivo_sistema = ?, efectivo_declarado = ?, "
                + "diferencia = ?, estado = 'CERRADO' WHERE turno_id = ? AND estado = 'ABIERTO'",
                cierre, dinero(sistema), dinero(declarado), dinero(Dinero.redondear(declarado - sistema)),
                turnoId(turno));
        if (filas != 1) {
            throw new ValidacionException("No se pudo guardar en la base: el turno ya estaba cerrado.");
        }
    }

    // ───────────────────────────── CLIENTES ─────────────────────────────

    public synchronized void guardarCliente(Cliente c) throws ValidacionException {
        ejecutar("INSERT INTO dbo.CLIENTE (numero_documento, nombre_completo, telefono, fecha_registro) VALUES (?, ?, ?, ?)",
                c.getDni(), c.getNombreCompleto(), telefono(c), c.getCreadoEn());
    }

    public synchronized void actualizarCliente(Cliente c) throws ValidacionException {
        ejecutar("UPDATE dbo.CLIENTE SET nombre_completo = ?, telefono = ? WHERE numero_documento = ?",
                c.getNombreCompleto(), telefono(c), c.getDni());
    }

    public synchronized void eliminarCliente(Cliente c) throws ValidacionException {
        ejecutar("DELETE FROM dbo.CLIENTE WHERE numero_documento = ?", c.getDni());
    }

    // ───────────────────────────── TICKETS (ALQUILER) ─────────────────────────────

    /** Entrada: registra el vehículo (si es nuevo) y el ticket EN_CURSO, todo junto. */
    public synchronized void guardarTicket(final Alquiler a, TurnoCaja turno) throws ValidacionException {
        if (turno == null) {
            throw new ValidacionException("El empleado no tiene un turno abierto.");
        }
        final int turnoId = turnoId(turno);
        enTransaccion(new Trabajo() {
            @Override
            public void hacer() throws SQLException {
                actualizar("IF NOT EXISTS (SELECT 1 FROM dbo.VEHICULO WHERE placa = ?) "
                        + "INSERT INTO dbo.VEHICULO (placa, fecha_registro) VALUES (?, ?)",
                        a.getPlaca(), a.getPlaca(), a.getHoraEntrada());
                boolean mensual = a instanceof AlquilerMensual;
                actualizar("INSERT INTO dbo.TICKET (codigo_ticket, placa, tarifa_id, turno_entrada_id, cliente_id, "
                        + "modelo_id, tipo_alquiler, fecha_entrada, fecha_inicio, fecha_fin, descuento, estado) "
                        + "VALUES (?, ?, ?, ?, (SELECT cliente_id FROM dbo.CLIENTE WHERE numero_documento = ?), "
                        + "?, ?, ?, ?, ?, ?, 'EN_CURSO')",
                        a.getCodigoBarras(), a.getPlaca(), a.getTarifa().getId(), turnoId, a.getCliente().getDni(),
                        a.getModelo() == null ? Nulo.ENTERO : a.getModelo().getId(),
                        a.getTipoAlquiler().name(), a.getHoraEntrada(),
                        mensual ? ((AlquilerMensual) a).getFechaInicio() : Nulo.FECHA,
                        mensual ? ((AlquilerMensual) a).getFechaFin() : Nulo.FECHA,
                        dinero(Math.max(0, a.calcularDescuento(a.getHoraEntrada()))));
            }
        });
    }

    /**
     * Cobro: en una sola transacción marca el ticket como PAGADO, crea el PAGO (con su nota de
     * venta NV01-000001 correlativa) y la VENTA. Si una parte falla, no queda nada a medias.
     */
    public synchronized void registrarCobro(final Pago pago, final Venta venta, final LocalDateTime salida,
                                            double recibido) throws ValidacionException {
        final Alquiler ticket = pago.getTicket();
        final int turnoId = turnoId(pago.getTurno());
        final Integer metodoId = metodoId(pago.getMetodoPago());
        final BigDecimal total = dinero(pago.getMontoTotal());
        final BigDecimal descuento = dinero(Math.max(0, ticket.calcularDescuento(salida)));
        final BigDecimal subtotal = total.add(descuento);
        BigDecimal rec = pago.getMetodoPago() == MetodoPago.EFECTIVO ? dinero(recibido) : total;
        final BigDecimal montoRecibido = rec.compareTo(total) < 0 ? total : rec;
        final BigDecimal vuelto = montoRecibido.subtract(total);
        enTransaccion(new Trabajo() {
            @Override
            public void hacer() throws SQLException, ValidacionException {
                int filas = actualizar("UPDATE dbo.TICKET SET estado = 'PAGADO', fecha_salida = ?, descuento = ? "
                        + "WHERE codigo_ticket = ? AND estado = 'EN_CURSO'", salida, descuento, ticket.getCodigoBarras());
                if (filas != 1) {
                    throw new ValidacionException("No se pudo guardar en la base: el ticket "
                            + ticket.getCodigoBarras() + " ya no está EN_CURSO.");
                }
                actualizar("SET NOCOUNT ON; "
                        + "DECLARE @t INT = (SELECT ticket_id FROM dbo.TICKET WHERE codigo_ticket = ?); "
                        + "DECLARE @c INT = (SELECT cliente_id FROM dbo.CLIENTE WHERE numero_documento = ?); "
                        + "DECLARE @n INT = ISNULL((SELECT MAX(CAST(SUBSTRING(numero_comprobante, 6, 6) AS INT)) "
                        + "FROM dbo.PAGO WITH (UPDLOCK, HOLDLOCK)), 0) + 1; "
                        + "INSERT INTO dbo.PAGO (ticket_id, turno_id, metodo_pago_id, numero_comprobante, cliente_id, "
                        + "monto_total, monto_recibido, vuelto, fecha_pago) "
                        + "VALUES (@t, ?, ?, 'NV01-' + RIGHT('000000' + CAST(@n AS VARCHAR(6)), 6), @c, ?, ?, ?, ?); "
                        + "INSERT INTO dbo.VENTA (cliente_id, ticket_id, pago_id, fecha, subtotal, descuento, total) "
                        + "VALUES (@c, @t, SCOPE_IDENTITY(), ?, ?, ?, ?);",
                        ticket.getCodigoBarras(), venta.getCliente().getDni(),
                        turnoId, metodoId, total, montoRecibido, vuelto, pago.getCreadoEn(),
                        venta.getFecha(), subtotal, descuento, total);
            }
        });
    }

    /** Anulación: cambia el estado y deja el registro en ANULACION (quién y por qué). */
    public synchronized void anularTicket(final Alquiler a, final Usuario admin) throws ValidacionException {
        enTransaccion(new Trabajo() {
            @Override
            public void hacer() throws SQLException, ValidacionException {
                int filas = actualizar("UPDATE dbo.TICKET SET estado = 'ANULADO' "
                        + "WHERE codigo_ticket = ? AND estado <> 'ANULADO'", a.getCodigoBarras());
                if (filas != 1) {
                    throw new ValidacionException("No se pudo guardar en la base: el ticket ya estaba anulado.");
                }
                actualizar("INSERT INTO dbo.ANULACION (ticket_id, usuario_id, motivo) VALUES ("
                        + "(SELECT ticket_id FROM dbo.TICKET WHERE codigo_ticket = ?), "
                        + "(SELECT usuario_id FROM dbo.USUARIO WHERE dni = ?), ?)",
                        a.getCodigoBarras(), admin.getDni(), "Anulado por el administrador");
            }
        });
    }

    // ───────────────────────────── PAGOS ─────────────────────────────

    /** Corrige el método de pago; el trigger TR_PAGO_auditoria_metodo guarda el cambio con quién y por qué. */
    public synchronized void cambiarMetodoPago(Pago p, MetodoPago nuevo, Usuario quien) throws ValidacionException {
        ejecutar("SET NOCOUNT ON; "
                + "DECLARE @u INT = (SELECT usuario_id FROM dbo.USUARIO WHERE dni = ?); "
                + "EXEC sp_set_session_context N'usuario_id', @u; "
                + "EXEC sp_set_session_context N'motivo', N'Corrección del método de pago'; "
                + "UPDATE dbo.PAGO SET metodo_pago_id = ? "
                + "WHERE ticket_id = (SELECT ticket_id FROM dbo.TICKET WHERE codigo_ticket = ?); "
                + "EXEC sp_set_session_context N'usuario_id', NULL; "
                + "EXEC sp_set_session_context N'motivo', NULL;",
                quien.getDni(), metodoId(nuevo), p.getTicket().getCodigoBarras());
    }

    // ───────────────────────────── AYUDANTES ─────────────────────────────

    /** Valor nulo con su tipo SQL (setNull necesita saber el tipo). */
    private enum Nulo {
        ENTERO(Types.INTEGER), FECHA(Types.TIMESTAMP);

        final int tipo;

        Nulo(int tipo) {
            this.tipo = tipo;
        }
    }

    private int ejecutar(String sql, Object... parametros) throws ValidacionException {
        try {
            return actualizar(sql, parametros);
        } catch (SQLException e) {
            throw error(e);
        }
    }

    private int actualizar(String sql, Object... parametros) throws SQLException {
        try (PreparedStatement ps = con.prepareStatement(sql)) {
            poner(ps, parametros);
            return ps.executeUpdate();
        }
    }

    /** INSERT con el id que ya eligió la app (las tablas usan IDENTITY). */
    private void conIdentidad(String tabla, String insert, Object... parametros) throws ValidacionException {
        try {
            actualizar("SET NOCOUNT ON; SET IDENTITY_INSERT dbo." + tabla + " ON; " + insert
                    + "; SET IDENTITY_INSERT dbo." + tabla + " OFF;", parametros);
        } catch (SQLException e) {
            try (Statement st = con.createStatement()) {
                st.execute("SET IDENTITY_INSERT dbo." + tabla + " OFF");
            } catch (SQLException ignorada) {
                // ya estaba apagado
            }
            throw error(e);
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

    private static void poner(PreparedStatement ps, Object... parametros) throws SQLException {
        for (int i = 0; i < parametros.length; i++) {
            Object p = parametros[i];
            if (p instanceof Nulo) {
                ps.setNull(i + 1, ((Nulo) p).tipo);
            } else if (p == null) {
                ps.setNull(i + 1, Types.VARCHAR);
            } else if (p instanceof LocalDateTime) {
                ps.setTimestamp(i + 1, Timestamp.valueOf((LocalDateTime) p));
            } else {
                ps.setObject(i + 1, p);
            }
        }
    }

    private int turnoId(TurnoCaja turno) throws ValidacionException {
        Integer id = idTurno.get(turno.getId());
        if (id == null) {
            throw new ValidacionException("No se pudo guardar en la base: el turno no está registrado en SQL Server.");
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

    private static String telefono(Cliente c) {
        String t = c.getTelefono();
        return t == null || t.trim().isEmpty() ? null : t.trim();
    }

    private static BigDecimal dinero(double monto) {
        return BigDecimal.valueOf(monto).setScale(2, RoundingMode.HALF_UP);
    }

    private static LocalDateTime fecha(ResultSet rs, int columna) throws SQLException {
        Timestamp t = rs.getTimestamp(columna);
        return t == null ? null : t.toLocalDateTime();
    }

    private static ValidacionException error(SQLException e) {
        return new ValidacionException("No se pudo guardar en la base: " + e.getMessage());
    }
}
