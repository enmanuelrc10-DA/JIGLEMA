# JIGLEMA · Punto 2: diez reportes comerciales

Componente asignado a **Glenda Rosales Montero**, desarrollado con asistencia de IA. Se integra con la tienda de ropa, calzado y accesorios del equipo.

**Estado: ejecutado y validado en Microsoft SQL Server 2019 Developer el 5 de diciembre de 2026.** La [ejecución real #2](https://github.com/enmanuelrc10-DA/JIGLEMA/actions/runs/47490457220) terminó correctamente sobre el commit `5ef814ef9ccf40e955d6f14cc2bfc75b17f27957`. Los resultados T-SQL coincidieron con la referencia independiente. Se generaron CSV de R1–R10, PDF del pedido 1, registros y respaldo `.bak` con CHECKSUM y RESTORE VERIFYONLY. Consultar `Evidencias/ESTADO_VALIDACION.md` y el ZIP de evidencias. Se capturaron lecturas y tiempos de R2/R7; no se capturaron planes de ejecución ni se realizaron pruebas de volumen.

## 1. Alcance e integración

Se incorporan archivos nuevos, sin editar los scripts 01–05, el esquema, las vistas ni los procedimientos operativos de otros integrantes. Tampoco se desarrollan las extracciones A1–A5, la app ni Power BI.

| Archivo | Función |
|---|---|
| `SQL/SQL_Server/06_reportes_comerciales.sql` | Diez procedimientos R1–R10 y rol de ejecución. |
| `SQL/SQL_Server/07_pruebas_reportes.sql` | Pruebas de lectura contra la carga original. Produce PASS únicamente al ejecutarse y comprobar los resultados. |
| `SQL/SQL_Server/07b_casos_limite_reportes.sql` | Fixtures aislados en una transacción revertida; usar solo una copia de pruebas. |
| `SQL/SQL_Server/07c_ejemplos_EXEC_reportes.sql` | Un ejemplo ejecutable de cada reporte y comandos para las exportaciones exigidas. |
| `Documentacion/referencia_carga_05.json` | Referencia independiente de importes y filas esperadas. No es una exportación SQL ni evidencia de ejecución. |
| `Evidencias/ESTADO_VALIDACION.md` | Estado real y pendientes de comprobación y entrega. |

Requisitos: Microsoft SQL Server 2019, compatibilidad 150 recomendada; esquema original y scripts 01, 02, 03 A/B/C, 04 y 05 ejecutados en ese orden. **No volver a ejecutar 01 sobre la base compartida: elimina la base completa.** Para una base ya cargada, instalar únicamente el 06 nuevo y luego ejecutar las pruebas. Los diez SP usan `CREATE OR ALTER`.

En DBeaver, la conexión debe ser **SQL Server**, no PostgreSQL. Ejecutar como script con separación de lotes `GO`; si la configuración del cliente no reconoce `GO`, ejecutar cada lote completo por separado. En SSMS se puede ejecutar el archivo completo.

## 2. Contrato de cálculo

- Una venta válida es un pedido cuyo estado tiene `ESTADOS_PEDIDO.EsVenta = 1`. En la carga original son Confirmado, Preparando, Enviado y Entregado. Pendiente y Cancelado no generan ventas.
- Una línea identifica un SKU (`IdVariante`); un producto comercial es `IdProducto`. Varias tallas o colores no aumentan el número de productos distintos de R1 y se agrupan en R5 y R7. R6 conserva el nivel SKU porque el inventario está allí.
- Ingreso de una línea = `Cantidad × (PrecioUnitario − DescuentoUnitario)`. **El descuento almacenado es por unidad**. `SubtotalLinea` ya guarda el ingreso neto: no se vuelve a descontar.
- Precio, costo y descuento provienen de la línea histórica; nunca se recalculan promociones pasadas con `vw_PromocionesVigentes` ni se utiliza el costo actual para R7.
- Ventas, ticket y utilidad excluyen envío. R10 muestra el total pagadero del encabezado e identifica el envío por separado.
- La baja lógica no excluye ventas históricas ni clientes del análisis. R6 incluye inventario inactivo por defecto y permite filtrarlo con `@SoloActivos=1`.
- Los rangos `@Desde`/`@Hasta` son inclusivos. Se transforma Hasta al siguiente día exclusivo para incluir todas las horas sin aplicar funciones a la columna filtrada. `NULL` significa sin límite. La fecha máxima `9999-12-31` se maneja sin desbordar `DATEADD`.
- Los años admitidos son 1–9998; se necesita construir el límite exclusivo del año siguiente.
- Se devuelve dinero como `DECIMAL(28,2)`, ticket como `DECIMAL(28,4)` y variación porcentual con cuatro decimales. Las fechas siguen siendo fechas. No se incluyen símbolos monetarios.
- La carga original no define moneda. Hasta que el equipo la confirme, usar **unidades monetarias (u.m.)**, sin atribuir colones o dólares.
- Los reportes describen los estados y clasificaciones que existen al ejecutarlos. No reconstruyen el estado de un pedido a una fecha pasada. Cambiar marca/categoría puede reclasificar ventas; precio, costo y descuento histórico sí están preservados en el modelo existente.

## 3. Reportes, EXEC y resultados esperados

Todos los ejemplos siguientes suponen la carga 05 original, sin operaciones posteriores. Sus cifras se calcularon de forma independiente y posteriormente se confirmaron mediante la ejecución real #2. Los CSV y logs del paquete de evidencias contienen las salidas del motor.

### R1 · Top 5 clientes

**Pregunta:** ¿qué clientes generan más ingreso neto? Una fila por cliente con ventas válidas; no se incluyen clientes sin compras para completar cinco posiciones.

```sql
EXEC dbo.usp_R1_TopClientes @Desde='20260101', @Hasta='20261231';
```

| Posición esperada | ID | Cliente | Monto | Pedidos distintos | Productos distintos |
|---:|---:|---|---:|---:|---:|
| 1 | 7 | Paola Andrea Herrera Cruz | 746,00 | 2 | 7 |
| 2 | 12 | Roberto Carlos Zuniga Leiva | 704,50 | 2 | 8 |
| 3 | 16 | Gabriel Esteban Acuna Porras | 696,00 | 2 | 9 |
| 4 | 6 | Luis Diego Campos Vega | 622,00 | 3 | 14 |
| 5 | 1 | Maria Fernanda Solano Rojas | 590,50 | 3 | 6 |

Salida: `IdCliente` INT, `Cliente` VARCHAR(150), `MontoComprado` DECIMAL(28,2), `CantidadPedidos` y `ProductosDistintos` INT. Desempate: monto descendente, pedidos descendentes e ID ascendente. `COUNT(DISTINCT IdPedido)` evita multiplicar pedidos por líneas. `HAVING` declara la población con al menos un pedido.

### R2 · Matriz cliente por categoría

**Pregunta:** ¿en cuáles categorías compra cada cliente? Una fila por cliente y una columna por categoría, con cero cuando no hubo compra. Incluye clientes sin compras y categorías inactivas para conservar historia.

```sql
EXEC dbo.usp_R2_MatrizClienteCategoria @Desde='20260101', @Hasta='20261231';
```

Esperado: **20 filas**, dos columnas identificadoras y diez columnas monetarias; suma de las diez columnas sobre todos los clientes = **7.231,13**. Clientes 17–20 tienen cero en todas las categorías.

Salida: `IdCliente` INT, `Cliente` VARCHAR(150), y `Categoria_<ID>_<Nombre>` DECIMAL(28,2). Se utiliza agregación condicional; se generan las columnas a partir del catálogo, evitando fijar diez categorías en producción. Los IDs hacen únicos los encabezados. Si no hay categorías, devuelve solo los identificadores.

La concatenación contiene exclusivamente IDs enteros internos y encabezados escapados con `QUOTENAME`; **no concatena entradas del usuario**. Las fechas se aplican en una consulta estática. El SQL dinámico lee temporales para funcionar con permisos de ejecución sin otorgar SELECT sobre tablas base. Este formato es ancho; no sustituye la extracción A2 de formato largo, que pertenece a otro componente.

### R3 · Ventas mensuales por marca

**Pregunta:** ¿cómo se distribuyen las ventas de cada marca durante un año?

```sql
EXEC dbo.usp_R3_VentasMensualesMarca @Anio=2026;
```

Esperado: **120 filas** (10 marcas × 12 meses), marzo en cero para todas las marcas y suma de ventas = **7.231,13**. Una marca sin ventas conserva sus doce filas.

Salida: `IdMarca` INT, `NombreMarca` VARCHAR(80), `InicioMes` DATE, `VentasNetas` DECIMAL(28,2). El calendario se cruza con marcas y luego se une a las ventas agregadas; filtrar ventas al final eliminaría los meses cero y sería incorrecto.

### R4 · Evolución mensual

**Pregunta:** ¿cómo cambian ventas, número de pedidos y ticket promedio mes a mes?

```sql
EXEC dbo.usp_R4_EvolucionMensual @Anio=2026;
```

| Mes 2026 | Ventas netas esperadas | Pedidos | Ticket esperado |
|---|---:|---:|---:|
| Enero | 399,50 | 3 | 133,1667 |
| Febrero | 469,50 | 1 | 469,5000 |
| Marzo | 0,00 | 0 | NULL |
| Abril | 545,50 | 2 | 272,7500 |
| Mayo | 1.056,00 | 4 | 264,0000 |
| Junio | 741,00 | 3 | 247,0000 |
| Julio | 1.021,50 | 4 | 255,3750 |
| Agosto | 410,00 | 2 | 205,0000 |
| Septiembre | 1.271,50 | 4 | 317,8750 |
| Octubre | 902,00 | 4 | 225,5000 |
| Noviembre | 414,63 | 4 | 103,6575 |
| Diciembre | 0,00 | 0 | NULL |

Salida: `InicioMes` DATE, `VentasNetas` DECIMAL(28,2), `Pedidos` INT, `TicketPromedio` DECIMAL(28,4). Ticket = ingreso neto / pedidos distintos, no promedio de líneas. `NULLIF` protege la división. Se convierte la suma a una precisión controlada **antes de dividir**, preservando cuatro decimales del ticket. La tabla está lista para graficar; no se exige generar un segundo gráfico.

### R5 · Productos más vendidos

**Pregunta:** ¿cuáles lideran por volumen y cuáles por ingreso?

```sql
EXEC dbo.usp_R5_ProductosMasVendidos @Desde='20260101', @Hasta='20261231';
```

Esperado: **20 filas**, diez por ranking. Primero por unidades: **Jean Recto Clasico, 11 unidades**. Primero por ingresos: **Chaqueta Cortaviento, 518,00**.

Salida: `Ranking` VARCHAR(8), `Posicion` BIGINT, `IdProducto` INT, `NombreProducto` VARCHAR(150), `IdMarca` INT, `NombreMarca` VARCHAR(80), `IdCategoria` INT, `NombreCategoria` VARCHAR(80), `Unidades` BIGINT, `IngresoNeto` DECIMAL(28,2).

Se devuelve una sola tabla con `Ranking='UNIDADES'` o `'INGRESOS'` para facilitar su consumo. `ROW_NUMBER` genera exactamente diez posiciones por criterio cuando hay suficientes productos vendidos. Empates: nombre del producto ascendente y luego ID ascendente, siguiendo lo planteado en el chat del equipo. Si hay menos de diez productos vendidos, se devuelve la cantidad disponible.

### R6 · Inventario crítico

**Pregunta:** ¿cuáles SKU requieren reposición y cuánto costaría llegar al mínimo?

```sql
EXEC dbo.usp_R6_InventarioCritico @IdMarca=NULL, @IdCategoria=NULL, @SoloActivos=0;
```

Esperado: **11 SKU**. `SUD01-GRI-XXL`: stock 0, mínimo 8, faltan 8 y reposición **178,72**. Stock igual al mínimo no es crítico.

Salida: identificadores, SKU, producto, marca, categoría, talla y color; estados de producto/variante; `StockActual`, `StockMinimo`, `UnidadesFaltantes` INT; `CostoUnitarioReposicion` y `CostoReposicion` DECIMAL(28,2). Reutiliza `vw_StockPorVariante`. Costo estimado = faltante × costo vigente, apropiado para reposición futura. No mezcla faltantes entre tallas.

### R7 · Rentabilidad por producto

**Pregunta:** ¿qué productos generan utilidad bruta y cuáles generan pérdidas?

```sql
EXEC dbo.usp_R7_RentabilidadProducto @Desde='20260101', @Hasta='20261231';
```

Esperado: **43 productos vendidos**, **175 unidades**, ingreso **7.231,13**, costo histórico **4.027,84**, utilidad **3.203,29**.

Salida: `IdProducto` INT, `NombreProducto` VARCHAR(150), `IdCategoria` INT, `NombreCategoria` VARCHAR(80), `Unidades` BIGINT y `IngresoNeto`, `CostoHistorico`, `UtilidadBruta` DECIMAL(28,2).

Costo = suma de cantidad × costo histórico unitario. Utilidad = ingreso neto − costo. Se mantienen utilidades negativas. Los agregados se convierten antes de restarse: restar dos DECIMAL(38,2) directamente puede reducir la escala y perder centavos. No se confunde utilidad bruta con utilidad neta: no hay costos operativos en este modelo.

### R8 · Clientes sin compras

**Pregunta:** ¿quiénes nunca han comprado y quiénes no compraron en el período seleccionado?

```sql
EXEC dbo.usp_R8_ClientesSinCompras @Modo='NUNCA';
EXEC dbo.usp_R8_ClientesSinCompras @Modo='PERIODO', @Desde='20260301', @Hasta='20260331';
```

Esperado: NUNCA devuelve los **IDs 17, 18, 19 y 20**. Marzo devuelve **11 clientes registrados antes del cierre de marzo**, todos sin ventas válidas en ese mes. No incluye clientes que aún no estaban registrados.

Salida: `IdCliente` INT, `Cliente` VARCHAR(150), `FechaRegistro` DATETIME2 y `Estado` VARCHAR(10). Se usa `NOT EXISTS` sobre pedidos y estados, sin necesitar unir líneas. NUNCA ignora el intervalo para buscar en toda la historia; PERIODO incluye también a quienes nunca compraron. Un pedido cancelado o pendiente no elimina a un cliente de este resultado.

### R9 · Comparación temporal

**Pregunta:** ¿cuánto aumentaron o disminuyeron las ventas respecto del mes calendario anterior?

```sql
EXEC dbo.usp_R9_ComparacionMensual @Anio=2026;
```

Esperado: **12 filas**. Enero sin historia anterior: comparaciones `NULL`. Marzo contra febrero: **−469,50 y −100 %**. Abril contra marzo: diferencia **545,50**, porcentaje `NULL` por base cero. Diciembre contra noviembre: **−414,63 y −100 %**.

Salida: `InicioMes` DATE, `VentasNetas`, `VentasMesAnterior`, `VariacionAbsoluta` DECIMAL(28,2), `VariacionPorcentual` DECIMAL(28,4). Porcentaje = (actual − anterior) / anterior × 100.

Se construyen trece meses, incluido diciembre del año anterior, y se aplica `LAG` **antes** de filtrar los doce meses pedidos. Así enero puede compararse con diciembre. Se considera sin base histórica si aún no existe ninguna venta válida anterior al inicio del mes; no se interpreta como crecimiento cero. Cuando existe historia pero el mes previo tiene cero, la diferencia sí se calcula y el porcentaje es `NULL`. Una base de cero no implica crecimiento infinito.

### R10 · Resumen de pedidos

**Pregunta:** ¿qué pedidos se registraron en el período y en qué estado están?

```sql
EXEC dbo.usp_R10_ResumenPedidos @Desde='20260101', @Hasta='20261231', @Estado=NULL;
EXEC dbo.usp_R10_ResumenPedidos @Estado='Cancelado';
```

Esperado: **36 filas únicas**, **124 líneas en total** y **5 cancelados**. Al filtrar Cancelado, cinco filas. R10 permite estos estados porque es un resumen operativo, no un cálculo de ventas.

Salida: `IdPedido`, `IdCliente` INT, `Cliente` VARCHAR(150), `FechaPedido` DATETIME2, `Estado` VARCHAR(20), `NumeroLineas` INT, y `Subtotal`, `DescuentoTotal`, `CostoEnvio`, `Total` DECIMAL(28,2). Las líneas se agrupan antes de unirlas a pedidos para evitar duplicar el total del encabezado. Un pedido sin líneas conserva una fila con cero líneas, permitiendo detectar una anomalía. El total es el registrado, no se ocultan desajustes corrigiéndolos dentro del reporte.

## 4. Cobertura explícita de técnicas

| Requisito del punto 2 | Implementación |
|---|---|
| HAVING | R1, población con al menos un pedido distinto. |
| Subconsulta o EXISTS | R8, NOT EXISTS correlacionado; R10 valida el estado con EXISTS. |
| Función de ventana | R5 usa ROW_NUMBER; R9 usa LAG. |
| Agrupación de varias tablas | R1 agrupa clientes unidos a la vista de ventas, que integra pedidos, líneas, variantes, productos, marcas y categorías. |
| Resultado matricial | R2, agregación condicional por categoría. |
| Diez SP identificados | `usp_R1_...` hasta `usp_R10_...`. |
| EXEC y resultado esperado por reporte | Secciones anteriores y archivo 07c. |
| Dos reportes exportados | CSV reales de R4 (12 filas) y R7 (43 filas), además de R1–R10, en el paquete de evidencias. |
| Pedido PDF o impresión | `pedido_1.pdf`, generado por el cliente Python desde las cuatro salidas reales de `usp_Pedido_Obtener`. |

## 5. Pruebas y evidencia

1. Instalar 06 en la base ya cargada o en una copia reconstruida por el equipo.
2. Ejecutar 07: solo lectura. Compara los diez reportes con cifras independientes, verifica conteos distintos, sumas cruzadas, ceros, NULL, filtros y once parámetros inválidos. Si la carga cambió, el script se detiene; no debe destruirse la base para forzar los valores esperados.
3. En una **copia de pruebas**, ejecutar 07b. Inserta temporalmente ventas con dos SKU del mismo producto, envío, hora límite del día, diciembre previo, pedidos pendientes/cancelados y cambio de precio/costo actual. Comprueba los resultados y hace ROLLBACK, incluso ante un error. Los contadores IDENTITY pueden avanzar; por eso se utiliza una copia.
4. Guardar las salidas reales y metadatos de ejecución. Un archivo de pruebas escrito no equivale a una prueba superada.
5. Verificar el rol con una cuenta de pruebas existente que solo tenga el rol asignado. No crear cuentas ni ampliar permisos desde los reportes. Probar R2 especialmente por su SQL dinámico sobre temporales.
6. Exportar R4 y R7 a CSV, con encabezados, desde el resultado del EXEC; exportar/imprimir un pedido a PDF. Abrir los archivos y cotejar cifras con la salida SQL.

Pruebas cruzadas centrales: sumas R2 = R3 = R4 = R7; R4 cuenta 31 pedidos válidos, mientras R10 muestra 36 pedidos; costo R7 se reconstruye desde líneas; la suma de utilidad R7 debe ser 3.203,29 y el ticket de enero debe conservar 133,1667.

## 6. Exportaciones desde el cliente SQL

Las exportaciones entregadas fueron generadas automáticamente por el cliente Python `08_validacion_sqlserver.py`, leyendo directamente los resultados de los EXEC en SQL Server. El PDF conserva los cuatro conjuntos de resultados del SP operativo. No se modifica el procedimiento del compañero. Para repetir la exportación manualmente:

- **R4:** ejecutar solo su EXEC en 07c. En la cuadrícula de resultados de DBeaver, usar Exportar datos → CSV, incluir encabezados y conservar fechas/montos sin símbolos. Guardar como `Evidencias/R4_evolucion_mensual_2026.csv`.
- **R7:** repetir para `R7_rentabilidad_2026.csv`.
- **Pedido:** ejecutar `EXEC dbo.usp_Pedido_Obtener @IdPedido=1;`. Imprimir/exportar desde el cliente SQL el encabezado y sus líneas a `pedido_1.pdf`, conservando ID, fecha, cliente y totales. El SP operativo existente devuelve cuatro resultados; no se necesita modificarlo ni crear otro reporte.
- En SSMS puede usarse Guardar resultados como o resultados a archivo; comprobar que el formato final realmente sea CSV y que tenga encabezados.

Los CSV o PDF elaborados a partir de cifras calculadas fuera del motor **no sustituyen estas exportaciones**.

## 7. Rendimiento y permisos

Los filtros temporales usan rangos sobre `FechaPedido`, favoreciendo los índices ya creados `IX_PEDIDOS_Fecha` e `IX_PEDIDOS_Cliente_Fecha`. Los agregados consolidan ventas antes de construir calendarios o matrices. R10 preagrupa líneas. Se usan BIGINT para unidades acumuladas y decimales amplios para montos.

No se usa `NOLOCK`: podría leer pedidos incompletos o contar filas inconsistentes. No se fuerzan índices ni se prometen mejoras sin medir planes. Con la carga pequeña, un scan puede ser la elección correcta del optimizador. El índice de variantes puede ayudar a agrupaciones, pero su utilidad real debe medirse con `SET STATISTICS IO ON` y planes reales en SQL Server.

Se crea `rol_reportes_comerciales` con EXECUTE únicamente sobre estos diez SP. No hay SELECT a tablas, logins ni contraseñas. R2 obtiene sus datos mediante SQL estático y usa SQL dinámico solo sobre temporales. El DBA decide qué usuario existente se incorpora al rol; no se reutiliza un rol operativo con permisos de escritura para leer reportes.

## 8. Defensa y límites por explicar

- **Relación:** PEDIDOS 1:N DETALLE_PEDIDO; cada línea referencia una variante, y varias variantes pertenecen a un producto. Explicar por qué el JOIN multiplica encabezados y por qué se cuenta DISTINCT.
- **Procedimiento:** R4. Mostrar calendario completo, ventas netas, pedidos únicos y ticket NULL cuando no hay pedidos. Cambiar @Anio=2025: doce filas en cero, ticket NULL.
- **Consulta analítica:** R9. Mostrar marzo y abril; explicar base cero y por qué LAG debe tener meses sin ventas y diciembre del año anterior.
- R6 repone hasta el mínimo, no hasta una cantidad objetivo inventada. R7 es utilidad bruta. R5 agrupa tallas y colores. R8 distingue nunca de período.
- La ejecución acreditada corresponde al commit y entorno identificados en `resultado.json`; no acredita instalaciones posteriores del equipo ni nuevas versiones de los scripts. Se preservan los originales 01–05. El primer intento real falló por QUOTED_IDENTIFIER; la opción `sqlcmd -I` resolvió la configuración de conexión sin editar esos scripts.
- La vigencia de promociones de 05 depende de la fecha actual aunque sus pedidos sean históricos. Los reportes respetan los descuentos ya guardados; revisar esa coherencia con el responsable de la carga, sin alterar componentes ajenos.
- El modelo no guarda moneda ni fecha de vigencia de marcas/categorías. Estos reportes no inventan esos atributos.

## 9. Referencias técnicas

Documentación oficial de Microsoft consultada para la implementación:

- [STRING_AGG](https://learn.microsoft.com/en-us/sql/t-sql/functions/string-agg-transact-sql?view=sql-server-ver15)
- [QUOTENAME](https://learn.microsoft.com/en-us/sql/t-sql/functions/quotename-transact-sql?view=sql-server-ver15)
- [sp_executesql](https://learn.microsoft.com/en-us/sql/relational-databases/system-stored-procedures/sp-executesql-transact-sql?view=sql-server-ver15)
- [LAG](https://learn.microsoft.com/en-us/sql/t-sql/functions/lag-transact-sql?view=sql-server-ver15)
- [NULLIF](https://learn.microsoft.com/en-us/sql/t-sql/language-elements/nullif-transact-sql?view=sql-server-ver15)

## 10. Cómo abrir la entrega validada

Descargar `Evidencias/JIGLEMA-ejecucion-SQL-2.zip` y extraerlo. `JIGLEMA_validada.bak` es la base ya creada y cargada, con los diez reportes instalados. Los `.sql` siguen siendo el código fuente; los `.log` y `.csv` son la evidencia de sus ejecuciones.

Para abrir el respaldo se necesita un motor Microsoft SQL Server 2019 o posterior. Desde SSMS: Bases de datos → Restaurar base de datos → Dispositivo → seleccionar el `.bak`; usar un nombre nuevo como `JIGLEMA_Glenda_Validada`, ajustar las rutas de archivos al servidor y no sobrescribir la base compartida. Desde DBeaver, conectarse al mismo motor y abrir la base restaurada. El `.bak` no se abre como documento de texto ni se importa en PostgreSQL.

Para reconstruir en otra copia, ejecutar los scripts 01–07c en el orden del ejecutor. Con `sqlcmd` utilizar `-I -b` (QUOTED_IDENTIFIER activado y parada ante errores). El script 01 elimina JIGLEMA: solo ejecutar en un entorno aislado. Los fixtures de 07b hacen ROLLBACK, aunque pueden dejar huecos en IDENTITY.

El respaldo pasó RESTORE VERIFYONLY WITH CHECKSUM; no se efectuó una restauración adicional en la computadora de Glenda. DBCC CHECKDB terminó sin errores. Los tiempos de esta carga pequeña no predicen rendimiento en producción. La advertencia de agregado de NULL observada se conserva en los logs y no representa un error de ejecución.
