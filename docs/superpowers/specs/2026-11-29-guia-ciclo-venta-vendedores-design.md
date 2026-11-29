# Guía para vendedores: el ciclo de una venta (con y sin señal)

## Para qué

Que los vendedores entiendan qué pasa con su venta desde que la arman en el
teléfono hasta que se factura, y sobre todo qué hacer cuando se corta la
señal: seguir vendiendo, sin miedo a perder la venta ni a duplicarla. Público
sin conocimiento técnico.

**Objetivos**
- Mostrar con capturas reales el flujo con señal y sin señal.
- Explicar en lenguaje simple qué pasa "en la oficina" (servidor y facturación),
  solo lo necesario para que el vendedor sepa cuándo su venta está lista.
- Que se pueda leer cómodamente en el celular.

**No es**
- Un manual de la web ni de la facturación (eso es para la oficina).
- Una explicación técnica (ETag, sincronización, uuid… no aparecen).

**Sería un fracaso si**
- Usa palabras técnicas o requiere a alguien que la explique.
- Expone datos de clientes reales (va a estar en una URL pública).
- No se lee bien en un teléfono.

## Enfoques considerados

- **A. Página web local, también exportada a PDF (elegido por el usuario).**
  Un HTML pensado para el celular, publicado en el servidor de producción, más
  un PDF para repartir por WhatsApp.
- B. PowerPoint: editable por el usuario, pero para el celular igual hay que
  pasarlo a PDF y no se adapta a pantallas chicas.

## Decisiones

- **Publicación:** `/opt/dipalza-app/downloads/guia/` en el servidor de
  producción, que ya es público (`/downloads/**`, `DownloadsStaticConfig`).
  URL: `/downloads/guia/ciclo-venta.html` del dominio público. No
  requiere cambios ni despliegue del server; solo copiar archivos.
- **Formato:** un único archivo HTML autocontenido (estilos e imágenes
  incluidos), para copiar y abrir sin dependencias ni internet extra.
  Diseño "celular primero": láminas una bajo otra con desplazamiento vertical,
  texto grande, una idea por lámina, captura del teléfono a lo alto. En un
  computador se ve centrado. Además se genera un PDF del mismo contenido.
- **Fuente en el repo:** `dipalza_mobile/docs/guia-vendedores/` (HTML fuente,
  capturas y el PDF generado).
- **Capturas:** reales, del DOOGEE contra PRUEBAS (el usuario maneja el
  teléfono, yo capturo con adb) y de la web en el 4200 con el navegador
  automatizado. Las imágenes se reducen y comprimen para que la página pese
  poco en datos móviles.
- **Privacidad (mi propuesta):** en todas las capturas se tapan nombre y RUT
  del cliente con una franja, o se usa un cliente de prueba. Ningún dato de
  usuarios ni contraseñas en pantalla.
- **Tono:** tuteo, frases cortas, verbos de acción ("Toca Finalizar").

## Contenido (borrador)

1. **Portada:** "Tu venta, paso a paso. Con señal y sin señal."
2. **El viaje de una venta** (dibujo simple): Teléfono → Oficina (servidor) → Factura.
3. **Con señal**
   - Abrir la app al empezar el día (se actualizan clientes y productos).
   - Nueva venta: cliente y condición de venta.
   - Agregar productos; numerados por piezas → la app calcula los kilos.
   - Finalizar → la venta llega al instante y muestra su hora.
4. **Sin señal**
   - Aparece el aviso rojo "No se puede conectar con el servidor": puedes
     seguir vendiendo igual.
   - Armar y finalizar la venta como siempre → queda "Pendiente de envío".
   - Aunque apagues el teléfono, la venta no se pierde.
   - Al volver la señal se envía sola: deja de decir "Pendiente" y muestra la
     hora en que la terminaste. No se duplica.
5. **En la oficina**
   - El servidor recibe y guarda tu venta (una sola vez).
   - La oficina la ve en el sistema y la factura.
   - Una venta facturada ya no se puede modificar en el teléfono.
6. **Recomendaciones**
   - Abre la app con señal antes de salir a ruta.
   - Deja la hora del teléfono en automático.
   - No borres la app ni sus datos si tienes ventas pendientes.
   - Si un numerado muestra 0 kg, avisa a la oficina.
7. **Preguntas frecuentes** (¿y si cierro sesión?, ¿y si se envía dos veces?,
   ¿cuánto demora en enviarse?).

## Lo que queda abierto

- **Facturación en las capturas (decidido por el usuario):** se crea una venta
  **totalmente nueva** en PRUEBAS y se factura de verdad, para mostrar todo su
  ciclo con la misma venta. El perfil local de IntelliJ factura en el
  Mastersoft de PRUEBAS, no en producción.
- La copia a `/opt/dipalza-app/downloads/guia/` en producción la hace el
  usuario o se hace con su autorización explícita.

## Para quien lo construye

Elegir paleta acorde a la app (rojo Dipalza), tipografía legible, orden exacto
de las capturas dentro de cada parte, y el texto final de cada lámina dentro
del tono acordado.
