/* JIGLEMA | Punto 2. Pruebas reproducibles, SOLO LECTURA.
   Ejecutar despues del 06, sobre la carga original 05 sin modificaciones.
   No recrea la base ni altera datos. Si falla la precondicion, no ejecutar
   el script 01 para arreglarlo: usar una COPIA de pruebas acordada con el equipo.
   Las cifras esperadas son referencias calculadas desde 05, no resultados
   ya obtenidos. PASS solo se produce al ejecutar y superar cada comprobacion.
   Guardar la salida real, fecha, @@VERSION y los errores completos.
*/
USE JIGLEMA;
GO
SET NOCOUNT ON;
SET XACT_ABORT ON;
DROP TABLE IF EXISTS #R1,#R2,#R3,#R4,#R5,#R6,#R7,#R8,#R9,#R10;

IF (SELECT COUNT(*) FROM dbo.PEDIDOS)<>36
 OR (SELECT COUNT(*) FROM dbo.PRODUCTOS)<>50
 OR (SELECT COUNT(*) FROM dbo.CLIENTES)<>20
 OR (SELECT COUNT(*) FROM dbo.CATEGORIAS)<>10
 OR (SELECT COUNT(*) FROM dbo.MARCAS)<>10
    THROW 51000,'La carga no coincide con 05. Validar en una copia de pruebas, sin borrar la base compartida.',1;

DECLARE @Pruebas TABLE(Caso VARCHAR(100),Esperado VARCHAR(150),Obtenido VARCHAR(150),Resultado VARCHAR(5));
DECLARE @Total DECIMAL(28,2),@Costo DECIMAL(28,2);
-- Oraculo independiente: tablas y formula primitiva, sin reutilizar la vista.
SELECT @Total=SUM(CAST(d.Cantidad*(d.PrecioUnitario-d.DescuentoUnitario) AS DECIMAL(28,2))),
       @Costo=SUM(CAST(d.Cantidad*CAST(d.CostoUnitario AS DECIMAL(18,2)) AS DECIMAL(28,2)))
FROM dbo.PEDIDOS p INNER JOIN dbo.DETALLE_PEDIDO d ON d.IdPedido=p.IdPedido
WHERE p.EstadoPedido IN('Confirmado','Preparando','Enviado','Entregado')
  AND p.FechaPedido>='20260101' AND p.FechaPedido<'20270101';
IF @Total IS NULL OR @Total<>7231.13 OR @Costo IS NULL OR @Costo<>4027.84
    THROW 51001,'Los importes historicos no coinciden con la referencia de 05.',1;
INSERT @Pruebas VALUES('Base historica','Ingreso 7231.13; costo 4027.84',CONCAT(@Total,'; ',@Costo),'PASS');

CREATE TABLE #R1(IdCliente INT,Cliente VARCHAR(150),MontoComprado DECIMAL(28,2),CantidadPedidos INT,ProductosDistintos INT);
INSERT #R1 EXEC dbo.usp_R1_TopClientes @Desde='20260101',@Hasta='20261231';
IF (SELECT COUNT(*) FROM #R1)<>5
 OR EXISTS(SELECT IdCliente,MontoComprado,CantidadPedidos,ProductosDistintos FROM #R1
 EXCEPT SELECT * FROM(VALUES(7,746.00,2,7),(12,704.50,2,8),(16,696.00,2,9),(6,622.00,3,14),(1,590.50,3,6)) e(Id,Monto,Pedidos,Productos))
    THROW 51002,'R1 no coincide con el top 5 independiente.',1;
INSERT @Pruebas VALUES('R1: top 5 y pedidos distintos','IDs 7,12,16,6,1; lider 746.00','Coincidencia de las 5 filas','PASS');

-- La carga tiene exactamente 10 categorias; sus IDs son el orden de 05.
CREATE TABLE #R2(IdCliente INT,Cliente VARCHAR(150),C1 DECIMAL(28,2),C2 DECIMAL(28,2),C3 DECIMAL(28,2),C4 DECIMAL(28,2),C5 DECIMAL(28,2),C6 DECIMAL(28,2),C7 DECIMAL(28,2),C8 DECIMAL(28,2),C9 DECIMAL(28,2),C10 DECIMAL(28,2));
INSERT #R2 EXEC dbo.usp_R2_MatrizClienteCategoria @Desde='20260101',@Hasta='20261231';
IF (SELECT COUNT(*) FROM #R2)<>20
 OR (SELECT COUNT(DISTINCT IdCliente) FROM #R2)<>20
 OR (SELECT SUM(C1+C2+C3+C4+C5+C6+C7+C8+C9+C10) FROM #R2)<>@Total
 OR EXISTS(SELECT 1 FROM #R2 WHERE IdCliente BETWEEN 17 AND 20 AND C1+C2+C3+C4+C5+C6+C7+C8+C9+C10<>0)
    THROW 51003,'R2 duplica clientes, omite ceros o no concilia.',1;
INSERT @Pruebas VALUES('R2: matriz y ceros','20 clientes; suma 7231.13; 17-20 cero','Coincide','PASS');

CREATE TABLE #R3(IdMarca INT,NombreMarca VARCHAR(80),InicioMes DATE,VentasNetas DECIMAL(28,2));
INSERT #R3 EXEC dbo.usp_R3_VentasMensualesMarca @Anio=2026;
IF (SELECT COUNT(*) FROM #R3)<>120
 OR EXISTS(SELECT IdMarca FROM #R3 GROUP BY IdMarca HAVING COUNT(*)<>12)
 OR EXISTS(SELECT IdMarca,InicioMes FROM #R3 GROUP BY IdMarca,InicioMes HAVING COUNT(*)<>1)
 OR (SELECT SUM(VentasNetas) FROM #R3)<>@Total
 OR EXISTS(SELECT 1 FROM #R3 WHERE MONTH(InicioMes)=3 AND VentasNetas<>0)
    THROW 51004,'R3 no conserva doce meses por marca o no concilia.',1;
INSERT @Pruebas VALUES('R3: calendario completo','120 filas; marzo cero; suma 7231.13','Coincide','PASS');

CREATE TABLE #R4(InicioMes DATE,VentasNetas DECIMAL(28,2),Pedidos INT,TicketPromedio DECIMAL(28,4));
INSERT #R4 EXEC dbo.usp_R4_EvolucionMensual @Anio=2026;
IF (SELECT COUNT(*) FROM #R4)<>12
 OR (SELECT SUM(VentasNetas) FROM #R4)<>@Total
 OR (SELECT SUM(Pedidos) FROM #R4)<>31
 OR EXISTS(SELECT MONTH(InicioMes),VentasNetas,Pedidos,TicketPromedio FROM #R4
 EXCEPT SELECT * FROM(VALUES
 (1,399.50,3,133.1667),(2,469.50,1,469.5000),(3,0.00,0,NULL),
 (4,545.50,2,272.7500),(5,1056.00,4,264.0000),(6,741.00,3,247.0000),
 (7,1021.50,4,255.3750),(8,410.00,2,205.0000),(9,1271.50,4,317.8750),
 (10,902.00,4,225.5000),(11,414.63,4,103.6575),(12,0.00,0,NULL)) e(Mes,Ventas,Pedidos,Ticket))
    THROW 51005,'R4 no coincide con meses, pedidos o ticket esperado.',1;
INSERT @Pruebas VALUES('R4: meses, ticket y ausencia de ventas','12 filas; 31 pedidos; enero 133.1667; marzo NULL','Coincide','PASS');

CREATE TABLE #R5(Ranking VARCHAR(8),Posicion BIGINT,IdProducto INT,NombreProducto VARCHAR(150),IdMarca INT,NombreMarca VARCHAR(80),IdCategoria INT,NombreCategoria VARCHAR(80),Unidades BIGINT,IngresoNeto DECIMAL(28,2));
INSERT #R5 EXEC dbo.usp_R5_ProductosMasVendidos @Desde='20260101',@Hasta='20261231';
IF (SELECT COUNT(*) FROM #R5)<>20
 OR EXISTS(SELECT Ranking FROM #R5 GROUP BY Ranking HAVING COUNT(*)<>10 OR COUNT(DISTINCT Posicion)<>10)
 OR NOT EXISTS(SELECT 1 FROM #R5 WHERE Ranking='UNIDADES' AND Posicion=1 AND IdProducto=17 AND Unidades=11)
 OR NOT EXISTS(SELECT 1 FROM #R5 WHERE Ranking='INGRESOS' AND Posicion=1 AND IdProducto=32 AND IngresoNeto=518.00)
 OR EXISTS(SELECT Ranking,IdProducto FROM #R5 GROUP BY Ranking,IdProducto HAVING COUNT(*)<>1)
    THROW 51006,'R5 no genera dos top 10 correctos por producto.',1;
IF EXISTS(SELECT Ranking,Posicion,IdProducto,Unidades,IngresoNeto FROM #R5
 EXCEPT SELECT * FROM(VALUES
 ('UNIDADES',1,17,11,517.00),
 ('UNIDADES',2,12,10,435.00),
 ('UNIDADES',3,7,8,144.28),
 ('UNIDADES',4,48,7,196.00),
 ('UNIDADES',5,32,7,518.00),
 ('UNIDADES',6,31,7,374.50),
 ('UNIDADES',7,33,6,369.00),
 ('UNIDADES',8,18,6,294.00),
 ('UNIDADES',9,8,5,150.00),
 ('UNIDADES',10,9,5,107.50),
 ('INGRESOS',1,32,7,518.00),
 ('INGRESOS',2,17,11,517.00),
 ('INGRESOS',3,12,10,435.00),
 ('INGRESOS',4,31,7,374.50),
 ('INGRESOS',5,42,5,372.50),
 ('INGRESOS',6,33,6,369.00),
 ('INGRESOS',7,22,5,345.00),
 ('INGRESOS',8,18,6,294.00),
 ('INGRESOS',9,38,5,272.50),
 ('INGRESOS',10,36,5,222.50)) e(Ranking,Posicion,IdProducto,Unidades,IngresoNeto))
    THROW 51017,'R5 no coincide con las veinte posiciones de referencia.',1;
INSERT @Pruebas VALUES('R5: dos rankings','Unidades: Jean Recto Clasico 11; ingresos: Chaqueta Cortaviento 518','Coincide','PASS');

CREATE TABLE #R6(IdVariante INT,SKU VARCHAR(40),IdProducto INT,NombreProducto VARCHAR(150),IdMarca INT,NombreMarca VARCHAR(80),IdCategoria INT,NombreCategoria VARCHAR(80),Talla VARCHAR(5),Color VARCHAR(30),EstadoVariante VARCHAR(10),EstadoProducto VARCHAR(10),StockActual INT,StockMinimo INT,UnidadesFaltantes INT,CostoUnitarioReposicion DECIMAL(28,2),CostoReposicion DECIMAL(28,2));
INSERT #R6 EXEC dbo.usp_R6_InventarioCritico;
IF (SELECT COUNT(*) FROM #R6)<>11
 OR EXISTS(SELECT 1 FROM #R6 WHERE StockActual>=StockMinimo OR UnidadesFaltantes<>StockMinimo-StockActual OR CostoReposicion<>UnidadesFaltantes*CostoUnitarioReposicion)
 OR NOT EXISTS(SELECT 1 FROM #R6 WHERE SKU='SUD01-GRI-XXL' AND StockActual=0 AND UnidadesFaltantes=8 AND CostoReposicion=178.72)
    THROW 51007,'R6 no coincide con las once variantes bajo minimo.',1;
INSERT @Pruebas VALUES('R6: faltantes y reposicion','11 SKU; SUD01-GRI-XXL faltan 8, costo 178.72','Coincide','PASS');

CREATE TABLE #R7(IdProducto INT,NombreProducto VARCHAR(150),IdCategoria INT,NombreCategoria VARCHAR(80),Unidades BIGINT,IngresoNeto DECIMAL(28,2),CostoHistorico DECIMAL(28,2),UtilidadBruta DECIMAL(28,2));
INSERT #R7 EXEC dbo.usp_R7_RentabilidadProducto @Desde='20260101',@Hasta='20261231';
IF (SELECT COUNT(*) FROM #R7)<>43 OR (SELECT SUM(Unidades) FROM #R7)<>175
 OR (SELECT SUM(IngresoNeto) FROM #R7)<>@Total
 OR (SELECT SUM(CostoHistorico) FROM #R7)<>@Costo
 OR (SELECT SUM(UtilidadBruta) FROM #R7)<>3203.29
 OR EXISTS(SELECT 1 FROM #R7 WHERE UtilidadBruta<>IngresoNeto-CostoHistorico)
    THROW 51008,'R7 no concilia ingreso, costo o utilidad historica.',1;
INSERT @Pruebas VALUES('R7: rentabilidad sin redondeo prematuro','43 productos; 175 unidades; utilidad 3203.29','Coincide','PASS');

CREATE TABLE #R8(IdCliente INT,Cliente VARCHAR(150),FechaRegistro DATETIME2,Estado VARCHAR(10));
INSERT #R8 EXEC dbo.usp_R8_ClientesSinCompras @Modo='NUNCA';
IF (SELECT COUNT(*) FROM #R8)<>4 OR EXISTS(SELECT IdCliente FROM #R8 EXCEPT SELECT n FROM(VALUES(17),(18),(19),(20)) v(n))
    THROW 51009,'R8 NUNCA no coincide con los clientes 17-20.',1;
TRUNCATE TABLE #R8;
INSERT #R8 EXEC dbo.usp_R8_ClientesSinCompras @Modo='PERIODO',@Desde='20260301',@Hasta='20260331';
IF (SELECT COUNT(*) FROM #R8)<>11
    THROW 51010,'R8 en marzo debe devolver once clientes registrados al cierre.',1;
INSERT @Pruebas VALUES('R8: nunca y periodo','4 nunca; 11 sin compra en marzo y registrados al cierre','Coincide','PASS');

CREATE TABLE #R9(InicioMes DATE,VentasNetas DECIMAL(28,2),VentasMesAnterior DECIMAL(28,2),VariacionAbsoluta DECIMAL(28,2),VariacionPorcentual DECIMAL(28,4));
INSERT #R9 EXEC dbo.usp_R9_ComparacionMensual @Anio=2026;
IF (SELECT COUNT(*) FROM #R9)<>12 OR (SELECT SUM(VentasNetas) FROM #R9)<>@Total
 OR NOT EXISTS(SELECT 1 FROM #R9 WHERE InicioMes='20260101' AND VentasMesAnterior IS NULL AND VariacionAbsoluta IS NULL AND VariacionPorcentual IS NULL)
 OR NOT EXISTS(SELECT 1 FROM #R9 WHERE InicioMes='20260301' AND VentasMesAnterior=469.50 AND VariacionAbsoluta=-469.50 AND VariacionPorcentual=-100)
 OR NOT EXISTS(SELECT 1 FROM #R9 WHERE InicioMes='20260401' AND VentasMesAnterior=0 AND VariacionAbsoluta=545.50 AND VariacionPorcentual IS NULL)
 OR NOT EXISTS(SELECT 1 FROM #R9 WHERE InicioMes='20261201' AND VariacionAbsoluta=-414.63 AND VariacionPorcentual=-100)
    THROW 51011,'R9 no maneja correctamente meses cero, sin base o LAG.',1;
INSERT @Pruebas VALUES('R9: LAG y base cero','Enero sin base; marzo -100%; abril porcentaje NULL','Coincide','PASS');

CREATE TABLE #R10(IdPedido INT,IdCliente INT,Cliente VARCHAR(150),FechaPedido DATETIME2,Estado VARCHAR(20),NumeroLineas INT,Subtotal DECIMAL(28,2),DescuentoTotal DECIMAL(28,2),CostoEnvio DECIMAL(28,2),Total DECIMAL(28,2));
INSERT #R10 EXEC dbo.usp_R10_ResumenPedidos @Desde='20260101',@Hasta='20261231';
IF (SELECT COUNT(*) FROM #R10)<>36 OR (SELECT COUNT(DISTINCT IdPedido) FROM #R10)<>36
 OR (SELECT COUNT(*) FROM #R10 WHERE Estado='Cancelado')<>5
 OR (SELECT SUM(NumeroLineas) FROM #R10)<>124
 OR EXISTS(SELECT 1 FROM #R10 r WHERE r.Total<>r.Subtotal-r.DescuentoTotal+r.CostoEnvio
 OR r.NumeroLineas<>(SELECT COUNT(*) FROM dbo.DETALLE_PEDIDO d WHERE d.IdPedido=r.IdPedido))
    THROW 51012,'R10 duplica pedidos o no concilia encabezado y numero de lineas.',1;
TRUNCATE TABLE #R10;
INSERT #R10 EXEC dbo.usp_R10_ResumenPedidos @Estado='Cancelado';
IF (SELECT COUNT(*) FROM #R10)<>5 OR EXISTS(SELECT 1 FROM #R10 WHERE Estado<>'Cancelado')
    THROW 51013,'R10 no respeta el filtro de estado.',1;
INSERT @Pruebas VALUES('R10: encabezados sin duplicacion','36 pedidos; 124 lineas; 5 cancelados','Coincide','PASS');

-- Meses sin datos: filas de calendario presentes, importes cero, ticket NULL.
TRUNCATE TABLE #R4;
INSERT #R4 EXEC dbo.usp_R4_EvolucionMensual @Anio=2025;
IF (SELECT COUNT(*) FROM #R4)<>12 OR EXISTS(SELECT 1 FROM #R4 WHERE VentasNetas<>0 OR Pedidos<>0 OR TicketPromedio IS NOT NULL)
    THROW 51014,'R4 no respeta un anio completo sin ventas.',1;
TRUNCATE TABLE #R1;
INSERT #R1 EXEC dbo.usp_R1_TopClientes @Hasta='99991231';
IF (SELECT COUNT(*) FROM #R1)<>5
    THROW 51015,'El ultimo dia soportado por DATE provoca un filtro incorrecto.',1;
INSERT @Pruebas VALUES('Limites: anio vacio y fecha maxima','2025=12 meses vacios; Hasta 9999-12-31 sin error','Coincide','PASS');

-- Cada comando es literal controlado de esta prueba, sin entradas del usuario.
DECLARE @Invalidos TABLE(Id INT IDENTITY(1,1),Comando NVARCHAR(400));
INSERT @Invalidos(Comando) VALUES
(N'EXEC dbo.usp_R1_TopClientes @Desde=''20260201'',@Hasta=''20260101'';'),
(N'EXEC dbo.usp_R2_MatrizClienteCategoria @Desde=''20260201'',@Hasta=''20260101'';'),
(N'EXEC dbo.usp_R5_ProductosMasVendidos @Desde=''20260201'',@Hasta=''20260101'';'),
(N'EXEC dbo.usp_R7_RentabilidadProducto @Desde=''20260201'',@Hasta=''20260101'';'),
(N'EXEC dbo.usp_R8_ClientesSinCompras @Desde=''20260201'',@Hasta=''20260101'';'),
(N'EXEC dbo.usp_R10_ResumenPedidos @Desde=''20260201'',@Hasta=''20260101'';'),
(N'EXEC dbo.usp_R3_VentasMensualesMarca @Anio=0;'),
(N'EXEC dbo.usp_R4_EvolucionMensual @Anio=NULL;'),
(N'EXEC dbo.usp_R9_ComparacionMensual @Anio=9999;'),
(N'EXEC dbo.usp_R8_ClientesSinCompras @Modo=''ERROR'';'),
(N'EXEC dbo.usp_R10_ResumenPedidos @Estado=''Inexistente'';');
DECLARE @i INT=1,@n INT=(SELECT COUNT(*) FROM @Invalidos),@cmd NVARCHAR(400);
WHILE @i<=@n
BEGIN
    SELECT @cmd=Comando FROM @Invalidos WHERE Id=@i;
    BEGIN TRY
        EXEC sys.sp_executesql @cmd;
        THROW 51016,'Se acepto un parametro invalido.',1;
    END TRY
    BEGIN CATCH
        IF ERROR_NUMBER()<>50001 THROW;
    END CATCH;
    SET @i+=1;
END;
INSERT @Pruebas VALUES('Parametros invalidos','11 errores de negocio 50001','11 rechazados','PASS');

SELECT SYSDATETIME() AS FechaEjecucion,DB_NAME() AS BaseDatos,@@VERSION AS VersionSQLServer;
SELECT Caso,Esperado,Obtenido,Resultado FROM @Pruebas;
DROP TABLE #R1,#R2,#R3,#R4,#R5,#R6,#R7,#R8,#R9,#R10;
GO
