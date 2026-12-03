package cochera.servicio;

import cochera.datos.BaseDatos;
import cochera.excepcion.CocheraException;
import cochera.excepcion.ValidacionException;
import cochera.modelo.Marca;
import cochera.modelo.Modelo;
import cochera.modelo.Tarifa;
import cochera.util.Texto;
import java.util.List;

/**
 * Catálogo de vehículos: marcas, modelos (cada modelo con su tipo) y tipos de vehículo.
 * Consultar lo puede cualquier empleado con sesión; agregar y eliminar es del administrador,
 * así se agregan opciones sin cambiar el programa.
 */
public class VehiculoServicio {

    private final BaseDatos bd;
    private final AutenticacionServicio auth;

    public VehiculoServicio(BaseDatos bd, AutenticacionServicio auth) {
        this.bd = bd;
        this.auth = auth;
    }

    public List<Marca> listarMarcas() {
        return bd.listarMarcas();
    }

    /** Modelos de la marca para el segundo combo (en orden alfabético). */
    public List<Modelo> modelosDe(Marca marca) {
        return bd.modelosDeMarca(marca);
    }

    /** Modelo "Genérico" del tipo (marca Desconocido): se usa cuando no se conoce la marca. */
    public Modelo modeloGenerico(Tarifa tipo) {
        return bd.buscarModeloGenerico(tipo);
    }

    /** Compatibilidad: modelo genérico de Auto (o del primer tipo). */
    public Modelo modeloDesconocido() {
        Tarifa auto = bd.buscarTarifa(6);
        if (auto == null && !bd.listarTarifas().isEmpty()) {
            auto = bd.listarTarifas().get(0);
        }
        return auto == null ? null : bd.buscarModeloGenerico(auto);
    }

    /** Agrega una marca nueva (sus modelos se agregan aparte, cada uno con su tipo). */
    public Marca agregarMarca(String nombre) throws CocheraException {
        auth.requerirAdmin();
        if (Texto.vacio(nombre)) {
            throw new ValidacionException("Escribe el nombre de la marca.");
        }
        return bd.crearMarca(nombre);
    }

    /** Agrega un modelo a una marca; todo modelo conocido debe tener su tipo de vehículo. */
    public Modelo agregarModelo(Marca marca, String nombre, Tarifa tipo) throws CocheraException {
        auth.requerirAdmin();
        if (marca == null) {
            throw new ValidacionException("Selecciona la marca del modelo.");
        }
        if (Texto.vacio(nombre)) {
            throw new ValidacionException("Escribe el nombre del modelo.");
        }
        if (tipo == null) {
            throw new ValidacionException("Selecciona el tipo de vehículo del modelo.");
        }
        if (marca.esDesconocida()) {
            throw new ValidacionException("La marca \"Desconocido\" solo tiene modelos genéricos (uno por tipo).");
        }
        return bd.crearModelo(marca, nombre, tipo);
    }

    public void eliminarModelo(Modelo modelo) throws CocheraException {
        auth.requerirAdmin();
        if (modelo == null) {
            throw new ValidacionException("Selecciona un modelo.");
        }
        if (modelo.esDesconocido()) {
            throw new ValidacionException("Los modelos \"Genérico\" no se pueden eliminar.");
        }
        bd.eliminarModelo(modelo);
    }

    public void eliminarMarca(Marca marca) throws CocheraException {
        auth.requerirAdmin();
        if (marca == null) {
            throw new ValidacionException("Selecciona una marca.");
        }
        if (marca.esDesconocida()) {
            throw new ValidacionException("La marca \"Desconocido\" no se puede eliminar.");
        }
        bd.eliminarMarca(marca);
    }

    /** RF-TAR-04: agrega un tipo de vehículo nuevo con su tarifa base de 12 h y su sobrecargo (sin tarifa mensual). */
    public Tarifa agregarTipoVehiculo(String nombre, double costoBase, double sobrecargoHora) throws CocheraException {
        return agregarTipoVehiculo(nombre, costoBase, sobrecargoHora, 0);
    }

    /** Agrega un tipo de vehículo nuevo con tarifa base de 12 h, sobrecargo y tarifa mensual. */
    public Tarifa agregarTipoVehiculo(String nombre, double costoBase, double sobrecargoHora, double tarifaMensual)
            throws CocheraException {
        auth.requerirAdmin();
        if (Texto.vacio(nombre)) {
            throw new ValidacionException("Escribe el nombre del tipo de vehículo.");
        }
        if (costoBase < 0 || sobrecargoHora < 0 || tarifaMensual < 0) {
            throw new ValidacionException("Los precios no pueden ser negativos.");
        }
        return bd.crearTipoVehiculo(nombre, costoBase, sobrecargoHora, tarifaMensual);   // crea también su "Genérico"
    }
}
