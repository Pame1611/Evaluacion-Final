# Sistema de Gestión – Cochera Los Ángeles

## Introducción y alcance

La gestión diaria de un estacionamiento implica registrar continuamente entradas y salidas de vehículos, calcular montos según el tiempo de permanencia y la categoría vehicular, emitir comprobantes y cuadrar el dinero recaudado al final de cada turno. 

Tradicionalmente, la Cochera Los Ángeles realizaba estos procesos de forma manual en papel, lo que generaba cinco problemas operativos principales:
* **Control vehicular:** Dificultad para rastrear estancias prolongadas y consultar rápidamente por placa o número de ticket.
* **Tarificación:** Errores de cálculo manual del monto según el tiempo de permanencia y el tipo de vehículo.
* **Cobros:** Falta de vinculación ordenada entre cada ticket y su medio de pago (Efectivo, Yape o Plin).
* **Turnos y arqueo:** Descuadres frecuentes al contrastar el efectivo físico con lo recaudado durante el turno y en el corte diario.
* **Supervisión y datos:** Ausencia de historial estructurado, control de accesos por rol y reportes consolidados.

Este proyecto surge para reemplazar el control manual por una plataforma digital ordenada, trazable y fácil de usar para personal con cualquier nivel de experiencia tecnológica.

### Objetivo general
Automatizar el registro de vehículos, el cálculo de tarifas, el cobro de salidas y el control de caja por turnos de la Cochera Los Ángeles, mejorando la precisión operativa, la transparencia hacia los conductores y la supervisión administrativa.

### Alcance por perfil

El sistema separa las operaciones en dos perfiles de usuario con permisos diferenciados:

#### Perfil Empleado (Cajero)
* **Gestión de Turno de Caja:** Apertura obligatoria de turno antes de operar (máximo un turno abierto a la vez por empleado), cierre de turno con declaración de efectivo físico y cálculo automático de diferencias (arqueo).
* **Registro de Entrada (Check-in):** DNI del cliente (se registra si es nuevo), placa, marca y modelo en combos ("Desconocido" por defecto), tipo de vehículo (obligatorio) y modalidad por hora o por mes. Genera automáticamente un código único con formato `TK-AAAA-NNNNNN` y un ticket térmico simulado de 58 mm.
* **Monitoreo en Vivo (Autos dentro):** Visualización en tiempo real de los vehículos estacionados (actualización automática cada 5 segundos) con alertas visuales según el tiempo transcurrido:
  * **OK:** Menos de 10 horas.
  * **POR VENCER:** Entre 10 horas y menos de 12 horas.
  * **+12H:** 12 horas o más.
  * En los alquileres por mes: **MENSUAL**, **POR VENCER (MES)** en los últimos 3 días y **+MES VENCIDO**.
* **Salida y Cobro (Check-out):** Búsqueda por placa, código de ticket o DNI del cliente, desglose automático del tiempo y monto a pagar, selección de método de pago (`Efectivo`, `Yape`, `Plin`), cálculo de vuelto en efectivo y emisión del ticket de salida (comprobante interno simulado, con subtotal, descuento y total). Impide cobrar un ticket que ya fue pagado o anulado.

#### Perfil Administrador
* **Supervisión y Reportes:** Resumen diario de ingresos, vehículos dentro, distribución por método de pago, revisión de turnos cerrados y generación del **Cierre General de 2 PM**.
* **Gestión de Pagos:** Consulta histórica por rango de fechas, corrección del método de pago y anulación de registros (conservando siempre la trazabilidad histórica).
* **Mantenimiento de Tarifario:** Visualización y actualización de la tarifa base por bloque de 12 h, el sobrecargo por hora extra y la tarifa mensual de cada tipo de vehículo, y registro de tipos nuevos (con validación contra valores negativos).
* **Gestión de Usuarios:** Registro de empleados con DNI y contraseña.
* **Clientes, marcas y modelos:** CRUD de clientes con sus ventas, y mantenimiento de marcas, modelos y tipos de vehículo.
* **Alquiler mensual:** Consulta de alquileres por mes por cliente con el 10% de descuento por vehículo.
* **Exportación de Datos:** Generación de reportes de ventas en formato `.csv` (una fila por cobro y fila de total, compatible con Excel) y simulación de tickets térmicos en archivo `.txt`.

### Responsabilidad social y ética
* **Ecoeficiencia:** Digitalización de registros para reducir el uso de cuadernos e impresión opcional de tickets físicos.
* **Transparencia:** El conductor conoce su hora de ingreso, tiempo exacto y desglose tarifario antes de efectuar el pago.
* **Privacidad y Marco Legal:** Protección de contraseñas mediante hash `SHA-256` y almacenamiento mínimo de datos personales en concordancia con la Ley de Protección de Datos Personales (Ley N.° 29733). Los comprobantes son notas de venta (serie `NV01`, por ejemplo `NV01-000001`) con correlativo simulado para control interno.

---

## 1. Requisitos

| Programa | Versión | Para qué |
| :--- | :--- | :--- |
| **JDK** (Java Development Kit) | 8 o superior (recomendado 17 o 21) | Compilar y ejecutar. NetBeans 17+ ya trae un JDK. |
| **Apache NetBeans** | 12 o superior | Abrir el proyecto, editar los formularios y ejecutar. |
| **SQL Server** + **SSMS** *(opcional)* | 2019 o superior (Express sirve) | Base de datos del proyecto (se conecta en un PR aparte, ver sección 3). |
| **Driver JDBC de SQL Server** *(opcional)* | `mssql-jdbc` 12.x | Conectar Java con SQL Server. |

Comprueba el JDK con:

```
java -version
javac -version
```

## 2 Diagrama UML

```mermaid
erDiagram
    USUARIO {
        string id PK
        string dni UK
        string password_hash
        string nombre_completo
        string rol "ADMIN | EMPLEADO"
        datetime creado_en
    }

    CLIENTE {
        string dni PK
        string nombre_completo
        string telefono
        datetime creado_en
    }

    MARCA {
        int id PK
        string nombre
    }

    TARIFA {
        int id PK
        string tipo_vehiculo
        double costo_base
        double sobrecargo_hora
        double tarifa_mensual
    }

    MODELO {
        int id PK
        string nombre
        int marca_id FK
        int tarifa_id FK
    }

    TURNO_CAJA {
        string id PK
        string empleado_id FK
        datetime fecha_apertura
        datetime fecha_cierre
        string estado "ABIERTO | CERRADO"
        double efectivo_declarado
        double diferencia_caja
    }

    ALQUILER {
        string id PK
        string placa
        string codigo_barras UK
        datetime hora_entrada
        datetime hora_salida
        string estado "EN_CURSO | PAGADO | ANULADO"
        string tipo_alquiler "POR_HORA | MENSUAL"
        int tarifa_id FK
        string cliente_dni FK
        string empleado_id FK
        int modelo_id FK
    }

    ALQUILER_MENSUAL {
        string alquiler_id PK, FK
        datetime fecha_fin
        double descuento
        int dias_por_mes
    }

    PAGO {
        string id PK
        string alquiler_id FK
        string turno_id FK
        double monto_total
        datetime creado_en
        string metodo_pago "EFECTIVO | YAPE | PLIN"
    }

    VENTA {
        string id PK
        string cliente_dni FK
        string alquiler_id FK
        string pago_id FK
    }

    USUARIO ||--o{ ALQUILER : "registra"
    USUARIO ||--o{ TURNO_CAJA : "opera"
    CLIENTE ||--o{ ALQUILER : "pertenece a"
    CLIENTE ||--o{ VENTA : "emite"
    MARCA ||--o{ MODELO : "pertenece a"
    TARIFA |o--o{ MODELO : "clasifica"
    TARIFA ||--o{ ALQUILER : "aplica"
    MODELO ||--o{ ALQUILER : "asocia"
    ALQUILER ||--o| ALQUILER_MENSUAL : "extiende"
    ALQUILER ||--o| PAGO : "cobra"
    ALQUILER ||--o| VENTA : "consolida"
    TURNO_CAJA ||--o{ PAGO : "se registra en"
    PAGO ||--o| VENTA : "incluye"
```  

## 3. Usuarios y datos de prueba

| Perfil | DNI | Contraseña | Nombre |
| :--- | :--- | :--- | :--- |
| Administrador | `11111111` | `admin123` | Administrador General |
| Cajero (vendedor) | `22222222` | `cajero123` | Carlos Ramírez |
| Cajero (vendedor) | `33333333` | `cajero123` | Maria Torres |

## 4. Reglas de negocio

* **Cobro por hora (bloques de 12 h)** – `Alquiler.calcularMonto()`:
  1. Menos de 12 horas: paga la **tarifa base** de su tipo de vehículo.
  2. Pasadas las 12 horas hay **30 minutos de tolerancia** gratis.
  3. Desde el minuto 31, cada fracción de hora se cobra como **hora extra** completa (sobrecargo del tipo).
  4. **Tope:** las horas extra nunca superan una tarifa base; cada 12 horas completas se cobra otro bloque.
  Ej.: Auto (base S/ 6.00, hora extra S/ 1.00): 11h59 → S/ 6.00; 12h30 → S/ 6.00; 12h31 → S/ 7.00; 15h → S/ 9.00; 25h → S/ 13.00.
* **Alquiler por mes** – `AlquilerMensual` **hereda** de `Alquiler` y **redefine** `calcularMonto()`: tarifa mensual del tipo × 0.90. El 10% se aplica **por vehículo**: un cliente con 2 autos de S/ 200.00 paga S/ 360.00. Guarda fecha de inicio y de fin (30 días); si se pasa del mes se cobra otro mes. El cobro por bloques de 12 h no cambia.
* **Cliente y venta** – Cada entrada pide el DNI del cliente (8 dígitos) y lo registra si es nuevo. Cada cobro genera una **venta** con el DNI del cliente como llave foránea; no hay venta sin cliente y no se elimina un cliente con ventas.
* **Marca y modelo** – Combo de marca y combo de modelo filtrado por la marca; por defecto "Desconocido". Cada modelo tiene su tipo de vehículo, del que sale la tarifa.
* **Turnos y caja** – Sin turno abierto no se registra ni se cobra. El pago queda en el turno de quien cobra. Al cerrar: diferencia = efectivo declarado − efectivo del sistema (Yape y Plin no entran).
* **Alertas** – Por hora: OK (< 10 h), POR VENCER (10 h a < 12 h), +12H. Por mes: MENSUAL, POR VENCER (MES) en los últimos 3 días y +MES VENCIDO.
* **Seguridad** – Contraseñas con hash SHA-256; solo el administrador crea cuentas y ve Mantenimiento (tarifario, usuarios, clientes, marcas y modelos).

## 5. Estructura del proyecto

```
src/cochera/
├── modelo/      Usuario, Empleado, Administrador, Cliente, Venta, Alquiler, AlquilerMensual,
│                TipoAlquiler, Marca, Modelo, Tarifa, TurnoCaja, Pago
├── datos/       BaseDatos (en memoria, con llaves primarias y foráneas) y DatosIniciales
├── servicio/    Autenticacion, Checkin, Checkout, Cliente, Venta, Vehiculo, AlquilerMensual,
│                Turno, Cobros, Monitoreo, Admin y ExportadorCSV
├── dto/         Resultados y reportes (ResultadoTarifa, CierreGeneral, KpiHoy...)
├── impresion/   Tickets de 58 mm (TicketEntrada, TicketSalida) e impresoras simuladas
├── gui/         Formularios NetBeans (FrmLogin, FrmPrincipal y una pestaña JPanel por tarea)
├── vista/       Menús de la versión por consola
├── util/        Dinero, FechaUtil, Placa, Dni, Reloj, Texto
└── prueba/      Pruebas automáticas
docs/            Manual de usuario, pruebas manuales, documento técnico, capturas y diagramas
```


## 6. Equipo de desarrollo (Grupo 3)

Estudiantes de Ingeniería de Sistemas Computacionales – Universidad Privada del Norte (UPN), Trujillo – Perú. Curso: Técnicas de Programación Orientada a Objetos.

* **Araujo Lazo, Pamela Lisette**
* **Cabrera Castillo, Nilton Manolo**
* **Castro Aguilar, Axel David**
* **Castro Reyes, Leslie Melanie**
* **Obeso Guarniz, Marcos Diego**
* **Palacios Alzamora, Oskar Alonso**
