/* JIGLEMA | Power BI con permisos minimos.
   Ejecutar como administrador despues de ZZZ_Crear_Usuario_PowerBI.sql.
   Power BI solo necesita ejecutar el SP del informe; no necesita leer tablas.
   Se quita db_datareader y se usa el rol de reportes creado en el script 06.
*/
USE JIGLEMA;
GO
IF EXISTS (SELECT 1 FROM sys.database_role_members AS rm
           WHERE rm.role_principal_id = DATABASE_PRINCIPAL_ID('db_datareader')
             AND rm.member_principal_id = DATABASE_PRINCIPAL_ID('PowerBI_JIGLEMA'))
    ALTER ROLE db_datareader DROP MEMBER PowerBI_JIGLEMA;
GO
IF NOT EXISTS (SELECT 1 FROM sys.database_role_members AS rm
               WHERE rm.role_principal_id = DATABASE_PRINCIPAL_ID('rol_reportes_comerciales')
                 AND rm.member_principal_id = DATABASE_PRINCIPAL_ID('PowerBI_JIGLEMA'))
    ALTER ROLE rol_reportes_comerciales ADD MEMBER PowerBI_JIGLEMA;
GO

/* Comprobacion: el SP del informe funciona y la lectura directa se rechaza (229). */
EXECUTE AS USER = 'PowerBI_JIGLEMA';
EXEC dbo.usp_R3_VentasMensualesMarca @Anio = 2026;
BEGIN TRY
    EXEC ('SELECT TOP (1) * FROM dbo.PEDIDOS;');
    PRINT 'FALLA: PowerBI_JIGLEMA todavia puede leer tablas.';
END TRY
BEGIN CATCH
    PRINT CONCAT('PASS: lectura directa denegada (error ', ERROR_NUMBER(), ').');
END CATCH;
REVERT;
GO
