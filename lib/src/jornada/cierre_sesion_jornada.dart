import '../log/db_log_provider.dart';
import '../log/log_util.dart';
import 'almacen_jornada.dart';
import 'avisos_jornada.dart';
import 'control_jornada.dart';

/// Limpia lo de la jornada al terminar la sesión: vacía la agenda y las marcas,
/// cancela los avisos programados y desbloquea la app. NO toca la cola de
/// eventos: se envía con la siguiente sesión.
///
/// Solo para el isolate principal (no meterla en `borrarCredenciales`, que
/// también corre en el isolate del servicio). Nunca lanza.
Future<void> cerrarSesionJornada({
  AlmacenJornada? almacen,
  Future<void> Function()? cancelarAvisos,
  Future<void> Function()? reiniciarControl,
}) async {
  try {
    await (almacen ?? AlmacenJornadaSqlite.instancia).borrarAgendaYMarcas();
  } catch (e) {
    try {
      DBLogProvider.db.nuevoLog(creaLogError(
          'cerrarSesionJornada', 'borrarAgendaYMarcas', e.toString()));
    } catch (_) {}
  }
  try {
    await (cancelarAvisos ?? AvisosJornada.instancia.cancelarTodos)();
  } catch (_) {}
  try {
    await (reiniciarControl ?? ControlJornada.instancia.reiniciarSesion)();
  } catch (_) {}
}
