# Datos maestros livianos y al día en el teléfono — diseño

Fecha: 2026-11-28 · Repos: `dipalza_server`, `dipalza_mobile`

## Por qué

El vendedor arma ventas sin señal con los clientes, productos y condiciones de venta guardados en el
teléfono (ver `2026-11-24-venta-sin-senal-design.md`). Dos preocupaciones del usuario:

1. **Que el teléfono tenga la información al día cuando se queda sin señal.** Hoy solo se actualiza al
   entrar a la app, al volver la señal y al abrir ciertas pantallas (con TTL de 15–30 min).
2. **El consumo de datos móviles.** Hoy cada actualización baja las listas completas sin comprimir.

## Lo que hay hoy (medido en PRUEBAS, 2026-11-28)

| Dato | Consulta | Tamaño aprox. (JSON sin comprimir) | Cambia en el server |
|---|---|---|---|
| Clientes del vendedor | `GET /api/clientes/vendedor` | hasta ~850 clientes ≈ 185 kB | sync Mastersoft cada 60 s |
| Productos (catálogo + precio + ILA + stock) | `GET /api/productos` | 935 productos ≈ 276 kB | precio cada 15 s, ILA cada 60 s, stock cada 15 s y con cada venta |
| ↳ solo la parte de stock | — | ≈ 51 kB | |
| Condiciones de venta | `GET /api/condicionventa` | 11 filas, < 1 kB | tablas maestras |
| Rutas / rutas del vendedor | `GET /api/rutas`, `GET /api/vendedores/{c}/{t}/rutas` | ~1 kB | tablas maestras / sync vendedores |

- El server **no comprime** respuestas (no hay `server.compression`).
- Ninguna consulta usa ETag.
- La web (`dipalza_web_client`) también usa `GET /api/productos`; las apps ya instaladas usan todas estas consultas.

## Objetivos

- Con señal, el teléfono revisa los datos maestros **cada 5 minutos**, además de al entrar a la app y al volver la señal.
- Una revisión sin cambios cuesta casi nada: el server responde **304 Not Modified** sin cuerpo.
- Toda respuesta JSON va comprimida (gzip).
- El stock, que cambia con cada venta, se baja aparte y liviano, para que su cambio no obligue a bajar el catálogo.

## No objetivos

- Deltas por fila ("solo lo que cambió desde X"). Queda como paso siguiente posible, solo para stock, si el stock completo sigue pesando.
- Cambiar cómo se consulta el stock "en vivo" al agregar un producto (`GET /api/productos/{articulo}`): queda igual.
- Cambiar la web.

## Anti-objetivos (sería un fracaso aunque funcione)

- Que una app ya instalada o la web dejen de funcionar: `GET /api/productos` y las demás consultas siguen respondiendo igual que hoy (solo se agregan compresión y ETag, que un cliente que no los pide ignora).
- Que sin señal el teléfono pierda lo que tenía guardado: un 304 o un fallo **nunca** borra la caché.
- Que el vendedor vea un producto sin precio o un stock de otro producto por un cruce mal hecho entre catálogo y stock.

## Enfoques considerados

- **A. ETag por consulta + stock separado + revisión cada 5 min** — *elegido por el usuario.* Piezas
  estándar, sin migración; el server sigue armando cada lista (barato).
- B. Una consulta de "versiones" por tipo y descargar solo lo que cambió: ahorra lo mismo que A con una pieza propia más que mantener.
- C. Deltas por fila: lo más ahorrador, pero exige versión por fila en BD (migración + triggers) y manejar borrados.

## Diseño

### Server (`dipalza_server`)

1. **Compresión:** `server.compression.enabled=true`, tipos `application/json` (y los de texto que ya
   sirve el frontend embebido), umbral `min-response-size` 1 KB. Aplica a todos los perfiles.
2. **ETag:** `ShallowEtagHeaderFilter` (Spring) registrado solo para:
   `/api/clientes/vendedor`, `/api/productos`, `/api/productos/catalogo`, `/api/productos/stock`,
   `/api/condicionventa`, `/api/rutas`, `/api/vendedores/*/*/rutas`.
   El filtro calcula el hash de la respuesta y, si coincide con `If-None-Match`, responde 304 sin cuerpo.
   Usar **ETag débil** (`W/"..."`, `setWriteWeakETag(true)`) para que convivan con la compresión.
   *Llamada mía:* registrar con `FilterRegistrationBean` y esos patrones, no global, para no tocar
   ventas, posiciones ni facturación.
3. **Consultas nuevas de productos** (las actuales quedan igual):
   - `GET /api/productos/catalogo` → todos los campos de `ProductoDTO` **menos** el stock
     (`stock`, `stockVentas`, `piezasVentas`).
   - `GET /api/productos/stock` → lista de `{articulo, stock, stockVentas, piezasVentas}`.
   - El catálogo **no incluye `costo`**: la app no lo usa y es un dato que no tiene por qué viajar a
     los teléfonos (*llamada mía*; `GET /api/productos` lo sigue entregando a la web).
   - `numerados` hoy siempre va `null` (`ProductoMapper`), así que no pesa; el catálogo no lo incluye.
   - `lastUpdate` va en el catálogo: cambia a lo más una vez al día por producto.
4. Orden del filtro respecto del JWT: el 304 solo se responde a pedidos autenticados (el filtro de ETag
   corre después de la autenticación). Una respuesta 401 nunca lleva ETag.

### App (`dipalza_mobile`)

1. **Pedido con hash:** las listas guardadas en el teléfono (`CachedListStore`) guardan también el ETag.
   Al pedir: se envía `If-None-Match` con el ETag guardado; **304** → se conserva lo guardado y se marca
   como revisado ahora; **200** → se reemplaza la lista y el ETag. Dio debe aceptar 304 como respuesta
   válida en esas consultas. Un error o falta de señal no toca lo guardado.
   *Llamada mía:* una sola pieza reutilizable ("descarga condicional") que usan clientes, catálogo,
   stock y condiciones, en vez de repetir la lógica en cada provider. Las rutas no se guardan en el
   teléfono (se consultan al elegir ruta, ~1 kB), así que en la app quedan como están; el server igual
   les pone ETag, que no molesta.
2. **Productos = catálogo + stock:** el bloc de productos baja catálogo y stock por separado y los
   junta por `articulo`. Un producto del catálogo sin fila de stock queda con stock 0; una fila de stock
   sin producto en el catálogo se ignora. Lo que ve el resto de la app (`ProductosModel` con stock)
   no cambia.
3. **Revisión cada 5 minutos:** `PrecargaDatosVenta` agrega un timer de 5 min que corre solo con sesión
   y con el servidor alcanzable (`ServerStatus.online`). Siempre manda el pedido con hash (sin TTL: el
   304 ya lo hace barato). Se mantienen los disparadores de entrar a la app y volver la señal.
   Los TTL actuales (15/30 min) dejan de decidir si se va a red; las pantallas siguen mostrando primero
   lo guardado.
4. **Compatibilidad hacia atrás del server:** la app nueva necesita las consultas nuevas. Orden de
   despliegue: server primero, después la app. Si la app nueva habla con un server viejo
   (`/api/productos/catalogo` responde 404), usa `GET /api/productos` como hoy.

## Cómo sabemos que funciona

- `curl` con `Accept-Encoding: gzip` contra PRUEBAS: la respuesta llega con `Content-Encoding: gzip` y un `ETag`.
- Repetir con `If-None-Match` igual → 304 sin cuerpo.
- En el teléfono: con señal y sin cambios, las revisiones cada 5 min devuelven 304; al cambiar el
  stock de un producto en PRUEBAS, a los ≤5 min el teléfono lo muestra; sin señal, la venta se arma con
  lo último guardado.
- Medir el tamaño real de cada respuesta antes y después (comprimida) y anotarlo en el PR.

## Lo que queda al builder

- Lista exacta de tipos MIME y umbral de compresión.
- Nombre del DTO de stock y de catálogo, y si el catálogo es un DTO nuevo o el mismo con campos nulos (preferible DTO nuevo).
- Cómo inyectar la descarga condicional para poder probarla sin red (tests).
