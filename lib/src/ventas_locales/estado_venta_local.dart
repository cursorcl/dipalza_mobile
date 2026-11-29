/// Estado de una venta nueva que todavía solo existe en el teléfono.
enum EstadoVentaLocal {
  /// En curso: el vendedor la está armando.
  borrador,

  /// Finalizada en el teléfono, esperando enviarse al server.
  pendiente,
}
