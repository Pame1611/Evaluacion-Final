package cochera.modelo;

import java.time.LocalDateTime;

/**
 * Dueño/administrador. Ve reportes, KPIs, auditoría de turnos, edita el tarifario
 * y corrige pagos. No tiene turno de caja, por lo tanto no cobra.
 */
public class Administrador extends Usuario {

    public Administrador(String dni, String password, String nombreCompleto, LocalDateTime creadoEn) {
        super(dni, password, nombreCompleto, creadoEn);
    }

    private Administrador(String dni, String passwordHash, String nombreCompleto, LocalDateTime creadoEn, boolean yaCifrada) {
        super(dni, passwordHash, nombreCompleto, creadoEn, yaCifrada);
    }

    /** Crea el usuario con la clave ya cifrada que viene de la base de datos. */
    public static Administrador desdeBase(String dni, String passwordHash, String nombreCompleto, LocalDateTime creadoEn) {
        return new Administrador(dni, passwordHash, nombreCompleto, creadoEn, true);
    }

    @Override
    public Rol getRol() {
        return Rol.ADMIN;
    }

    @Override
    public boolean puedeOperarCaja() {
        return false;
    }
}
