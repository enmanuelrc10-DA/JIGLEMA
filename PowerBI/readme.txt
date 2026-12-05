# JIGLEMA – Conexión y actualización de Power BI

Este documento explica cómo configurar Power BI Desktop para conectarse a la base de datos **JIGLEMA** en SQL Server y actualizar los informes del proyecto desde una computadora diferente.

## 1. Requisitos previos

Antes de comenzar, es necesario contar con:

- [Microsoft Power BI Desktop](https://www.microsoft.com/es-es/power-platform/products/power-bi/desktop).
- Microsoft SQL Server (preferiblemente SQL Server Express 2019 o superior).
- SQL Server Management Studio (SSMS).
- Una copia de la base de datos JIGLEMA.
- El archivo `.pbix` del proyecto.

## 2. Preparar la base de datos JIGLEMA

La base de datos debe estar instalada y disponible en SQL Server.

Si todavía no se encuentra instalada:

1. Descargar los scripts SQL del repositorio.
2. Ejecutar los scripts de creación de la base de datos.
3. Ejecutar los scripts necesarios para insertar los datos.
4. Verificar que la base de datos `JIGLEMA` exista.
5. Comprobar que los procedimientos almacenados utilizados por Power BI estén creados.

## 3. Habilitar autenticación de SQL Server

Power BI utilizará un usuario específico para conectarse a la base de datos.

En SQL Server Management Studio:

1. Abrir las propiedades del servidor.
2. Seleccionar **Security**.
3. Habilitar **SQL Server and Windows Authentication mode**.
4. Reiniciar el servicio de SQL Server.

## 4. Crear el usuario de Power BI

Se recomienda utilizar un usuario independiente para Power BI, con permisos de lectura y ejecución de los procedimientos almacenados que necesiten los informes.

Ejecutar el siguiente script desde SSMS utilizando una cuenta administradora.

**Importante:** reemplazar la contraseña por una propia y segura.

```sql
-- Crear inicio de sesión
USE master;
GO

CREATE LOGIN PowerBI_JIGLEMA
WITH PASSWORD = 'COLOCAR_CONTRASENA_SEGURA';
GO

-- Crear usuario en JIGLEMA
USE JIGLEMA;
GO

CREATE USER PowerBI_JIGLEMA
FOR LOGIN PowerBI_JIGLEMA;
GO

-- Permisos de lectura
ALTER ROLE db_datareader
ADD MEMBER PowerBI_JIGLEMA;
GO

-- Permiso para ejecutar el procedimiento utilizado
-- por el informe de ventas mensuales por marca

GRANT EXECUTE
ON OBJECT::dbo.usp_R3_VentasMensualesMarca
TO PowerBI_JIGLEMA;
GO
```

Si el usuario ya existe, no se debe ejecutar nuevamente el script de creación sin comprobar primero su existencia.

Si Power BI utiliza otros procedimientos almacenados, también se deben conceder los permisos `EXECUTE` correspondientes.

## 5. Identificar el servidor SQL Server

Cada computadora puede tener un nombre de servidor diferente.

Para identificarlo, ejecutar en SSMS:

```sql
SELECT
    @@SERVERNAME AS NombreServidor,
    SERVERPROPERTY('InstanceName') AS NombreInstancia;
```

Por ejemplo, si el resultado es:

```text
NombreServidor: LAPTOP-FNILRGS2\SQLEXPRESS
NombreInstancia: SQLEXPRESS
```

Se puede utilizar:

```text
LAPTOP-FNILRGS2\SQLEXPRESS
```

También se puede utilizar:

```text
localhost\SQLEXPRESS
```

**Importante:**

- `localhost` funciona cuando SQL Server está instalado en la misma computadora donde se ejecuta Power BI.
- Si SQL Server está instalado en otra computadora, se debe utilizar el nombre del equipo servidor y permitir las conexiones de red correspondientes.

## 6. Configurar Power BI Desktop

Abrir el archivo `.pbix` del proyecto.

Si es la primera conexión, seguir estos pasos:

1. Abrir Power BI Desktop.
2. Seleccionar **Obtener datos**.
3. Seleccionar **Base de datos SQL Server**.
4. Introducir los siguientes datos:

| Campo | Valor |
|---|---|
| Servidor | Nombre de la instancia SQL Server |
| Base de datos | JIGLEMA |
| Modo de conectividad | Importar |

5. Seleccionar **Aceptar**.

## 7. Configurar las credenciales

Cuando Power BI solicite autenticación, seleccionar:

**Authentication kind: Basic**

Introducir las credenciales:

| Campo | Valor |
|---|---|
| Username | PowerBI_JIGLEMA |
| Password | Contraseña configurada en SQL Server |
| Privacy Level | Organizational |

Si aparece el error relacionado con la conexión cifrada y el certificado del servidor no es de confianza, se puede desmarcar **Use encrypted connection** para esta conexión local de desarrollo.

Se recomienda configurar certificados válidos y utilizar conexiones cifradas cuando se trabaje en un entorno compartido o de producción.

## 8. Actualizar los informes

Una vez establecida la conexión:

1. Abrir el archivo de Power BI.
2. Seleccionar la opción **Actualizar (Refresh)**.
3. Esperar a que finalice la consulta de los datos.
4. Verificar que los gráficos, indicadores y tablas presenten información actualizada.

Si aparece un error de permisos, verificar que el usuario `PowerBI_JIGLEMA` tenga acceso a las tablas y permisos `EXECUTE` sobre los procedimientos almacenados utilizados por el informe.

## 9. Solución de problemas frecuentes

| Error | Posible solución |
|---|---|
| Invalid credentials | Verificar usuario, contraseña y tipo de autenticación Basic. |
| Encrypted connection | Revisar la configuración de cifrado y el certificado del servidor. |
| Login failed | Comprobar que esté habilitada la autenticación mixta de SQL Server. |
| Server not found | Verificar el nombre de la instancia y que el servicio SQL Server esté iniciado. |
| EXECUTE permission denied | Otorgar permisos EXECUTE sobre el procedimiento correspondiente. |
| Cannot open database JIGLEMA | Verificar que la base de datos exista y que el usuario tenga acceso. |

## 10. Consideraciones importantes

- No compartir contraseñas en el repositorio de GitHub.
- Cada persona debe utilizar sus propias credenciales de acceso.
- El usuario de Power BI debe tener únicamente los permisos necesarios.
- Si la base de datos está instalada en otra computadora, esta debe permitir conexiones de red y SQL Server debe estar configurado para aceptarlas.
- Para actualizar informes publicados en Power BI Service desde una base de datos local, será necesario configurar un On-premises Data Gateway.

---

**Proyecto JIGLEMA**

Base de datos: SQL Server  
Herramienta de visualización: Microsoft Power BI Desktop  
Conexión: SQL Server mediante autenticación de usuario y contraseña.
