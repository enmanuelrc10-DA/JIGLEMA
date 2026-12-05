
/*
  USUARIO DE CONEXION PARA POWER BI
  Base de datos: JIGLEMA
*/

-- 1. Crear o actualizar el inicio de sesión
USE master;
GO

IF NOT EXISTS (
    SELECT 1
    FROM sys.sql_logins
    WHERE name = 'PowerBI_JIGLEMA'
)
BEGIN
    CREATE LOGIN PowerBI_JIGLEMA
    WITH PASSWORD = 'CAMBIAR_POR_UNA_CLAVE_SEGURA';
END
ELSE
BEGIN
    ALTER LOGIN PowerBI_JIGLEMA
    WITH PASSWORD = 'CAMBIAR_POR_UNA_CLAVE_SEGURA',
         CHECK_POLICY = ON;
END;
GO

-- 2. Seleccionar la base de datos
USE JIGLEMA;
GO

-- 3. Crear o vincular el usuario
IF DATABASE_PRINCIPAL_ID('PowerBI_JIGLEMA') IS NULL
BEGIN
    CREATE USER PowerBI_JIGLEMA
    FOR LOGIN PowerBI_JIGLEMA;
END
ELSE
BEGIN
    ALTER USER PowerBI_JIGLEMA
    WITH LOGIN = PowerBI_JIGLEMA;
END;
GO

-- 4. Otorgar permisos de lectura
IF NOT EXISTS (
    SELECT 1
    FROM sys.database_role_members rm
    INNER JOIN sys.database_principals r
        ON rm.role_principal_id = r.principal_id
    INNER JOIN sys.database_principals u
        ON rm.member_principal_id = u.principal_id
    WHERE r.name = 'db_datareader'
      AND u.name = 'PowerBI_JIGLEMA'
)
BEGIN
    ALTER ROLE db_datareader
    ADD MEMBER PowerBI_JIGLEMA;
END;
GO

-- 5. Permitir ejecutar el procedimiento de ventas
GRANT EXECUTE
ON OBJECT::dbo.usp_R3_VentasMensualesMarca
TO PowerBI_JIGLEMA;
GO

