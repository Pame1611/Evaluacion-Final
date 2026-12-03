# Scripts SQL — Cochera Los Ángeles (Proyecto Final de Base de Datos)

Base de datos: **CocheraLosAngelesBD** (24 tablas en 3FN) · Servidor de prueba: SQL Server 2025 Express (`localhost\SQLEXPRESS`).

## Orden de ejecución en SSMS

| # | Archivo | Qué hace | ¿Se puede repetir? |
|---|---|---|---|
| 1 | `01_crear_base.sql` | **Borra y vuelve a crear** la base con las 24 tablas | Sí (vuelve a empezar de cero) |
| 2 | `02_programacion.sql` | 7 funciones, 8 vistas, 5 triggers y 30 procedimientos | Sí |
| 3 | `03_datos_iniciales.sql` | Catálogos, ubigeo, sede, zonas/espacios y datos de demostración | **No** (repetir 01 → 02 → 03) |
| 3′ | `04_migracion.sql` | **En lugar del 03**: pasa los datos de la base anterior `CocheraLosAngeles` | Solo sobre 01 + 02 recién ejecutados |
| 4 | `05_seguridad.sql` | Roles, permisos, usuarios de prueba y 13 pruebas con `EXECUTE AS` | Sí |
| 5 | `06_backup_restauracion.sql` | Backups FULL/DIFF/LOG, simulacro de restauración e historial | Sí |
| 6 | `07_consultas_y_pruebas.sql` | 11 consultas del informe y prueba de 15 requerimientos (se deshace) | Sí |

Cómo ejecutar cada uno: **File → Open → File…**, elegir el archivo, **no seleccionar texto** y pulsar **F5**.

Desde la consola (siempre con `-I`, si no fallan los índices filtrados):

```powershell
sqlcmd -S "localhost\SQLEXPRESS" -E -C -I -b -f 65001 -i 01_crear_base.sql
```

## Usuarios de la aplicación (datos de demostración)

| DNI | Contraseña | Rol |
|---|---|---|
| 11111111 | admin123 | Administrador |
| 22222222 | cajero123 | Carlos Ramírez Soto |
| 33333333 | cajero123 | María Torres Vega |
| 44444444 | cajero123 | Lucía Mendoza Ríos |
| 55555555 | cajero123 | Jorge Vargas León (inactivo) |

## Migración desde la versión POO (sección 5.7)

1. Si no tienes la base anterior, créala: `version_poo/01_crear_base.sql` y `version_poo/02_datos_de_prueba.sql`.
2. Ejecuta `01_crear_base.sql` y `02_programacion.sql` (**sin** el 03).
3. Ejecuta `04_migracion.sql`. Al final muestra: filas origen vs destino, nombres para revisar, teléfonos no migrados y los vehículos que quedaron en la zona `MIG`.

## Backups programados (SQL Server Express no tiene Agente SQL)

1. Ejecuta una vez `06_backup_restauracion.sql` (crea `dbo.sp_backup_ejecutar`).
2. Abre **PowerShell como administrador** y crea las 3 tareas (cambia la ruta si tu repositorio está en otra carpeta):

```powershell
schtasks /Create /TN "Cochera\Backup FULL" /TR "\"C:\REPOS\Evaluacion-Final\sql\backup_programado.bat\" FULL" /SC DAILY /ST 03:00 /RU SYSTEM /F
```
```powershell
schtasks /Create /TN "Cochera\Backup DIFF" /TR "\"C:\REPOS\Evaluacion-Final\sql\backup_programado.bat\" DIFF" /SC DAILY /ST 14:15 /RU SYSTEM /F
```
```powershell
schtasks /Create /TN "Cochera\Backup LOG" /TR "\"C:\REPOS\Evaluacion-Final\sql\backup_programado.bat\" LOG" /SC DAILY /ST 06:00 /RI 30 /DU 17:30 /RU SYSTEM /F
```

3. Probar una tarea ahora: `schtasks /Run /TN "Cochera\Backup FULL"` y revisar `sql/backup_bitacora.log`.
4. Los archivos quedan en `C:\Program Files\Microsoft SQL Server\MSSQL17.SQLEXPRESS\MSSQL\Backup` y se borran a los 14 días.

> La cuenta `SYSTEM` puede entrar a SQL Server Express porque es administradora local. Si en otra PC falla con "Login failed", ejecuta la tarea con tu usuario de Windows en lugar de `/RU SYSTEM`.
