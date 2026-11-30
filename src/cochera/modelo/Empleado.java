package cochera.modelo;

import java.time.LocalDateTime;

/**
 * Cajero de la cochera. Abre/cierra turno, registra entradas y cobra salidas.
 * Es el rol por defecto de todo usuario nuevo (trigger handle_new_user).
 */
public class Empleado extends Usuario {

    public Empleado(String dni, String password, String nombreCompleto, LocalDateTime creadoEn) {
        super(dni, password, nombreCompleto, creadoEn);
    }

    private Empleado(String dni, String passwordHash, String nombreCompleto, LocalDateTime creadoEn, boolean yaCifrada) {
        super(dni, passwordHash, nombreCompleto, creadoEn, yaCifrada);
    }

    /** Crea el usuario con la clave ya cifrada que viene de la base de datos. */
    public static Empleado desdeBase(String dni, String passwordHash, String nombreCompleto, LocalDateTime creadoEn) {
        return new Empleado(dni, passwordHash, nombreCompleto, creadoEn, true);
    }

    @Override
    public Rol getRol() {
        return Rol.EMPLEADO;
    }

    @Override
    public boolean puedeOperarCaja() {
        return true;
    }
}
