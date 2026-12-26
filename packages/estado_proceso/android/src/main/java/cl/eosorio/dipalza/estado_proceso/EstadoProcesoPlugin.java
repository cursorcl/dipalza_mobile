package cl.eosorio.dipalza.estado_proceso;

import android.app.ActivityManager;
import android.content.Context;
import android.os.Process;

import androidx.annotation.NonNull;

import java.util.HashMap;
import java.util.List;
import java.util.Map;

import io.flutter.embedding.engine.plugins.FlutterPlugin;
import io.flutter.plugin.common.MethodCall;
import io.flutter.plugin.common.MethodChannel;

/**
 * Se registra en todos los motores de Flutter, incluido el del servicio GPS,
 * que no ve los canales declarados en MainActivity.
 */
public class EstadoProcesoPlugin implements FlutterPlugin, MethodChannel.MethodCallHandler {
    private static final String SERVICIO_GPS =
            "id.flutter.flutter_background_service.BackgroundService";

    private MethodChannel canal;
    private Context contexto;

    @Override
    public void onAttachedToEngine(@NonNull FlutterPluginBinding binding) {
        contexto = binding.getApplicationContext();
        canal = new MethodChannel(binding.getBinaryMessenger(), "cl.eosorio.dipalza.movil/estado_proceso");
        canal.setMethodCallHandler(this);
    }

    @Override
    public void onDetachedFromEngine(@NonNull FlutterPluginBinding binding) {
        canal.setMethodCallHandler(null);
        canal = null;
    }

    @Override
    public void onMethodCall(@NonNull MethodCall call, @NonNull MethodChannel.Result result) {
        if (!"leer".equals(call.method)) {
            result.notImplemented();
            return;
        }
        try {
            result.success(leer());
        } catch (Exception e) {
            result.error("estado_proceso", e.getMessage(), null);
        }
    }

    private Map<String, Object> leer() {
        Map<String, Object> estado = new HashMap<>();

        ActivityManager.RunningAppProcessInfo proceso = new ActivityManager.RunningAppProcessInfo();
        ActivityManager.getMyMemoryState(proceso);
        estado.put("importancia_proceso", proceso.importance);

        // Desde Android 8 solo devuelve los servicios de la propia app.
        ActivityManager manager = (ActivityManager) contexto.getSystemService(Context.ACTIVITY_SERVICE);
        List<ActivityManager.RunningServiceInfo> servicios = manager.getRunningServices(Integer.MAX_VALUE);
        for (ActivityManager.RunningServiceInfo servicio : servicios) {
            if (servicio.pid == Process.myPid() && SERVICIO_GPS.equals(servicio.service.getClassName())) {
                estado.put("servicio_primer_plano", servicio.foreground);
            }
        }
        return estado;
    }
}
