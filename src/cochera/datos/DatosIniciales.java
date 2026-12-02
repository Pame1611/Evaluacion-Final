package cochera.datos;

import cochera.excepcion.ValidacionException;
import cochera.modelo.Administrador;
import cochera.modelo.Alquiler;
import cochera.modelo.Cliente;
import cochera.modelo.Distrito;
import cochera.modelo.Empleado;
import cochera.modelo.Espacio;
import cochera.modelo.Zona;
import cochera.modelo.Marca;
import cochera.modelo.MetodoPago;
import cochera.modelo.Modelo;
import cochera.modelo.Pago;
import cochera.modelo.Tarifa;
import cochera.modelo.TipoAlquiler;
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
        LocalDateTime ahora = reloj.ahora();
        try {
            cargarTarifario(bd);
            cargarMarcasYModelos(bd);
            cargarUbigeoYEspacios(bd);
            bd.insertarUsuario(new Administrador(DNI_ADMIN, CLAVE_DEMO_ADMIN, "Administrador General", ahora));
            bd.insertarUsuario(new Empleado(DNI_CAJERO1, CLAVE_DEMO_CAJERO, "Carlos Ramírez", ahora));
            bd.insertarUsuario(new Empleado(DNI_CAJERO2, CLAVE_DEMO_CAJERO, "Maria Torres", ahora));
        } catch (ValidacionException e) {
            throw new IllegalStateException(e);
        }
    }

    /**
     * Tarifario: costo por bloque de 12 h, sobrecargo por hora extra y tarifa mensual de cada tipo
     * de vehículo (el alquiler por mes tiene 10% de descuento sobre la tarifa mensual).
     */
    private static void cargarTarifario(BaseDatos bd) throws ValidacionException {
        Object[][] filas = {
            {"Bicicleta", 3.00, 1.00, 40.00},
            {"Triciclo", 4.00, 1.00, 60.00},
            {"Moto Lineal", 4.00, 1.00, 60.00},
            {"Carretilla", 5.00, 1.00, 60.00},
            {"Mototaxi", 5.00, 1.00, 80.00},
            {"Auto", 6.00, 1.00, 200.00},
            {"Furgo Pequeño", 8.00, 1.00, 250.00},
            {"Camioneta Cerrada y Abierta", 8.00, 1.50, 300.00},
            {"Minivan Pequeña", 9.00, 1.50, 300.00},
            {"Furgon Grande", 10.00, 1.50, 350.00},
            {"Minivan Grande", 10.00, 1.50, 350.00},
            {"Camion 1 Eje", 12.00, 1.50, 400.00},
            {"Micro", 12.00, 1.50, 400.00},
            {"Maquinaria Pequeña", 12.00, 1.50, 400.00},
            {"Omnibus", 13.00, 1.50, 450.00},
            {"Mini Bus", 13.00, 1.50, 450.00},
            {"Camion 2 Ejes", 15.00, 1.50, 500.00},
            {"Maquinaria Grande", 15.00, 1.50, 500.00},
            {"Volquete", 15.00, 1.50, 500.00},
            {"Omnibus 2 Pisos", 20.00, 1.50, 650.00},
            {"Trailer Sin Carreta", 20.00, 1.50, 650.00},
            {"Trailer Con Carreta", 30.00, 1.50, 800.00},
        };
        for (int i = 0; i < filas.length; i++) {
            bd.insertarTarifa(new Tarifa(i + 1, (String) filas[i][0], (Double) filas[i][1], (Double) filas[i][2],
                    (Double) filas[i][3]));
        }
    }

    /**
     * Distritos de Trujillo (ubigeo INEI), la sede y zonas/espacios de ejemplo para el modo en memoria
     * (con SQL Server se leen de la base). Hay espacios de sobra para las pruebas de concurrencia.
     */
    private static void cargarUbigeoYEspacios(BaseDatos bd) {
        String[][] distritos = {
            {"130101", "Trujillo"}, {"130102", "El Porvenir"}, {"130103", "Florencia de Mora"},
            {"130104", "Huanchaco"}, {"130105", "La Esperanza"}, {"130106", "Laredo"}, {"130107", "Moche"},
            {"130108", "Poroto"}, {"130109", "Salaverry"}, {"130110", "Simbal"}, {"130111", "Víctor Larco Herrera"},
        };
        for (String[] d : distritos) {
            bd.insertarDistrito(new Distrito(d[0], d[1], "Trujillo", "La Libertad"));
        }
        Zona a = new Zona(1, bd.getNombreSede(), "A", "Autos y camionetas (techada)", true);
        Zona b = new Zona(2, bd.getNombreSede(), "B", "Motos, mototaxis y bicicletas", true);
        Zona c = new Zona(3, bd.getNombreSede(), "C", "Vehículos pesados (patio)", true);
        bd.insertarZona(a);
        bd.insertarZona(b);
        bd.insertarZona(c);
        // {zona, id del tipo de vehículo, cantidad de espacios}
        Object[][] plan = {
            {a, 6, 20}, {a, 8, 6}, {a, 7, 2}, {a, 9, 2}, {a, 11, 2},
            {b, 1, 45}, {b, 3, 15}, {b, 5, 6}, {b, 2, 2}, {b, 4, 2},
            {c, 10, 2}, {c, 12, 1}, {c, 13, 1}, {c, 14, 1}, {c, 15, 2}, {c, 16, 1}, {c, 17, 2},
            {c, 18, 1}, {c, 19, 1}, {c, 20, 1}, {c, 21, 1}, {c, 22, 1},
        };
        int[] siguiente = new int[4];
        for (Object[] p : plan) {
            Zona z = (Zona) p[0];
            for (int i = 0; i < (Integer) p[2]; i++) {
                bd.insertarEspacio(new Espacio(bd.siguienteIdEspacio(), z, ++siguiente[z.getId()],
                        bd.buscarTarifa((Integer) p[1]), true));
            }
        }
    }

    /**
     * Marcas y modelos iniciales. Cada modelo tiene su tipo de vehículo (id del tarifario);
     * la marca "Desconocido" tiene un modelo "Genérico" por cada tipo.
     */
    private static void cargarMarcasYModelos(BaseDatos bd) throws ValidacionException {
        Marca desconocida = new Marca(bd.siguienteIdMarca(), Marca.DESCONOCIDO);
        bd.insertarMarca(desconocida);
        for (Tarifa t : bd.listarTarifas()) {
            bd.insertarModelo(new Modelo(bd.siguienteIdModelo(), Modelo.nombreGenerico(t), desconocida, t));
        }
        Object[][] catalogo = {
            {"Toyota", "Yaris", 6, "Corolla", 6, "Hilux", 8, "Hiace", 11},
            {"Nissan", "Sentra", 6, "Versa", 6, "Frontier", 8},
            {"Hyundai", "Accent", 6, "Tucson", 8, "H-1", 9},
            {"Kia", "Rio", 6, "Picanto", 6, "Sportage", 8},
            {"Chevrolet", "Sail", 6, "N300", 7},
            {"Honda", "CB190R", 3, "Wave 110", 3},
            {"Bajaj", "Torito", 5, "Pulsar NS200", 3},
            {"Mercedes-Benz", "Sprinter", 10, "Actros", 17},
            {"Volvo", "B12M", 15, "FH", 22},
        };
        for (Object[] fila : catalogo) {
            Marca marca = new Marca(bd.siguienteIdMarca(), (String) fila[0]);
            bd.insertarMarca(marca);
            for (int i = 1; i < fila.length; i += 2) {
                bd.insertarModelo(new Modelo(bd.siguienteIdModelo(), (String) fila[i], marca,
                        bd.buscarTarifa((Integer) fila[i + 1])));
            }
        }
    }

    /** Busca un modelo inicial por marca y nombre (para los datos de demostración). */
    private static Modelo modelo(BaseDatos bd, String marca, String nombre) {
        for (Modelo m : bd.modelosDeMarca(bd.buscarMarcaPorNombre(marca))) {
            if (m.getNombre().equals(nombre)) {
                return m;
            }
        }
        throw new IllegalStateException("Modelo inicial no encontrado: " + marca + " " + nombre);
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

            // {placa, id tarifa, minutos de estadía, hora de salida (desde la apertura), método, cliente, modelo}
            Object[][] historicos = {
                {"T7Y274", 6, 190, 4, MetodoPago.EFECTIVO, juan, modelo(bd, "Kia", "Rio")},           // Auto, 3h10 -> base
                {"AJH908", 17, 790, 6, MetodoPago.YAPE, luis, modelo(bd, "Mercedes-Benz", "Actros")}, // Camion 2 ejes, 13h10 -> base + 2 h extra
                {"Z1I490", 3, 130, 8, MetodoPago.EFECTIVO, rosa, modelo(bd, "Bajaj", "Pulsar NS200")}, // Moto lineal, 2h10 -> base
                {"T8R822", 8, 550, 10, MetodoPago.PLIN, juan, modelo(bd, "Nissan", "Frontier")},      // Camioneta, 9h10 -> base
            };
            double efectivo = 0;
            for (Object[] h : historicos) {
                LocalDateTime salida = apertura.plusHours((Integer) h[3]);
                LocalDateTime entrada = salida.minusMinutes((Integer) h[2]);
                Tarifa tarifa = bd.buscarTarifa((Integer) h[1]);
                Alquiler t = new Alquiler((String) h[0], tarifa, entrada,
                        bd.generarCorrelativoTicket(entrada.getYear()), (Cliente) h[5], maria, (Modelo) h[6]);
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
                {"ABC123", 6, 120, ana, modelo(bd, "Toyota", "Yaris")},     // Auto, 2 h             -> tarifa base, OK
                {"XYZ789", 8, 710, rosa, modelo(bd, "Toyota", "Hilux")},    // Camioneta, 11 h 50 m  -> tarifa base, POR VENCER
                {"BUS321", 15, 740, luis, modelo(bd, "Volvo", "B12M")},     // Omnibus, 12 h 20 m    -> gracia de 30 min, +12H
                {"MTR456", 3, 785, juan, modelo(bd, "Honda", "CB190R")},    // Moto lineal, 13 h 05 m -> base + horas extra, +12H
            };
            for (Object[] d : dentro) {
                LocalDateTime entrada = ahora.minusMinutes((Integer) d[2]);
                Tarifa tipo = bd.buscarTarifa((Integer) d[1]);
                Alquiler t = new Alquiler((String) d[0], tipo, entrada,
                        bd.generarCorrelativoTicket(entrada.getYear()), (Cliente) d[3], carlos, (Modelo) d[4],
                        bd.primerEspacioLibre(tipo));
                bd.insertarTicket(t);
            }

            // ── Alquiler mensual: Pedro guarda 2 autos por mes (S/ 200.00 - 10% = S/ 180.00 cada uno) ──
            LocalDateTime inicioMes = ahora.minusDays(3).withHour(8).withMinute(30).withSecond(0).withNano(0);
            bd.registrarTicket("AMX111", bd.buscarTarifa(6), inicioMes, pedro, carlos,
                    modelo(bd, "Toyota", "Corolla"), TipoAlquiler.MENSUAL);
            bd.registrarTicket("AMX222", bd.buscarTarifa(6), inicioMes.plusMinutes(5), pedro, carlos,
                    modelo(bd, "Kia", "Picanto"), TipoAlquiler.MENSUAL);
        } catch (ValidacionException e) {
            throw new IllegalStateException(e);
        }
    }
}
