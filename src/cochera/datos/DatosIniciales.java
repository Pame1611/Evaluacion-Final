package cochera.datos;

import cochera.excepcion.ValidacionException;
import cochera.modelo.Administrador;
import cochera.modelo.Alquiler;
import cochera.modelo.Cliente;
import cochera.modelo.Empleado;
import cochera.modelo.MetodoPago;
import cochera.modelo.Pago;
import cochera.modelo.Tarifa;
import cochera.modelo.TurnoCaja;
import cochera.modelo.Venta;
import cochera.util.Reloj;
import java.time.LocalDateTime;

/**
 * Carga inicial de datos: tarifario por hora, usuarios de prueba (DNI + contraseña)
 * y, opcionalmente, clientes y movimientos de demostración.
 */
public final class DatosIniciales {

    public static final String DNI_ADMIN = "11111111";
    public static final String DNI_CAJERO1 = "22222222";
    public static final String DNI_CAJERO2 = "33333333";
    public static final String CLAVE_DEMO_ADMIN = "admin123";
    public static final String CLAVE_DEMO_CAJERO = "cajero123";

    private DatosIniciales() {
    }

    public static void cargar(BaseDatos bd, Reloj reloj) {
        cargarTarifario(bd);
        LocalDateTime ahora = reloj.ahora();
        try {
            bd.insertarUsuario(new Administrador(DNI_ADMIN, CLAVE_DEMO_ADMIN, "Administrador General", ahora));
            bd.insertarUsuario(new Empleado(DNI_CAJERO1, CLAVE_DEMO_CAJERO, "Carlos Ramírez", ahora));
            bd.insertarUsuario(new Empleado(DNI_CAJERO2, CLAVE_DEMO_CAJERO, "Maria Torres", ahora));
        } catch (ValidacionException e) {
            throw new IllegalStateException(e);
        }
    }

    /** Tarifario: costo por bloque de 12 h y sobrecargo por hora extra de cada tipo de vehículo. */
    private static void cargarTarifario(BaseDatos bd) {
        Object[][] filas = {
            {"Bicicleta", 3.00, 1.00},
            {"Triciclo", 4.00, 1.00},
            {"Moto Lineal", 4.00, 1.00},
            {"Carretilla", 5.00, 1.00},
            {"Mototaxi", 5.00, 1.00},
            {"Auto", 6.00, 1.00},
            {"Furgo Pequeño", 8.00, 1.00},
            {"Camioneta Cerrada y Abierta", 8.00, 1.50},
            {"Minivan Pequeña", 9.00, 1.50},
            {"Furgon Grande", 10.00, 1.50},
            {"Minivan Grande", 10.00, 1.50},
            {"Camion 1 Eje", 12.00, 1.50},
            {"Micro", 12.00, 1.50},
            {"Maquinaria Pequeña", 12.00, 1.50},
            {"Omnibus", 13.00, 1.50},
            {"Mini Bus", 13.00, 1.50},
            {"Camion 2 Ejes", 15.00, 1.50},
            {"Maquinaria Grande", 15.00, 1.50},
            {"Volquete", 15.00, 1.50},
            {"Omnibus 2 Pisos", 20.00, 1.50},
            {"Trailer Sin Carreta", 20.00, 1.50},
            {"Trailer Con Carreta", 30.00, 1.50},
        };
        for (int i = 0; i < filas.length; i++) {
            bd.insertarTarifa(new Tarifa(i + 1, (String) filas[i][0], (Double) filas[i][1], (Double) filas[i][2]));
        }
    }

    /**
     * Datos para la exposición: clientes, un turno cerrado de ayer con 4 ventas y
     * 4 vehículos dentro con tiempos que muestran los casos de la regla de 12 h.
     */
    public static void cargarDemostracion(BaseDatos bd, Reloj reloj) {
        LocalDateTime ahora = reloj.ahora();
        Empleado carlos = (Empleado) bd.buscarUsuarioPorDni(DNI_CAJERO1);
        Empleado maria = (Empleado) bd.buscarUsuarioPorDni(DNI_CAJERO2);
        try {
            Cliente juan = new Cliente("45678912", "Juan Pérez Rojas", "949123456", ahora.minusDays(3));
            Cliente rosa = new Cliente("47851236", "Rosa Díaz Vega", "", ahora.minusDays(3));
            Cliente luis = new Cliente("41236987", "Luis Gómez Paredes", "961457823", ahora.minusDays(2));
            Cliente ana = new Cliente("48521473", "Ana Castillo León", "", ahora.minusDays(1));
            Cliente pedro = new Cliente("46587912", "Pedro Salazar Ruiz", "987654321", ahora.minusDays(1));
            for (Cliente c : new Cliente[] {juan, rosa, luis, ana, pedro}) {
                bd.insertarCliente(c);
            }

            // ── Turno cerrado de ayer (María) con 4 cobros, cada uno con su venta ──
            LocalDateTime apertura = ahora.minusDays(1).withHour(7).withMinute(0).withSecond(0).withNano(0);
            TurnoCaja turnoAyer = new TurnoCaja(maria, apertura);
            bd.insertarTurno(turnoAyer);

            // {placa, id tarifa, minutos de estadía, hora de salida (desde la apertura), método, cliente}
            Object[][] historicos = {
                {"T7Y274", 6, 190, 4, MetodoPago.EFECTIVO, juan},   // Auto, 3h10         -> base
                {"AJH908", 17, 790, 6, MetodoPago.YAPE, luis},      // Camion 2 ejes, 13h10 -> base + 2 h extra
                {"Z1I490", 3, 130, 8, MetodoPago.EFECTIVO, rosa},   // Moto lineal, 2h10  -> base
                {"T8R822", 8, 550, 10, MetodoPago.PLIN, juan},      // Camioneta, 9h10    -> base
            };
            double efectivo = 0;
            for (Object[] h : historicos) {
                LocalDateTime salida = apertura.plusHours((Integer) h[3]);
                LocalDateTime entrada = salida.minusMinutes((Integer) h[2]);
                Tarifa tarifa = bd.buscarTarifa((Integer) h[1]);
                Alquiler t = new Alquiler((String) h[0], tarifa, entrada,
                        bd.generarCorrelativoTicket(entrada.getYear()), (Cliente) h[5], maria);
                bd.insertarTicket(t);
                double monto = t.calcularMonto(salida);
                t.registrarSalida(salida);
                Pago p = new Pago(t, turnoAyer, monto, (MetodoPago) h[4], salida);
                bd.insertarPago(p);
                bd.insertarVenta(new Venta(t.getCliente(), t, p));
                if (h[4] == MetodoPago.EFECTIVO) {
                    efectivo += monto;
                }
            }
            turnoAyer.cerrar(apertura.plusHours(12), efectivo - 1.0, efectivo); // faltó S/ 1.00

            // ── Vehículos que siguen dentro ──
            Object[][] dentro = {
                {"ABC123", 6, 120, ana},    // Auto, 2 h             -> tarifa base, OK
                {"XYZ789", 8, 710, rosa},   // Camioneta, 11 h 50 m  -> tarifa base, POR VENCER
                {"BUS321", 15, 740, luis},  // Omnibus, 12 h 20 m    -> gracia de 30 min, +12H
                {"MTR456", 3, 785, juan},   // Moto lineal, 13 h 05 m -> base + horas extra, +12H
            };
            for (Object[] d : dentro) {
                LocalDateTime entrada = ahora.minusMinutes((Integer) d[2]);
                Alquiler t = new Alquiler((String) d[0], bd.buscarTarifa((Integer) d[1]), entrada,
                        bd.generarCorrelativoTicket(entrada.getYear()), (Cliente) d[3], carlos);
                bd.insertarTicket(t);
            }
        } catch (ValidacionException e) {
            throw new IllegalStateException(e);
        }
    }
}
