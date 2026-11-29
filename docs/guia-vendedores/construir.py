#!/usr/bin/env python3
"""Arma ciclo-venta.html a partir de plantilla.html, incrustando las capturas.

Uso: python3 construir.py   (desde docs/guia-vendedores/)

Reemplaza cada {{img:NOMBRE}} por la imagen capturas/NOMBRE.jpg en base64.
Sale con código 1 si falta una imagen, si queda algún marcador sin reemplazar
o si la página carga algo de internet (src/href con http): la página tiene
que funcionar sola, sin datos extra.
"""
import base64
import re
import sys
from pathlib import Path

AQUI = Path(__file__).resolve().parent
PLANTILLA = AQUI / "plantilla.html"
CAPTURAS = AQUI / "capturas"
SALIDA = AQUI / "ciclo-venta.html"
PESO_MAXIMO = 2_621_440  # 2,5 MB

MARCADOR = re.compile(r"\{\{img:([\w-]+)\}\}")
EXTERNO = re.compile(r"""(?:src|href)\s*=\s*["']https?:""", re.IGNORECASE)


def incrustar(m):
    imagen = CAPTURAS / f"{m.group(1)}.jpg"
    if not imagen.exists():
        raise FileNotFoundError(imagen)
    return "data:image/jpeg;base64," + base64.b64encode(imagen.read_bytes()).decode()


def main():
    html = PLANTILLA.read_text(encoding="utf-8")
    try:
        html = MARCADOR.sub(incrustar, html)
    except FileNotFoundError as e:
        print(f"Falta la imagen {e}", file=sys.stderr)
        return 1
    if "{{" in html:
        print("Quedó un marcador sin reemplazar", file=sys.stderr)
        return 1
    if EXTERNO.search(html):
        print("La página carga recursos de internet", file=sys.stderr)
        return 1
    SALIDA.write_text(html, encoding="utf-8")
    peso = SALIDA.stat().st_size
    print(f"{SALIDA.name}: {peso / 1024:.0f} KB")
    if peso > PESO_MAXIMO:
        print("Pesa más de 2,5 MB", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())
