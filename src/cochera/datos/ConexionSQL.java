package cochera.datos;

import java.io.File;
import java.io.IOException;
import java.nio.charset.StandardCharsets;
import java.nio.file.Files;
import java.sql.Connection;
import java.sql.DriverManager;
import java.sql.SQLException;
import java.util.List;

/**
 * Abre la conexión JDBC con SQL Server.
 *
 * El nombre del servidor NO va en el código: se lee del archivo "servidor.txt" que está en la
 * carpeta del proyecto (cada integrante pone el de su PC). La primera línea con texto que no
 * empiece con # es el servidor, por ejemplo:
 *
 *   localhost\SQLEXPRESS01        (servidor\instancia, como aparece en SSMS)
 *   localhost,1433                (servidor,puerto)
 *   jdbc:sqlserver://...          (una URL JDBC completa, si se quiere controlar todo)
 *
 * Se entra con la cuenta de Windows (integratedSecurity=true), sin escribir contraseñas.
 * Para eso NetBeans arranca la app con -Djava.library.path=lib, donde está mssql-jdbc_auth.dll.
 *
 * Si no hay archivo o la conexión falla, devuelve null y la app sigue trabajando en memoria.
 */
public final class ConexionSQL {

    public static final String ARCHIVO = "servidor.txt";
    /** Base normalizada del curso de Base de Datos (scripts sql/01 a 03). */
    public static final String BASE = System.getProperty("cochera.base", "CocheraLosAngelesBD");   // -Dcochera.base=... solo para pruebas
    private static final String OPCIONES = ";databaseName=" + BASE
            + ";encrypt=true;trustServerCertificate=true;loginTimeout=5";

    private ConexionSQL() {
    }

    /** Conexión abierta con la base CocheraLosAngeles, o null si no se pudo conectar. */
    public static Connection conectar() {
        File archivo = new File(ARCHIVO);
        if (!archivo.isFile()) {
            System.out.println("[Base de datos] No existe " + archivo.getAbsolutePath()
                    + ". La app trabaja en memoria (los datos se pierden al cerrar).");
            return null;
        }
        String servidor = leerServidor(archivo);
        if (servidor == null) {
            System.out.println("[Base de datos] " + ARCHIVO + " está vacío. La app trabaja en memoria.");
            return null;
        }
        String usuario = leerValor(archivo, "usuario");
        String clave = leerValor(archivo, "clave");
        try {
            Class.forName("com.microsoft.sqlserver.jdbc.SQLServerDriver");
            String url = armarUrl(servidor);
            Connection con;
            if (usuario != null && !url.toLowerCase().contains("integratedsecurity")) {
                con = DriverManager.getConnection(url, usuario, clave == null ? "" : clave);   // login SQL (cochera_app)
            } else {
                con = DriverManager.getConnection(url.toLowerCase().contains("integratedsecurity")
                        ? url : url + ";integratedSecurity=true");                               // cuenta de Windows
            }
            System.out.println("[Base de datos] Conectado a SQL Server: " + servidor + " / " + BASE
                    + (usuario != null ? " (usuario " + usuario + ")" : " (Windows)") + ".");
            return con;
        } catch (ClassNotFoundException e) {
            System.out.println("[Base de datos] Falta el driver lib/mssql-jdbc-13.6.3.jre8.jar en las "
                    + "librerías del proyecto. La app trabaja en memoria.");
        } catch (SQLException e) {
            System.out.println("[Base de datos] No se pudo conectar a " + servidor + ": " + e.getMessage()
                    + " La app trabaja en memoria.");
        }
        return null;
    }

    /** Primera línea útil del archivo (sin espacios, sin comentarios #). */
    static String leerServidor(File archivo) {
        try {
            List<String> lineas = Files.readAllLines(archivo.toPath(), StandardCharsets.UTF_8);
            for (String linea : lineas) {
                String limpia = linea.replace("\uFEFF", "").trim();   // el Bloc de notas a veces agrega un BOM
                String min = limpia.toLowerCase();
                if (!limpia.isEmpty() && !limpia.startsWith("#") && !min.startsWith("usuario=")
                        && !min.startsWith("clave=")) {
                    return limpia;
                }
            }
        } catch (IOException e) {
            System.out.println("[Base de datos] No se pudo leer " + ARCHIVO + ": " + e.getMessage());
        }
        return null;
    }

    /**
     * Línea opcional "usuario=cochera_app" o "clave=..." de servidor.txt (login SQL en lugar de Windows).
     * Devuelve null si no está.
     */
    static String leerValor(File archivo, String clave) {
        try {
            for (String linea : Files.readAllLines(archivo.toPath(), StandardCharsets.UTF_8)) {
                String limpia = linea.replace("﻿", "").trim();
                if (limpia.toLowerCase().startsWith(clave + "=")) {
                    String valor = limpia.substring(clave.length() + 1).trim();
                    return valor.isEmpty() ? null : valor;
                }
            }
        } catch (IOException e) {
            System.out.println("[Base de datos] No se pudo leer " + ARCHIVO + ": " + e.getMessage());
        }
        return null;
    }

    /** Convierte "servidor\instancia" o "servidor,puerto" en la URL JDBC. */
    static String armarUrl(String servidor) {
        if (servidor.toLowerCase().startsWith("jdbc:")) {
            return servidor;
        }
        String url;
        int barra = servidor.indexOf('\\');
        int coma = servidor.indexOf(',');
        if (barra > 0) {
            url = "jdbc:sqlserver://" + servidor.substring(0, barra).trim()
                    + ";instanceName=" + servidor.substring(barra + 1).trim();
        } else if (coma > 0) {
            url = "jdbc:sqlserver://" + servidor.substring(0, coma).trim()
                    + ":" + servidor.substring(coma + 1).trim();
        } else {
            url = "jdbc:sqlserver://" + servidor;
        }
        return url + OPCIONES;
    }
}
