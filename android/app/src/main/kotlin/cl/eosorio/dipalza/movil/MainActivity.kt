package cl.eosorio.dipalza.movil

import android.app.ActivityManager
import android.app.ApplicationExitInfo
import android.content.Context
import android.os.Build
import androidx.annotation.RequiresApi
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "cl.eosorio.dipalza.movil/cierres")
            .setMethodCallHandler { call, result ->
                if (call.method != "ultimosCierres") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }
                try {
                    result.success(
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) ultimosCierres() else emptyList<Any>()
                    )
                } catch (e: Exception) {
                    result.error("cierres", e.message, null)
                }
            }
    }

    /** Motivos de los últimos cierres del proceso, guardados por Android (ver motivo_cierre.dart). */
    @RequiresApi(Build.VERSION_CODES.R)
    private fun ultimosCierres(): List<Map<String, Any?>> {
        val manager = getSystemService(Context.ACTIVITY_SERVICE) as ActivityManager
        return manager.getHistoricalProcessExitReasons(packageName, 0, 0)
            .filter { it.processName == packageName }
            .map {
                mapOf(
                    "momento" to it.timestamp,
                    "motivo" to nombreMotivo(it.reason),
                    "descripcion" to it.description,
                    "importancia" to it.importance,
                    "estado" to it.status,
                    "memoriaKb" to it.rss,
                )
            }
    }

    @RequiresApi(Build.VERSION_CODES.R)
    private fun nombreMotivo(motivo: Int): String = when (motivo) {
        ApplicationExitInfo.REASON_EXIT_SELF -> "EXIT_SELF"
        ApplicationExitInfo.REASON_SIGNALED -> "SIGNALED"
        ApplicationExitInfo.REASON_LOW_MEMORY -> "LOW_MEMORY"
        ApplicationExitInfo.REASON_CRASH -> "CRASH"
        ApplicationExitInfo.REASON_CRASH_NATIVE -> "CRASH_NATIVE"
        ApplicationExitInfo.REASON_ANR -> "ANR"
        ApplicationExitInfo.REASON_INITIALIZATION_FAILURE -> "INITIALIZATION_FAILURE"
        ApplicationExitInfo.REASON_PERMISSION_CHANGE -> "PERMISSION_CHANGE"
        ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE -> "EXCESSIVE_RESOURCE_USAGE"
        ApplicationExitInfo.REASON_USER_REQUESTED -> "USER_REQUESTED"
        ApplicationExitInfo.REASON_USER_STOPPED -> "USER_STOPPED"
        ApplicationExitInfo.REASON_DEPENDENCY_DIED -> "DEPENDENCY_DIED"
        ApplicationExitInfo.REASON_OTHER -> "OTHER"
        ApplicationExitInfo.REASON_FREEZER -> "FREEZER"
        ApplicationExitInfo.REASON_PACKAGE_STATE_CHANGE -> "PACKAGE_STATE_CHANGE"
        ApplicationExitInfo.REASON_PACKAGE_UPDATED -> "PACKAGE_UPDATED"
        else -> "MOTIVO_$motivo"
    }
}
