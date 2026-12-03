# Sistema de Gestión – Cochera Los Ángeles

**Proyecto Final del curso Base de Datos** · Ingeniería de Sistemas Computacionales · Universidad Privada del Norte (UPN), Trujillo – Perú · 2026-2

Aplicación de escritorio en Java (Swing) conectada a una base de datos **SQL Server normalizada hasta la Tercera Forma Normal (3FN)**. La aplicación nunca escribe directo en las tablas: todo pasa por **procedimientos almacenados**, que validan las reglas del negocio dentro de la base.

> El proyecto nació en el curso de Programación Orientada a Objetos (versión con datos en memoria). Para el curso de Base de Datos se rediseñó el modelo de datos, se normalizó y se conectó a SQL Server.

---

## Introducción y alcance

La Cochera Los Ángeles (La Esperanza, Trujillo) controlaba en papel las entradas y salidas de vehículos, el cálculo de montos, los cobros y el cuadre de caja. Esto generaba errores de cálculo, descuadres de caja, datos repetidos y falta de historial.

### Objetivo general
Diseñar e implementar una base de datos relacional normalizada (3FN) en SQL Server, integrada con una aplicación Java, que automatice el registro de vehículos, la asignación de espacios, el cálculo de tarifas, los cobros y el control de caja por turnos, con políticas de seguridad y un plan de respaldo y recuperación.

### Alcance por perfil

#### Cajero (EMPLEADO)
* **Turno de caja:** apertura obligatoria (máximo un turno abierto) y cierre con arqueo calculado por la base de datos.
* **Entrada (check-in):** documento del cliente (DNI, carné de extranjería o pasaporte), nombres y apellidos por separado, placa, marca y modelo (el tipo de vehículo sale del modelo), modalidad por hora o mensual (1 a 12 meses) y **espacio** donde se estaciona (solo se ofrecen los libres del tipo del vehículo). Genera el ticket `TK-AAAA-NNNNNN`.
* **Autos dentro:** vehículos estacionados con su espacio, tiempo, monto actual y alerta (OK, POR VENCER, +12H; en mensual: ABONADO, POR VENCER, VENCIDO).
* **Salida y cobro:** por placa, código o documento; método Efectivo, Yape o Plin; la base recalcula el monto y genera el código interno de cobro `NV01-NNNNNN`.

#### Administrador
* Resumen del día, cierre de 2 p. m., turnos cerrados, pagos (corrección de método y anulación con motivo, ambas auditadas).
* **Espacios:** zonas y espacios configurables (agregar zonas, ampliar espacios, cambiar tipo, desactivar por mantenimiento).
* Tarifario (auditado), usuarios, clientes (varios teléfonos y dirección con ubigeo), marcas y modelos, alquiler mensual y exportación a Excel (CSV).

### Fuera del alcance
* El sistema es de **gestión interna**: no emite comprobantes electrónicos (boleta o factura) ni se conecta con SUNAT. `NV01-…` es solo un código interno de cobro.
* No incluye reservas en línea ni pagos con tarjeta.

---

## 1. Requisitos

| Programa | Versión | Para qué |
| :--- | :--- | :--- |
| **JDK** | 8 o superior (probado con 25) | Compilar y ejecutar |
| **Apache NetBeans** | 12 o superior | Abrir el proyecto y editar los formularios |
| **SQL Server** | 2019 o superior (probado con **2025 Express**) | Base de datos `CocheraLosAngelesBD` |
| **SSMS** | 20 o superior | Ejecutar los scripts |
| **Driver JDBC** | `lib/mssql-jdbc-13.6.3.jre8.jar` (incluido) | Conexión Java – SQL Server |

## 2. Instalación paso a paso

### 2.1 Activar TCP/IP en SQL Server (una sola vez por PC)
El driver JDBC solo se conecta por TCP/IP.
1. Abrir **SQL Server Configuration Manager** → *SQL Server Network Configuration* → *Protocols for SQLEXPRESS*.
2. Clic derecho en **TCP/IP → Enable**.
3. Clic derecho en **TCP/IP → Properties → IP Addresses → IPAll**: *TCP Dynamic Ports* vacío y *TCP Port* = `1433`.
4. *SQL Server Services* → clic derecho en **SQL Server (SQLEXPRESS) → Restart**.
5. Comprobar en PowerShell (debe responder `True`): `Test-NetConnection 127.0.0.1 -Port 1433 -InformationLevel Quiet`

### 2.2 Crear la base de datos (SSMS)
Conectarse a `localhost\SQLEXPRESS` con autenticación de Windows y ejecutar con **F5**, en este orden, los scripts de la carpeta [`sql/`](sql/LEEME_SQL.md):

| # | Script | Contenido |
|---|---|---|
| 1 | `01_crear_base.sql` | Crea `CocheraLosAngelesBD` con 24 tablas en 3FN (borra la base si ya existía) |
| 2 | `02_programacion.sql` | 7 funciones, 8 vistas, 5 triggers y 30 procedimientos |
| 3 | `03_datos_iniciales.sql` | Catálogos, ubigeo, sede, zonas, espacios y datos de demostración |
| 4 | `05_seguridad.sql` | Roles, permisos y pruebas con `EXECUTE AS` |
| 5 | `06_backup_restauracion.sql` | Backups FULL/DIFF/LOG y simulacro de restauración |
| 6 | `07_consultas_y_pruebas.sql` | Consultas del informe y prueba de 15 requerimientos |

`04_migracion.sql` pasa los datos de la base anterior (versión POO) y se usa **en lugar** del 03.

### 2.3 Conectar la aplicación
1. Copiar `servidor.ejemplo.txt` como **`servidor.txt`** (en la carpeta del proyecto). Por defecto contiene `localhost,1433`.
2. Ejecutar `ejecutar.bat` o, en NetBeans, **Run Project** (F6).
3. En la consola debe aparecer: `[Base de datos] Conectado a SQL Server: localhost,1433 / CocheraLosAngelesBD`.

Sin `servidor.txt` (o si la base no responde), la aplicación funciona **en memoria** con datos de ejemplo.

## 3. Usuarios de prueba

| Perfil | DNI | Contraseña | Nombre |
| :--- | :--- | :--- | :--- |
| Administrador | `11111111` | `admin123` | Administrador General |
| Cajero | `22222222` | `cajero123` | Carlos Ramírez Soto (turno abierto) |
| Cajero | `33333333` | `cajero123` | María Torres Vega |
| Cajero | `44444444` | `cajero123` | Lucía Mendoza Ríos |
| Cajero (inactivo) | `55555555` | `cajero123` | Jorge Vargas León (no puede entrar) |

## 4. Modelo de datos (3FN)

24 tablas agrupadas en 7 bloques:

| Bloque | Tablas |
|---|---|
| Seguridad | `ROL`, `USUARIO` |
| Ubigeo y sede | `DEPARTAMENTO`, `PROVINCIA`, `DISTRITO`, `SEDE` |
| Espacios | `ZONA`, `ESPACIO` |
| Catálogos | `TIPO_DOCUMENTO`, `TIPO_VEHICULO`, `TARIFA`, `MARCA`, `MODELO`, `METODO_PAGO` |
| Clientes y vehículos | `CLIENTE`, `TELEFONO_CLIENTE`, `VEHICULO` |
| Operación | `TURNO_CAJA`, `TICKET`, `ALQUILER_MENSUAL`, `PAGO`, `ANULACION` |
| Auditoría | `AUDITORIA_TARIFA`, `AUDITORIA_METODO_PAGO` |

```mermaid
erDiagram
    DEPARTAMENTO ||--o{ PROVINCIA : tiene
    PROVINCIA ||--o{ DISTRITO : tiene
    DISTRITO ||--o{ SEDE : ubica
    DISTRITO |o--o{ CLIENTE : domicilio
    SEDE ||--o{ ZONA : tiene
    ZONA ||--o{ ESPACIO : tiene
    TIPO_VEHICULO ||--|| TARIFA : precio
    TIPO_VEHICULO ||--o{ MODELO : clasifica
    TIPO_VEHICULO ||--o{ ESPACIO : admite
    MARCA ||--o{ MODELO : tiene
    MODELO ||--o{ VEHICULO : es
    TIPO_DOCUMENTO ||--o{ CLIENTE : identifica
    CLIENTE ||--o{ TELEFONO_CLIENTE : tiene
    CLIENTE |o--o{ VEHICULO : propietario
    CLIENTE ||--o{ TICKET : contrata
    VEHICULO ||--o{ TICKET : ingresa
    ESPACIO ||--o{ TICKET : ocupa
    ROL ||--o{ USUARIO : asigna
    USUARIO ||--o{ TURNO_CAJA : abre
    TURNO_CAJA ||--o{ TICKET : registra
    TURNO_CAJA ||--o{ PAGO : cobra
    METODO_PAGO ||--o{ PAGO : usa
    TICKET ||--o| ALQUILER_MENSUAL : "si es mensual"
    TICKET ||--o| PAGO : "se paga"
    TICKET ||--o| ANULACION : "se anula"
    USUARIO ||--o{ ANULACION : autoriza
    TARIFA ||--o{ AUDITORIA_TARIFA : audita
    PAGO ||--o{ AUDITORIA_METODO_PAGO : audita
```

### Decisiones de normalización
* **1FN:** nombres separados en `nombres`, `apellido_paterno`, `apellido_materno`; los teléfonos van en `TELEFONO_CLIENTE` (un cliente, varios teléfonos); la ubicación de texto libre se reemplazó por `ZONA` + `ESPACIO`.
* **3FN:** el modelo depende de la placa (`VEHICULO.modelo_id`), no del ticket; la tarifa se obtiene por placa → modelo → tipo → tarifa; distrito → provincia → departamento en tablas separadas; se eliminó la tabla `VENTA` y `PAGO.cliente_id` (eran derivables).
* **Columnas calculadas:** `PAGO.vuelto`, `TURNO_CAJA.diferencia`, `TURNO_CAJA.estado` y `nombre_completo`.
* **Se conservan a propósito:** `TICKET.estado` (lo usan los índices únicos filtrados), `TURNO_CAJA.efectivo_sistema` (foto del arqueo) y `PAGO.monto_total` (precio cobrado en ese momento).

## 5. Reglas de negocio (en la base y en Java)

* **Cobro por hora:** bloques de 12 h; menos de 12 h = tarifa base; después, 30 min de tolerancia y cada fracción de hora extra cuenta completa; el extra nunca supera la tarifa base (`fn_calcular_monto` y `Alquiler.calcularMonto()`).
* **Alquiler mensual:** 1 a 12 meses con **precio y 10 % de descuento pactados** al contratar (no cambian si sube la tarifa); el espacio queda reservado; si se excede, se cobra cada periodo de 30 días iniciado.
* **Espacios:** un espacio solo puede tener un vehículo dentro (índice único filtrado), debe ser del tipo del vehículo y estar activo.
* **Turnos:** un turno abierto por cajero; sin turno no se registra ni se cobra; el pago queda en el turno de quien cobra.
* **Integridad:** no se borran pagos (trigger); no se elimina un cliente con alquileres; cambios de tarifa y de método de pago quedan auditados.
* **Seguridad:** contraseñas con SHA-256; roles de base de datos `rol_cajero`, `rol_administrador`, `rol_auditor` y `rol_aplicacion` con `DENY` de escritura directa.

## 6. Estructura del proyecto

```
sql/             Scripts 01 a 07, backup_programado.bat y LEEME_SQL.md
  version_poo/   Scripts de la versión anterior (POO), para la migración
src/cochera/
├── modelo/      Usuario, Cliente, Telefono, Distrito, Zona, Espacio, Alquiler, AlquilerMensual,
│                Marca, Modelo, Tarifa, TurnoCaja, Pago, Venta…
├── datos/       ConexionSQL, PersistenciaSQL (llama a los procedimientos), BaseDatos, DatosIniciales
├── servicio/    Checkin, Checkout, Cliente, Espacio, Vehiculo, Turno, Cobros, Admin…
├── gui/         Formularios Swing (una pestaña por tarea, incluida PnlEspacios)
├── impresion/   Tickets de 58 mm simulados
├── vista/       Versión por consola
├── util/        Dinero, FechaUtil, Placa, Documento, Reloj, Texto
└── prueba/      Pruebas automáticas (PruebaSqlServer prueba todo contra SQL Server)
docs/            Informe, plantilla oficial, capturas y diagramas
```

## 7. Pruebas

| Prueba | Cómo se ejecuta | Resultado |
|---|---|---|
| Reglas en memoria (4 programas) | `java -cp "bin;lib\*" cochera.prueba.PruebaFlujoOperativo` (y las otras) | 112/112 |
| Integración con SQL Server | `java -Dcochera.base=CocheraLosAngelesBD_PRUEBA -Djava.library.path=lib -cp "bin;lib\*" cochera.prueba.PruebaSqlServer` (usar una base de prueba) | 31/31 |
| Requerimientos en SQL | `sql/07_consultas_y_pruebas.sql` | 15/15 |
| Permisos | `sql/05_seguridad.sql` | 13/13 |

## 8. Equipo de desarrollo (Grupo 3)

Curso: **Base de Datos** · Docente: Mg. Ing. Víctor Enemesio Dávila Rodríguez

* **Araujo Lazo, Pamela Lisette**
* **Cabrera Castillo, Nilton Manolo**
* **Castro Aguilar, Axel David**
* **Castro Reyes, Leslie Melanie**
* **Díaz Arias, José Joaquín**
