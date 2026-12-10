# JIGLEMA · Punto 3: cinco extracciones para ciencia de datos

**Estado: código escrito, falta la ejecución real en SQL Server.** Los valores esperados se calcularon de forma independiente a partir del script 05 (ver sección 6). Para obtener la evidencia real se ejecuta `08b_validacion_punto3_4.py` en GitHub Actions o se corren los scripts a mano en SSMS (sección 7). Hasta que eso pase, ningún resultado de este documento debe presentarse como salida del motor.

## 1. Archivos

| Archivo | Función |
|---|---|
| `SQL/SQL_Server/06b_extracciones_analiticas.sql` | Cinco SP (A1 a A5) y el rol `rol_extracciones_analiticas`. |
| `SQL/SQL_Server/07d_pruebas_extracciones.sql` | Comprobaciones con esperado, obtenido y PASS/FAIL. Los datos aislados se revierten con ROLLBACK. |
| `SQL/SQL_Server/07e_ejemplos_EXEC_extracciones.sql` | Un EXEC por extracción y la forma de exportar el CSV. |
| `Documentacion/referencia_punto3/calcular_referencia_punto3.py` | Reproduce la carga 05 en Python y calcula los valores esperados. |
| `Documentacion/referencia_punto3/referencia_punto3.json` | Valores esperados de A1 a A5. No es una salida de SQL Server. |
| `Documentacion/referencia_punto3/muestras_referencia/*.csv` | Muestras calculadas desde 05, mientras no existan las exportaciones reales. |

Se instalan después del 06. No modifican tablas, vistas, datos ni SP de otros integrantes. `07d` se ejecuta sobre la carga original, antes de `07f`, porque `07f` sí agrega pedidos de prueba.

## 2. Reglas comunes

- Cada SP devuelve una sola tabla, con encabezados y sin filas de subtotales.
- Venta: una línea de `vw_VentasLinea`, o sea, de un pedido cuyo estado tiene `EsVenta = 1` (Confirmado, Preparando, Enviado o Entregado). Es la misma regla de R1 a R10. A3 es la excepción: evalúa el estado que tenía el pedido en la fecha de corte.
- Ingreso neto de una línea = `Cantidad × (PrecioUnitario − DescuentoUnitario)`, con los valores guardados en la línea. Ya está en `SubtotalLinea`. No incluye envío.
- Fechas como `DATE` o `DATETIME2` y montos como `DECIMAL`. No se agregan símbolos de moneda. La carga no define moneda, así que los montos van en unidades monetarias (u.m.).
- `@Desde` y `@Hasta` incluyen el día completo. `NULL` significa sin límite.
- No se entrega nombre ni correo del cliente, solo `IdCliente`.
- Parámetros tipados. Ningún SP arma SQL con texto que venga del usuario.

## 3. Extracciones

### A1 · Detalle de ventas en formato plano

**Granularidad:** una fila por línea vendida. **Clave:** `IdLinea` (es `IdDetalle`). La pareja `IdPedido + SKU` también es única por la restricción `UQ_DETALLE_PEDIDO_Pedido_Variante`.

```sql
EXEC dbo.usp_A1_DetalleVentas @Desde = '20260101', @Hasta = '20261231';
```

| Columna | Tipo | Unidad o significado | NULL |
|---|---|---|---|
| IdPedido | INT | Pedido | No |
| IdLinea | INT | Línea del pedido | No |
| FechaPedido | DATETIME2(7) | Fecha y hora de la compra | No |
| FechaVenta | DATE | Día de la compra | No |
| EstadoPedido | VARCHAR(20) | Estado actual (siempre de venta) | No |
| IdCliente | INT | Cliente, sin datos personales | No |
| SKU | VARCHAR(40) | Variante vendida (producto, talla y color) | No |
| IdProducto | INT | Producto comercial | No |
| IdCategoria, Categoria | INT, VARCHAR(80) | Categoría actual del producto | No |
| IdMarca, Marca | INT, VARCHAR(80) | Marca actual del producto | No |
| Cantidad | INT | Unidades | No |
| PrecioUnitario | DECIMAL(12,2) | u.m. por unidad, precio histórico | No |
| DescuentoUnitario | DECIMAL(12,2) | u.m. por unidad, histórico (0 si no hubo) | No |
| DescuentoLinea | DECIMAL(12,2) | Cantidad × DescuentoUnitario | No |
| IngresoNeto | DECIMAL(12,2) | u.m., sin envío | No |
| IdProductoPromocion | INT | Promoción aplicada | Sí: la línea no tuvo promoción |

**Esperado con la carga 05:** 112 filas, 112 claves distintas, 175 unidades y 7 231,13 u.m. Esa suma es la misma de R4 para 2026.

**Prueba (07d, A1-1 a A1-3):** la clave no se repite, la suma neta del año es igual a la de R4, cada mes concilia con R4 (ventas y pedidos distintos) y todas las líneas cumplen la fórmula de ingreso.

### A2 · Serie mensual en formato largo

**Granularidad:** una fila por mes del año y categoría. **Clave:** `(inicio_mes, id_categoria)`. **Parámetro:** `@Anio INT`, de 1 a 9998.

```sql
EXEC dbo.usp_A2_SerieMensualCategoria @Anio = 2026;
```

| Columna | Tipo | Unidad o significado | NULL |
|---|---|---|---|
| inicio_mes | DATE | Primer día del mes | No |
| id_categoria | INT | Categoría | No |
| unidades | INT | Unidades vendidas en el mes | No, 0 si no hubo ventas |
| ingreso_neto | DECIMAL(28,2) | u.m., sin envío | No, 0 si no hubo ventas |

Los doce meses se generan con una tabla de valores y se cruzan (`CROSS JOIN`) con todas las categorías del catálogo, activas o no. Así aparecen las combinaciones sin ventas. Se incluyen las inactivas porque la baja lógica no borra ventas pasadas. El modelo no guarda desde cuándo está vigente cada categoría, entonces no se puede filtrar por vigencia dentro del año.

**Esperado:** 120 filas (12 × 10), 68 con ventas, marzo con 10 filas en cero, 175 unidades y 7 231,13 u.m.

**Contraste con R2:** R2 es ancha: 20 filas (una por cliente) y una columna por categoría. Sirve para leerla o pegarla en un informe, pero si se agrega una categoría cambia el número de columnas. A2 es larga: 120 filas de 4 columnas fijas. Ese formato es el que esperan pandas, R o Power BI para filtrar, agrupar o graficar series, y una categoría nueva solo agrega filas. La prueba A2-3 comprueba que el total de cada categoría es igual en las dos formas.

### A3 · Perfil de clientes a una fecha de corte

**Granularidad:** una fila por cliente registrado hasta el final del día de corte. **Clave:** `IdCliente`. **Parámetro:** `@FechaCorte DATE`, obligatorio.

```sql
EXEC dbo.usp_A3_PerfilClientesCorte @FechaCorte = '20260630';
```

| Columna | Tipo | Unidad o significado | NULL |
|---|---|---|---|
| FechaCorte | DATE | Fecha de la foto | No |
| IdCliente | INT | Cliente | No |
| FechaRegistro | DATE | Día de registro | No |
| DiasDesdeRegistro | INT | Días calendario hasta el corte | No |
| DiasDesdeUltimaCompra | INT | Días calendario entre la última compra y el corte | Sí: no había comprado al corte |
| NumeroPedidos | INT | Pedidos válidos al corte | No, 0 sin compras |
| MontoAcumulado | DECIMAL(28,2) | u.m. netas, sin envío | No, 0 sin compras |

**Cómo se evita usar información posterior al corte.** Se toman solo pedidos con fecha hasta el corte. Además, el estado de cada pedido se busca en `HISTORIAL_ESTADOS_PEDIDO`: se usa el último cambio registrado hasta el corte y no el estado actual. Con el estado actual, un pedido cancelado después del corte desaparecería del perfil, y eso es usar un dato que en esa fecha no existía. En la carga 05 pasa con el pedido 4: se compró el 8 de febrero y se canceló el 9. Al corte del 8 de febrero sí cuenta para el cliente 3 (1 pedido, 86,00 u.m., 0 días). Al corte del 30 de junio ya no cuenta.

**Esperado:** al 2026-06-30, 16 clientes, 4 sin compras, 13 pedidos y 3 211,50 u.m. Al 2026-02-08, 10 clientes, 4 pedidos y 485,50 u.m.

**Prueba exigida (07d, A3-3):** se hace una compra real con `usp_Carrito_AgregarLinea` y `usp_Pedido_Comprar` dentro de una transacción. El perfil al 2026-06-30 queda idéntico (0 filas distintas). Para mostrar que la prueba sí detecta cambios, el perfil con corte de hoy sí suma un pedido al cliente 1. Al final se hace ROLLBACK.

### A4 · Canasta de productos

**Granularidad:** una fila por par de SKU distintos que aparecen juntos en al menos `@MinPedidos` pedidos válidos. **Clave:** `(SKU_A, SKU_B)` con `SKU_A < SKU_B`. **Parámetros:** `@Desde`, `@Hasta` y `@MinPedidos` (por defecto 1).

```sql
EXEC dbo.usp_A4_CanastaParesSKU;
EXEC dbo.usp_A4_CanastaParesSKU @MinPedidos = 2;
```

| Columna | Tipo | Significado | NULL |
|---|---|---|---|
| SKU_A | VARCHAR(40) | SKU menor del par | No |
| SKU_B | VARCHAR(40) | SKU mayor del par | No |
| PedidosConPar | INT | Pedidos distintos que tienen los dos SKU | No |

La comparación `SKU_A < SKU_B` usa la intercalación binaria `Latin1_General_BIN2`. Así el orden no depende de la configuración del servidor y nunca aparece A–B y B–A. Primero se toma `DISTINCT IdPedido, SKU`, por eso se cuenta presencia y no unidades.

**Esperado:** 202 pares. La suma de `PedidosConPar` es 203 y coincide con un cálculo directo sobre las tablas (suma de n·(n−1)/2 por pedido). Solo el par `CMS03-BEI-L` + `JEA02-GRI-S` se repite en dos pedidos.

**Prueba exigida (07d, A4-2):** se inserta un pedido aislado con 3 SKU, uno con 5 unidades, en una fecha sin ventas (2025-06-15). A4 devuelve exactamente 3 pares, cada uno con 1 pedido. Luego se hace ROLLBACK.

### A5 · Calidad de datos

**Granularidad:** una fila por control. **Clave:** `IdControl`. Sin parámetros.

```sql
EXEC dbo.usp_A5_CalidadDatos;
```

| Columna | Tipo | Significado | NULL |
|---|---|---|---|
| IdControl | INT | Número del control | No |
| Control | VARCHAR(60) | Nombre | No |
| Poblacion | VARCHAR(150) | Qué registros se evalúan | No |
| RegistrosEvaluados | INT | Tamaño de la población | No |
| RegistrosConIncidencia | INT | Registros que fallan el control | No |
| PorcentajeIncidencia | DECIMAL(7,4) | Incidencias × 100 / evaluados | Sí: no hay registros que evaluar |
| ProtegidoPor | VARCHAR(150) | Restricción que impide el error | Sí: ninguna restricción lo impide |

| # | Control | Población | Incidencia | Protegido por | Esperado |
|---|---|---|---|---|---|
| 1 | SKU duplicado | Todas las variantes | SKU que, sin espacios y en mayúscula, aparece más de una vez | `UQ_VARIANTES_PRODUCTO_SKU` | 0 / 130 |
| 2 | Categoría ausente | Todos los productos | `IdCategoria` nulo o sin fila en CATEGORIAS | NOT NULL + FK | 0 / 50 |
| 3 | Total que no concilia | Todos los pedidos, también cancelados | Subtotal o descuento distinto de la suma de sus líneas, o Total distinto de Subtotal − Descuento + Envío | Ninguna | 0 / 36 |
| 4 | Stock negativo | Filas de INVENTARIO | `StockActual < 0` | `CK_INVENTARIO_StockActual` | 0 / 130 |
| 5 | Stock vs. movimientos | Filas de INVENTARIO | Stock distinto de la suma de sus movimientos | Ninguna | 0 / 130 |
| 6 | Pedido válido sin líneas | Pedidos con `EsVenta = 1` | Pedido sin filas en DETALLE_PEDIDO | Ninguna | 0 / 31 |

En los controles 1, 2 y 4 un cero es esperado, porque la restricción no deja guardar el error. En el control 3 el CHECK de PEDIDOS solo obliga a que Total cuadre con Subtotal, Descuento y Envío. Nada impide que el Subtotal del encabezado difiera de sus líneas, así que ahí el control es la única defensa. Los controles 5 y 6 se agregaron porque también pueden fallar sin que una restricción lo detenga.

**Defectos demostrados sin desactivar restricciones (07d):**

- A5-2: dentro de una transacción se suben en 10 el Subtotal y el Total del pedido 1. El CHECK lo acepta porque Total sigue cuadrando, pero ya no coincide con las líneas. A5 reporta 1/36 = 2,7778 %. ROLLBACK.
- A5-3: se suma 1 al stock de una variante sin registrar movimiento. A5 reporta 1/130 = 0,7692 %. ROLLBACK.
- A5-4: se intenta guardar un SKU repetido, un stock de −1 y un producto sin categoría. Las restricciones responden con los errores 2627, 547 y 515. Cada intento va en su propia transacción revertida.
- A5-5: en una tabla temporal se cargan `CAM01-ROJ-XL`, `' cam01-roj-xl '` y `CAM01-ROJ-XS`. La misma regla del control 1 marca 2 de 3 (66,6667 %). Con la tabla vacía, el porcentaje es NULL.

## 4. Técnicas usadas

| Técnica | Dónde |
|---|---|
| Función de ventana | A5, `COUNT(*) OVER (PARTITION BY ...)` para detectar SKU repetidos |
| `CROSS APPLY` con `TOP (1)` | A3, último estado de cada pedido hasta el corte |
| `EXISTS` | A3, montos solo de pedidos válidos |
| `CROSS JOIN` para completar combinaciones | A2, meses × categorías |
| Autounión con `HAVING` | A4, pares por pedido y filtro `@MinPedidos` |
| Agregación condicional | A5, conteo de incidencias |

## 5. Comprobaciones de 07d

| Caso | Esperado | Obtenido |
|---|---|---|
| 0 Tipos nativos, A1 sin datos personales | 14 columnas con el tipo esperado; 0 columnas de nombre o correo | Pendiente de ejecución |
| A1-1 Clave única | 112 filas, 112 IdLinea distintos | Pendiente |
| A1-2 Suma = R4 | 7 231,13 en A1 y en R4 | Pendiente |
| A1-3 Conciliación mensual | 0 meses distintos; 0 líneas fuera de la fórmula | Pendiente |
| A2-1 Combinaciones | 120 filas, 0 NULL, marzo en cero | Pendiente |
| A2-2 Totales | 7 231,13 u.m.; 175 unidades | Pendiente |
| A2-3 A2 frente a R2 | 0 categorías con monto distinto | Pendiente |
| A3-1 Corte 2026-06-30 | 16 clientes; 4 sin compras con NULL/0/0; 13 pedidos; 3 211,50 | Pendiente |
| A3-2 Corte 2026-02-08 | 10 clientes; 4 pedidos; 485,50; cliente 3 = 0/1/86,00 | Pendiente |
| A3-3 Compra posterior | 0 filas distintas al corte | Pendiente |
| A4-1 Pares | 202 pares; suma 203 = cálculo directo; 0 espejos | Pendiente |
| A4-2 Pedido de 3 SKU | 3 pares de 1 pedido cada uno | Pendiente |
| A5-1 Base cargada | Seis controles en 0 | Pendiente |
| A5-2 a A5-5 | Ver sección 3 | Pendiente |
| Z Base intacta | 36 pedidos; 0 carritos activos | Pendiente |

El script imprime esta misma tabla con la columna Obtenido llena y termina con error si algún caso queda en FAIL. Después de ejecutarlo, copiar aquí la columna Obtenido o adjuntar el log.

## 6. Referencia independiente y muestras CSV

`calcular_referencia_punto3.py` lee el script 05 como texto y repite la carga en Python con aritmética `Decimal`: precios, promociones vigentes al cargar, compras, estados con sus fechas y movimientos. Antes de calcular A1 a A5 compara su resultado con `referencia_carga_05.json` del punto 2, que ya se confirmó en SQL Server. Coinciden 36 pedidos, 31 válidos, 112 líneas, 175 unidades, 7 231,13 de ingreso, 4 027,84 de costo, los doce meses de R4 y los 286 movimientos que espera el resumen de la carga.

Las muestras de `muestras_referencia/` salen de ese cálculo. Hay una diferencia posible: en A1 los números de `IdLinea` dependen del orden en que SQL Server inserte las líneas, que no está garantizado. Por eso, para la entrega deben usarse los CSV reales que genera `08b_validacion_punto3_4.py` (carpeta `Ejecucion_SQL_punto3_4/extracciones/`) o los que se exporten desde SSMS con los EXEC de `07e`.

## 7. Cómo ejecutar

En una copia de pruebas:

1. Scripts 01, 02, 03 (A, B, C), 04, 05 y 06, como en el punto 2.
2. `06b_extracciones_analiticas.sql`.
3. `07d_pruebas_extracciones.sql`. Debe terminar con `PASS: n comprobaciones de A1-A5.`
4. `07e_ejemplos_EXEC_extracciones.sql`, para exportar los cinco CSV.

Para dar acceso a un analista: `ALTER ROLE rol_extracciones_analiticas ADD MEMBER <usuario>;`. Ese rol solo puede ejecutar los cinco SP y no puede leer tablas.
