package cochera.util;

import cochera.excepcion.ValidacionException;

/**
 * Documento de identidad del cliente (tabla TIPO_DOCUMENTO): DNI, carné de extranjería o pasaporte.
 * Las mismas reglas están en SQL Server (función dbo.fn_documento_valido).
 */
public final class Documento {

    public static final String DNI = "DNI";
    public static final String CE = "CE";
    public static final String PASAPORTE = "PAS";
    public static final String[] TIPOS = {DNI, CE, PASAPORTE};

    private Documento() {
    }

    /** Mayúsculas y sin espacios: " ab 1234 " -> "AB1234". */
    public static String normalizar(String numero) {
        return numero == null ? "" : numero.replace(" ", "").trim().toUpperCase();
    }

    public static String normalizarTipo(String tipo) {
        String t = tipo == null ? DNI : tipo.trim().toUpperCase();
        return t.isEmpty() ? DNI : t;
    }

    public static String etiqueta(String tipo) {
        switch (normalizarTipo(tipo)) {
            case CE:
                return "Carné de extranjería";
            case PASAPORTE:
                return "Pasaporte";
            default:
                return "DNI";
        }
    }

    public static boolean esValido(String tipo, String numero) {
        String n = normalizar(numero);
        switch (normalizarTipo(tipo)) {
            case DNI:
                return n.matches("\\d{8}");
            case CE:
                return n.matches("[0-9A-Z]{9,12}");
            case PASAPORTE:
                return n.matches("[0-9A-Z]{6,12}");
            default:
                return false;
        }
    }

    /** Devuelve el número normalizado o un mensaje claro para el usuario. */
    public static String validar(String tipo, String numero, String quien) throws ValidacionException {
        String t = normalizarTipo(tipo);
        String n = normalizar(numero);
        if (!DNI.equals(t) && !CE.equals(t) && !PASAPORTE.equals(t)) {
            throw new ValidacionException("Tipo de documento no válido (DNI, CE o PAS).");
        }
        if (n.isEmpty()) {
            throw new ValidacionException("Ingresa el " + etiqueta(t) + " " + quien + ".");
        }
        if (!esValido(t, n)) {
            String regla = DNI.equals(t) ? "exactamente 8 dígitos"
                    : CE.equals(t) ? "de 9 a 12 letras o números" : "de 6 a 12 letras o números";
            throw new ValidacionException("El " + etiqueta(t) + " " + quien + " debe tener " + regla + ".");
        }
        return n;
    }
}
