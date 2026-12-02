package cochera.modelo;

/**
 * Teléfono de un cliente (tabla TELEFONO_CLIENTE). Un cliente tiene uno o más teléfonos (1:N)
 * y solo uno es el principal.
 */
public class Telefono {

    public static final String CELULAR = "CELULAR";
    public static final String FIJO = "FIJO";

    private int id;
    private final String numero;
    private final String tipo;
    private boolean principal;

    public Telefono(int id, String numero, String tipo, boolean principal) {
        this.id = id;
        this.numero = numero.trim();
        this.tipo = tipo == null ? tipoDe(numero) : tipo;
        this.principal = principal;
    }

    /** Celular = 9 dígitos que empiezan en 9; lo demás, fijo (igual que sp_telefono_agregar). */
    public static String tipoDe(String numero) {
        String n = numero == null ? "" : numero.trim();
        return n.length() == 9 && n.startsWith("9") ? CELULAR : FIJO;
    }

    /** Mismas reglas que el CHECK de la tabla. */
    public static boolean esValido(String numero) {
        String n = numero == null ? "" : numero.trim();
        if (!n.matches("\\d+")) {
            return false;
        }
        return CELULAR.equals(tipoDe(n)) || (n.length() >= 6 && n.length() <= 9);
    }

    public int getId() {
        return id;
    }

    public void setId(int id) {
        this.id = id;
    }

    public String getNumero() {
        return numero;
    }

    public String getTipo() {
        return tipo;
    }

    public boolean esPrincipal() {
        return principal;
    }

    public void setPrincipal(boolean principal) {
        this.principal = principal;
    }

    @Override
    public String toString() {
        return numero + (principal ? " (principal)" : "");
    }
}
