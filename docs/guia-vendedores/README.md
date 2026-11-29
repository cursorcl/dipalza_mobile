# Guía para vendedores: el ciclo de una venta

Página para celular (`ciclo-venta.html`) y su PDF (`ciclo-venta.pdf`) que explican a los vendedores qué pasa con una venta con señal, sin señal y en la oficina. Diseño en `docs/superpowers/specs/2026-11-29-guia-ciclo-venta-vendedores-design.md`.

## Archivos

| Archivo | Qué es |
|---|---|
| `plantilla.html` | Texto y estilos de la página, con marcadores `{{img:NOMBRE}}` |
| `construir.py` | Arma `ciclo-venta.html` incrustando `capturas/NOMBRE.jpg` (falla si falta una imagen, si carga algo de internet o si pesa más de 2,5 MB) |
| `procesar_capturas.py` | Tapa datos de clientes en las capturas crudas y las reduce a JPEG |
| `capturas/zonas.json` | Zonas a tapar a mano (cuando el OCR no basta) y recortes: las capturas de la web se arman como mosaico con solo las columnas útiles, para que se lean en el celular |
| `capturas/lista.md` | Qué muestra cada captura y en qué parte va |
| `capturas/*.jpg` | Capturas ya procesadas (sin datos de clientes) |
| `capturas/crudas/` | Capturas originales. **No se versionan** (tienen nombres y RUT reales) |

## Regenerar

Requiere `magick` (ImageMagick), `tesseract`, `psql` y Google Chrome.

```bash
cd docs/guia-vendedores

# 1. Nombres de clientes/vendedores/usuarios y de productos, desde PRUEBAS.
#    Quedan FUERA del repo: contienen datos personales.
export PGPASSWORD=...   # clave de dipalza_app en PRUEBAS
q() { psql -h HOST_PRUEBAS -p PUERTO_PRUEBAS -U USUARIO_PRUEBAS -d ventas -At -c "$1"; }
q "select razon from dbo.cliente union all select direccion from dbo.cliente
   union all select ciudad from dbo.cliente union all select nombre from dbo.vendedor
   union all select nombre from dbo.app_user where nombre is not null" > /tmp/personas.txt
q 'select "Descripcion" from dbo.producto' > /tmp/productos.txt

# 2. Tapar y reducir las capturas.
python3 procesar_capturas.py capturas/crudas capturas/zonas.json capturas \
  --personas /tmp/personas.txt --productos /tmp/productos.txt
rm /tmp/personas.txt /tmp/productos.txt

# 3. Revisar CADA JPEG a ojo: ningún nombre ni RUT legible.

# 4. Armar la página y el PDF.
python3 construir.py
"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless --disable-gpu \
  --no-pdf-header-footer --print-to-pdf=ciclo-venta.pdf ciclo-venta.html
```

## Publicar

La carpeta `/opt/dipalza-app/downloads/` del servidor de producción ya es pública, así que no hace falta desplegar el servidor:

```bash
# SERVIDOR, PUERTO y USUARIO: los del acceso SSH a producción.
ssh -p PUERTO USUARIO@SERVIDOR 'mkdir -p /opt/dipalza-app/downloads/guia'
scp -P PUERTO ciclo-venta.html ciclo-venta.pdf USUARIO@SERVIDOR:/opt/dipalza-app/downloads/guia/
```

Queda en `/downloads/guia/ciclo-venta.html` (y `.pdf`) del dominio público de la aplicación.
