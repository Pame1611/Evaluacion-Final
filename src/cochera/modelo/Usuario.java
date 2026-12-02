package cochera.modelo;

import java.nio.charset.StandardCharsets;
import java.security.MessageDigest;
import java.security.NoSuchAlgorithmException;
import java.time.LocalDateTime;
import java.util.UUID;

/**
 * Usuario del sistema (tabla empleado).
 *
 * Clase ABSTRACTA: no existe un "usuario genérico", siempre es un
 * Administrador o un Empleado (herencia). Se identifica por su DNI de 8 dígitos,
 * con el que inicia sesión (ValidarAcceso). La contraseña nunca se guarda
 * en texto plano, solo su hash SHA-256 (encapsulamiento).
 */
public abstract class Usuario {

    private final String id;
    private final String dni;
    private final String passwordHash;
    private final String nombreCompleto;
    private final LocalDateTime creadoEn;
    private boolean activo = true;

    protected Usuario(String dni, String password, String nombreCompleto, LocalDateTime creadoEn) {
        this.id = UUID.randomUUID().toString();
        this.dni = dni.trim();
        this.passwordHash = hashear(password);
        this.nombreCompleto = nombreCompleto == null ? "" : nombreCompleto.trim();
        this.creadoEn = creadoEn;
    }

    /**
     * Usuario leído de SQL Server: la clave ya viene cifrada (password_hash, SHA-256),
     * así que no se vuelve a cifrar. El parámetro {@code yaCifrada} solo distingue este constructor.
     */
    protected Usuario(String dni, String passwordHash, String nombreCompleto, LocalDateTime creadoEn,
                      boolean yaCifrada) {
        this.id = UUID.randomUUID().toString();
        this.dni = dni.trim();
        this.passwordHash = passwordHash.trim().toLowerCase();
        this.nombreCompleto = nombreCompleto == null ? "" : nombreCompleto.trim();
        this.creadoEn = creadoEn;
    }

    /** Rol del usuario: cada subclase define el suyo (polimorfismo). */
    public abstract Rol getRol();

    /** ¿Puede abrir turno, registrar entradas y cobrar? */
    public abstract boolean puedeOperarCaja();

    public boolean esAdministrador() {
        return getRol() == Rol.ADMIN;
    }

    public boolean verificarPassword(String password) {
        return password != null && passwordHash.equals(hashear(password));
    }

    public String getId() {
        return id;
    }

    /** DNI de 8 dígitos: es el usuario con el que se inicia sesión. */
    public String getDni() {
        return dni;
    }

    public String getNombreCompleto() {
        return nombreCompleto.isEmpty() ? dni : nombreCompleto;
    }

    /** Nombres, apellido paterno y apellido materno por separado (columnas de la tabla USUARIO, 1FN). */
    public String[] getNombrePartido() {
        String[] p = cochera.util.Texto.partirNombre(nombreCompleto);
        if (p[0].isEmpty()) {
            p[0] = dni;
        }
        if (p[1].isEmpty()) {
            p[1] = "-";
        }
        return p;
    }

    /** Un usuario inactivo (USUARIO.activo = 0) no puede iniciar sesión. */
    public boolean estaActivo() {
        return activo;
    }

    public void setActivo(boolean activo) {
        this.activo = activo;
    }

    public LocalDateTime getCreadoEn() {
        return creadoEn;
    }

    /** Clave cifrada (SHA-256), para guardarla en la columna password_hash. Nunca la clave real. */
    public String getPasswordHash() {
        return passwordHash;
    }

    @Override
    public String toString() {
        return getNombreCompleto() + " (" + getRol() + ")";
    }

    private static String hashear(String texto) {
        try {
            MessageDigest md = MessageDigest.getInstance("SHA-256");
            byte[] bytes = md.digest(texto.getBytes(StandardCharsets.UTF_8));
            StringBuilder sb = new StringBuilder();
            for (byte b : bytes) {
                sb.append(String.format("%02x", b));
            }
            return sb.toString();
        } catch (NoSuchAlgorithmException e) {
            throw new IllegalStateException("SHA-256 no disponible", e);
        }
    }
}
