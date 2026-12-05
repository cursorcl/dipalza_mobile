import '../log/db_log_provider.dart';
import 'almacen_jornada.dart';
import 'avisos_jornada.dart';
import 'control_jornada.dart';

/// Sin await: el log es de mejor esfuerzo y no debe retrasar el cierre de sesión.
void _registrar(String metodo, Object error) {
  try {
    DBLogProvider.db
        .nuevoLog(creaLogError('cerrarSesionJornada', metodo, error.toString()))
        .catchError((_) => 0);
  } catch (_) {}
}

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
    _registrar('borrarAgendaYMarcas', e);
  }
  try {
    await (cancelarAvisos ?? AvisosJornada.instancia.cancelarTodos)();
  } catch (e) {
    _registrar('cancelarAvisos', e);
  }
  try {
    await (reiniciarControl ?? ControlJornada.instancia.reiniciarSesion)();
  } catch (e) {
    _registrar('reiniciarControl', e);
  }
}
