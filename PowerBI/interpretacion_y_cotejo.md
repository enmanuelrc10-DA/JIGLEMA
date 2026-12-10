# Power BI · Pregunta, interpretación y cotejo

## Lo que ya tiene el .pbix

El archivo `Power_BI_Fuente_Actualizable.pbix` tiene dos páginas:

- Un gráfico de columnas con la suma de `VentasNetas` por `NombreMarca`, ordenado de mayor a menor, con etiquetas de datos y el título de texto "Ventas 2026 por Marca JIGLEMA".
- Una página de validación con la tarjeta del total y la captura `validacion.PNG`.

La fuente es el conector SQL Server en modo Importar con la instrucción `EXEC dbo.usp_R3_VentasMensualesMarca @Anio = 2026;`. Esto cumple la conexión a un SP con columnas estables (`IdMarca`, `NombreMarca`, `InicioMes`, `VentasNetas`) sin usar un CSV.

## Lo que falta agregar en Power BI Desktop

La rúbrica pide título que identifique la pregunta, ejes con unidad, período y dos frases de interpretación. Se recomienda:

1. Cambiar el título por la pregunta: **¿Qué marcas generaron más ventas netas en 2026?**
2. Activar los títulos de ejes: eje X "Marca" y eje Y "Ventas netas (u.m.)". La base no define moneda, por eso se usa unidades monetarias.
3. Agregar un cuadro de texto con el período: "Período: 1 de enero a 31 de diciembre de 2026. Ventas netas = pedidos confirmados o posteriores, sin envío. Fuente: EXEC dbo.usp_R3_VentasMensualesMarca @Anio = 2026."
4. Agregar las dos frases de interpretación de la sección siguiente.

## Interpretación propuesta

Las cifras salen del cálculo independiente del punto 3 (`Documentacion/referencia_punto3/referencia_punto3.json`), cuyo total coincide con el 7 231,13 ya validado en SQL Server. Antes de copiarlas al informe hay que compararlas con las etiquetas del gráfico después de actualizar.

| Marca | Ventas netas 2026 (u.m.) |
|---|---:|
| Costa Norte | 1 059,50 |
| Arenal | 929,00 |
| Volcan Wear | 886,50 |
| Pura Vida Denim | 853,70 |
| Bosque Verde | 849,50 |
| Montana Azul | 804,00 |
| Rio Claro | 536,50 |
| Selva Moda | 515,15 |
| Urbano | 447,00 |
| Cafe Tropical | 350,28 |
| **Total** | **7 231,13** |

> Costa Norte fue la marca con más ventas netas en 2026 (1 059,50 u.m., 14,65 % del total), y junto con Arenal y Volcan Wear suma 39,76 % de las ventas del año. En el otro extremo, Urbano y Cafe Tropical juntas apenas llegan a 11,03 %, y Costa Norte vendió unas tres veces lo que vendió Cafe Tropical.

## Cotejo con SQL Server

1. En Power BI: Inicio > Actualizar. Anotar la fecha y hora.
2. En SSMS ejecutar `PowerBI/scriptvalidacion.sql`, que guarda la salida del mismo EXEC en una tabla temporal y suma `VentasNetas`.
3. Comparar ese total con la tarjeta de la página de validación. Valor esperado con la carga 05: **7 231,13**. Para cotejar una sola marca:

```sql
DROP TABLE IF EXISTS #R3;
CREATE TABLE #R3 (IdMarca INT, NombreMarca VARCHAR(80), InicioMes DATE, VentasNetas DECIMAL(28,2));
INSERT INTO #R3 EXEC dbo.usp_R3_VentasMensualesMarca @Anio = 2026;
SELECT NombreMarca, SUM(VentasNetas) AS VentasNetas
FROM #R3 WHERE NombreMarca = 'Costa Norte' GROUP BY NombreMarca;   -- esperado 1059.50
```

4. Guardar una captura de la tarjeta junto al resultado del EXEC como evidencia.

## Permisos

`ZZZ_Crear_Usuario_PowerBI.sql` agrega el usuario a `db_datareader`, que le permite leer todas las tablas. El enunciado pide permisos mínimos y Power BI solo ejecuta un SP, así que conviene correr después `permisos_minimos_powerbi.sql`, que quita ese rol y deja solo EXECUTE sobre los reportes.
