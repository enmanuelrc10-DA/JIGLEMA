/* JIGLEMA | Usuario de la aplicacion con permisos minimos.
   Ejecutar como administrador DESPUES de instalar los scripts 01-06b.
   La aplicacion solo puede EJECUTAR los SP que usa; no tiene SELECT,
   INSERT, UPDATE ni DELETE sobre tablas (los SP acceden por
   encadenamiento de propiedad dbo).
   CAMBIAR la contrasena antes de ejecutar y NO subirla al repositorio.
*/
USE master;
GO
IF NOT EXISTS (SELECT 1 FROM sys.sql_logins WHERE name = 'app_jiglema')
    CREATE LOGIN app_jiglema WITH PASSWORD = 'CAMBIAR_POR_UNA_CLAVE_SEGURA', CHECK_POLICY = ON;
GO
USE JIGLEMA;
GO
IF DATABASE_PRINCIPAL_ID('app_jiglema') IS NULL
    CREATE USER app_jiglema FOR LOGIN app_jiglema;
GO
IF DATABASE_PRINCIPAL_ID('rol_app_jiglema') IS NULL
    CREATE ROLE rol_app_jiglema;
GO
-- Pantalla 1: catalogo (lista, filtros y detalle)
GRANT EXECUTE ON OBJECT::dbo.usp_Producto_Buscar    TO rol_app_jiglema;
GRANT EXECUTE ON OBJECT::dbo.usp_Producto_Obtener   TO rol_app_jiglema;
GRANT EXECUTE ON OBJECT::dbo.usp_Categoria_Buscar   TO rol_app_jiglema;
-- Pantalla 2: CRUD de marcas (usp_Marca_Buscar tambien llena el filtro de marcas)
GRANT EXECUTE ON OBJECT::dbo.usp_Marca_Buscar        TO rol_app_jiglema;
GRANT EXECUTE ON OBJECT::dbo.usp_Marca_Obtener       TO rol_app_jiglema;
GRANT EXECUTE ON OBJECT::dbo.usp_Marca_Crear         TO rol_app_jiglema;
GRANT EXECUTE ON OBJECT::dbo.usp_Marca_Actualizar    TO rol_app_jiglema;
GRANT EXECUTE ON OBJECT::dbo.usp_Marca_CambiarEstado TO rol_app_jiglema;
GO
IF NOT EXISTS (SELECT 1 FROM sys.database_role_members AS rm
               WHERE rm.role_principal_id = DATABASE_PRINCIPAL_ID('rol_app_jiglema')
                 AND rm.member_principal_id = DATABASE_PRINCIPAL_ID('app_jiglema'))
    ALTER ROLE rol_app_jiglema ADD MEMBER app_jiglema;
GO

/* Comprobacion: con el usuario de la app, un SP funciona y un SELECT directo falla (error 229). */
EXECUTE AS USER = 'app_jiglema';
EXEC dbo.usp_Marca_Buscar @Texto = NULL, @Estado = 'Activo';
BEGIN TRY
    EXEC ('SELECT TOP (1) * FROM dbo.MARCAS;');
    THROW 51700, 'FALLA: el usuario de la aplicacion puede leer tablas directamente.', 1;
END TRY
BEGIN CATCH
    IF ERROR_NUMBER() <> 229 BEGIN REVERT; THROW; END;
    PRINT 'PASS: SELECT directo denegado (error 229).';
END CATCH;
REVERT;
GO
