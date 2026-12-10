# JIGLEMA · Aplicación mínima

Aplicación en Python con Streamlit. Tiene dos pantallas y todas sus acciones ejecutan procedimientos almacenados. No hay SQL de negocio en el código: `db.py` solo arma `EXEC dbo.usp_... @Param = ?` y envía los valores como parámetros. La conexión se abre en el servidor de Streamlit, así que el navegador nunca recibe la contraseña.

## Pantallas y SP

| Pantalla | Acción | SP y parámetros |
|---|---|---|
| Catálogo | Llenar filtros de marca y categoría | `usp_Marca_Buscar @Texto = NULL, @Estado = 'Activo'` y `usp_Categoria_Buscar` con los mismos parámetros |
| Catálogo | Listar y filtrar | `usp_Producto_Buscar @Texto, @IdMarca, @IdCategoria, @PrecioMin, @PrecioMax, @Estado = 'Activo', @SoloConStock` |
| Catálogo | Detalle (datos y calificación, variantes con disponibilidad, oferta vigente) | `usp_Producto_Obtener @IdProducto` |
| Marcas | Listar y buscar | `usp_Marca_Buscar @Texto, @Estado` |
| Marcas | Crear | `usp_Marca_Crear @NombreMarca, @IdMarca OUTPUT` (muestra el Id creado) |
| Marcas | Leer | `usp_Marca_Obtener @IdMarca` |
| Marcas | Editar | `usp_Marca_Actualizar @IdMarca, @NombreMarca` |
| Marcas | Desactivar o reactivar | `usp_Marca_CambiarEstado @IdMarca, @Estado` |

Cada acción tiene un desplegable "SP ejecutado" con el EXEC exacto, para identificarlo en la defensa.

**Política de eliminación.** Las marcas no se borran. El modelo usa baja lógica (`Estado = 'Inactivo'`) para no romper el historial de productos y ventas. El SP no deja desactivar una marca que todavía tiene productos activos.

**Errores.** Si el SP lanza un error (por ejemplo `50003 Ya existe una marca con ese nombre.` o `50004 No se puede desactivar la marca: tiene productos activos.`), la pantalla lo muestra con su número, el nombre del SP y el EXEC que lo produjo.

## Instalación

Requisitos: Python 3.10 o superior, el [controlador ODBC 18 para SQL Server](https://learn.microsoft.com/sql/connect/odbc/download-odbc-driver-for-sql-server) y la base JIGLEMA instalada (scripts 01 a 06b).

```bash
cd Aplicacion
python -m venv .venv
.venv\Scripts\activate          # en macOS o Linux: source .venv/bin/activate
pip install -r requirements.txt
```

1. En SSMS, cambiar la contraseña dentro de `crear_usuario_app.sql` y ejecutarlo. Crea el login `app_jiglema` con permiso solo para los ocho SP de la tabla. Al final comprueba que un `SELECT` directo a MARCAS se rechaza con el error 229.
2. Copiar `config_ejemplo.toml` como `.streamlit/secrets.toml` (dentro de `Aplicacion`) y poner el servidor y la contraseña. Ese archivo está en `.gitignore`.
3. Ejecutar:

```bash
streamlit run app.py
```

Se abre en `http://localhost:8501`.

## Pruebas sin servidor

`test_db.py` prueba la capa de datos con una conexión simulada: que los valores viajan como parámetros (incluido un texto con comilla y `DROP TABLE`), que se lee el parámetro OUTPUT, que se recorren varios resultados y que el mensaje de error del SP se separa en número y texto.

```bash
python -m unittest test_db.py -v
```

## Prueba manual sugerida para la defensa

1. Catálogo: buscar "camisa", filtrar una marca y un precio máximo, abrir el detalle de un producto con oferta vigente (una camiseta o camisa tiene el 15 % de temporada).
2. Marcas: crear "Marca Demo" y ver el Id devuelto. Intentar crearla otra vez y ver el error 50003.
3. Editar el nombre, desactivarla y reactivarla.
4. Intentar desactivar "Urbano" y ver el error 50004 porque tiene productos activos.
