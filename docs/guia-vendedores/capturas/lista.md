# Capturas de la guía

Crudas en `crudas/` (no se versionan). Procesadas (tapadas, reducidas) en esta carpeta como `.jpg`.

| Archivo | Qué muestra | Lámina |
|---|---|---|
| 01-lista-ventas | Lista de ventas del día | Con señal |
| 02-nueva-venta-vacia | Nueva venta, sin cliente | Con señal |
| 03-lista-clientes | Elegir cliente | Con señal |
| 04-venta-con-cliente | Venta con cliente elegido | Con señal |
| 05-metodo-pago | Elegir método de pago | Con señal |
| 06-detalle-vacio | Venta sin productos | Con señal |
| 07-lista-productos | Elegir producto | Con señal |
| 08-producto-normal | Producto por unidad (12 néctares) | Con señal |
| 09-venta-un-producto | Venta con un producto | Con señal |
| 10-producto-numerado | Numerado: 2 piezas → 5,16 kg estimados | Con señal |
| 11-venta-dos-productos | Venta con néctar + queso | Con señal |
| 12-venta-terminada | Venta terminada a las 12:55 en la lista | Con señal |
| 13-sin-senal-lista | "Sin conexión" + Reintentar | Sin señal |
| 14-clientes-sin-senal | Clientes guardados en el teléfono, aviso rojo | Sin señal |
| 15-producto-sin-senal | Producto con stock "sin conexión" | Sin señal |
| 16-venta-sin-senal | Venta armada sin señal | Sin señal |
| 17-pendiente-envio | "Pendiente de envío" | Sin señal |
| 18-pendiente-tras-reiniciar | Sigue pendiente tras cerrar y abrir la app | Sin señal |
| 19-enviada-al-volver-senal | Se envió sola, conserva la hora 13:01 | Sin señal |
| web-01-por-facturar | La oficina ve la venta en "Ventas por facturar" | Oficina |
| web-02-confirmar-facturar | Confirmación de facturar | Oficina |
| web-03-resultado-facturar | Resultado de la facturación | Oficina |
| web-04-facturadas | Factura N° 9418662, total $67.054 | Oficina |
| 20-venta-facturada-lista | En el teléfono: verde con candado | Oficina |
| 21-venta-facturada-detalle | Detalle con la línea DISTRIBUCION ($450) | Oficina |

Datos de prueba (PRUEBAS): venta 107 (con señal, facturada, CLOSED) y venta 108 (sin señal, FINISHED). Cada una existe una sola vez en `dbo.venta` (verificado por `uuid_movil`).
