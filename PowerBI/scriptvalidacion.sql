USE JIGLEMA;
GO


drop table if exists #Ventas500;

CREATE TABLE #Ventas500 (
	idmarca int,
	nombremarca nvarchar(50),
	iniciomes date,
    VentasNetas DECIMAL(18,2),

);

INSERT INTO #Ventas500
EXEC dbo.usp_R3_VentasMensualesMarca
    @Anio = 2026;

SELECT SUM(VentasNetas) AS TotalVentasNetas
FROM #Ventas500;



