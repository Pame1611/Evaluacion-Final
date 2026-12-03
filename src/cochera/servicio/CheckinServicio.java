package cochera.servicio;

import cochera.datos.BaseDatos;
import cochera.excepcion.CocheraException;
import cochera.excepcion.ValidacionException;
import cochera.modelo.Alquiler;
import cochera.modelo.Cliente;
import cochera.modelo.Espacio;
import cochera.modelo.Modelo;
import cochera.modelo.Tarifa;
import cochera.modelo.TipoAlquiler;
import cochera.modelo.TurnoCaja;
import cochera.util.Documento;
import cochera.util.Placa;
import cochera.util.Reloj;
import java.util.List;

/**
 * Registro de ENTRADA de vehículos: crea el alquiler con el DNI del cliente y del empleado.
 */
public class CheckinServicio {

    private final BaseDatos bd;
    private final Reloj reloj;
    private final TurnoServicio turnos;
    private final ClienteServicio clientes;
    private final VehiculoServicio vehiculos;

    public CheckinServicio(BaseDatos bd, Reloj reloj, TurnoServicio turnos, ClienteServicio clientes,
                           VehiculoServicio vehiculos) {
        this.bd = bd;
        this.reloj = reloj;
        this.turnos = turnos;
        this.clientes = clientes;
        this.vehiculos = vehiculos;
    }

    public List<Tarifa> obtenerTarifario() {
        return bd.listarTarifas();
    }

    /**
     * Flujo:
     *  1. Verifica turno ABIERTO (el empleado del turno queda en el alquiler).
     *  2. Valida el DNI del cliente y lo registra si todavía no existe.
     *  3. Normaliza la placa y valida el modelo y el tipo de vehículo. Sin modelo se usa
     *     "Desconocido"; si el modelo tiene tipo y no se eligió otro, se usa el del modelo.
     *  4. Rechaza duplicados (misma placa ya EN_CURSO).
     *  5. Genera el correlativo "TK-AAAA-NNNNNN" e inserta, en una sola operación atómica.
     *
     * @param nombreCliente solo se usa si el cliente es nuevo (puede ir vacío).
     * @param idModelo 0 = Desconocido.
     * @param idTarifa 0 = el tipo del modelo.
     */
    public Alquiler registrarEntrada(String dniCliente, String nombreCliente, String placa, int idModelo,
                                     int idTarifa) throws CocheraException {
        return registrarEntrada(dniCliente, nombreCliente, placa, idModelo, idTarifa, TipoAlquiler.POR_HORA);
    }

    /**
     * Registra la entrada por hora o por mes. El alquiler por mes guarda la fecha de inicio y la
     * de fin (30 días) y cobra la tarifa mensual del tipo con 10% de descuento.
     */
    public Alquiler registrarEntrada(String dniCliente, String nombreCliente, String placa, int idModelo,
                                     int idTarifa, TipoAlquiler tipo) throws CocheraException {
        String[] n = cochera.util.Texto.partirNombre(nombreCliente);
        return registrarEntrada(Documento.DNI, dniCliente, n[0], n[1], n[2], placa, idModelo, idTarifa, tipo, 0, 1);
    }

    /**
     * Entrada completa (pantalla de check-in):
     *  1. Turno ABIERTO.  2. Placa válida.
     *  3. Modelo → tipo → tarifa (3FN). Si no se conoce el modelo (idModelo = 0) se usa el modelo
     *     "Genérico" del tipo elegido (idTarifa).
     *  4. Cliente por tipo y número de documento; si no existe, se registra con sus nombres y apellidos.
     *  5. Espacio: el elegido (espacioId) o, con 0, el primer espacio libre del tipo.
     *  6. Mensual: meses contratados (1 a 12) con el precio y el 10 % de descuento pactados.
     * Con SQL Server, sp_checkin vuelve a validar todo dentro de una transacción.
     */
    public Alquiler registrarEntrada(String tipoDocumento, String numeroDocumento, String nombres,
                                     String apellidoPaterno, String apellidoMaterno, String placa, int idModelo,
                                     int idTarifa, TipoAlquiler tipo, int espacioId, int meses)
            throws CocheraException {
        TurnoCaja turno = turnos.requerirTurnoAbierto(
                "No tienes un turno abierto. Abre tu turno desde el Inicio antes de registrar entradas.");
        TipoAlquiler modalidad = tipo == null ? TipoAlquiler.POR_HORA : tipo;

        String placaNorm = Placa.normalizar(placa);
        if (placaNorm.isEmpty()) {
            throw new ValidacionException("La placa no puede estar vacía.");
        }
        if (placaNorm.length() < 3) {
            throw new ValidacionException("La placa ingresada es demasiado corta.");
        }
        Modelo modelo;
        if (idModelo > 0) {
            modelo = bd.buscarModelo(idModelo);
        } else {
            if (idTarifa <= 0) {
                throw new ValidacionException("Selecciona un tipo de vehículo.");
            }
            Tarifa elegido = bd.buscarTarifa(idTarifa);
            if (elegido == null) {
                throw new ValidacionException("Tipo de vehículo no válido.");
            }
            modelo = bd.buscarModeloGenerico(elegido);
        }
        if (modelo == null || modelo.getTipoVehiculo() == null) {
            throw new ValidacionException("Modelo de vehículo no válido.");
        }
        Tarifa tarifa = modelo.getTipoVehiculo();      // el tipo SIEMPRE sale del modelo

        if (modalidad == TipoAlquiler.MENSUAL && !tarifa.ofreceMensual()) {
            throw new ValidacionException("El tipo " + tarifa.getTipoVehiculo() + " no tiene tarifa mensual.");
        }
        if (modalidad == TipoAlquiler.MENSUAL && (meses < 1 || meses > 12)) {
            throw new ValidacionException("Los meses contratados deben estar entre 1 y 12.");
        }

        Alquiler duplicado = bd.buscarTicketEnCursoPorPlaca(placaNorm);
        if (duplicado != null) {
            throw new ValidacionException("Esta placa ya tiene un alquiler activo (" + duplicado.getCodigoBarras()
                    + "). Realiza la salida primero.");
        }

        Espacio espacio = null;
        if (espacioId > 0) {
            espacio = bd.buscarEspacio(espacioId);
            if (espacio == null) {
                throw new ValidacionException("El espacio elegido no existe.");
            }
        }

        Cliente cliente = clientes.obtenerORegistrar(tipoDocumento, numeroDocumento, nombres, apellidoPaterno,
                apellidoMaterno);
        return bd.registrarTicket(placaNorm, tarifa, reloj.ahora(), cliente, turno.getEmpleado(), modelo,
                modalidad, turno, espacio, modalidad == TipoAlquiler.MENSUAL ? meses : 1);
    }

    /** Espacios libres para el tipo de vehículo (combo de la pantalla de entrada). */
    public List<Espacio> espaciosLibres(Tarifa tipo) {
        return bd.espaciosLibres(tipo);
    }
}
