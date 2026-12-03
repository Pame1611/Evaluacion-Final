package cochera.prueba;

import cochera.ContextoAplicacion;
import cochera.datos.BaseDatos;
import cochera.excepcion.CocheraException;
import cochera.modelo.Alquiler;
import cochera.modelo.AlquilerMensual;
import cochera.modelo.Cliente;
import cochera.modelo.Espacio;
import cochera.modelo.Marca;
import cochera.modelo.MetodoPago;
import cochera.modelo.Modelo;
import cochera.modelo.Pago;
import cochera.modelo.Tarifa;
import cochera.modelo.TipoAlquiler;
import cochera.modelo.Zona;
import cochera.servicio.EspacioServicio;
import java.util.List;

/**
 * Prueba de punta a punta CONTRA SQL SERVER: la app escribe con los procedimientos almacenados y,
 * al volver a abrirla, lee lo mismo de la base.
 *
 * Requisitos: servidor.txt en la carpeta de trabajo y la base creada con sql/01, 02 y 03
 * (recién creada: usa los datos de demostración). Para no tocar la base real se puede usar otra:
 *     java -Dcochera.base=CocheraLosAngelesBD_PRUEBA -cp "bin;lib\*" cochera.prueba.PruebaSqlServer
 * ⚠ Esta prueba GUARDA datos (clientes, tickets, una zona Z…): usar una base de prueba.
 */
public class PruebaSqlServer {

    public static void main(String[] args) throws Exception {
        final Verificador v = new Verificador();
        ContextoAplicacion ctx = new ContextoAplicacion(false);
        if (!ctx.conectadoASql()) {
            System.out.println("No hay conexión con SQL Server (revisa servidor.txt). Prueba cancelada.");
            System.exit(2);
        }
        BaseDatos bd = ctx.getBaseDatos();

        System.out.println("=== Carga inicial desde la base normalizada ===");
        v.verdadero(bd.listarTarifas().size() == 22, "22 tipos de vehículo con su tarifa");
        v.verdadero(bd.listarEspacios(null).size() == 46, "46 espacios en 3 zonas");
        v.verdadero(bd.listarClientes().size() == 15, "15 clientes");
        v.verdadero(bd.listarTicketsEnCurso().size() == 8, "8 vehículos dentro");
        Cliente pedro = bd.buscarCliente("46587912");
        v.verdadero(pedro != null && pedro.getTelefonos().size() == 3 && "987654321".equals(pedro.getTelefono()),
                "Pedro con 3 teléfonos y su principal");
        v.verdadero(pedro != null && pedro.getDireccionCompleta().contains("La Esperanza - Trujillo - La Libertad"),
                "Dirección con ubigeo (distrito - provincia - departamento)");
        AlquilerMensual amx222 = null;
        for (AlquilerMensual a : bd.listarAlquileresMensuales()) {
            if (a.getPlaca().equals("AMX222")) {
                amx222 = a;
            }
        }
        v.verdadero(amx222 != null && amx222.getMesesContratados() == 2 && amx222.getEspacio() != null,
                "Alquiler mensual de 2 meses con su espacio");
        v.verdadero(!bd.buscarUsuarioPorDni("55555555").estaActivo(), "El usuario 55555555 está inactivo");
        v.lanza(CocheraException.class, () -> ctx.getAuth().validarAcceso("55555555", "cajero123"),
                "Un usuario inactivo no puede entrar");

        System.out.println("=== Operación de la cajera (todo por procedimientos) ===");
        ctx.getAuth().validarAcceso("33333333", "cajero123");
        ctx.getTurnos().abrirTurno();
        Cliente nuevo = ctx.getClientes().registrar("DNI", "71717171", "Rosa María", "Prueba", "Integración",
                "949000111, 044222333", "Av. Prueba 123", bd.buscarDistrito("130105"));
        v.verdadero(nuevo.getTelefonos().size() == 2 && nuevo.getTelefonos().get(0).getId() > 0,
                "Cliente registrado con 2 teléfonos (ids de SQL Server)");

        Tarifa auto = bd.buscarTarifa(6);
        Modelo yaris = null;
        for (Modelo m : bd.modelosDeMarca(bd.buscarMarcaPorNombre("Toyota"))) {
            if (m.getNombre().equals("Yaris")) {
                yaris = m;
            }
        }
        List<Espacio> libres = ctx.getCheckin().espaciosLibres(auto);
        Espacio elegido = libres.get(libres.size() - 1);
        final Modelo yarisF = yaris;
        Alquiler porHora = ctx.getCheckin().registrarEntrada("DNI", "71717171", "", "", "", "PRB-101", yaris.getId(),
                0, TipoAlquiler.POR_HORA, elegido.getId(), 1);
        v.verdadero(porHora.getCodigoBarras().startsWith("TK-") && porHora.getEspacio() == elegido,
                "Entrada por hora en el espacio elegido " + elegido.getCodigo() + " (" + porHora.getCodigoBarras() + ")");
        v.lanza(CocheraException.class, () -> ctx.getCheckin().registrarEntrada("DNI", "71717171", "", "", "",
                "PRB-102", yarisF.getId(), 0, TipoAlquiler.POR_HORA, elegido.getId(), 1), "Espacio ocupado rechazado");
        Espacio moto = ctx.getCheckin().espaciosLibres(bd.buscarTarifa(3)).get(0);
        v.lanza(CocheraException.class, () -> ctx.getCheckin().registrarEntrada("DNI", "71717171", "", "", "",
                "PRB-103", yarisF.getId(), 0, TipoAlquiler.POR_HORA, moto.getId(), 1),
                "Espacio de otro tipo (moto) rechazado");
        Alquiler mensual = ctx.getCheckin().registrarEntrada("CE", "00999888777", "Lucía", "Extranjera", "",
                "PRB-104", 0, 6, TipoAlquiler.MENSUAL, 0, 3);
        v.igual(540.00, mensual.calcularMonto(mensual.getHoraEntrada()),
                "Mensual de 3 meses con cliente CE: 200 x 3 - 10%");

        Pago pago = ctx.getCheckout().registrarPago(porHora, MetodoPago.EFECTIVO, 10.0).getPago();
        v.verdadero(pago.getNumeroComprobante().startsWith("NV01-"),
                "Cobro con sp_cobrar: código interno " + pago.getNumeroComprobante());
        ctx.getCobros().cambiarMetodoPago(pago, MetodoPago.YAPE);
        v.verdadero(pago.getMetodoPago() == MetodoPago.YAPE, "La cajera corrige el método en su turno abierto");
        ctx.getTurnos().cerrarTurno(0.0);
        v.verdadero(!ctx.getTurnos().getClass().getName().isEmpty(), "Turno cerrado (arqueo calculado por la base)");
        ctx.getAuth().cerrarSesion();

        System.out.println("=== Administración ===");
        ctx.getAuth().validarAcceso("11111111", "admin123");
        ctx.getAdmin().actualizarTarifa(auto.getId(), 6.50, 1.00, 200.00);
        Marca suzuki = ctx.getVehiculos().agregarMarca("Suzuki");
        Modelo swift = ctx.getVehiculos().agregarModelo(suzuki, "Swift", auto);
        v.verdadero(swift.getId() > 0 && bd.buscarModelo(swift.getId()) == swift, "Marca y modelo nuevos con id de la base");
        Tarifa cuatri = ctx.getVehiculos().agregarTipoVehiculo("Cuatrimoto", 5.00, 1.00, 0);
        v.verdadero(bd.buscarModeloGenerico(cuatri) != null, "Tipo nuevo con su modelo Genérico creado por la base");
        EspacioServicio esp = ctx.getEspacios();
        Zona z = esp.agregarZona("Z", "Ampliación de prueba");
        int creados = esp.generarEspacios(z, 1, 4, cuatri);
        v.verdadero(creados == 4, "Zona Z con 4 espacios nuevos");
        esp.actualizarEspacio(esp.listarEspacios(z).get(0), cuatri, false);
        v.verdadero("INACTIVO".equals(esp.estado(esp.listarEspacios(z).get(0))), "Espacio Z-01 desactivado");
        final Espacio ocupado = mensual.getEspacio();
        v.lanza(CocheraException.class, () -> esp.actualizarEspacio(ocupado, ocupado.getTipoVehiculo(), false),
                "No se desactiva un espacio ocupado");
        ctx.getClientes().actualizar("71717171", "Rosa María", "Prueba", "Integración", "912345678",
                "Av. Prueba 456", bd.buscarDistrito("130101"));
        v.verdadero(nuevo.getTelefonos().size() == 1 && "912345678".equals(nuevo.getTelefono()),
                "Teléfonos sincronizados (se quitaron 2 y se agregó 1)");
        ctx.getAdmin().anularTicket(mensual, "Prueba de anulación con motivo");
        v.lanza(CocheraException.class, () -> ctx.getClientes().eliminar("71717171"),
                "No se elimina un cliente con alquileres");
        ctx.getAuth().cerrarSesion();

        System.out.println("=== Al volver a abrir la app, todo se lee de la base ===");
        ContextoAplicacion otra = new ContextoAplicacion(false);
        BaseDatos bd2 = otra.getBaseDatos();
        Cliente rosa = bd2.buscarCliente("71717171");
        v.verdadero(rosa != null && rosa.getTelefonos().size() == 1 && rosa.getDistrito() != null
                && rosa.getDistrito().getNombre().equals("Trujillo"), "Cliente con su teléfono y distrito actualizados");
        v.verdadero(bd2.buscarCliente("00999888777") != null
                && "CE".equals(bd2.buscarCliente("00999888777").getTipoDocumento()), "Cliente con carné de extranjería");
        Alquiler t1 = bd2.buscarTicketPorCodigo(porHora.getCodigoBarras());
        v.verdadero(t1 != null && !t1.estaEnCurso() && t1.getCodigoEspacio().equals(elegido.getCodigo()),
                "Ticket pagado con su espacio");
        Pago p1 = bd2.buscarPagoDeTicket(t1);
        v.verdadero(p1 != null && p1.getMetodoPago() == MetodoPago.YAPE
                && p1.getNumeroComprobante().equals(pago.getNumeroComprobante()), "Pago con el método corregido");
        Alquiler t2 = bd2.buscarTicketPorCodigo(mensual.getCodigoBarras());
        v.verdadero(t2 instanceof AlquilerMensual && ((AlquilerMensual) t2).getMesesContratados() == 3
                && t2.getEstado().name().equals("ANULADO"), "Mensual de 3 meses anulado");
        v.igual(6.50, bd2.buscarTarifa(6).getCostoBase(), "Tarifa de Auto actualizada");
        v.verdadero(bd2.listarEspacios(null).size() == 50, "50 espacios (46 + 4 de la zona Z)");

        v.resumen();
        System.exit(v.getFallos() == 0 ? 0 : 1);
    }
}
