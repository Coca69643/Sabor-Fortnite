package com.sabor.royale;

import android.content.Context;
import android.graphics.SurfaceTexture;
import android.os.Build;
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
