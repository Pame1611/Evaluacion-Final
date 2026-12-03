package cochera.gui;

import cochera.modelo.Alquiler;
import cochera.modelo.Espacio;
import cochera.modelo.Tarifa;
import cochera.modelo.Zona;
import cochera.servicio.EspacioServicio;
import java.awt.BorderLayout;
import java.awt.Color;
import java.awt.Component;
import java.awt.Font;
import java.awt.GridBagConstraints;
import java.awt.GridBagLayout;
import java.awt.Insets;
import java.util.ArrayList;
import java.util.List;
import javax.swing.BorderFactory;
import javax.swing.DefaultComboBoxModel;
import javax.swing.JButton;
import javax.swing.JCheckBox;
import javax.swing.JComboBox;
import javax.swing.JLabel;
import javax.swing.JPanel;
import javax.swing.JScrollPane;
import javax.swing.JSpinner;
import javax.swing.JTable;
import javax.swing.JTextField;
import javax.swing.SpinnerNumberModel;

/**
 * Pestaña "Espacios" (administrador): ubicaciones dentro de la cochera (tablas ZONA y ESPACIO).
 * Muestra la ocupación de cada espacio y permite agregar zonas, ampliar espacios, cambiar el tipo
 * de un espacio o desactivarlo (mantenimiento). Nada es fijo: la sede puede crecer o reducirse.
 * Pantalla armada por código (sin .form).
 */
public class PnlEspacios extends JPanel implements Refrescable {

    private static final long serialVersionUID = 1L;
    private static final String TODAS = "Todas las zonas";

    private final transient ContextoGui gui;
    private final transient EspacioServicio srv;
    private final ModeloTabla<Espacio> modelo;
    private final JTable tabla = new JTable();
    private final JComboBox<Object> cboFiltroZona = new JComboBox<>();
    private final JLabel lblResumen = new JLabel(" ");

    // Nueva zona
    private final JTextField txtZonaNombre = new JTextField(6);
    private final JTextField txtZonaDescripcion = new JTextField(14);
    // Ampliar espacios
    private final JComboBox<Zona> cboZona = new JComboBox<>();
    private final JSpinner spnDesde = new JSpinner(new SpinnerNumberModel(1, 1, 999, 1));
    private final JSpinner spnHasta = new JSpinner(new SpinnerNumberModel(5, 1, 999, 1));
    private final JComboBox<Tarifa> cboTipoNuevo = new JComboBox<>();
    // Espacio seleccionado
    private final JLabel lblSeleccion = new JLabel("Selecciona un espacio de la tabla.");
    private final JComboBox<Tarifa> cboTipoEspacio = new JComboBox<>();
    private final JCheckBox chkActivo = new JCheckBox("Activo (disponible para alquilar)");

    public PnlEspacios(ContextoGui gui) {
        this.gui = gui;
        this.srv = gui.getApp().getEspacios();
        setBackground(new Color(244, 244, 245));
        setBorder(BorderFactory.createEmptyBorder(16, 16, 16, 16));
        setLayout(new BorderLayout(12, 0));

        modelo = new ModeloTabla<Espacio>()
                .columna("Espacio", Espacio::getCodigo)
                .columna("Zona", e -> e.getZona().getNombre() + (e.getZona().getDescripcion().isEmpty() ? ""
                        : " - " + e.getZona().getDescripcion()))
                .columna("Tipo de vehículo", e -> e.getTipoVehiculo().getTipoVehiculo())
                .columna("Estado", srv::estado)
                .columna("Placa", e -> {
                    Alquiler a = srv.ocupante(e);
                    return a == null ? "" : a.getPlacaFormateada();
                })
                .columna("Cliente", e -> {
                    Alquiler a = srv.ocupante(e);
                    return a == null ? "" : a.getCliente().getNombreCompleto();
                })
                .columna("Desde", e -> {
                    Alquiler a = srv.ocupante(e);
                    return a == null ? "" : cochera.util.FechaUtil.fechaHora(a.getHoraEntrada())
                            + (a.getTipoAlquiler().name().equals("MENSUAL") ? " (mensual)" : "");
                });
        tabla.setModel(modelo);
        Estilo.tabla(tabla);
        Estilo.anchos(tabla, 70, 230, 200, 90, 90, 200, 170);
        tabla.getSelectionModel().addListSelectionListener(e -> {
            if (!e.getValueIsAdjusting()) {
                mostrarSeleccion();
            }
        });

        add(armarListado(), BorderLayout.CENTER);
        add(armarAcciones(), BorderLayout.EAST);
    }

    private JPanel armarListado() {
        JPanel filtro = new JPanel(new java.awt.FlowLayout(java.awt.FlowLayout.LEFT, 10, 6));
        filtro.setBackground(Color.WHITE);
        filtro.setBorder(BorderFactory.createLineBorder(new Color(228, 228, 231)));
        JLabel l = new JLabel("Zona:");
        l.setFont(new Font("Segoe UI", Font.BOLD, 13));
        filtro.add(l);
        cboFiltroZona.addActionListener(e -> cargarTabla());
        filtro.add(cboFiltroZona);
        lblResumen.setFont(new Font("Segoe UI", Font.BOLD, 13));
        filtro.add(lblResumen);

        JPanel p = new JPanel(new BorderLayout(0, 8));
        p.setOpaque(false);
        p.add(filtro, BorderLayout.NORTH);
        p.add(new JScrollPane(tabla), BorderLayout.CENTER);
        return p;
    }

    private JPanel armarAcciones() {
        JPanel p = new JPanel(new GridBagLayout());
        p.setBackground(Color.WHITE);
        p.setBorder(BorderFactory.createCompoundBorder(BorderFactory.createLineBorder(new Color(228, 228, 231)),
                BorderFactory.createEmptyBorder(16, 16, 16, 16)));
        p.setPreferredSize(new java.awt.Dimension(340, 100));
        int[] y = {0};

        fila(p, y, titulo("Nueva zona"), 0);
        fila(p, y, par("Nombre (A, B, Techada…)", txtZonaNombre), 6);
        fila(p, y, par("Descripción", txtZonaDescripcion), 4);
        JButton btnZona = new JButton("Agregar zona");
        Estilo.botonSecundario(btnZona);
        btnZona.addActionListener(e -> agregarZona());
        fila(p, y, btnZona, 6);
        JButton btnZonaActiva = new JButton("Activar / desactivar la zona elegida arriba");
        Estilo.botonSecundario(btnZonaActiva);
        btnZonaActiva.addActionListener(e -> alternarZona());
        fila(p, y, btnZonaActiva, 6);

        fila(p, y, titulo("Ampliar espacios"), 18);
        fila(p, y, par("Zona", cboZona), 6);
        JPanel rango = new JPanel(new java.awt.FlowLayout(java.awt.FlowLayout.LEFT, 4, 0));
        rango.setOpaque(false);
        rango.add(new JLabel("Del número"));
        rango.add(spnDesde);
        rango.add(new JLabel("al"));
        rango.add(spnHasta);
        fila(p, y, rango, 4);
        fila(p, y, par("Tipo de vehículo", cboTipoNuevo), 4);
        JButton btnGenerar = new JButton("Crear espacios");
        Estilo.botonPrimario(btnGenerar);
        btnGenerar.addActionListener(e -> generar());
        fila(p, y, btnGenerar, 6);

        fila(p, y, titulo("Espacio seleccionado"), 18);
        lblSeleccion.setFont(new Font("Segoe UI", Font.BOLD, 13));
        fila(p, y, lblSeleccion, 6);
        fila(p, y, par("Tipo de vehículo", cboTipoEspacio), 4);
        chkActivo.setOpaque(false);
        fila(p, y, chkActivo, 4);
        JButton btnGuardar = new JButton("Guardar cambios del espacio");
        Estilo.botonPrimario(btnGuardar);
        btnGuardar.addActionListener(e -> guardarEspacio());
        fila(p, y, btnGuardar, 6);
        JButton btnEliminar = new JButton("Eliminar espacio (solo si nunca se usó)");
        Estilo.botonPeligro(btnEliminar);
        btnEliminar.addActionListener(e -> eliminarEspacio());
        fila(p, y, btnEliminar, 6);

        JLabel nota = new JLabel("<html><body style=\"width:280px\">Un espacio ocupado no se puede desactivar "
                + "ni cambiar de tipo. Si un espacio ya tuvo alquileres, se desactiva en lugar de eliminarse "
                + "(se conserva el historial).</body></html>");
        nota.setForeground(new Color(113, 113, 122));
        fila(p, y, nota, 14);
        GridBagConstraints g = new GridBagConstraints();
        g.gridy = y[0];
        g.weighty = 1;
        p.add(new JLabel(" "), g);
        return p;
    }

    private static void fila(JPanel p, int[] y, Component c, int arriba) {
        GridBagConstraints g = new GridBagConstraints();
        g.gridx = 0;
        g.gridy = y[0]++;
        g.fill = GridBagConstraints.HORIZONTAL;
        g.weightx = 1;
        g.insets = new Insets(arriba, 0, 0, 0);
        p.add(c, g);
    }

    private static JLabel titulo(String texto) {
        JLabel l = new JLabel(texto);
        l.setFont(new Font("Segoe UI", Font.BOLD, 16));
        return l;
    }

    private static JPanel par(String etiqueta, Component campo) {
        JPanel p = new JPanel(new BorderLayout(0, 2));
        p.setOpaque(false);
        JLabel l = new JLabel(etiqueta);
        l.setFont(new Font("Segoe UI", Font.PLAIN, 12));
        p.add(l, BorderLayout.NORTH);
        p.add(campo, BorderLayout.CENTER);
        return p;
    }

    @Override
    public void refrescar() {
        Object filtro = cboFiltroZona.getSelectedItem();
        DefaultComboBoxModel<Object> zonasFiltro = new DefaultComboBoxModel<>();
        zonasFiltro.addElement(TODAS);
        DefaultComboBoxModel<Zona> zonas = new DefaultComboBoxModel<>();
        for (Zona z : srv.listarZonas()) {
            zonasFiltro.addElement(z);
            zonas.addElement(z);
        }
        cboFiltroZona.setModel(zonasFiltro);
        if (filtro != null && zonasFiltro.getIndexOf(filtro) >= 0) {
            cboFiltroZona.setSelectedItem(filtro);
        }
        Object zonaElegida = cboZona.getSelectedItem();
        cboZona.setModel(zonas);
        if (zonaElegida != null) {
            cboZona.setSelectedItem(zonaElegida);
        }
        Tarifa[] tipos = gui.getApp().getBaseDatos().listarTarifas().toArray(new Tarifa[0]);
        Object tipoNuevo = cboTipoNuevo.getSelectedItem();
        cboTipoNuevo.setModel(new DefaultComboBoxModel<>(tipos));
        cboTipoNuevo.setSelectedItem(tipoNuevo != null ? tipoNuevo : gui.getApp().getBaseDatos().buscarTarifa(6));
        cboTipoEspacio.setModel(new DefaultComboBoxModel<>(tipos));
        cargarTabla();
    }

    private void cargarTabla() {
        Object f = cboFiltroZona.getSelectedItem();
        List<Espacio> lista = new ArrayList<>(srv.listarEspacios(f instanceof Zona ? (Zona) f : null));
        modelo.setFilasConservandoSeleccion(tabla, lista);
        int libres = 0;
        int ocupados = 0;
        int inactivos = 0;
        for (Espacio e : lista) {
            String est = srv.estado(e);
            if ("LIBRE".equals(est)) {
                libres++;
            } else if ("OCUPADO".equals(est)) {
                ocupados++;
            } else {
                inactivos++;
            }
        }
        int disponibles = libres + ocupados;
        lblResumen.setText(lista.size() + " espacios  ·  " + libres + " libres  ·  " + ocupados + " ocupados  ·  "
                + inactivos + " inactivos" + (disponibles == 0 ? "" : "  ·  ocupación " + (100 * ocupados / disponibles) + "%"));
        mostrarSeleccion();
    }

    private void mostrarSeleccion() {
        Espacio e = modelo.getSeleccionado(tabla);
        if (e == null) {
            lblSeleccion.setText("Selecciona un espacio de la tabla.");
            return;
        }
        lblSeleccion.setText("Espacio " + e.getCodigo() + "  ·  " + srv.estado(e));
        cboTipoEspacio.setSelectedItem(e.getTipoVehiculo());
        chkActivo.setSelected(e.estaActivoPropio());
    }

    private void agregarZona() {
        final String nombre = txtZonaNombre.getText();
        final String descripcion = txtZonaDescripcion.getText();
        if (gui.ejecutar(this, () -> {
            Zona z = srv.agregarZona(nombre, descripcion);
            Dialogos.info(this, "Zona " + z.getNombre() + " creada. Ahora agrégale espacios en \"Ampliar espacios\".");
        })) {
            txtZonaNombre.setText("");
            txtZonaDescripcion.setText("");
            refrescar();
        }
    }

    private void alternarZona() {
        final Object f = cboFiltroZona.getSelectedItem();
        if (!(f instanceof Zona)) {
            Dialogos.error(this, "Elige una zona en el filtro de arriba.");
            return;
        }
        final Zona z = (Zona) f;
        if (gui.ejecutar(this, () -> srv.actualizarZona(z, z.getNombre(), z.getDescripcion(), !z.estaActiva()))) {
            Dialogos.info(this, "Zona " + z.getNombre() + (z.estaActiva() ? " activada." : " desactivada."));
            refrescar();
        }
    }

    private void generar() {
        final Zona z = (Zona) cboZona.getSelectedItem();
        final Tarifa tipo = (Tarifa) cboTipoNuevo.getSelectedItem();
        final int desde = (Integer) spnDesde.getValue();
        final int hasta = (Integer) spnHasta.getValue();
        if (gui.ejecutar(this, () -> {
            int n = srv.generarEspacios(z, desde, hasta, tipo);
            Dialogos.info(this, n + " espacio(s) nuevo(s) en la zona " + z.getNombre()
                    + (n < hasta - desde + 1 ? " (los números que ya existían se omitieron)." : "."));
        })) {
            refrescar();
        }
    }

    private void guardarEspacio() {
        final Espacio e = modelo.getSeleccionado(tabla);
        if (e == null) {
            Dialogos.error(this, "Selecciona un espacio de la tabla.");
            return;
        }
        final Tarifa tipo = (Tarifa) cboTipoEspacio.getSelectedItem();
        final boolean activo = chkActivo.isSelected();
        if (gui.ejecutar(this, () -> srv.actualizarEspacio(e, tipo, activo))) {
            refrescar();
        }
    }

    private void eliminarEspacio() {
        final Espacio e = modelo.getSeleccionado(tabla);
        if (e == null || !Dialogos.confirmar(this, "¿Eliminar el espacio " + e.getCodigo() + "?")) {
            return;
        }
        if (gui.ejecutar(this, () -> srv.eliminarEspacio(e))) {
            refrescar();
        }
    }
}
