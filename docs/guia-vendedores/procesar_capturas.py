#!/usr/bin/env python3
"""Procesa las capturas crudas de la guía para vendedores.

Uso:
  python3 procesar_capturas.py CRUDAS ZONAS SALIDA --personas P.txt --productos Q.txt

- CRUDAS: carpeta con los PNG crudos (teléfono y web-*).
- ZONAS: zonas.json con, por imagen (nombre sin extensión), rectángulos extra
  a tapar ("tapar": [[x, y, ancho, alto], ...]), recorte opcional
  ("recorte": [x, y, ancho, alto]) o un mosaico de pedazos ("mosaico":
  [[pedazo, pedazo, ...], ...], cada fila se une a lo ancho y las filas se
  apilan), "sin_ocr": true para tapar solo las zonas
  manuales (cuando el OCR junta el RUT con una etiqueta que debe verse) y
  "omitir": true para no publicarla.
- P.txt: nombres de clientes, direcciones, ciudades, vendedores y usuarios (uno
  por línea). NO se versiona: se exporta de la base de PRUEBAS al momento.
- Q.txt: descripciones de productos (para no tapar productos por error).

Tapa automáticamente, leyendo el texto con tesseract, toda línea que tenga un
RUT, un teléfono o palabras de P.txt; después tapa las zonas de ZONAS. Reduce a
540 px (teléfono) o 900 px (web) de ancho y guarda JPEG calidad 72.
"""
import argparse
import csv
import io
import json
import re
import subprocess
import sys
import unicodedata
from pathlib import Path

ANCHO_TELEFONO = 540
ANCHO_WEB = 900
CALIDAD = 72
RELLENO = 10  # px alrededor de cada línea tapada
GRIS = "#9e9e9e"

# Palabras de pantalla que también existen en nombres/direcciones de clientes.
PALABRAS_DE_PANTALLA = {
    "VENTA", "VENTAS", "NUEVA", "CLIENTE", "CLIENTES", "PRODUCTO", "PRODUCTOS",
    "BUSCAR", "TOTAL", "AGREGAR", "FINALIZAR", "GUARDAR", "DETALLE", "FECHA",
    "FACTURACION", "FACTURAR", "FACTURADA", "FACTURADAS", "METODO", "PAGO",
    "CONTADO", "EFECTIVO", "TRANSFERENCIA", "CREDITO", "CRED", "TARJETA",
    "DEBITO", "CHEQUE", "ABONO", "TRANSPORTE", "VENDEDOR", "DIAS", "STOCK",
    "PRECIO", "UNITARIO", "DESCUENTO", "CANTIDAD", "PESO", "CONEXION",
    "SERVIDOR", "PENDIENTE", "ENVIO", "TERMINADA", "CURSO", "REINTENTAR",
    "SENAL", "NOVIEMBRE", "MAPA", "FALTANTES", "HOJA", "RUTA", "NUMERADOS",
    "GESTIONAR", "USUARIOS", "LISTAS", "METAS", "INICIO", "RESULTADO",
    "CODIGO", "NOMBRE", "NETO", "ACCIONES", "HORA", "LISTA", "SELECTED",
    "ITEM", "SIGUIENTE", "ATRAS", "NORMAL", "NUMERO", "PARA", "COMENZAR",
    "PRIMER", "ESTA", "HAY", "AUN", "CONFIRMAR", "CANCELAR", "MASTERSOFT",
    "ACCION", "PUEDE", "DESHACER", "TOTAL", "DIPALZA", "NETO", "IVA", "ILA",
}

RUT = re.compile(r"\b\d{1,2}\.?\d{3}\.?\d{3}-?[\dkK]\b|\b0\d{8}[\dkK]\b")
TELEFONO = re.compile(r"\b\d{8,9}\b")


def normalizar(palabra):
    sin_tildes = unicodedata.normalize("NFD", palabra.upper())
    return "".join(c for c in sin_tildes if c.isalpha())


def palabras(texto):
    return [p for p in (normalizar(w) for w in texto.split()) if len(p) >= 3]


def cargar_vocabulario(personas, productos):
    de_productos = {p for linea in Path(productos).read_text().splitlines() for p in palabras(linea)}
    de_personas = {p for linea in Path(personas).read_text().splitlines() for p in palabras(linea)}
    return de_personas - de_productos - PALABRAS_DE_PANTALLA


def lineas_ocr(imagen, aumento=1):
    """Líneas de texto con sus palabras y cajas. Con aumento > 1 amplía la
    imagen antes de leerla (la letra chica de la web se lee mal a 1x) y
    devuelve las cajas en coordenadas de la imagen original."""
    ampliada = subprocess.run(
        ["magick", str(imagen), "-resize", f"{aumento * 100}%", "png:-"],
        capture_output=True, check=True).stdout
    salida = subprocess.run(
        ["tesseract", "-", "-", "--psm", "11", "tsv"],
        input=ampliada, capture_output=True, check=True).stdout.decode()
    lineas = {}
    for fila in csv.DictReader(io.StringIO(salida), delimiter="\t", quoting=csv.QUOTE_NONE):
        texto = (fila.get("text") or "").strip()
        if not texto or fila["level"] != "5":
            continue
        clave = (fila["block_num"], fila["par_num"], fila["line_num"])
        x, y, w, h = (int(fila[k]) // aumento for k in ("left", "top", "width", "height"))
        lineas.setdefault(clave, []).append((texto, (x, y, x + w, y + h)))
    return list(lineas.values())


def caja(cajas):
    return (min(c[0] for c in cajas), min(c[1] for c in cajas),
            max(c[2] for c in cajas), max(c[3] for c in cajas))


def zonas_de_linea(linea, vocabulario):
    """Rectángulos a tapar de una línea OCR: la línea entera si es un nombre o
    dirección; solo las palabras con RUT/teléfono si no (para no tapar
    etiquetas como "Pendiente de envío" que comparten línea con el RUT)."""
    texto = " ".join(t for t, _ in linea)
    if es_nombre(texto, vocabulario):
        return [caja([c for _, c in linea])]
    return [c for t, c in linea if RUT.search(t) or TELEFONO.search(t)]


def es_nombre(texto, vocabulario):
    ps = palabras(texto)
    if not ps:
        return False
    coinciden = sum(p in vocabulario for p in ps)
    return coinciden >= 2 or (coinciden >= 1 and coinciden / len(ps) >= 0.5)


def procesar(imagen, zonas, salida, vocabulario):
    nombre = imagen.stem
    cfg = zonas.get(nombre, {})
    if cfg.get("omitir"):
        return None
    es_web = nombre.startswith("web-")
    rects = []
    for linea in ([] if cfg.get("sin_ocr") else lineas_ocr(imagen, 3 if es_web else 1)):
        for x0, y0, x1, y1 in zonas_de_linea(linea, vocabulario):
            rects.append((x0 - RELLENO, y0 - RELLENO, x1 + RELLENO, y1 + RELLENO))
    for x, y, w, h in cfg.get("tapar", []):
        rects.append((x, y, x + w, y + h))

    dibujo = []
    for x0, y0, x1, y1 in rects:
        dibujo += ["-fill", GRIS, "-draw", f"roundrectangle {x0},{y0} {x1},{y1} 12,12"]
    ancho = ANCHO_WEB if es_web else ANCHO_TELEFONO
    recorte = []
    if "recorte" in cfg:
        x, y, w, h = cfg["recorte"]
        recorte = ["-crop", f"{w}x{h}+{x}+{y}", "+repage"]
    elif "mosaico" in cfg:
        # Filas de pedazos: cada fila une sus pedazos de izquierda a derecha y
        # las filas se apilan. Sirve para dejar de una tabla ancha de la web
        # solo las columnas que importan, legible en un celular.
        recorte = ["-write", "mpr:base", "+delete"]
        for fila in cfg["mosaico"]:
            recorte.append("(")
            for x, y, w, h in fila:
                recorte += ["(", "mpr:base", "-crop", f"{w}x{h}+{x}+{y}", "+repage", ")"]
            recorte += ["-background", "white", "+append", ")"]
        recorte += ["-background", "white", "-gravity", "west", "-append",
                    "-bordercolor", "white", "-border", "12"]
    destino = salida / f"{nombre}.jpg"
    subprocess.run(
        ["magick", str(imagen), *dibujo, *recorte, "-resize", f"{ancho}x>",
         "-strip", "-quality", str(CALIDAD), str(destino)],
        check=True)
    return destino, len(rects)


def main():
    ap = argparse.ArgumentParser()
    ap.add_argument("crudas")
    ap.add_argument("zonas")
    ap.add_argument("salida")
    ap.add_argument("--personas", required=True)
    ap.add_argument("--productos", required=True)
    a = ap.parse_args()

    vocabulario = cargar_vocabulario(a.personas, a.productos)
    zonas = json.loads(Path(a.zonas).read_text())
    salida = Path(a.salida)
    salida.mkdir(parents=True, exist_ok=True)
    for imagen in sorted(Path(a.crudas).glob("*.png")):
        r = procesar(imagen, zonas, salida, vocabulario)
        if r:
            destino, n = r
            print(f"{destino.name}: {n} zonas tapadas, {destino.stat().st_size // 1024} KB")
    return 0


if __name__ == "__main__":
    sys.exit(main())
