"""Referencia INDEPENDIENTE de las extracciones A1-A5 (punto 3 de JIGLEMA).

Lee SQL/SQL_Server/05_carga_datos.sql como texto, reproduce en Python la
logica de carga (carrito -> compra -> estados) con aritmetica Decimal y
calcula lo que deben devolver los SP de 06b_extracciones_analiticas.sql.

NO es evidencia de ejecucion en SQL Server: sirve para fijar los valores
esperados de 07d_pruebas_extracciones.sql y para revisar a mano las
salidas reales. Primero concilia contra Documentacion/referencia_carga_05.json
(cifras del punto 2 ya confirmadas en SQL Server); si no coincide, se detiene.

Uso:  python Documentacion/referencia_punto3/calcular_referencia_punto3.py
Salida: referencia_punto3.json y muestras_referencia/A1..A5_*.csv en esta carpeta.
"""
import csv
import json
import re
from collections import defaultdict
from datetime import date, datetime, timedelta
from decimal import Decimal, ROUND_HALF_UP
from itertools import combinations
from pathlib import Path

AQUI = Path(__file__).resolve().parent
ROOT = AQUI.parents[1]
CARGA = (ROOT / 'SQL' / 'SQL_Server' / '05_carga_datos.sql').read_text(encoding='latin-1')
REF2 = json.loads((ROOT / 'Documentacion' / 'referencia_carga_05.json').read_text(encoding='utf-8'))
D = Decimal
CENT = D('0.01')


def r2(x):
    return x.quantize(CENT, rounding=ROUND_HALF_UP)


def bloque(tabla):
    """Filas de 'INSERT INTO #tabla (...) VALUES (...),(...);' como tuplas."""
    m = re.search(r'INSERT INTO #' + tabla + r' \([^)]*\) VALUES\s*(.*?);\s*\nGO', CARGA, re.S)
    filas = []
    for t in re.findall(r"\((.*?)\)\s*[,;]?\s*$", m.group(1), re.M):
        valores = re.findall(r"'((?:[^']|'')*)'|(-?\d+(?:\.\d+)?)|(NULL)", t)
        filas.append(tuple(a if a or (not b and not c) else (b if b else None) for a, b, c in valores))
    return filas


marcas = [f[0] for f in bloque('Marca')]
categorias = [f[0] for f in bloque('Cat')]
id_marca = {n: i + 1 for i, n in enumerate(marcas)}
id_cat = {n: i + 1 for i, n in enumerate(categorias)}

productos = {}
for i, (nom, mar, cat, _des, cos, pre) in enumerate(bloque('Prod'), 1):
    productos[nom] = dict(id=i, nombre=nom, marca=id_marca[mar], categoria=id_cat[cat],
                          costo=D(cos), precio=D(pre))
prod_por_id = {p['id']: p for p in productos.values()}

variantes = {}
for i, (prod, sku, _t, _c, minimo) in enumerate(bloque('Var'), 1):
    variantes[sku] = dict(id=i, sku=sku, producto=productos[prod]['id'], minimo=int(minimo), stock=0, mov=0)

clientes = {}
for i, (ide, nom, _cor, _tel, fec) in enumerate(bloque('Cli'), 1):
    clientes[ide] = dict(id=i, nombre=nom, registro=datetime.fromisoformat(fec))

movimientos = 0
for fec, sku, tipo, cant, _mot, _prov in bloque('Mov'):
    delta = int(cant) if tipo != 'Salida' else -int(cant)
    v = variantes[sku]
    assert v['stock'] + delta >= 0, 'La carga dejaria stock negativo'
    v['stock'] += delta
    v['mov'] += delta
    movimientos += 1

# ---- Promociones: vigentes al cargar (fechas relativas a HOY) ------------
# 1 'Descuento de temporada' 15% Camisetas, Camisas (vigente)
# 2 'Liquidacion de calzado' 8 fijo Calzado + Camiseta Basica Algodon (vigente)
# 3, 4 vencidas; 5 futura. IdProductoPromocion sigue el orden de insercion.
promo_lineas = []  # (IdProductoPromocion, IdProducto, tipo, valor)
orden_insercion = [(1, 'Camisetas'), (1, 'Camisas'), (2, 'Calzado'), (3, 'Pantalones'), (3, 'Jeans'),
                   (4, 'Chaquetas'), (5, 'Vestidos'), (5, 'Faldas')]
vigentes = {1: ('Porcentaje', D(15)), 2: ('MontoFijo', D(8))}
# El INSERT...SELECT con JOIN no garantiza orden; el desempate solo importa
# con descuentos iguales, que aqui no ocurren (se verifica abajo).
pp = 0
for promo, cat in orden_insercion:
    for p in sorted(productos.values(), key=lambda x: x['id']):
        if p['categoria'] == id_cat[cat]:
            pp += 1
            promo_lineas.append((pp, p['id'], promo))
pp += 1
promo_lineas.append((pp, productos['Camiseta Basica Algodon']['id'], 2))
promos_activas = False


def mejor_promo(id_producto):
    if not promos_activas:
        return None, D('0.00')
    precio = prod_por_id[id_producto]['precio']
    opciones = []
    for ipp, idp, promo in promo_lineas:
        if idp == id_producto and promo in vigentes:
            tipo, valor = vigentes[promo]
            desc = r2(precio * valor / 100) if tipo == 'Porcentaje' else min(valor, precio)
            opciones.append((-desc, ipp))
    if not opciones:
        return None, D('0.00')
    opciones.sort()
    if len(opciones) > 1:
        assert opciones[0][0] != opciones[1][0], 'Empate de promociones: el orden importaria'
    return opciones[0][1], -opciones[0][0]


# ---- Pedidos ----------------------------------------------------------------
pedidos, lineas = [], []
patron = re.compile(r"EXEC dbo\.usp_Carga_Pedido @Identificacion = '([^']+)', @Fecha = '([^']+)', "
                    r"@Metodo = '[^']+',\s*@Lineas = '([^']+)',\s*@EstadoFinal = '([^']+)'")
partes = CARGA.split('EXEC dbo.usp_Carga_Promociones;')
assert len(partes) == 2
id_detalle = 0
for bloque_texto, activas in ((partes[0], False), (partes[1], True)):
    promos_activas = activas
    for ide, fec, txt, estado in patron.findall(bloque_texto):
        f = datetime.fromisoformat(fec)
        cli = clientes[ide]
        items = sorted(txt.split(','))  # STRING_SPLIT ... ORDER BY value
        id_pedido = len(pedidos) + 1
        lin = []
        for it in items:
            sku, cant = it.split(':')
            v = variantes[sku]
            p = prod_por_id[v['producto']]
            ipp, desc = mejor_promo(p['id'])
            cant = int(cant)
            assert v['stock'] >= cant, 'La compra se rechazaria por stock: ' + sku
            id_detalle += 1
            lin.append(dict(IdPedido=id_pedido, IdDetalle=id_detalle, IdVariante=v['id'], SKU=sku,
                            IdProducto=p['id'], IdMarca=p['marca'], IdCategoria=p['categoria'],
                            Cantidad=cant, Precio=p['precio'], Costo=p['costo'], Desc=desc,
                            Neto=r2(cant * (p['precio'] - desc)), IdPP=ipp))
        for l in lin:
            variantes[l['SKU']]['stock'] -= l['Cantidad']
            variantes[l['SKU']]['mov'] -= l['Cantidad']
            movimientos += 1
        # Historial de estados con las fechas exactas de usp_Carga_Pedido
        hist = [(f, 'Pendiente'), (f, 'Confirmado')]
        if estado == 'Cancelado':
            hist.append((f + timedelta(days=1), 'Cancelado'))
            for l in lin:
                variantes[l['SKU']]['stock'] += l['Cantidad']
                variantes[l['SKU']]['mov'] += l['Cantidad']
                movimientos += 1
        for paso, dias in (('Preparando', 1), ('Enviado', 2), ('Entregado', 5)):
            if estado in ('Preparando', 'Enviado', 'Entregado')[('Preparando', 'Enviado', 'Entregado').index(paso):]:
                hist.append((f + timedelta(days=dias), paso))
        pedidos.append(dict(IdPedido=id_pedido, IdCliente=cli['id'], Fecha=f, Estado=estado, hist=hist,
                            Subtotal=sum(r2(l['Cantidad'] * l['Precio']) for l in lin),
                            Descuento=sum(r2(l['Cantidad'] * l['Desc']) for l in lin)))
        lineas.extend(lin)

ES_VENTA = {'Confirmado', 'Preparando', 'Enviado', 'Entregado'}
validos = {p['IdPedido'] for p in pedidos if p['Estado'] in ES_VENTA}
ventas = [l for l in lineas if l['IdPedido'] in validos]
fecha_ped = {p['IdPedido']: p['Fecha'] for p in pedidos}

# ---- Conciliacion contra la referencia del punto 2 (ya validada en SQL) ----
total = sum(l['Neto'] for l in ventas)
costo = sum(l['Cantidad'] * l['Costo'] for l in ventas)
assert len(pedidos) == REF2['pedidos'] == 36
assert len(validos) == REF2['pedidos_validos']
assert len(ventas) == REF2['lineas_validas'], (len(ventas), REF2['lineas_validas'])
assert sum(l['Cantidad'] for l in ventas) == REF2['unidades']
assert total == D(REF2['ventas']), total
assert r2(costo) == D(REF2['costo'])
for mes in REF2['R4']:
    m = int(mes['mes'][5:7])
    assert sum(l['Neto'] for l in ventas if fecha_ped[l['IdPedido']].month == m) == D(mes['ventas']), mes
print('Conciliacion con referencia_carga_05.json: OK')

# ---- A1 ---------------------------------------------------------------------
A1 = []
for l in sorted(ventas, key=lambda x: (fecha_ped[x['IdPedido']], x['IdPedido'], x['IdDetalle'])):
    p = pedidos[l['IdPedido'] - 1]
    A1.append(dict(IdPedido=l['IdPedido'], IdLinea=l['IdDetalle'], FechaPedido=p['Fecha'].isoformat(sep=' '),
                   FechaVenta=p['Fecha'].date().isoformat(), EstadoPedido=p['Estado'], IdCliente=p['IdCliente'], SKU=l['SKU'],
                   IdProducto=l['IdProducto'], IdCategoria=l['IdCategoria'],
                   Categoria=categorias[l['IdCategoria'] - 1], IdMarca=l['IdMarca'], Marca=marcas[l['IdMarca'] - 1],
                   Cantidad=l['Cantidad'], PrecioUnitario=str(l['Precio']), DescuentoUnitario=str(l['Desc']),
                   DescuentoLinea=str(r2(l['Cantidad'] * l['Desc'])), IngresoNeto=str(l['Neto']),
                   IdProductoPromocion=l['IdPP']))

# ---- A2 (anio 2026, formato largo) -----------------------------------------
A2 = []
for mes in range(1, 13):
    for c in range(1, len(categorias) + 1):
        sel = [l for l in ventas if fecha_ped[l['IdPedido']].year == 2026
               and fecha_ped[l['IdPedido']].month == mes and l['IdCategoria'] == c]
        A2.append(dict(inicio_mes=date(2026, mes, 1).isoformat(), id_categoria=c,
                       unidades=sum(l['Cantidad'] for l in sel),
                       ingreso_neto=str(sum((l['Neto'] for l in sel), D('0.00')))))


# ---- A3 (perfil a fecha de corte, estado reconstruido con el historial) ----
def estado_al_corte(p, fin):
    previos = [e for f, e in p['hist'] if f < fin]
    return previos[-1] if previos else None


def a3(corte):
    fin = datetime.combine(corte + timedelta(days=1), datetime.min.time())
    filas = []
    for c in sorted(clientes.values(), key=lambda x: x['id']):
        if c['registro'] >= fin:
            continue
        ped = [p for p in pedidos if p['IdCliente'] == c['id'] and p['Fecha'] < fin
               and estado_al_corte(p, fin) in ES_VENTA]
        ids = {p['IdPedido'] for p in ped}
        monto = sum((l['Neto'] for l in lineas if l['IdPedido'] in ids), D('0.00'))
        ultima = max((p['Fecha'] for p in ped), default=None)
        filas.append(dict(FechaCorte=corte.isoformat(), IdCliente=c['id'],
                          FechaRegistro=c['registro'].date().isoformat(),
                          DiasDesdeRegistro=(corte - c['registro'].date()).days,
                          DiasDesdeUltimaCompra=None if ultima is None else (corte - ultima.date()).days,
                          NumeroPedidos=len(ped), MontoAcumulado=str(monto)))
    return filas


# ---- A4 (pares de SKU en pedidos validos) -----------------------------------
pares = defaultdict(set)
for idp in validos:
    skus = sorted({l['SKU'] for l in lineas if l['IdPedido'] == idp})
    for a, b in combinations(skus, 2):
        pares[(a, b)].add(idp)
A4 = [dict(SKU_A=a, SKU_B=b, PedidosConPar=len(s))
      for (a, b), s in sorted(pares.items(), key=lambda kv: (-len(kv[1]), kv[0]))]

# ---- A5 (calidad de datos) --------------------------------------------------
nvar = len(variantes)
A5 = [
    dict(Control='SKU duplicado', Evaluados=nvar, Incidencias=0),
    dict(Control='Producto con categoria ausente', Evaluados=len(productos), Incidencias=0),
    dict(Control='Total de pedido que no concilia', Evaluados=len(pedidos),
         Incidencias=0),
    dict(Control='Stock negativo', Evaluados=nvar, Incidencias=sum(1 for v in variantes.values() if v['stock'] < 0)),
    dict(Control='Stock que no concilia con movimientos', Evaluados=nvar,
         Incidencias=sum(1 for v in variantes.values() if v['stock'] != v['mov'])),
    dict(Control='Pedido valido sin lineas', Evaluados=len(validos), Incidencias=0),
]
for fila in A5:
    fila['Porcentaje'] = None if fila['Evaluados'] == 0 else str(
        (D(fila['Incidencias']) * 100 / fila['Evaluados']).quantize(D('0.0001')))

# ---- Cifras para Power BI (R3 por marca, 2026) -----------------------------
por_marca = defaultdict(lambda: D('0.00'))
for l in ventas:
    if fecha_ped[l['IdPedido']].year == 2026:
        por_marca[marcas[l['IdMarca'] - 1]] += l['Neto']

cortes = {c: a3(date.fromisoformat(c)) for c in ('2026-02-08', '2026-06-30', '2026-12-31')}
ref = {
    'advertencia': 'REFERENCIA INDEPENDIENTE calculada desde el script 05 con Python Decimal; '
                   'NO es evidencia de ejecucion T-SQL. Regenerar las muestras CSV desde SQL Server.',
    'A1': dict(filas=len(A1), ingreso_neto=str(sum(D(f['IngresoNeto']) for f in A1)),
               unidades=sum(f['Cantidad'] for f in A1), claves_repetidas=len(A1) - len({f['IdLinea'] for f in A1})),
    'A2_2026': dict(filas=len(A2), ingreso_neto=str(sum(D(f['ingreso_neto']) for f in A2)),
                    unidades=sum(f['unidades'] for f in A2),
                    filas_con_ventas=sum(1 for f in A2 if f['unidades'] > 0),
                    marzo_unidades=sum(f['unidades'] for f in A2 if f['inicio_mes'] == '2026-03-01')),
    'A3': {c: dict(clientes=len(f), sin_compras=sum(1 for x in f if x['NumeroPedidos'] == 0),
                   pedidos=sum(x['NumeroPedidos'] for x in f),
                   monto=str(sum(D(x['MontoAcumulado']) for x in f)),
                   detalle={x['IdCliente']: [x['DiasDesdeUltimaCompra'], x['NumeroPedidos'], x['MontoAcumulado']]
                            for x in f})
           for c, f in cortes.items()},
    'A4': dict(pares=len(A4), suma_pedidos=sum(f['PedidosConPar'] for f in A4),
               pares_en_2_o_mas=sum(1 for f in A4 if f['PedidosConPar'] >= 2), top=A4[:5]),
    'A5': A5,
    'movimientos_totales': movimientos,
    'powerbi_R3_2026_por_marca': {k: str(v) for k, v in sorted(por_marca.items(), key=lambda kv: -kv[1])},
}
(AQUI / 'referencia_punto3.json').write_text(json.dumps(ref, ensure_ascii=False, indent=2), encoding='utf-8')

muestras = AQUI / 'muestras_referencia'
muestras.mkdir(exist_ok=True)
for nombre, filas in (('A1_detalle_ventas', A1), ('A2_serie_mensual_categoria_2026', A2),
                      ('A3_perfil_clientes_corte_2026-06-30', cortes['2026-06-30']),
                      ('A4_canasta_pares_sku', A4), ('A5_calidad_datos', A5)):
    with (muestras / (nombre + '.csv')).open('w', encoding='utf-8', newline='') as s:
        w = csv.DictWriter(s, fieldnames=list(filas[0]))
        w.writeheader()
        for f in filas:
            w.writerow({k: ('' if v is None else v) for k, v in f.items()})
print(json.dumps({k: v for k, v in ref.items() if k not in ('A3',)}, ensure_ascii=False, indent=1)[:3000])
for c, f in ref['A3'].items():
    print('A3', c, {k: v for k, v in f.items() if k != 'detalle'})
