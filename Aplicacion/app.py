"""JIGLEMA - aplicacion minima (punto 4 del proyecto).

Pantalla 1: catalogo de productos con busqueda por nombre y filtros por
            marca, categoria y precio (dbo.usp_Producto_Buscar) y detalle
            con disponibilidad, oferta vigente y calificacion
            (dbo.usp_Producto_Obtener).
Pantalla 2: CRUD de la tabla MARCAS (crear, leer, editar y desactivar o
            reactivar). Las marcas no se borran: la politica del modelo es
            baja logica (Estado = 'Inactivo') para preservar el historial.

Toda lectura y escritura pasa por un SP; la interfaz solo envia parametros
y muestra resultados o el error que devuelve el SP. En cada accion se
muestra el EXEC exacto que se ejecuto (para la defensa).

Ejecutar:  streamlit run app.py
"""
from __future__ import annotations

import os
from decimal import Decimal

import pandas as pd
import streamlit as st

from db import ErrorSP, Jiglema, cadena_conexion

st.set_page_config(page_title='JIGLEMA', layout='wide')


# ---------------------------------------------------------------------------
# Conexion (del lado del servidor)
# ---------------------------------------------------------------------------
def configuracion() -> dict:
    """Lee .streamlit/secrets.toml [sqlserver] o variables JIGLEMA_*."""
    try:
        if 'sqlserver' in st.secrets:
            return dict(st.secrets['sqlserver'])
    except Exception:  # sin secrets.toml
        pass
    claves = ('servidor', 'base_datos', 'usuario', 'contrasena', 'driver',
              'autenticacion_windows', 'encrypt', 'trust_server_certificate')
    cfg = {k: os.environ['JIGLEMA_' + k.upper()] for k in claves if 'JIGLEMA_' + k.upper() in os.environ}
    if 'servidor' not in cfg:
        st.error('Falta la configuracion de conexion. Copie config_ejemplo.toml a .streamlit/secrets.toml '
                 'y complete sus datos (ver README de la aplicacion).')
        st.stop()
    return cfg


@st.cache_resource
def base() -> Jiglema:
    return Jiglema(cadena_conexion(configuracion()))


def ejecutar(sp: str, parametros: dict | None = None, salida: str | None = None):
    """Ejecuta un SP, muestra el EXEC y devuelve el resultado o None si fallo."""
    try:
        resultado = base().ejecutar(sp, parametros, salida)
    except ErrorSP as error:
        st.error(str(error))
        st.code(error.exec_texto, language='sql')
        return None
    except RuntimeError as error:
        st.error(str(error))
        return None
    with st.expander('SP ejecutado', expanded=False):
        st.code(resultado.exec_texto, language='sql')
    return resultado


def tabla(resultado, i: int = 0) -> pd.DataFrame:
    if resultado is None or i >= len(resultado.tablas):
        return pd.DataFrame()
    columnas, filas = resultado.tablas[i]
    return pd.DataFrame.from_records(filas, columns=columnas)


def opciones(sp: str) -> dict[str, int | None]:
    """Marcas o categorias activas para los filtros (via SP)."""
    resultado = ejecutar(sp, {'Texto': None, 'Estado': 'Activo'})
    datos = tabla(resultado)
    if datos.empty:
        return {'Todas': None}
    nombre = 'NombreMarca' if 'NombreMarca' in datos else 'NombreCategoria'
    clave = 'IdMarca' if 'IdMarca' in datos else 'IdCategoria'
    return {'Todas': None, **{fila[nombre]: int(fila[clave]) for _, fila in datos.iterrows()}}


# ---------------------------------------------------------------------------
# Pantalla 1: catalogo
# ---------------------------------------------------------------------------
def pantalla_catalogo():
    st.header('Catalogo de productos')
    st.caption('SP: dbo.usp_Producto_Buscar (lista y filtros) y dbo.usp_Producto_Obtener (detalle). '
               'Montos en unidades monetarias (u.m.).')
    with st.sidebar:
        st.subheader('Filtros')
        marcas = opciones('usp_Marca_Buscar')
        categorias = opciones('usp_Categoria_Buscar')
    c1, c2, c3 = st.columns([2, 1, 1])
    texto = c1.text_input('Buscar por nombre', placeholder='Ejemplo: camisa')
    marca = c2.selectbox('Marca', list(marcas))
    categoria = c3.selectbox('Categoria', list(categorias))
    c4, c5, c6 = st.columns([1, 1, 2])
    precio_min = c4.number_input('Precio minimo', min_value=0.0, value=None, step=1.0, format='%.2f')
    precio_max = c5.number_input('Precio maximo', min_value=0.0, value=None, step=1.0, format='%.2f')
    solo_stock = c6.checkbox('Solo productos con stock disponible')

    parametros = {
        'Texto': texto.strip() or None,
        'IdMarca': marcas[marca],
        'IdCategoria': categorias[categoria],
        'PrecioMin': None if precio_min is None else Decimal(str(precio_min)),
        'PrecioMax': None if precio_max is None else Decimal(str(precio_max)),
        'Estado': 'Activo',
        'SoloConStock': 1 if solo_stock else 0,
    }
    resultado = ejecutar('usp_Producto_Buscar', parametros)
    datos = tabla(resultado)
    if resultado is None:
        return
    st.write(f'{len(datos)} producto(s) encontrados.')
    st.dataframe(datos, hide_index=True, use_container_width=True)

    if datos.empty:
        return
    st.subheader('Detalle del producto')
    elegido = st.selectbox('Producto', datos['IdProducto'].tolist(),
                           format_func=lambda i: f"{i} - {datos.loc[datos['IdProducto'] == i, 'Nombre'].iloc[0]}")
    detalle = ejecutar('usp_Producto_Obtener', {'IdProducto': int(elegido)})
    if detalle is None:
        return
    st.markdown('**Datos y calificacion**')
    st.dataframe(tabla(detalle, 0), hide_index=True, use_container_width=True)
    st.markdown('**Variantes (SKU) y disponibilidad**')
    st.dataframe(tabla(detalle, 1), hide_index=True, use_container_width=True)
    oferta = tabla(detalle, 2)
    st.markdown('**Oferta vigente**')
    if oferta.empty:
        st.info('Sin oferta vigente para este producto.')
    else:
        st.dataframe(oferta, hide_index=True, use_container_width=True)


# ---------------------------------------------------------------------------
# Pantalla 2: CRUD de marcas
# ---------------------------------------------------------------------------
def pantalla_marcas():
    st.header('Mantenimiento de marcas')
    st.caption('SP: usp_Marca_Buscar, usp_Marca_Obtener, usp_Marca_Crear, usp_Marca_Actualizar y '
               'usp_Marca_CambiarEstado. No se borran marcas: se desactivan (baja logica) para '
               'conservar el historial de productos y ventas.')
    listar, crear, editar, estado = st.tabs(['Listar y buscar', 'Crear', 'Ver y editar', 'Desactivar / reactivar'])

    with listar:
        c1, c2 = st.columns([2, 1])
        texto = c1.text_input('Nombre contiene', key='buscar_marca')
        filtro = c2.selectbox('Estado', ['Todos', 'Activo', 'Inactivo'], key='estado_marca')
        resultado = ejecutar('usp_Marca_Buscar', {'Texto': texto.strip() or None,
                                                  'Estado': None if filtro == 'Todos' else filtro})
        st.dataframe(tabla(resultado), hide_index=True, use_container_width=True)

    with crear:
        with st.form('crear_marca', clear_on_submit=True):
            nombre = st.text_input('Nombre de la marca', max_chars=80)
            if st.form_submit_button('Crear marca'):
                resultado = ejecutar('usp_Marca_Crear', {'NombreMarca': nombre}, salida='IdMarca')
                if resultado is not None:
                    st.success(f'Marca creada con IdMarca = {resultado.salida}.')

    todas = tabla(ejecutar('usp_Marca_Buscar', {'Texto': None, 'Estado': None}))
    if todas.empty:
        return
    etiquetas = {int(f.IdMarca): f'{f.IdMarca} - {f.NombreMarca} ({f.Estado})' for f in todas.itertuples()}

    with editar:
        id_marca = st.selectbox('Marca', list(etiquetas), format_func=etiquetas.get, key='marca_editar')
        actual = ejecutar('usp_Marca_Obtener', {'IdMarca': id_marca})
        datos = tabla(actual)
        st.dataframe(datos, hide_index=True, use_container_width=True)
        if not datos.empty:
            with st.form('editar_marca'):
                nuevo = st.text_input('Nuevo nombre', value=str(datos.loc[0, 'NombreMarca']), max_chars=80)
                if st.form_submit_button('Guardar cambios'):
                    if ejecutar('usp_Marca_Actualizar', {'IdMarca': id_marca, 'NombreMarca': nuevo}) is not None:
                        st.success('Marca actualizada.')

    with estado:
        id_marca = st.selectbox('Marca', list(etiquetas), format_func=etiquetas.get, key='marca_estado')
        st.write('Una marca con productos activos no se puede desactivar: el SP lo rechaza y aqui se '
                 'muestra su mensaje.')
        c1, c2 = st.columns(2)
        if c1.button('Desactivar (baja logica)', type='primary'):
            if ejecutar('usp_Marca_CambiarEstado', {'IdMarca': id_marca, 'Estado': 'Inactivo'}) is not None:
                st.success('Marca desactivada.')
        if c2.button('Reactivar'):
            if ejecutar('usp_Marca_CambiarEstado', {'IdMarca': id_marca, 'Estado': 'Activo'}) is not None:
                st.success('Marca reactivada.')


# ---------------------------------------------------------------------------
st.sidebar.title('JIGLEMA')
pantalla = st.sidebar.radio('Pantalla', ['Catalogo', 'Marcas (CRUD)'])
if pantalla == 'Catalogo':
    pantalla_catalogo()
else:
    pantalla_marcas()
