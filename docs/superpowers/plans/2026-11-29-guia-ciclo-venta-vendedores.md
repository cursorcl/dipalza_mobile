# Guía para vendedores: ciclo de una venta — Plan de implementación

> **Para agentes:** SUB-SKILL REQUERIDO: superpowers:executing-plans (el usuario trabaja sin subagentes). Los pasos usan casillas (`- [ ]`).

**Objetivo:** una página HTML autocontenida, legible en celular, con capturas reales del ciclo de una venta (con señal, sin señal, oficina y facturación), más su PDF, lista para copiar a `/opt/dipalza-app/downloads/guia/` en producción.

**Arquitectura:** las capturas crudas (PNG del DOOGEE con `adb exec-out screencap`, y de la web con Playwright) se procesan con un script que tapa datos de clientes, recorta, reduce y comprime a JPEG. Otro script arma `ciclo-venta.html` a partir de una plantilla e incrusta las imágenes en base64. El PDF se imprime con Chrome sin interfaz.

**Tecnología:** HTML/CSS sin librerías ni recursos externos; Python 3 + ImageMagick (`magick`, ya instalado) para procesar imágenes; Playwright (MCP) para capturar la web y verificar la página en ancho de celular; Chrome headless para el PDF.

**Spec:** `docs/superpowers/specs/2026-11-29-guia-ciclo-venta-vendedores-design.md`

## Restricciones globales

- Público: vendedores sin conocimiento técnico; tuteo, frases cortas, verbos de acción; sin palabras técnicas (ETag, servidor como "la oficina", uuid, sincronización…).
- Ningún nombre ni RUT de cliente legible en ninguna imagen; ningún usuario ni contraseña en pantalla.
- Un único archivo HTML autocontenido: cero `http://`/`https://` en `src`/`href` de recursos; sin fuentes ni scripts externos.
- Celular primero: sin desplazamiento horizontal a 360 px de ancho; texto base ≥ 16 px.
- Peso total del HTML ≤ 2,5 MB (datos móviles).
- Paleta acorde a la app (rojo Dipalza); se ve bien con modo oscuro del teléfono.
- Rama `docs/guia-ciclo-venta` desde `origin/main` en dipalza_mobile; PR con título `docs:`.
- Los datos de prueba viven en PRUEBAS (Postgres y Mastersoft del servidor de pruebas). Nada en producción, salvo la copia final que hace o autoriza el usuario.

## Puntos para la revisión

1. Una captura con el nombre o RUT del cliente sin tapar (franja corrida o mal ubicada) → se espera que ninguna imagen los muestre.
2. A 360 px algo se desborda (tabla, imagen o palabra larga) → se espera cero desplazamiento horizontal.
3. El HTML queda pesado por capturas sin comprimir → se espera ≤ 2,5 MB.
4. Con modo oscuro del teléfono, el texto queda ilegible → se espera fondo y texto definidos explícitamente.
5. Una lámina usa lenguaje técnico → se espera lenguaje de vendedor.

Cada punto tiene su verificación en la tarea 4.

---

### Tarea 1: Capturas del teléfono (con señal, sin señal y venta facturada)

**Archivos:**
- Crear: `docs/guia-vendedores/capturas/crudas/*.png` (no se versionan, en `.gitignore`)
- Crear: `docs/guia-vendedores/capturas/lista.md` (nombre de archivo → qué muestra → en qué lámina va)

**Interfaces:**
- Produce: PNG crudos con nombres `NN-tema.png` (por ejemplo `01-lista-ventas.png`, `12-pendiente-envio.png`) que consume la tarea 3.

- [ ] **Paso 1:** con IntelliJ arriba y `adb reverse tcp:8080 tcp:8080`, el usuario maneja el teléfono y yo capturo en cada pantalla: lista de ventas, nueva venta (cliente y condición), agregar producto normal, agregar numerado (piezas → kilos), detalle de la venta, Finalizar, venta enviada con su hora.
- [ ] **Paso 2:** cortar la señal (`adb reverse --remove-all`) y capturar: aviso rojo, venta nueva sin señal, "Pendiente de envío", la venta aún ahí después de reiniciar (opcional), y la venta enviada al volver la señal (`adb reverse tcp:8080 tcp:8080`).
- [ ] **Paso 3:** después de la facturación (tarea 2), capturar en el teléfono la venta ya cerrada (solo lectura).
- [ ] **Paso 4:** verificar en Postgres de PRUEBAS que la venta nueva existe una sola vez (`select ... from dbo.venta where uuid_movil = ...`).

Esperado: todas las pantallas del borrador del diseño tienen al menos una captura en `lista.md`.

### Tarea 2: Facturar la venta nueva y capturar la web

**Archivos:**
- Crear: `docs/guia-vendedores/capturas/crudas/web-*.png`

- [ ] **Paso 1:** en la web (localhost:4200) con Playwright, con el usuario iniciando sesión si hace falta (yo no escribo contraseñas): capturar la venta en "Ventas" / "Ventas por facturar".
- [ ] **Paso 2:** facturar la venta nueva desde la web (Mastersoft de PRUEBAS) y capturar el resultado y "Ventas facturadas".
- [ ] **Paso 3:** verificar en Postgres que la venta quedó `CLOSED`.

Esperado: 2 a 4 capturas de la web que muestran la misma venta antes y después de facturar.

### Tarea 3: Procesar las capturas

**Archivos:**
- Crear: `docs/guia-vendedores/procesar_capturas.py`
- Crear: `docs/guia-vendedores/capturas/zonas.json` (por imagen: rectángulos a tapar y recorte opcional)
- Crear: `docs/guia-vendedores/capturas/*.jpg` (procesadas, sí se versionan)

**Interfaces:**
- Produce: `capturas/NN-tema.jpg`, ancho máximo 540 px (teléfono) o 900 px (web), JPEG calidad 72.

- [ ] **Paso 1:** escribir `procesar_capturas.py crudas/ zonas.json salida/` llamando a `magick`: tapa cada rectángulo con una franja gris y el texto "Cliente", recorta y reduce.
- [ ] **Paso 2:** ejecutarlo y revisar visualmente cada JPEG (abrir cada imagen y confirmar que no se lee ningún nombre ni RUT).

Esperado: ninguna imagen supera 120 KB; nada legible de clientes.

### Tarea 4: Armar la página, verificarla y generar el PDF

**Archivos:**
- Crear: `docs/guia-vendedores/plantilla.html` (texto de las láminas, con marcadores `{{img:NN-tema}}`)
- Crear: `docs/guia-vendedores/construir.py` (reemplaza marcadores por `data:image/jpeg;base64,...`)
- Crear: `docs/guia-vendedores/ciclo-venta.html` y `docs/guia-vendedores/ciclo-venta.pdf` (generados, se versionan)
- Crear: `docs/guia-vendedores/README.md` (cómo regenerar y cómo publicar en `/opt/dipalza-app/downloads/guia/`)

- [ ] **Paso 1:** escribir `plantilla.html` con las láminas del diseño (portada, viaje de la venta, con señal, sin señal, oficina, recomendaciones, preguntas frecuentes).
- [ ] **Paso 2:** `construir.py` falla (sale con código ≠ 0) si queda un marcador sin imagen o si el resultado contiene `src="http` o `href="http`.
- [ ] **Paso 3:** verificar con Playwright a 360×780 y 390×844: `document.documentElement.scrollWidth <= window.innerWidth`, con modo oscuro (`emulate_media colorScheme: dark`) y claro; tomar captura de las primeras láminas y revisarla.
- [ ] **Paso 4:** verificar el peso: `stat -f%z ciclo-venta.html` ≤ 2.621.440.
- [ ] **Paso 5:** releer todo el texto buscando palabras técnicas (lista: servidor, API, token, ETag, sincroniz, uuid, base de datos, 304, endpoint) con `grep -i -E`; esperado: 0 coincidencias en el texto visible ("servidor" solo si se explica como "la oficina").
- [ ] **Paso 6:** generar el PDF: `"/Applications/Google Chrome.app/Contents/MacOS/Google Chrome" --headless --disable-gpu --no-pdf-header-footer --print-to-pdf=ciclo-venta.pdf ciclo-venta.html` y revisar 2 páginas.
- [ ] **Paso 7:** commit en `docs/guia-ciclo-venta`, push y PR `docs: guía para vendedores del ciclo de una venta`.

Esperado: página que se lee bien en el celular, PDF generado, PR abierto. La copia a producción queda para el usuario (comando en el README).
