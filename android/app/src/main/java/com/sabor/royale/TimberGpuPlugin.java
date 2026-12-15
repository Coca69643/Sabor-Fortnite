package com.sabor.royale;

import android.app.ActivityManager;
import android.app.ApplicationExitInfo;
import android.content.Context;
import android.graphics.SurfaceTexture;
import android.os.Build;
import android.os.Debug;
import android.os.Handler;
import android.os.HandlerThread;
import android.os.Looper;
import android.os.PowerManager;
import android.os.SystemClock;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.view.TextureRegistry;
import java.util.ArrayList;
import java.util.HashMap;
import java.util.List;
import java.util.Map;

/** EGL/OpenGL ES scene bridge. Every EGL/GL operation is confined to its thread.
 * Thermal headroom (ADPF) is polled on the main UI thread at <= 1 call / 10.5s.
 */
public final class TimberGpuPlugin {

  private final Context context;
  private final FlutterEngine engine;
  private final MethodChannel channel;
  private final Handler main = new Handler(Looper.getMainLooper());
  private final Map<Long, Session> sessions = new HashMap<>();
  private volatile boolean activityPaused;

  // ADPF thermal telemetry state (confined to main thread, >= 10.5s interval).
  private long lastThermalPollMs = -20000L;
  private float cachedThermalHeadroom = -1f;
  private int cachedThermalStatus = -1;
  private int thermalPollCount = 0;

  public TimberGpuPlugin(Context context, FlutterEngine engine) {
    this.context = context;
    this.engine = engine;
    channel = new MethodChannel(
      engine.getDartExecutor().getBinaryMessenger(),
      "timberfall/gpu"
    );
    channel.setMethodCallHandler((call, result) -> {
      if (
        (context.getApplicationInfo().flags &
          android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) !=
          0 &&
        call.method.equals("evidenceMarker")
      ) {
        android.util.Log.i(
          "TIMBERFALL-EVIDENCE",
          "TIMBER-SCREENSHOT " + call.arguments
        );
        result.success(null);
        return;
      }
      if (call.method.equals("thermal")) {
        pollThermalOnMainThread();
        Map<String, Object> t = new HashMap<>();
        t.put("headroom", (double) cachedThermalHeadroom);
        t.put("status", cachedThermalStatus);
        t.put("polls", thermalPollCount);
        t.put("sdkInt", Build.VERSION.SDK_INT);
        result.success(t);
        return;
      }
      if (call.method.equals("create")) {
        if (sessions.size() >= 2) {
          result.error("GPU_LIMIT", "Limite de cenas nativas excedido", null);
          return;
        }
        TextureRegistry.SurfaceTextureEntry entry = engine
          .getRenderer()
          .createSurfaceTexture();
        boolean initPaused = Boolean.TRUE.equals(call.argument("paused"));
        Session s = new Session(
          entry,
          Boolean.TRUE.equals(call.argument("lobby")),
          Boolean.TRUE.equals(call.argument("benchmark"))
        );
        s.dartPaused = initPaused;
        sessions.put(entry.id(), s);
        int width = number(call.argument("width"), 1280),
          height = number(call.argument("height"), 720);
        s.handler.post(() -> {
          try {
            s.renderer.initialize(width, height);
            s.paused = s.dartPaused || activityPaused;
            if (!s.paused) s.handler.post(s.draw);
            main.post(() -> result.success(entry.id()));
          } catch (Exception ex) {
            s.error = ex.toString();
            main.post(() -> {
              sessions.remove(entry.id());
              s.release();
              result.error("GPU_INIT", s.error, null);
            });
          }
        });
        return;
      }
      if (call.method.equals("stats")) {
        pollThermalOnMainThread();
        ArrayList<Map<String, Object>> list = new ArrayList<>();
        for (Session session : sessions.values()) {
          Map<String, Object> status = session.renderer.stats();
          status.put("id", session.entry.id());
          status.put("error", session.error);
          status.put("paused", session.paused);
          status.put("dartPaused", session.dartPaused);
          status.put("activityPaused", activityPaused);
          status.put("thermalHeadroom", (double) cachedThermalHeadroom);
          status.put("thermalStatus", cachedThermalStatus);
          status.put("thermalPolls", thermalPollCount);
          status.put("sdkInt", Build.VERSION.SDK_INT);
          list.add(status);
        }
        result.success(list);
        return;
      }
      if (call.method.equals("thermalHeadroom")) {
        pollThermalOnMainThread();
        java.util.HashMap<String, Object> th = new java.util.HashMap<>();
        th.put("thermalHeadroom", (double) cachedThermalHeadroom);
        th.put("thermalStatus", cachedThermalStatus);
        th.put("thermalPolls", thermalPollCount);
        th.put("sdkInt", Build.VERSION.SDK_INT);
        result.success(th);
        return;
      }
      if (call.method.equals("perfSnapshot")) {
        pollThermalOnMainThread();
        long targetId = call.arguments instanceof Number
          ? ((Number) call.arguments).longValue()
          : -1L;
        Session target = sessions.get(targetId);
        if (target == null) {
          for (Session cand : sessions.values()) {
            target = cand;
          }
        }
        Map<String, Object> snap = new HashMap<>();
        if (target != null) {
          snap.put("frames", target.renderer.totalFrames());
          snap.put("totalDrawNs", target.renderer.totalDrawNs());
          snap.put("totalTriangles", target.renderer.totalTriangles());
          snap.put("totalDrawCalls", target.renderer.totalDrawCalls());
          snap.put("triangles", target.renderer.lastTriangles());
          snap.put("drawCalls", target.renderer.lastDrawCalls());
          snap.put("lastDrawMs", (double) target.renderer.lastDrawMs());
        }
        fillMemoryInfo(snap);
        snap.put("thermalHeadroom", (double) cachedThermalHeadroom);
        snap.put("thermalStatus", cachedThermalStatus);
        snap.put("sdkInt", Build.VERSION.SDK_INT);
        snap.put("filesDir", context.getFilesDir().getAbsolutePath());
        result.success(snap);
        return;
      }
      if (call.method.equals("deviceExitReport")) {
        pollThermalOnMainThread();
        Map<String, Object> info = new HashMap<>();
        info.put("manufacturer", Build.MANUFACTURER);
        info.put("brand", Build.BRAND);
        info.put("model", Build.MODEL);
        info.put("device", Build.DEVICE);
        info.put("hardware", Build.HARDWARE);
        info.put("androidRelease", Build.VERSION.RELEASE);
        info.put("sdkInt", Build.VERSION.SDK_INT);
        info.put("gpuVendor", TimberRenderer.gpuVendor);
        info.put("gpuRenderer", TimberRenderer.gpuRenderer);
        info.put("gpuVersion", TimberRenderer.gpuVersion);
        info.put("thermalHeadroom", (double) cachedThermalHeadroom);
        info.put("thermalStatus", cachedThermalStatus);
        info.put("filesDir", context.getFilesDir().getAbsolutePath());
        fillMemoryInfo(info);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
          info.put("exitSupported", true);
          Api30ExitHelper.fillExitReason(context, info);
        } else {
          info.put("exitSupported", false);
          info.put("hasExit", false);
        }
        result.success(info);
        return;
      }
      long id;
      if (call.method.equals("dispose")) {
        id = ((Number) call.arguments).longValue();
        Session s = sessions.remove(id);
        if (s != null) s.release();
        result.success(null);
        return;
      }
      Number value = call.argument("id");
      id = value == null ? -1 : value.longValue();
      Session s = sessions.get(id);
      if (s == null) {
        result.success(null);
        return;
      }
      if (call.method.equals("pause")) {
        boolean paused = Boolean.TRUE.equals(call.argument("paused"));
        s.dartPaused = paused;
        android.util.Log.i(
          "TIMBERFALL-GPU",
          "Dart paused=" + paused + " activityPaused=" + activityPaused
        );
        s.setPaused(paused || activityPaused);
        result.success(null);
        return;
      }
      if (call.method.equals("frame")) {
        byte[] packet = call.argument("data");
        int width = number(call.argument("width"), 1280),
          height = number(call.argument("height"), 720);
        if (s.error != null) {
          result.error("GPU_RENDER", s.error, null);
          return;
        }
        if (packet == null || packet.length != 16384 * 4) {
          result.error("GPU_PACKET", "Tamanho inválido de cena", null);
          return;
        }
        // Reply only after consumption: Dart cannot queue an unbounded backlog.
        s.handler.post(() -> {
          try {
            if (!s.disposed) s.renderer.update(packet, width, height);
            main.post(() -> result.success(null));
          } catch (Exception ex) {
            s.error = ex.toString();
            main.post(() -> result.error("GPU_PACKET", s.error, null));
          }
        });
        return;
      }
      result.notImplemented();
    });
  }

  private void fillMemoryInfo(Map<String, Object> out) {
    try {
      long nativeKb = Debug.getNativeHeapAllocatedSize() / 1024L;
      Runtime rt = Runtime.getRuntime();
      long javaKb = (rt.totalMemory() - rt.freeMemory()) / 1024L;
      out.put("nativeHeapKb", nativeKb);
      out.put("javaHeapKb", javaKb);
    } catch (Throwable ignored) {
      out.put("nativeHeapKb", -1L);
      out.put("javaHeapKb", -1L);
    }
    try {
      ActivityManager am = (ActivityManager) context.getSystemService(
        Context.ACTIVITY_SERVICE
      );
      if (am != null) {
        ActivityManager.MemoryInfo mi = new ActivityManager.MemoryInfo();
        am.getMemoryInfo(mi);
        out.put("availRamMb", mi.availMem / (1024L * 1024L));
        out.put("totalRamMb", mi.totalMem / (1024L * 1024L));
        out.put("lowMemory", mi.lowMemory);
        return;
      }
    } catch (Throwable ignored) {}
    out.put("availRamMb", -1L);
    out.put("totalRamMb", -1L);
    out.put("lowMemory", false);
  }

  private static final class Api30ExitHelper {

    static void fillExitReason(Context context, Map<String, Object> out) {
      if (Build.VERSION.SDK_INT < Build.VERSION_CODES.R) {
        out.put("hasExit", false);
        return;
      }
      try {
        ActivityManager am = (ActivityManager) context.getSystemService(
          Context.ACTIVITY_SERVICE
        );
        if (am == null) {
          out.put("hasExit", false);
          return;
        }
        List<ApplicationExitInfo> exits = am.getHistoricalProcessExitReasons(
          context.getPackageName(),
          0,
          1
        );
        if (exits == null || exits.isEmpty()) {
          out.put("hasExit", false);
          return;
        }
        ApplicationExitInfo exit = exits.get(0);
        int reason = exit.getReason();
        out.put("hasExit", true);
        out.put("exitReasonCode", reason);
        out.put("exitReasonName", reasonName(reason));
        out.put("exitStatus", exit.getStatus());
        out.put("exitImportance", exit.getImportance());
        out.put("exitPssKb", exit.getPss());
        out.put("exitRssKb", exit.getRss());
        out.put("exitTimestampMs", exit.getTimestamp());
        String desc = exit.getDescription();
        if (desc != null && desc.length() > 240) {
          desc = desc.substring(0, 240);
        }
        out.put("exitDescription", desc == null ? "" : desc);
      } catch (Throwable t) {
        out.put("hasExit", false);
        out.put("exitError", t.getClass().getSimpleName());
      }
    }

    private static String reasonName(int reason) {
      switch (reason) {
        case ApplicationExitInfo.REASON_EXIT_SELF:
          return "EXIT_SELF (encerramento próprio)";
        case ApplicationExitInfo.REASON_SIGNALED:
          return "SIGNALED (sinal do sistema)";
        case ApplicationExitInfo.REASON_LOW_MEMORY:
          return "LOW_MEMORY (falta de RAM / LMK)";
        case ApplicationExitInfo.REASON_CRASH:
          return "CRASH (exceção não tratada)";
        case ApplicationExitInfo.REASON_CRASH_NATIVE:
          return "CRASH_NATIVE (falha nativa C/GLES)";
        case ApplicationExitInfo.REASON_ANR:
          return "ANR (aplicativo parou de responder)";
        case ApplicationExitInfo.REASON_INITIALIZATION_FAILURE:
          return "INITIALIZATION_FAILURE (falha ao iniciar)";
        case ApplicationExitInfo.REASON_PERMISSION_CHANGE:
          return "PERMISSION_CHANGE (mudança de permissão)";
        case ApplicationExitInfo.REASON_EXCESSIVE_RESOURCE_USAGE:
          return "EXCESSIVE_RESOURCE_USAGE (uso excessivo de recursos)";
        case ApplicationExitInfo.REASON_USER_REQUESTED:
          return "USER_REQUESTED (fechado pelo usuário)";
        case ApplicationExitInfo.REASON_USER_STOPPED:
          return "USER_STOPPED (usuário parado)";
        case ApplicationExitInfo.REASON_DEPENDENCY_DIED:
          return "DEPENDENCY_DIED (serviço dependente encerrado)";
        case ApplicationExitInfo.REASON_OTHER:
          return "OTHER (outro motivo do sistema)";
        case 14:
          return "FREEZER (congelamento de processo)";
        case 15:
          return "PACKAGE_STATE_CHANGE (mudança de pacote)";
        case 16:
          return "PACKAGE_UPDATED (atualização do app)";
        default:
          return "UNKNOWN (" + reason + ")";
      }
    }
  }

  private void pollThermalOnMainThread() {
    if (Looper.myLooper() != Looper.getMainLooper()) return;
    long now = SystemClock.elapsedRealtime();
    // Respect Android ADPF rate limit: never call more than once per 10 seconds.
    if (now - lastThermalPollMs < 10500L) return;
    lastThermalPollMs = now;
    thermalPollCount++;
    try {
      PowerManager pm = (PowerManager) context.getSystemService(
        Context.POWER_SERVICE
      );
      if (pm == null) return;
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q) {
        cachedThermalStatus = pm.getCurrentThermalStatus();
      }
      if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R) {
        float hr = pm.getThermalHeadroom(10);
        cachedThermalHeadroom =
          (Float.isNaN(hr) || Float.isInfinite(hr) || hr <= 0f) ? -1f : hr;
      }
    } catch (Throwable ignored) {
      // Emulator / vendor ROMs without thermal HAL fallback cleanly to frame-time.
    }
  }

  private static int number(Object o, int fallback) {
    return o instanceof Number ? ((Number) o).intValue() : fallback;
  }

  public void pause(boolean pause) {
    android.util.Log.i("TIMBERFALL-GPU", "Activity paused=" + pause);
    activityPaused = pause;
    for (Session s : sessions.values()) s.setPaused(s.dartPaused || pause);
  }

  public void dispose() {
    channel.setMethodCallHandler(null);
    for (Session s : sessions.values()) s.release();
    sessions.clear();
  }

  private final class Session {

    final TextureRegistry.SurfaceTextureEntry entry;
    final HandlerThread thread = new HandlerThread("Timberfall-GLES");
    final Handler handler;
    final TimberRenderer renderer;
    volatile boolean disposed, paused, dartPaused;
    volatile String error;
    final Runnable draw = new Runnable() {
      @Override
      public void run() {
        if (disposed || paused || error != null) return;
        long start = System.nanoTime();
        try {
          renderer.draw();
        } catch (Exception ex) {
          error = ex.toString();
          return;
        }
        long elapsed = (System.nanoTime() - start) / 1000000;
        handler.postDelayed(
          this,
          Math.max(1, renderer.frameIntervalMs() - elapsed)
        );
      }
    };

    Session(
      TextureRegistry.SurfaceTextureEntry entry,
      boolean lobby,
      boolean benchmark
    ) {
      this.entry = entry;
      thread.start();
      handler = new Handler(thread.getLooper());
      SurfaceTexture texture = entry.surfaceTexture();
      renderer = new TimberRenderer(context, texture, lobby, benchmark);
    }

    void setPaused(boolean value) {
      handler.post(() -> {
        paused = value;
        if (value) renderer.notifyPaused();
        handler.removeCallbacks(draw);
        if (!value && !disposed && error == null) handler.post(draw);
      });
    }

    void release() {
      disposed = true;
      handler.removeCallbacks(draw);
      handler.post(() -> {
        renderer.dispose();
        main.post(entry::release);
        thread.quitSafely();
      });
    }
  }
}
