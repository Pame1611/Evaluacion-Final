package cochera;

import cochera.datos.BaseDatos;
import cochera.datos.ConexionSQL;
import cochera.datos.DatosIniciales;
import cochera.datos.PersistenciaSQL;
import cochera.impresion.Impresora;
import cochera.impresion.ImpresoraArchivo;
import cochera.impresion.ImpresoraTermicaConsola;
import cochera.servicio.AdminServicio;
import cochera.servicio.AlquilerMensualServicio;
import cochera.servicio.AutenticacionServicio;
import cochera.servicio.CalculadoraTarifa;
import cochera.servicio.CheckinServicio;
import cochera.servicio.CheckoutServicio;
import cochera.servicio.ClienteServicio;
import cochera.servicio.EspacioServicio;
import cochera.servicio.CobrosServicio;
import cochera.servicio.ExportadorCSV;
import cochera.servicio.MonitoreoServicio;
import cochera.servicio.TurnoServicio;
import cochera.servicio.VehiculoServicio;
import cochera.servicio.VentaServicio;
import cochera.util.Reloj;
import java.io.File;
import java.sql.Connection;
import java.sql.SQLException;

/**
 * Crea y conecta TODOS los objetos del sistema (inyección de dependencias manual).
 * Cada servicio recibe en su constructor los objetos que necesita.
 */
public class ContextoAplicacion {

    private final Reloj reloj = new Reloj();
    private final BaseDatos baseDatos;
    private final CalculadoraTarifa calculadora = new CalculadoraTarifa();
    private final AutenticacionServicio auth;
    private final TurnoServicio turnos;
    private final ClienteServicio clientes;
    private final VentaServicio ventas;
    private final VehiculoServicio vehiculos;
    private final EspacioServicio espacios;
    private final AlquilerMensualServicio mensuales;
    private final CheckinServicio checkin;
    private final CheckoutServicio checkout;
    private final CobrosServicio cobros;
    private final MonitoreoServicio monitoreo;
    private final AdminServicio admin;
    private final ExportadorCSV exportador;
    private final Impresora impresoraPrincipal;
    private final Impresora impresoraArchivo = new ImpresoraArchivo(new File("impresiones"));
    private Impresora impresora;

    /** Versión de consola: imprime los tickets en la consola. */
    public ContextoAplicacion(boolean cargarDatosDemostracion) {
        this(cargarDatosDemostracion, new ImpresoraTermicaConsola());
    }

    /** Permite elegir la impresora principal (la versión gráfica usa una ventana). */
    public ContextoAplicacion(boolean cargarDatosDemostracion, Impresora impresoraPrincipal) {
        this.impresoraPrincipal = impresoraPrincipal;
        this.impresora = impresoraPrincipal;
        BaseDatos desdeSql = cargarDesdeSql();
        if (desdeSql != null) {
            baseDatos = desdeSql;                 // datos reales de SQL Server; cada cambio se guarda ahÃ­
        } else {
            baseDatos = new BaseDatos();          // sin base: datos de ejemplo en memoria, como antes
            DatosIniciales.cargar(baseDatos, reloj);
            if (cargarDatosDemostracion) {
                DatosIniciales.cargarDemostracion(baseDatos, reloj);
            }
        }
        auth = new AutenticacionServicio(baseDatos, reloj);
        turnos = new TurnoServicio(baseDatos, reloj, auth);
        clientes = new ClienteServicio(baseDatos, reloj, auth);
        ventas = new VentaServicio(baseDatos, auth);
        vehiculos = new VehiculoServicio(baseDatos, auth);
        espacios = new EspacioServicio(baseDatos, auth);
        checkin = new CheckinServicio(baseDatos, reloj, turnos, clientes, vehiculos);
        mensuales = new AlquilerMensualServicio(baseDatos, reloj, auth);
        checkout = new CheckoutServicio(baseDatos, reloj, auth, turnos, calculadora, ventas);
        cobros = new CobrosServicio(baseDatos, auth, turnos);
        monitoreo = new MonitoreoServicio(baseDatos, reloj, auth, turnos, calculadora);
        admin = new AdminServicio(baseDatos, reloj, auth);
        exportador = new ExportadorCSV(new File("reportes"));
    }

    /**
     * Si existe servidor.txt y SQL Server responde, carga todos los datos de la base
     * (CRUD por JDBC). Si algo falla, devuelve null y la app sigue en memoria.
     */
    private static BaseDatos cargarDesdeSql() {
        Connection con = ConexionSQL.conectar();
        if (con == null) {
            return null;
        }
        try {
            BaseDatos bd = new BaseDatos();
            PersistenciaSQL sql = new PersistenciaSQL(con);
            sql.cargarEn(bd);
            bd.setSql(sql);
            return bd;
        } catch (Exception e) {
            System.out.println("[Base de datos] No se pudieron cargar los datos: " + e.getMessage()
                    + " La app trabaja en memoria.");
            try {
                con.close();
            } catch (SQLException ignorada) {
                // ya no importa
            }
            return null;
        }
    }

    /** Alterna entre la impresora principal y la de archivos (polimorfismo vía la interfaz Impresora). */
    public Impresora alternarImpresora() {
        return usarImpresoraArchivo(impresora != impresoraArchivo);
    }

    /** Cambia a la impresora de archivos .txt (true) o a la principal (false), manteniendo la conexión. */
    public Impresora usarImpresoraArchivo(boolean archivo) {
        Impresora nueva = archivo ? impresoraArchivo : impresoraPrincipal;
        if (nueva == impresora) {
            return impresora;
        }
        boolean estabaConectada = impresora.estaConectada();
        impresora.desconectar();
        impresora = nueva;
        if (estabaConectada) {
            try {
                impresora.conectar();
            } catch (Exception e) {
                // queda desconectada; el usuario puede reconectar desde su menú
            }
        }
        return impresora;
    }

    public boolean usaImpresoraArchivo() {
        return impresora == impresoraArchivo;
    }

    public Reloj getReloj() {
        return reloj;
    }

    public BaseDatos getBaseDatos() {
        return baseDatos;
    }

    public CalculadoraTarifa getCalculadora() {
        return calculadora;
    }

    public AutenticacionServicio getAuth() {
        return auth;
    }

    public TurnoServicio getTurnos() {
        return turnos;
    }

    public ClienteServicio getClientes() {
        return clientes;
    }

    public VentaServicio getVentas() {
        return ventas;
    }

    public VehiculoServicio getVehiculos() {
        return vehiculos;
    }

    public EspacioServicio getEspacios() {
        return espacios;
    }

    /** true si la app está conectada a SQL Server (CocheraLosAngelesBD); false = modo en memoria. */
    public boolean conectadoASql() {
        return baseDatos.getSql() != null;
    }

    public AlquilerMensualServicio getMensuales() {
        return mensuales;
    }

    public CheckinServicio getCheckin() {
        return checkin;
    }

    public CheckoutServicio getCheckout() {
        return checkout;
    }

    public CobrosServicio getCobros() {
        return cobros;
    }

    public MonitoreoServicio getMonitoreo() {
        return monitoreo;
    }

    public AdminServicio getAdmin() {
        return admin;
    }

    public ExportadorCSV getExportador() {
        return exportador;
    }

    public Impresora getImpresora() {
        return impresora;
    }
}
