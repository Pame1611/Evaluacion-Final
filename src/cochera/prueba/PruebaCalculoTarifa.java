package cochera.prueba;

import cochera.dto.ResultadoTarifa;
import cochera.modelo.Alquiler;
import cochera.modelo.Cliente;
import cochera.modelo.Tarifa;
import cochera.servicio.CalculadoraTarifa;
import java.time.LocalDateTime;

/**
 * Casos límite de Alquiler.calcularMonto() con la regla de bloques de 12 h
 * (11h59, 12h00, 12h30, 12h31, 25h...).
 * Ejecutar: java -cp bin cochera.prueba.PruebaCalculoTarifa
 */
public class PruebaCalculoTarifa {

    public static void main(String[] args) {
        Verificador v = new Verificador();
        CalculadoraTarifa calc = new CalculadoraTarifa();
        LocalDateTime entrada = LocalDateTime.of(2026, 11, 2, 8, 0);
        Cliente cliente = new Cliente("45678912", "Cliente de prueba", "", entrada);
        Tarifa auto = new Tarifa(6, "Auto", 6.00, 1.00);

        System.out.println("=== Auto: tarifa base S/ 6.00, hora extra S/ 1.00 ===");
        Alquiler a = new Alquiler("ABC123", auto, entrada, "TK-2026-000001", cliente, null, null);
        // {minutos, total esperado}
        int[][] casosAuto = {
            {10 * 60, 6}, {11 * 60 + 59, 6}, {12 * 60, 6}, {12 * 60 + 1, 6},
            {12 * 60 + 30, 6}, {12 * 60 + 31, 7}, {15 * 60, 9}, {24 * 60, 12},
            {25 * 60, 13}, {26 * 60, 14}, {36 * 60, 18},
        };
        for (int[] c : casosAuto) {
            v.igual(c[1], a.calcularMonto(entrada.plusMinutes(c[0])), (c[0] / 60) + "h" + String.format("%02d", c[0] % 60));
        }

        System.out.println("=== Tope: el sobrecargo nunca supera la tarifa base ===");
        Alquiler bici = new Alquiler("BIC001", new Tarifa(1, "Bicicleta", 3.00, 1.00), entrada, "TK-2026-000002", cliente, null, null);
        v.igual(6.00, bici.calcularMonto(entrada.plusHours(18)), "Bicicleta 18h: 3 + min(6 x 1, 3)");

        System.out.println("=== Camioneta: base S/ 8.00, hora extra S/ 1.50 ===");
        Alquiler cam = new Alquiler("XYZ789", new Tarifa(8, "Camioneta", 8.00, 1.50), entrada, "TK-2026-000003", cliente, null, null);
        ResultadoTarifa r = calc.calcular(cam, entrada.plusMinutes(13 * 60 + 5));
        v.igual(11.00, r.getTarifaTotal(), "13h05: 8 + 2 h extra x 1.50");
        v.verdadero(r.getHorasExtra() == 2, "13h05 cobra 2 horas extra (fraccion = hora completa)");
        v.igual(cam.calcularMonto(entrada.plusMinutes(13 * 60 + 5)),
                calc.calcular(entrada, entrada.plusMinutes(13 * 60 + 5), 8.00, 1.50).getTarifaTotal(),
                "CalculadoraTarifa usa la misma regla que Alquiler.calcularMonto()");

        v.resumen();
        System.exit(v.getFallos() == 0 ? 0 : 1);
    }
}
