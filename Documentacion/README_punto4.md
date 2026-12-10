# JIGLEMA · Punto 4: integraciones y pruebas

**Estado: código escrito, falta la ejecución real.** Los scripts de aceptación y concurrencia no se han corrido todavía en SQL Server. La sección 5 explica cómo generar la evidencia.

## 1. Aplicación mínima

Está en `Aplicacion/` (Python y Streamlit). La primera pantalla es el catálogo, con búsqueda por nombre y filtros por marca, categoría y precio. La segunda es el CRUD de MARCAS con baja lógica. Cada acción ejecuta un SP y muestra el EXEC usado. Los errores del SP se muestran con su número y mensaje. Instalación, tabla de SP por acción y permisos: `Aplicacion/README.md`.

## 2. Power BI

El `.pbix` ya se conecta en modo Importar con `EXEC dbo.usp_R3_VentasMensualesMarca @Anio = 2026;`. En `PowerBI/interpretacion_y_cotejo.md` está lo que falta agregar en Desktop (pregunta como título, ejes con unidad, período y dos frases), la interpretación propuesta y los pasos para cotejar el total con SQL Server. `PowerBI/permisos_minimos_powerbi.sql` deja al usuario de Power BI solo con EXECUTE.

## 3. Datos reproducibles

La carga del script 05 se hace con SP y cumple los mínimos del enunciado:

| Requisito | Mínimo | Carga 05 |
|---|---|---|
| Marcas | 10 | 10 |
| Categorías | 10 | 10 |
| Productos | 50 | 50 (130 SKU) |
| Clientes | 20 | 20 |
| Pedidos | 30 | 36 (31 válidos, 5 cancelados) |
| Clientes con dos pedidos o más | 15 | 16 |
| Productos por pedido | 1 a 8 | 1 a 8 |
| Promociones | 5 | 5 (2 vigentes, 2 vencidas, 1 futura) |
| Reseñas | 20 | 20 |
| Varios meses y uno sin ventas | Sí | Enero a noviembre de 2026; marzo sin ventas |
| Clientes sin compras | Sí | 4 (clientes 17 a 20) |
| Movimientos que concilian con el stock | 30 | 286; control 5 de A5 en 0 |

## 4. Pruebas de aceptación

`SQL/SQL_Server/07f_pruebas_aceptacion.sql` corre los casos 1 a 8 y la verificación final. La prueba de dos sesiones está en los cuatro archivos `07g_concurrencia_*.sql`. Cada caso guarda estado inicial, acción, esperado y obtenido. No se revisa solo el mensaje de error: también se comprueban stock, pedidos, pagos, movimientos e historial.

`07f` deja datos de prueba (un pedido, una variante, movimientos y filas de auditoría). Por eso va al final y en una copia de pruebas. Los SP de compra y cancelación hacen ROLLBACK de toda la transacción cuando fallan, así que no se pueden envolver en una transacción externa para deshacer la prueba.

| # | Caso | Estado inicial | EXEC o acción | Esperado | Obtenido |
|---|---|---|---|---|---|
| 1 | Compra válida | Cliente 1-1037-2011 sin carrito; SKU con más stock | `usp_Carrito_AgregarLinea` (x2) y `usp_Pedido_Comprar` | Pedido Confirmado, 1 línea, pago Aprobado igual al total, stock −2, salida −2, historial de 2 filas, carrito Convertido | Pendiente |
| 2a | SKU sin stock al carrito | Variante ACEP-SIN-STOCK con stock 0 | `usp_Carrito_AgregarLinea` | Error 50004 y ninguna línea en el carrito | Pendiente |
| 2b | Compra sin stock | Carrito con 1 unidad; luego el stock se agota por merma | `usp_Pedido_Comprar` | Error 50004; 0 pedidos y 0 salidas nuevas; stock en 0; carrito sigue Activo | Pendiente |
| 3 | Dos productos, uno agotado | Carrito con 2 SKU; se agota uno | `usp_Pedido_Comprar` | Error 50004 que nombra el SKU agotado; 0 pedidos; el stock del otro SKU no cambia | Pendiente |
| 4 | Cancelación y segundo intento | Pedido del caso 1, Confirmado | `usp_Pedido_Cancelar` dos veces | 1.ª: Cancelado, stock +2, pago Reembolsado. 2.ª: error 50004, stock igual, 1 solo movimiento de cancelación | Pendiente |
| 5 | Transiciones inválidas | Un pedido Entregado, uno Enviado y uno Confirmado | Entregado → Preparando; cancelar el Enviado; Confirmado → Entregado | Tres errores 50004; estados e historial sin cambio | Pendiente |
| 6 | Cambio de precio | Producto de la primera línea del pedido 1 | `usp_Producto_Actualizar` con precio +5 | Catálogo con el precio nuevo; líneas históricas y ventas totales iguales; 1 fila de auditoría | Pendiente |
| 7 | Duplicados | Reseña, marca y SKU que ya existen | `usp_Resena_Crear`, `usp_Marca_Crear`, `usp_Variante_Crear` | Tres errores 50003; conteos sin cambio | Pendiente |
| 8 | Trigger sobre varias filas | 3 productos activos | Un solo `UPDATE` de Costo + 0,01; intento de editar HISTORIAL y de borrar MOVIMIENTOS | 3 filas de auditoría con valor anterior, nuevo, fecha, login y usuario; los otros dos intentos dan 50004 | Pendiente |
| 9 | Saldos finales | 36 pedidos al inicio | `usp_A5_CalidadDatos` y consultas de control | 1 pedido nuevo; 0 pedidos sin líneas o sin pago; stock igual a la suma de movimientos; 0 negativos | Pendiente |
| 10 | Dos compras simultáneas de la última unidad | ACEP-ULTIMA-UNIDAD con stock 1 en dos carritos | Sesión A compra con `@DemoraPrueba = '00:00:15'`; sesión B compra mientras A espera | A aceptada; B rechazada con 50004 después de esperar; 1 pedido, stock 0, 1 salida, carrito de B sigue Activo | Pendiente |

En el caso 6 se restaura el precio original al final. En el 8 el `UPDATE` directo es un dato de prueba para disparar el trigger, y también se revierte con otro `UPDATE`.

### Cómo correr la prueba de concurrencia a mano (SSMS)

1. Ejecutar `07g_concurrencia_1_preparar.sql`. Debe mostrar stock 1 y dos carritos con la unidad.
2. Abrir una ventana nueva y ejecutar `07g_concurrencia_2_sesion_A.sql`. Queda esperando 15 segundos con el stock bloqueado.
3. Antes de que pasen los 15 segundos, en otra ventana (otra sesión), ejecutar `07g_concurrencia_3_sesion_B.sql`. B queda en espera hasta que A termina.
4. Ejecutar `07g_concurrencia_4_verificar.sql`. Debe dar PASS y mostrar el pedido y los movimientos de esa variante.

Funciona porque `usp_Pedido_Comprar` bloquea las filas de INVENTARIO con `UPDLOCK, HOLDLOCK` en orden de `IdVariante` antes de validar el stock. B no puede leer el stock hasta que A confirma, y cuando lo lee ya está en 0.

## 5. Generar la evidencia real

**Opción A, GitHub Actions.** El flujo `.github/workflows/validacion-sql-punto3-4.yml` corre `SQL/SQL_Server/08b_validacion_punto3_4.py` en un SQL Server 2019 Developer temporal. Instala todo (01 a 06b), corre 07, 07b y 07d, exporta los CSV de A1 a A5, prueba los permisos del rol de extracciones y del usuario de la app, corre 07f, hace la compra simultánea con dos conexiones reales y ejecuta la verificación y `DBCC CHECKDB`. Se activa con un push que toque `SQL/SQL_Server/` o desde la pestaña Actions (Run workflow). El artefacto `JIGLEMA-puntos-3-4-<n>` trae logs, CSV y `resultado.json`.

**Opción B, SSMS.** En una copia de pruebas: 01 a 06, 06b, 07, 07b, 07d, 07f y los cuatro 07g en orden. Guardar la salida de cada uno (Resultados en texto o captura) y pasar la columna Obtenido a la tabla de arriba.
