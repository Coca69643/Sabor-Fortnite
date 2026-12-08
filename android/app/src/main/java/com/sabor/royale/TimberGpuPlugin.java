package com.sabor.royale;

import android.content.Context;
import android.graphics.SurfaceTexture;
import android.os.Handler;
import android.os.HandlerThread;
import io.flutter.embedding.engine.FlutterEngine;
import io.flutter.plugin.common.MethodChannel;
import io.flutter.view.TextureRegistry;
import java.util.HashMap;
import java.util.Map;

/** EGL/OpenGL ES scene bridge. Every EGL/GL operation is confined to its thread.
 * No ABI-specific libraries, no downloaded native renderer, no platform view.
 */
public final class TimberGpuPlugin {

  private final Context context;
  private final FlutterEngine engine;
  private final MethodChannel channel;
  private final Handler main = new Handler(android.os.Looper.getMainLooper());
  private final Map<Long, Session> sessions = new HashMap<>();
  private volatile boolean activityPaused;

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
      } else if (call.method.equals("create")) {
        if (sessions.size() >= 2) {
          result.error("GPU_LIMIT", "Limite de cenas nativas excedido", null);
          return;
        }
        TextureRegistry.SurfaceTextureEntry entry = engine
          .getRenderer()
          .createSurfaceTexture();
        Session s = new Session(
          entry,
          Boolean.TRUE.equals(call.argument("lobby")),
          Boolean.TRUE.equals(call.argument("benchmark"))
        );
        sessions.put(entry.id(), s);
        int width = number(call.argument("width"), 1280),
          height = number(call.argument("height"), 720);
        s.handler.post(() -> {
          try {
            s.renderer.initialize(width, height);
            s.paused = activityPaused;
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
        java.util.ArrayList<Map<String, Object>> list =
          new java.util.ArrayList<>();
        for (Session session : sessions.values()) {
          Map<String, Object> status = session.renderer.stats();
          status.put("id", session.entry.id());
          status.put("error", session.error);
          status.put("paused", session.paused);
          status.put("activityPaused", activityPaused);
          list.add(status);
        }
        result.success(list);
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

  private static int number(Object o, int fallback) {
    return o instanceof Number ? ((Number) o).intValue() : fallback;
  }

  public void pause(boolean pause) {
    android.util.Log.i("TIMBERFALL-GPU", "Activity paused=" + pause);
    activityPaused = pause;
    for (Session s : sessions.values()) s.setPaused(pause);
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
    volatile boolean disposed, paused;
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
