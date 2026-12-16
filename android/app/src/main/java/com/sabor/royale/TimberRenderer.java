package com.sabor.royale;

import static android.opengl.GLES20.*;

import android.content.Context;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.SurfaceTexture;
import android.opengl.*;
import android.util.Log;
import android.view.Surface;
import io.flutter.FlutterInjector;
import java.io.*;
import java.nio.*;
import java.util.*;
import org.json.*;

/** GPU vertex transforms, multi-texture 512x512 detail splatting, contact shadows,
 * near-camera Bayer dithering, enemy rim lighting, 14-state character pose
 * evaluation, dynamic renderScale, and rolling 300-frame p50/p95/p99 telemetry.
 */
final class TimberRenderer {

  private static int displayUsers;

  private static synchronized EGLDisplay acquireDisplay() {
    EGLDisplay d = EGL14.eglGetDisplay(EGL14.EGL_DEFAULT_DISPLAY);
    if (displayUsers == 0) {
      int[] v = new int[2];
      check(EGL14.eglInitialize(d, v, 0, v, 1), "EGL initialize");
    }
    displayUsers++;
    return d;
  }

  private static synchronized void releaseDisplay(EGLDisplay d) {
    if (--displayUsers == 0) EGL14.eglTerminate(d);
  }

  private final Context context;
  private final SurfaceTexture texture;
  private final boolean lobby, benchmark;
  private final boolean diagnostics;
  private static final float[][] skinColors = {
    { .12f, .43f, .64f },
    { .75f, .23f, .16f },
    { .27f, .56f, .35f },
    { .56f, .31f, .70f },
    { .86f, .53f, .13f },
    { .16f, .65f, .64f },
    { .72f, .25f, .47f },
    { .25f, .32f, .43f },
  };
  private static final float[][] weaponColors = {
    { .72f, .61f, .38f },
    { .48f, .55f, .55f },
    { .60f, .42f, .31f },
  };
  private static final float[] POI_COORDS = {
    -27f, 12f, -30f, -29f, 0f, 22f, 32f, -24f, 0f, -55f, 85f, 35f, 65f, 100f, -85f, -65f,
  };
  private Surface surface;
  private EGLDisplay display = EGL14.EGL_NO_DISPLAY;
  private EGLContext eglContext = EGL14.EGL_NO_CONTEXT;
  private EGLSurface eglSurface = EGL14.EGL_NO_SURFACE;
  private int program,
    uMvp,
    uModel,
    uColor,
    uTex,
    uDetailGrass,
    uDetailDirt,
    uDetailStone,
    uUseTex,
    uEye,
    uFog,
    uStyle,
    uAlpha,
    uTime,
    uGroundY,
    uDither,
    uEnemyRim;
  private int texGrass, texDirt, texStone;
  private int width,
    height,
    quality = 1,
    requestsW,
    requestsH;
  private float renderScale = 0.85f;
  private final float[] state = new float[16384];
  private boolean hasState;
  private Model island, character, props, weapons, bench;
  private final float[] projection = new float[16],
    view = new float[16],
    vp = new float[16];
  private final float[] model = new float[16],
    mvp = new float[16];
  private final float[] root = new float[16],
    local = new float[16];
  private final float[][] nodeWorld = new float[128][16];
  private final float[] planes = new float[24];
  private final int[] ids = new int[2];
  private final float[] terrainCenters = new float[64 * 3];
  private final int[][] terrainMeshes = new int[64][3];
  private final int[][] terrainSeams = new int[64][3];
  private float drawAlpha = 1,
    drawGroundY = 0,
    drawDither = 0,
    drawEnemyRim = 0,
    styleOverride = -1;
  private static final int LootChest = 6;
  private int[] subtree;
  private int weaponSocket = -1;
  private final String[] weaponNames = {
    "Extractor",
    "Rifle",
    "Shotgun",
    "Sniper",
    "Medkit",
  };
  static volatile String gpuVendor = "";
  static volatile String gpuRenderer = "";
  static volatile String gpuVersion = "";

  private int contextVersion = 2;
  private volatile long frames, totalDrawNs, totalTriangles, totalDrawCalls;
  private volatile float lastDrawMs;
  private long lastLog, lastResize, lastFrameStartNs;
  private volatile int drawCalls,
    triangles,
    nonSkySamples,
    cornerAlpha,
    drawnPoiStructures,
    rigAnimations;
  private final ByteBuffer pixel = ByteBuffer.allocateDirect(4);
  private volatile long pixelChecksum;
  private float eyeX, eyeY, eyeZ, time;

  // Rolling 300-frame wall-clock interval & GPU-submit ring buffers for p50/p95/p99.
  private static final int TELEMETRY_WINDOW = 300;
  private final float[] frameIntervalRing = new float[TELEMETRY_WINDOW];
  private final float[] submitRing = new float[TELEMETRY_WINDOW];
  private final float[] sortScratch = new float[TELEMETRY_WINDOW];
  private int ringCount = 0, ringCursor = 0;
  private volatile float avgFrameMs, p50FrameMs, p95FrameMs, p99FrameMs;
  private volatile float avgSubmitMs, p95SubmitMs, p99SubmitMs;

  TimberRenderer(
    Context context,
    SurfaceTexture texture,
    boolean lobby,
    boolean benchmark
  ) {
    this.context = context;
    this.texture = texture;
    this.lobby = lobby;
    this.benchmark = benchmark;
    diagnostics =
      benchmark ||
      (context.getApplicationInfo().flags &
        android.content.pm.ApplicationInfo.FLAG_DEBUGGABLE) !=
        0;
  }

  void notifyPaused() {
    lastFrameStartNs = 0;
  }

  void initialize(int w, int h) throws Exception {
    display = acquireDisplay();
    EGLConfig[] configs = new EGLConfig[1];
    int[] count = new int[1];
    int[] attrs = {
      EGL14.EGL_RENDERABLE_TYPE,
      0x0040 | EGL14.EGL_OPENGL_ES2_BIT,
      EGL14.EGL_SURFACE_TYPE,
      EGL14.EGL_WINDOW_BIT,
      EGL14.EGL_RED_SIZE,
      8,
      EGL14.EGL_GREEN_SIZE,
      8,
      EGL14.EGL_BLUE_SIZE,
      8,
      EGL14.EGL_ALPHA_SIZE,
      8,
      EGL14.EGL_DEPTH_SIZE,
      24,
      EGL14.EGL_NONE,
    };
    EGL14.eglChooseConfig(display, attrs, 0, configs, 0, 1, count, 0);
    if (count[0] > 0) contextVersion = 3;
    else {
      attrs[1] = EGL14.EGL_OPENGL_ES2_BIT;
      EGL14.eglChooseConfig(display, attrs, 0, configs, 0, 1, count, 0);
    }
    if (count[0] == 0) {
      attrs[13] = 16;
      EGL14.eglChooseConfig(display, attrs, 0, configs, 0, 1, count, 0);
    }
    check(count[0] > 0, "EGL depth config");
    eglContext = EGL14.eglCreateContext(
      display,
      configs[0],
      EGL14.EGL_NO_CONTEXT,
      new int[] {
        EGL14.EGL_CONTEXT_CLIENT_VERSION,
        contextVersion,
        EGL14.EGL_NONE,
      },
      0
    );
    if (eglContext == EGL14.EGL_NO_CONTEXT && contextVersion == 3) {
      contextVersion = 2;
      eglContext = EGL14.eglCreateContext(
        display,
        configs[0],
        EGL14.EGL_NO_CONTEXT,
        new int[] { EGL14.EGL_CONTEXT_CLIENT_VERSION, 2, EGL14.EGL_NONE },
        0
      );
    }
    check(eglContext != EGL14.EGL_NO_CONTEXT, "EGL GLES context");
    resize(w, h, true);
    surface = new Surface(texture);
    eglSurface = EGL14.eglCreateWindowSurface(
      display,
      configs[0],
      surface,
      new int[] { EGL14.EGL_NONE },
      0
    );
    check(eglSurface != EGL14.EGL_NO_SURFACE, "EGL texture surface");
    check(
      EGL14.eglMakeCurrent(display, eglSurface, eglSurface, eglContext),
      "EGL make current"
    );
    EGL14.eglSwapInterval(display, 0);
    program = createProgram();
    uMvp = glGetUniformLocation(program, "uMvp");
    uModel = glGetUniformLocation(program, "uModel");
    uColor = glGetUniformLocation(program, "uColor");
    uStyle = glGetUniformLocation(program, "uStyle");
    uAlpha = glGetUniformLocation(program, "uAlpha");
    uTime = glGetUniformLocation(program, "uTime");
    uTex = glGetUniformLocation(program, "uTex");
    uDetailGrass = glGetUniformLocation(program, "uDetailGrass");
    uDetailDirt = glGetUniformLocation(program, "uDetailDirt");
    uDetailStone = glGetUniformLocation(program, "uDetailStone");
    uUseTex = glGetUniformLocation(program, "uUseTex");
    uEye = glGetUniformLocation(program, "uEye");
    uFog = glGetUniformLocation(program, "uFog");
    uGroundY = glGetUniformLocation(program, "uGroundY");
    uDither = glGetUniformLocation(program, "uDither");
    uEnemyRim = glGetUniformLocation(program, "uEnemyRim");

    glEnable(GL_DEPTH_TEST);
    glDepthFunc(GL_LEQUAL);
    glEnable(GL_CULL_FACE);
    glCullFace(GL_BACK);
    glFrontFace(GL_CCW);
    glClearColor(.34f, .70f, .94f, 1);

    texGrass = loadDetailTexture("grass.png");
    texDirt = loadDetailTexture("dirt.png");
    texStone = loadDetailTexture("stone.png");

    if (benchmark) bench = load("benchmark_5000.glb");
    else {
      character = load("character_rig.glb");
      rigAnimations = character.animationCount;
      weapons = load("weapons_and_builds.glb");
      subtree = new int[character.nodes.length];
      Arrays.fill(subtree, -1);
      for (
        int i = 0;
        i < character.nodes.length;
        i++
      ) for (int child : character.nodes[i].children) subtree[child] = i;
      check(
        character.nodes.length <= nodeWorld.length,
        "Rig capacity exceeded"
      );
      weaponSocket = character.findNode("weapon_socket");
      props = load("environment_props.glb");
      if (!lobby) {
        island = load("island_world.glb");
        for (int z = 0; z < 8; z++) for (int x = 0; x < 8; x++) {
          int n = z * 8 + x;
          terrainCenters[n * 3] = -168 + x * 48;
          terrainCenters[n * 3 + 2] = -168 + z * 48;
          for (int lod = 0; lod < 3; lod++) terrainMeshes[n][lod] =
            island.findNode("terrain_" + x + "_" + z + "_lod" + lod);
          for (int lod = 0; lod < 3; lod++) terrainSeams[n][lod] =
            island.findNode("seam_" + x + "_" + z + "_lod" + lod);
        }
      }
    }
    lastLog = System.nanoTime();
    String vStr = glGetString(GL_VENDOR);
    String rStr = glGetString(GL_RENDERER);
    String verStr = glGetString(GL_VERSION);
    if (vStr != null) gpuVendor = vStr;
    if (rStr != null) gpuRenderer = rStr;
    if (verStr != null) gpuVersion = verStr;
    Log.i(
      "TIMBERFALL-GPU",
      "Native GLES renderer ready; vendor=" +
        vStr +
        " renderer=" +
        rStr +
        " version=" +
        verStr +
        " rigAnims=" +
        rigAnimations +
        " benchmark=" +
        benchmark
    );
    check(glGetError() == GL_NO_ERROR, "GL asset upload error");
  }

  private int loadDetailTexture(String filename) throws Exception {
    String key = FlutterInjector.instance()
      .flutterLoader()
      .getLookupKeyForAsset("assets/textures/" + filename);
    Bitmap bitmap;
    try (InputStream in = context.getAssets().open(key)) {
      bitmap = BitmapFactory.decodeStream(in);
    }
    check(bitmap != null, "Detail texture decode " + filename);
    glGenTextures(1, ids, 0);
    int id = ids[0];
    glBindTexture(GL_TEXTURE_2D, id);
    glTexParameteri(
      GL_TEXTURE_2D,
      GL_TEXTURE_MIN_FILTER,
      GL_LINEAR_MIPMAP_LINEAR
    );
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, GL_REPEAT);
    glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, GL_REPEAT);
    GLUtils.texImage2D(GL_TEXTURE_2D, 0, bitmap, 0);
    glGenerateMipmap(GL_TEXTURE_2D);
    bitmap.recycle();
    return id;
  }

  private static void check(boolean ok, String message) {
    if (!ok) throw new IllegalStateException(message);
  }

  private void resize(int w, int h, boolean force) {
    requestsW = Math.max(1, w);
    requestsH = Math.max(1, h);
    long now = System.nanoTime();
    if (!force && now - lastResize < 600000000L) return;
    float presetScale = quality == 0 ? 1.0f : quality == 1 ? 0.80f : 0.60f;
    float effectiveScale =
      state[21] >= 0.45f && state[21] <= 1.05f ? state[21] : presetScale;
    renderScale = effectiveScale;
    float aspect = requestsW / (float) requestsH;
    int maxCapW = quality == 0 ? 2400 : quality == 1 ? 1680 : 1120;
    int maxCapH = quality == 0 ? 1350 : quality == 1 ? 945 : 630;
    int nw = Math.min(maxCapW, Math.max(32, Math.round(requestsW * effectiveScale)));
    int nh = Math.round(nw / aspect);
    if (nh > maxCapH) {
      nh = maxCapH;
      nw = Math.round(nh * aspect);
    }
    nw = Math.max(32, nw);
    nh = Math.max(32, nh);
    if (nw != width || nh != height) {
      width = nw;
      height = nh;
      texture.setDefaultBufferSize(width, height);
    }
    lastResize = now;
  }

  void update(byte[] packet, int w, int h) {
    ByteBuffer.wrap(packet)
      .order(ByteOrder.LITTLE_ENDIAN)
      .asFloatBuffer()
      .get(state);
    check(state[0] == 2107, "Scene protocol mismatch");
    for (int i = 0; i < state.length; i++) check(
      !Float.isNaN(state[i]) && !Float.isInfinite(state[i]),
      "Non-finite scene state"
    );
    int ac = (int) state[9],
      oc = (int) state[10],
      lc = (int) state[11],
      pc = (int) state[12],
      tc = (int) state[13];
    check(
      ac >= 1 &&
        ac <= 9 &&
        oc >= 0 &&
        oc <= 768 &&
        lc >= 0 &&
        lc <= 96 &&
        pc >= 0 &&
        pc <= 64 &&
        tc >= 0 &&
        tc <= 96,
      "Scene capacity exceeded"
    );
    int nextQuality = Math.max(0, Math.min(2, (int) state[2]));
    boolean scaleChanged =
      state[21] >= 0.45f && Math.abs(state[21] - renderScale) > 0.03f;
    boolean qualityChanged = nextQuality != quality;
    quality = nextQuality;
    resize(w, h, qualityChanged || scaleChanged);
    hasState = true;
  }

  int frameIntervalMs() {
    return quality == 2 ? 33 : 16;
  }

  private void recordTelemetry(long startNs, long endNs) {
    float submitMs = (endNs - startNs) / 1e6f;
    float intervalMs =
      lastFrameStartNs > 0
        ? Math.min(250f, (startNs - lastFrameStartNs) / 1e6f)
        : submitMs;
    lastFrameStartNs = startNs;
    frameIntervalRing[ringCursor] = intervalMs;
    submitRing[ringCursor] = submitMs;
    ringCursor = (ringCursor + 1) % TELEMETRY_WINDOW;
    if (ringCount < TELEMETRY_WINDOW) ringCount++;
    if (frames <= 4 || frames % 30 == 0) {
      int n = ringCount;
      float sumF = 0, sumS = 0;
      for (int i = 0; i < n; i++) {
        sortScratch[i] = frameIntervalRing[i];
        sumF += frameIntervalRing[i];
        sumS += submitRing[i];
      }
      Arrays.sort(sortScratch, 0, n);
      avgFrameMs = sumF / n;
      p50FrameMs = sortScratch[Math.min(n - 1, (n * 50) / 100)];
      p95FrameMs = sortScratch[Math.min(n - 1, (n * 95) / 100)];
      p99FrameMs = sortScratch[Math.min(n - 1, (n * 99) / 100)];
      for (int i = 0; i < n; i++) sortScratch[i] = submitRing[i];
      Arrays.sort(sortScratch, 0, n);
      avgSubmitMs = sumS / n;
      p95SubmitMs = sortScratch[Math.min(n - 1, (n * 95) / 100)];
      p99SubmitMs = sortScratch[Math.min(n - 1, (n * 99) / 100)];
    }
  }

  void draw() {
    if (!hasState) return;
    if (state[15] > 0) {
      lastFrameStartNs = 0;
      return;
    }
    long start = System.nanoTime();
    time = state[1];
    glViewport(0, 0, width, height);
    glClear(GL_COLOR_BUFFER_BIT | GL_DEPTH_BUFFER_BIT);
    glUseProgram(program);

    glActiveTexture(GL_TEXTURE1);
    glBindTexture(GL_TEXTURE_2D, texGrass);
    glUniform1i(uDetailGrass, 1);
    glActiveTexture(GL_TEXTURE2);
    glBindTexture(GL_TEXTURE_2D, texDirt);
    glUniform1i(uDetailDirt, 2);
    glActiveTexture(GL_TEXTURE3);
    glBindTexture(GL_TEXTURE_2D, texStone);
    glUniform1i(uDetailStone, 3);
    glActiveTexture(GL_TEXTURE0);
    glUniform1i(uTex, 0);

    glUniform1f(uTime, time);
    drawGroundY = 0;
    drawDither = 0;
    drawEnemyRim = 0;
    styleOverride = -1;

    eyeX = state[3];
    eyeY = state[4];
    eyeZ = state[5];
    float yaw = state[6],
      pitch = state[7];
    if (benchmark) {
      eyeX = 0;
      eyeY = 7;
      eyeZ = -12;
      yaw = 0;
      pitch = -.45f;
    }
    float cp = (float) Math.cos(pitch);
    float fov = (float) Math.toDegrees(
      2 * Math.atan(.5 / Math.max(.3f, state[8]))
    );
    Matrix.perspectiveM(projection, 0, fov, width / (float) height, .20f, 520f);
    Matrix.setLookAtM(
      view,
      0,
      eyeX,
      eyeY,
      eyeZ,
      eyeX + (float) Math.sin(yaw) * cp,
      eyeY + (float) Math.sin(pitch),
      eyeZ + (float) Math.cos(yaw) * cp,
      0,
      1,
      0
    );
    projection[0] = -projection[0];
    glFrontFace(GL_CW);
    Matrix.multiplyMM(vp, 0, projection, 0, view, 0);
    extractPlanes();
    glUniform3f(uEye, eyeX, eyeY, eyeZ);
    glUniform1f(uFog, lobby ? 0 : quality == 2 ? 95 : quality == 1 ? 140 : 190);
    drawCalls = 0;
    triangles = 0;
    drawnPoiStructures = 0;

    if (benchmark) {
      Matrix.setIdentityM(model, 0);
      Matrix.rotateM(model, 0, time * 8, 0, 1, 0);
      drawNode(bench, 0, model, false);
    } else {
      if (!lobby) drawWorld();
      else {
        drawCamp();
        transform(model, 0, 0, 0, 0, 1, 1, 1);
        drawNamed(props, "Pedestal", model, true, 1, 1, 1);
      }
      int offset = 24;
      int actorCount = (int) state[9];
      for (int i = 0; i < actorCount; i++, offset += 16) {
        drawActor(offset, i == 0);
      }
      if (!lobby) {
        drawObjects(offset);
        drawContactShadows(24, actorCount, offset);
      } else {
        drawLobbyShadow();
      }
    }

    if (diagnostics && (frames <= 3 || frames % 30 == 0 || cornerAlpha == 0)) {
      long checksum = 0;
      int changed = 0;
      for (int py = 1; py <= 5; py++) for (int px = 1; px <= 5; px++) {
        pixel.position(0);
        glReadPixels(
          (width * px) / 6,
          (height * py) / 6,
          1,
          1,
          GL_RGBA,
          GL_UNSIGNED_BYTE,
          pixel
        );
        int alpha = pixel.get(3) & 255;
        int r = pixel.get(0) & 255,
          g = pixel.get(1) & 255,
          b = pixel.get(2) & 255;
        checksum = checksum * 31 + r * 65536 + g * 256 + b;
        if (
          alpha > 0 &&
          Math.abs(r - 87) + Math.abs(g - 179) + Math.abs(b - 240) > 12
        ) changed++;
      }
      pixel.position(0);
      glReadPixels(1, height - 2, 1, 1, GL_RGBA, GL_UNSIGNED_BYTE, pixel);
      cornerAlpha = pixel.get(3) & 255;
      nonSkySamples = changed;
      pixelChecksum = checksum;
    }
    if (
      !EGL14.eglSwapBuffers(display, eglSurface)
    ) throw new IllegalStateException(
      "EGL swap failed: " + EGL14.eglGetError()
    );
    long end = System.nanoTime();
    lastDrawMs = (end - start) / 1e6f;
    totalDrawNs += end - start;
    totalTriangles += triangles;
    totalDrawCalls += drawCalls;
    frames++;
    recordTelemetry(start, end);
    if (frames < 5 || frames % 120 == 0) check(
      glGetError() == GL_NO_ERROR,
      "GL draw error"
    );
    if (end - lastLog >= 5000000000L) {
      Log.i(
        "TIMBERFALL-PERF",
        String.format(
          Locale.US,
          "frames=%d tier=%d scale=%.2f size=%dx%d tris=%d draws=%d frameMs(avg=%.2f p50=%.2f p95=%.2f p99=%.2f) submitMs(avg=%.2f p95=%.2f p99=%.2f)",
          frames,
          quality,
          renderScale,
          width,
          height,
          triangles,
          drawCalls,
          avgFrameMs,
          p50FrameMs,
          p95FrameMs,
          p99FrameMs,
          avgSubmitMs,
          p95SubmitMs,
          p99SubmitMs
        )
      );
      lastLog = end;
    }
  }

  private void drawCamp() {
    transform(model, 0, -3.10f, -50, 0, 300, .06f, 300);
    drawNamed(props, "Water", model, false, 1, 1, 1);
    transform(model, 0, -.25f, 0, 0, 1, 1, 1);
    drawNamed(props, "CampDeck", model, true, 1, 1, 1);
    for (int i = 0; i < 7; i++) {
      float x = (i - 3) * 3.8f;
      transform(
        model,
        x,
        -.5f,
        -9 - (i % 2) * 3,
        (float) Math.sin(time * .7 + i) * .025f,
        .8f,
        .8f,
        .8f
      );
      Matrix.rotateM(model, 0, (float) Math.sin(time * .9 + i) * 1.2f, 0, 0, 1);
      drawNamed(props, "TreeLow", model, true, .8f, 1, .85f);
    }
    transform(model, (float) Math.sin(time * .025) * 3, 0, 0, 0, 1, 1, 1);
    drawNamed(props, "CampClouds", model, true, 1, 1, 1);
    transform(model, 0, -3, -58, 0, .11f, .11f, .11f);
    drawNamed(props, "CampIsland", model, true, 1, 1, 1);
  }

  private static boolean chunkNearPoi(float cx, float cz) {
    for (int i = 0; i < POI_COORDS.length; i += 2) {
      if (
        Math.abs(cx - POI_COORDS[i]) < 58f &&
        Math.abs(cz - POI_COORDS[i + 1]) < 58f
      ) return true;
    }
    return false;
  }

  private void drawWorld() {
    Matrix.setIdentityM(model, 0);
    for (int n = 0; n < 64; n++) {
      float cx = terrainCenters[n * 3],
        cz = terrainCenters[n * 3 + 2];
      float dx = cx - eyeX,
        dz = cz - eyeZ;
      float dist = (float) Math.sqrt(dx * dx + dz * dz);
      if (
        dist > (eyeY > 15 ? 390 : quality == 2 ? 195 : quality == 1 ? 255 : 320)
      ) continue;
      if (!visible(cx, 0, cz, 44)) continue;
      int lod =
        dist < (quality == 0 ? 85 : quality == 1 ? 65 : 45)
          ? 0
          : dist < (quality == 0 ? 155 : quality == 1 ? 120 : 90)
            ? 1
            : 2;
      // Lock all POI chunks & inland river/lagoon basins to exact 6m LOD0 topology
      // so foundations never detach or float across coarse terrain triangles.
      if (
        (chunkNearPoi(cx, cz) && dist < 185) ||
        (Math.abs(cz + 24) < 60 && Math.abs(cx) < 155)
      ) lod = 0;
      drawNode(island, terrainMeshes[n][lod], model, false);
      glDisable(GL_CULL_FACE);
      drawNode(island, terrainSeams[n][lod], model, false);
      glEnable(GL_CULL_FACE);
    }

    transform(model, 0, -.42f, 0, 0, 880, .06f, 880);
    drawNamed(props, "Water", model, false, 1, 1, 1);
    Matrix.setIdentityM(model, 0);
    drawNamed(island, "Roads", model, false, 1, 1, 1);
    Matrix.setIdentityM(model, 0);
    drawNamed(island, "LagoonWater", model, false, 1, 1, 1);
    drawNamed(island, "RiverWater", model, false, 1, 1, 1);
    drawNamed(island, "WindingWater", model, false, 1, 1, 1);

    // Batched static meadow vegetation scaled by quality preset with near-camera dither.
    if (quality <= 1 || eyeY < 24) {
      Matrix.setIdentityM(model, 0);
      glDisable(GL_CULL_FACE);
      drawDither = 1f;
      drawNamed(island, "VegNear", model, false, 1, 1, 1);
      if (quality <= 1) drawNamed(island, "VegFlowers", model, false, 1, 1, 1);
      if (quality == 0) drawNamed(island, "VegFar", model, false, 1, 1, 1);
      drawDither = 0f;
      glEnable(GL_CULL_FACE);
    }

    styleOverride = 5;
    for (int house = 0; house < 2; house++) {
      float hx = house == 0 ? -33 : -20,
        hz = house == 0 ? 12 : 15;
      float gy = terrainHeight(hx, hz);
      drawGroundY = gy;
      transform(model, hx, gy, hz, 0, 1, 1, 1);
      drawNamed(props, "HouseFrames", model, false, 1, 1, 1);
      drawnPoiStructures++;
    }
    for (int hx = -12; hx <= 12; hx += 24) for (
      int hz = -73;
      hz <= -37;
      hz += 18
    ) {
      if (!visible(hx, 6, hz, 12)) continue;
      float dx = hx - eyeX,
        dz = hz - eyeZ;
      if (dx * dx + dz * dz > (quality == 2 ? 36100 : 70225)) continue;
      float gy = terrainHeight(hx, hz);
      drawGroundY = gy;
      transform(model, hx, gy, hz, 0, 1, 1, 1);
      drawNamed(props, "CityFrames", model, false, 1, 1, 1);
      drawnPoiStructures++;
    }
    for (int b = 0; b < 2; b++) {
      float bx = b == 0 ? 73f : 98f,
        bz = 27f;
      if (!visible(bx, 5, bz, 16)) continue;
      float dx = bx - eyeX,
        dz = bz - eyeZ;
      if (dx * dx + dz * dz > (quality == 2 ? 36100 : 70225)) continue;
      float gy = terrainHeight(bx, bz);
      drawGroundY = gy;
      transform(model, bx, gy, bz, 0, 1, 1, 1);
      drawNamed(props, "BarnFrames", model, false, 1, 1, 1);
      drawnPoiStructures++;
    }
    for (int hx = 53; hx <= 77; hx += 24) {
      if (!visible(hx, 9, 100, 14)) continue;
      float dx = hx - eyeX,
        dz = 100 - eyeZ;
      if (dx * dx + dz * dz > (quality == 2 ? 36100 : 70225)) continue;
      float gy = terrainHeight(hx, 100);
      drawGroundY = gy;
      transform(model, hx, gy, 100, 0, 1, 1, 1);
      drawNamed(props, "RiftBraces", model, false, 1, 1, 1);
      drawnPoiStructures++;
    }
    float towerGy = terrainHeight(0, 22);
    drawGroundY = towerGy;
    transform(model, 0, towerGy, 22, 0, 1, 1, 1);
    drawNamed(props, "Watchtower", model, true, 1, 1, 1);
    styleOverride = -1;
    drawGroundY = 0;

    transform(model, 0, towerGy + 8.9f, 22, 0, 1, 1, 1);
    drawNamed(props, "Rift", model, true, 1, 1, 1);
    for (int i = 0; i < 2; i++) {
      float x = i == 0 ? -12 : 12,
        z = i == 0 ? 4 : -6;
      transform(model, x, terrainHeight(x, z), z, 0, 1, 1, 1);
      drawNamed(props, "JumpPad", model, false, 1, 1, 1);
    }
  }

  private void drawObjects(int offset) {
    int obstacles = (int) state[10];
    float propDist = quality == 0 ? 190 : quality == 1 ? 135 : 95;
    float archDist = quality == 2 ? 195 : 265;
    boolean debugBounds = state[14] > 0.5f;
    int previewOffset = -1;
    int obsStart = offset;
    for (int i = 0; i < obstacles; i++, offset += 12) {
      float x = state[offset],
        y = state[offset + 1],
        z = state[offset + 2];
      float sx = state[offset + 3],
        sy = state[offset + 4],
        sz = state[offset + 5],
        yaw = state[offset + 6];
      int encoded = (int) state[offset + 7],
        kind = encoded % 8,
        visual = encoded / 8;
      boolean preview = state[offset + 8] == 2;
      if (preview) {
        previewOffset = offset;
        continue;
      }
      boolean architectural = visual >= 1 || state[offset + 8] > 0.5f;
      float limit = architectural ? archDist : propDist;
      float dx = x - eyeX,
        dz = z - eyeZ,
        r = Math.max(sy, Math.max(sx, sz));
      if (
        dx * dx + dz * dz > limit * limit || !visible(x, y + sy * .5f, z, r)
      ) continue;
      float shake = (float) Math.sin(time * 95) * state[offset + 11] * .13f;
      if (kind == 3) {
        drawDither = 1f;
        transform(model, x + shake, y, z, yaw, sx / 4.2f, sy / 7.4f, sz / 4.2f);
        drawNamed(
          props,
          dx * dx + dz * dz > 1900 || quality == 2 ? "TreeLow" : "Tree",
          model,
          true,
          .92f + (float) Math.sin(x * 3 + z) * .12f,
          1.1f,
          .87f + (float) Math.cos(z * 2) * .12f
        );
        drawDither = 0f;
      } else if (kind == 4) {
        styleOverride = 5;
        drawGroundY = terrainHeight(x, z);
        transform(model, x + shake, y, z, yaw, sx / 2.8f, sy / 1.7f, sz / 2.4f);
        drawNamed(props, "Rock", model, false, 1, 1, 1);
        styleOverride = -1;
      } else {
        styleOverride = 5;
        drawGroundY = terrainHeight(x, z);
        transform(model, x + shake, y, z, yaw, sx, sy, sz);
        float red =
          state[offset + 10] > 0
            ? .48f
            : state[offset + 9] > 0
              ? .70f
              : 1;
        float green =
          state[offset + 10] > 0
            ? .55f
            : state[offset + 9] > 0
              ? .72f
              : 1;
        float blue =
          state[offset + 10] > 0
            ? .57f
            : state[offset + 9] > 0
              ? .69f
              : 1;
        Model src = (visual > 0 && visual != 10) ? props : weapons;
        String meshName =
          visual == 1
            ? "PlasterWall"
            : visual == 2
              ? "RoofRed"
              : visual == 3
                ? "RoofBlue"
                : visual == 4
                  ? "BarnWood"
                  : visual == 5
                    ? "RiftMetal"
                    : visual == 6
                      ? "Silo"
                      : visual == 7
                        ? "HayBale"
                        : visual == 8
                          ? "Fence"
                          : visual == 9
                            ? "Stairs"
                            : visual == 10
                              ? "WallDoor"
                              : kind == 2
                                ? "Ramp"
                                : kind == 5
                                  ? "Floor"
                                  : "Wall";
        drawNamed(src, meshName, model, false, red, green, blue);
        if (visual >= 1 && visual <= 9) drawnPoiStructures++;
        styleOverride = -1;
      }
    }
    drawGroundY = 0;

    for (int i = 0; i < (int) state[11]; i++, offset += 6) {
      float x = state[offset],
        y = state[offset + 1],
        z = state[offset + 2];
      if (!visible(x, y + .6f, z, 1.2f)) continue;
      boolean chest = state[offset + 3] == LootChest;
      transform(
        model,
        x,
        y + (chest ? 0f : .08f + (float) Math.sin(time * 2) * .08f),
        z,
        chest ? 0 : time * .4f,
        chest ? 1 : .45f,
        chest ? 1 : .55f,
        chest ? 1 : .45f
      );
      drawNamed(props, "Chest", model, true, 1, 1, 1);
    }
    for (int i = 0; i < (int) state[12]; i++, offset += 6) {
      float size = state[offset + 3] * 2;
      transform(
        model,
        state[offset],
        state[offset + 1],
        state[offset + 2],
        time,
        size,
        size,
        size
      );
      drawNamed(weapons, "Wall", model, false, 1.25f, 1.08f, .62f);
    }
    for (int i = 0; i < (int) state[13]; i++, offset += 6) {
      float x = state[offset],
        y = state[offset + 1],
        z = state[offset + 2];
      float dx = state[offset + 3] - x,
        dy = state[offset + 4] - y,
        dz = state[offset + 5] - z;
      float len = (float) Math.sqrt(dx * dx + dy * dy + dz * dz);
      if (len < .001f) continue;
      Matrix.setIdentityM(model, 0);
      Matrix.translateM(model, 0, x + dx * .5f, y + dy * .5f, z + dz * .5f);
      Matrix.rotateM(
        model,
        0,
        (float) Math.toDegrees(Math.atan2(dx, dz)),
        0,
        1,
        0
      );
      Matrix.rotateM(
        model,
        0,
        -((float) Math.toDegrees(Math.asin(dy / len))),
        1,
        0,
        0
      );
      Matrix.scaleM(model, 0, .02f, .02f, len);
      drawNamed(weapons, "Wall", model, false, 1.85f, 1.55f, .62f);
    }
    if (previewOffset >= 0) {
      int o = previewOffset,
        encoded = (int) state[o + 7],
        kind = encoded % 8,
        visual = encoded / 8;
      transform(
        model,
        state[o],
        state[o + 1] + .025f,
        state[o + 2],
        state[o + 6],
        state[o + 3],
        state[o + 4],
        state[o + 5]
      );
      glEnable(GL_BLEND);
      glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
      glDepthMask(false);
      glDisable(GL_CULL_FACE);
      drawAlpha = .36f + .05f * (float) Math.sin(time * 5);
      drawNamed(
        weapons,
        visual == 10
          ? "WallDoor"
          : kind == 2
            ? "Ramp"
            : kind == 5
              ? "Floor"
              : "Wall",
        model,
        false,
        state[16] > 0 ? .4f : 2.5f,
        state[16] > 0 ? 2.8f : .35f,
        2.4f
      );
      drawAlpha = 1;
      glDepthMask(true);
      glEnable(GL_CULL_FACE);
      glDisable(GL_BLEND);
    }
    if (debugBounds) {
      glEnable(GL_BLEND);
      glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
      glDepthMask(false);
      drawAlpha = .24f;
      int db = obsStart;
      for (int i = 0; i < obstacles; i++, db += 12) {
        if (state[db + 8] == 2) continue;
        float x = state[db],
          y = state[db + 1],
          z = state[db + 2];
        float dx = x - eyeX,
          dz = z - eyeZ;
        if (dx * dx + dz * dz > 3600) continue;
        float gy = terrainHeight(x, z);
        boolean groundedOk = y <= gy + 0.08f;
        transform(
          model,
          x,
          y,
          z,
          state[db + 6],
          state[db + 3] * 1.02f,
          state[db + 4] * 1.01f,
          state[db + 5] * 1.02f
        );
        drawNamed(
          weapons,
          "Wall",
          model,
          false,
          groundedOk ? .2f : 2.5f,
          groundedOk ? 2.4f : .3f,
          .4f
        );
      }
      drawAlpha = 1;
      glDepthMask(true);
      glDisable(GL_BLEND);
    }
  }

  private void drawLobbyShadow() {
    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    glDepthMask(false);
    glDisable(GL_CULL_FACE);
    styleOverride = 6;
    drawAlpha = .42f;
    transform(model, 0, state[24 + 1] + .02f, 0, 0, .82f, 1f, .82f);
    drawNamed(props, "ShadowDisc", model, false, 1, 1, 1);
    styleOverride = -1;
    drawAlpha = 1f;
    glEnable(GL_CULL_FACE);
    glDepthMask(true);
    glDisable(GL_BLEND);
  }

  private void drawContactShadows(int actorStart, int actorCount, int obsStart) {
    glEnable(GL_BLEND);
    glBlendFunc(GL_SRC_ALPHA, GL_ONE_MINUS_SRC_ALPHA);
    glDepthMask(false);
    glDisable(GL_CULL_FACE);
    glEnable(GL_POLYGON_OFFSET_FILL);
    glPolygonOffset(-1.5f, -2.0f);
    styleOverride = 6;

    int ao = actorStart;
    for (int i = 0; i < actorCount; i++, ao += 16) {
      if (state[ao + 10] == 0f) continue;
      float ax = state[ao],
        ay = state[ao + 1],
        az = state[ao + 2];
      if (!visible(ax, ay, az, 2.5f)) continue;
      float gy = terrainHeight(ax, az);
      float base = ay > gy + .45f && state[ao + 14] > 0.1f ? ay : gy;
      float heightAbove = Math.max(0f, ay - base);
      if (heightAbove > 18f) continue;
      float fade = 1f - heightAbove / 18f;
      float rad = (.78f + heightAbove * .05f);
      drawAlpha = .44f * fade;
      transform(model, ax, base + .035f, az, 0, rad, 1f, rad);
      drawNamed(props, "ShadowDisc", model, false, 1, 1, 1);
    }

    if (quality <= 1) {
      float maxShadowDist2 = quality == 0 ? 4900f : 1800f;
      int obstacles = (int) state[10];
      int ob = obsStart;
      for (int i = 0; i < obstacles; i++, ob += 12) {
        if (state[ob + 8] == 2) continue;
        float x = state[ob],
          y = state[ob + 1],
          z = state[ob + 2];
        float dx = x - eyeX,
          dz = z - eyeZ;
        if (dx * dx + dz * dz > maxShadowDist2) continue;
        int encoded = (int) state[ob + 7],
          kind = encoded % 8,
          visual = encoded / 8;
        if (kind == 3 || kind == 4 || visual == 6 || visual == 7) {
          float rad =
            kind == 3
              ? state[ob + 3] * .58f
              : Math.max(state[ob + 3], state[ob + 5]) * .65f;
          float gy = terrainHeight(x, z);
          if (!visible(x, gy, z, rad)) continue;
          drawAlpha = kind == 3 ? .34f : .38f;
          transform(model, x, gy + .03f, z, 0, rad, 1f, rad);
          drawNamed(props, "ShadowDisc", model, false, 1, 1, 1);
        }
      }
    }

    styleOverride = -1;
    drawAlpha = 1f;
    glDisable(GL_POLYGON_OFFSET_FILL);
    glEnable(GL_CULL_FACE);
    glDepthMask(true);
    glDisable(GL_BLEND);
  }

  private final float[] armBlend = new float[9],
    poseTime = new float[9];
  private final float[] thighBlend = new float[18],
    kneeBlend = new float[18];

  private void drawActor(int o, boolean player) {
    float aliveCode = state[o + 10];
    if (aliveCode == 0f) return;
    float hurtFlinch =
      aliveCode >= 1f ? Math.min(1f, aliveCode - 1f) : 0f;
    float deathProgress =
      aliveCode < 0f ? Math.min(1f, -aliveCode) : 0f;

    float x = state[o],
      y = state[o + 1],
      z = state[o + 2],
      yaw = state[o + 3],
      legsYaw = state[o + 4];
    if (!player && !visible(x, y + 2, z, 6)) return;
    float dx = x - eyeX,
      dz = z - eyeZ;
    boolean distant = !player && (dx * dx + dz * dz > 1900 || quality == 2);
    if (!player && dx * dx + dz * dz > (quality == 2 ? 44100 : 108900)) return;

    drawEnemyRim = (!player && !lobby && deathProgress <= 0f) ? 1f : 0f;
    transform(root, x, y, z, yaw, 1, 1, 1);
    if (deathProgress > 0f) {
      Matrix.translateM(root, 0, 0, 0.08f, 0);
      Matrix.rotateM(root, 0, -86f * deathProgress, 1, 0, 0);
    }

    int packedAppearance = Math.max(0, (int) state[o + 15]);
    int extractor = (packedAppearance / 1024) % 4;
    int appearance = packedAppearance % 1024,
      skin = appearance >= 64 ? (appearance / 64 - 1) % 8 : appearance % 4,
      backpack = (appearance / 4) % 4,
      finish = (appearance / 16) % 3;
    float gait = state[o + 6],
      stride = state[o + 5],
      crouch = state[o + 7],
      recoil = state[o + 8];
    boolean gliding = state[o + 9] == 1;
    float groundedCode = state[o + 14];
    boolean grounded = groundedCode > 0.1f;
    float strafe = grounded ? Math.max(-1f, Math.min(1f, (groundedCode - 1f) / 0.4f)) : 0f;

    int action = (int) (state[o + 13] / 2);
    float reloadPose = state[o + 13] - action * 2;
    int actorIndex = Math.max(0, Math.min(8, (o - 24) / 16));
    // Action indices from ActorHfsm: 5=aiming, 6=firing, 7=reloading, 8=harvesting, 9=building, 10=healing
    float targetArm =
      action == 9
        ? 18f
        : action == 10
          ? 34f
          : action == 5
            ? -9f
            : action == 6
              ? -12f
              : 0f;
    float poseDt = Math.max(0, Math.min(.05f, time - poseTime[actorIndex]));
    poseTime[actorIndex] = time;
    armBlend[actorIndex] +=
      (targetArm - armBlend[actorIndex]) * (1 - (float) Math.exp(-14 * poseDt));

    float idleCycle = time % 24;
    int gesture = lobby
      ? state[18] > 0 && state[20] == 0
        ? -1
        : state[20] > 0
          ? (int) state[19] - 1
          : idleCycle < 8
            ? -1
            : idleCycle < 16
              ? 1
              : 2
      : -1;
    float gestureBlend = lobby
      ? state[20] > 0
        ? 1
        : (float) Math.sin(((idleCycle % 8) / 8) * Math.PI)
      : 0;

    for (int i = 0; i < character.nodes.length; i++) {
      Node n = character.nodes[i];
      int parent = subtree[i];
      Matrix.setIdentityM(local, 0);
      Matrix.translateM(local, 0, n.tx, n.ty, n.tz);
      String name = n.name;
      if (name.equals("pelvis")) {
        Matrix.translateM(local, 0, 0, -crouch * .32f, 0);
        if (Math.abs(strafe) > 0.02f) {
          Matrix.rotateM(local, 0, -strafe * 6f, 0, 0, 1);
        }
      }
      if (name.equals("chest")) {
        if (lobby) {
          float cycle = time % 24;
          float idle =
            cycle < 8
              ? (float) Math.sin(time * .8) * 2
              : cycle < 16
                ? (float) Math.sin((cycle - 8) * .7) * 3
                : 0;
          Matrix.rotateM(local, 0, idle, 0, 1, 0);
        } else if (stride < 0.08f && grounded) {
          Matrix.rotateM(local, 0, (float) Math.sin(time * 1.4) * 1.8f, 0, 1, 0);
        }
        Matrix.translateM(local, 0, 0, state[o + 12], -recoil * .055f);
        // Zero-blend-time immediate additive hurt flinch + crouch/ADS lean + recoil kick.
        float chestPitch =
          recoil * 5.5f +
          crouch * 11f +
          (action == 5 ? 3.5f : 0f) -
          hurtFlinch * 22f;
        Matrix.rotateM(local, 0, chestPitch, 1, 0, 0);
        if (hurtFlinch > 0.01f) {
          Matrix.rotateM(local, 0, hurtFlinch * 9f, 0, 0, 1);
        }
      }
      if (name.equals("head")) {
        if (lobby) {
          Matrix.rotateM(local, 0, (float) Math.sin(time * .65) * 9, 0, 1, 0);
        } else if (stride < 0.06f && action == 4 && grounded) {
          Matrix.rotateM(local, 0, (float) Math.sin(time * .75) * 5.5f, 0, 1, 0);
        }
        if (hurtFlinch > 0.01f) {
          Matrix.rotateM(local, 0, -hurtFlinch * 16f, 1, 0, 0);
        }
        if (action == 10) {
          Matrix.rotateM(local, 0, 12f, 1, 0, 0);
        }
      }
      if (name.equals("left_thigh") || name.equals("right_thigh")) {
        Matrix.rotateM(
          local,
          0,
          (float) Math.toDegrees(legsYaw - yaw),
          0,
          1,
          0
        );
        float baseCrouch = -crouch * .56f;
        float angle = grounded
          ? baseCrouch +
            (float) Math.sin(gait + (name.startsWith("left") ? 0 : Math.PI)) *
              stride *
              (.68f - crouch * .22f)
          : gliding
            ? .24f
            : -.48f;
        int leg = actorIndex * 2 + (name.startsWith("left") ? 0 : 1);
        thighBlend[leg] +=
          (angle - thighBlend[leg]) * (1 - (float) Math.exp(-18 * poseDt));
        Matrix.rotateM(
          local,
          0,
          (float) Math.toDegrees(thighBlend[leg]),
          1,
          0,
          0
        );
      }
      if (name.equals("left_knee") || name.equals("right_knee")) {
        float baseCrouch = crouch * .90f;
        float angle = grounded
          ? baseCrouch +
            Math.max(
              0,
              (float) Math.sin(gait + (name.startsWith("left") ? Math.PI : 0))
            ) *
              stride *
              (.82f - crouch * .28f)
          : gliding
            ? .22f
            : .65f;
        int leg = actorIndex * 2 + (name.startsWith("left") ? 0 : 1);
        kneeBlend[leg] +=
          (angle - kneeBlend[leg]) * (1 - (float) Math.exp(-18 * poseDt));
        Matrix.rotateM(
          local,
          0,
          (float) Math.toDegrees(kneeBlend[leg]),
          1,
          0,
          0
        );
      }
      if (lobby && name.endsWith("upper_arm") && gesture >= 0) {
        boolean left = name.startsWith("left");
        float angle =
          gesture == 2
            ? left
              ? -65
              : 65
            : gesture == 3
              ? left
                ? -125
                : 125
              : left
                ? 0
                : -95;
        Matrix.rotateM(local, 0, angle * gestureBlend, 0, 0, 1);
        if (gesture == 0 || gesture == 1) Matrix.rotateM(
          local,
          0,
          (left ? 0 : -65) * gestureBlend,
          1,
          0,
          0
        );
      }
      if (
        lobby &&
        name.endsWith("elbow") &&
        (gesture == 0 || gesture == 1) &&
        name.startsWith("right")
      ) Matrix.rotateM(local, 0, -55 * gestureBlend, 1, 0, 0);
      if (name.endsWith("upper_arm") && state[o + 9] > 0) {
        Matrix.rotateM(local, 0, name.startsWith("left") ? -42 : 42, 0, 0, 1);
        Matrix.rotateM(local, 0, gliding ? -35 : -65, 1, 0, 0);
      }
      if (name.endsWith("upper_arm") || name.endsWith("elbow")) {
        float pose =
          action == 7
            ? reloadPose * (name.startsWith("left") ? 42f : -14f)
            : action == 8
              ? (float) Math.sin(time * 14) * 38f
              : action == 9
                ? 18f + (float) Math.sin(time * 10) * 10f
                : action == 10
                  ? 34f + (float) Math.sin(time * 6) * 5f
                  : armBlend[actorIndex];
        Matrix.rotateM(local, 0, pose - recoil * 6f, 1, 0, 0);
      }
      Matrix.multiplyMM(
        nodeWorld[i],
        0,
        parent < 0 ? root : nodeWorld[parent],
        0,
        local,
        0
      );
      if (n.mesh < 0) continue;
      if (name.equals("backpack")) Matrix.scaleM(
        nodeWorld[i],
        0,
        backpack == 1 ? 1.2f : 1,
        backpack == 2 ? .85f : 1,
        backpack == 2 ? 1.3f : 1
      );
      if (!gliding && name.equals("canopy")) continue;
      if (
        distant &&
        (name.contains("fore") ||
          name.contains("upper") ||
          name.contains("backpack"))
      ) continue;
      if (name.equals("canopy")) glDisable(GL_CULL_FACE);
      Mesh mesh = character.meshes[n.mesh];
      drawMesh(
        mesh,
        nodeWorld[i],
        mesh.armor ? skinColors[skin][0] / .35f : 1,
        mesh.armor ? skinColors[skin][1] / .43f : 1,
        mesh.armor ? skinColors[skin][2] / .28f : 1
      );
      if (name.equals("canopy")) glEnable(GL_CULL_FACE);
    }
    if (
      state[o + 9] == 0 &&
      deathProgress < 0.8f &&
      weaponSocket >= 0 &&
      !(lobby && gesture >= 0 && gestureBlend > .15f)
    ) {
      int weapon = action == 10
        ? 4
        : Math.max(0, Math.min(4, (int) state[o + 11]));
      if (weapon == 0) Matrix.scaleM(
        nodeWorld[weaponSocket],
        0,
        1 + extractor * .12f,
        1,
        1 + extractor * .13f
      );
      int tint = weapon == 0 ? extractor % 3 : finish;
      drawNamed(
        weapons,
        weaponNames[weapon],
        nodeWorld[weaponSocket],
        true,
        weaponColors[tint][0] / .55f,
        weaponColors[tint][1] / .55f,
        weaponColors[tint][2] / .55f
      );
    }
    drawEnemyRim = 0f;
  }

  private void drawNamed(
    Model m,
    String name,
    float[] transform,
    boolean recursive,
    float r,
    float g,
    float b
  ) {
    Integer i = m.names.get(name);
    if (i != null) drawNodeTint(m, i, transform, recursive, r, g, b);
  }

  private void drawNode(Model m, int i, float[] transform, boolean recursive) {
    drawNodeTint(m, i, transform, recursive, 1, 1, 1);
  }

  private void drawNodeTint(
    Model m,
    int i,
    float[] transform,
    boolean recursive,
    float r,
    float g,
    float b
  ) {
    Node n = m.nodes[i];
    if (n.mesh >= 0) drawMesh(m.meshes[n.mesh], transform, r, g, b);
    if (recursive) for (int child : n.children)
      drawNodeTint(m, child, transform, true, r, g, b);
  }

  private void drawMesh(Mesh mesh, float[] matrix, float r, float g, float b) {
    Matrix.multiplyMM(mvp, 0, vp, 0, matrix, 0);
    glUniformMatrix4fv(uMvp, 1, false, mvp, 0);
    glUniformMatrix4fv(uModel, 1, false, matrix, 0);
    glUniform4f(
      uColor,
      mesh.color[0] * r,
      mesh.color[1] * g,
      mesh.color[2] * b,
      1
    );
    glUniform1f(uStyle, styleOverride >= 0 ? styleOverride : mesh.style);
    glUniform1f(uAlpha, drawAlpha);
    glUniform1f(uGroundY, drawGroundY);
    glUniform1f(uDither, drawDither);
    glUniform1f(uEnemyRim, drawEnemyRim);
    glUniform1f(uUseTex, mesh.texture != 0 ? 1 : 0);
    glBindTexture(GL_TEXTURE_2D, mesh.texture);
    glBindBuffer(GL_ARRAY_BUFFER, mesh.vbo);
    glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, mesh.ibo);
    glEnableVertexAttribArray(0);
    glEnableVertexAttribArray(1);
    glEnableVertexAttribArray(2);
    glVertexAttribPointer(0, 3, GL_FLOAT, false, 32, 0);
    glVertexAttribPointer(1, 3, GL_FLOAT, false, 32, 12);
    glVertexAttribPointer(2, 2, GL_FLOAT, false, 32, 24);
    glDrawElements(GL_TRIANGLES, mesh.indices, GL_UNSIGNED_SHORT, 0);
    drawCalls++;
    triangles += mesh.indices / 3;
  }

  private static void transform(
    float[] out,
    float x,
    float y,
    float z,
    float yaw,
    float sx,
    float sy,
    float sz
  ) {
    Matrix.setIdentityM(out, 0);
    Matrix.translateM(out, 0, x, y, z);
    Matrix.rotateM(out, 0, (float) Math.toDegrees(yaw), 0, 1, 0);
    Matrix.scaleM(out, 0, sx, sy, sz);
  }

  private void extractPlanes() {
    for (int i = 0; i < 6; i++) {
      int row = i / 2,
        sign = i % 2 == 0 ? 1 : -1;
      int p = i * 4;
      for (int j = 0; j < 4; j++) planes[p + j] =
        vp[j * 4 + 3] + sign * vp[j * 4 + row];
      float len = (float) Math.sqrt(
        planes[p] * planes[p] +
          planes[p + 1] * planes[p + 1] +
          planes[p + 2] * planes[p + 2]
      );
      for (int j = 0; j < 4; j++) planes[p + j] /= len;
    }
  }

  private boolean visible(float x, float y, float z, float r) {
    for (int p = 0; p < 24; p += 4) if (
      planes[p] * x + planes[p + 1] * y + planes[p + 2] * z + planes[p + 3] < -r
    ) return false;
    return true;
  }

  private int createProgram() {
    String vertex =
      "uniform mat4 uMvp,uModel; attribute vec3 aPosition,aNormal; attribute vec2 aUv; varying highp vec3 vWorld; varying mediump vec3 vNormal; varying mediump vec2 vUv; void main(){vec4 w=uModel*vec4(aPosition,1.0);vWorld=w.xyz;mat3 m=mat3(uModel);vec3 inv=vec3(dot(m[0],m[0]),dot(m[1],m[1]),dot(m[2],m[2]));vNormal=normalize(m*(aNormal/max(inv,vec3(0.00001))));vUv=aUv;gl_Position=uMvp*vec4(aPosition,1.0);}";
    String fragment =
      "#ifdef GL_FRAGMENT_PRECISION_HIGH\nprecision highp float;\n#else\nprecision mediump float;\n#endif\n" +
      "uniform vec4 uColor; uniform sampler2D uTex,uDetailGrass,uDetailDirt,uDetailStone; uniform float uUseTex,uFog,uStyle,uAlpha,uTime,uGroundY,uDither,uEnemyRim; uniform vec3 uEye; varying highp vec3 vWorld; varying mediump vec3 vNormal; varying mediump vec2 vUv;\n" +
      "float bayer(vec2 p){vec2 m=floor(mod(p,4.0));float idx=m.y*4.0+m.x;return mod(idx*7.0+m.y*3.0,16.0)/16.0;}\n" +
      "void main(){" +
      "if(uStyle>5.5&&uStyle<6.5){float r=length(vUv-vec2(0.5))*2.0;float a=pow(clamp(1.0-r,0.0,1.0),1.85)*uAlpha;if(a<0.01)discard;gl_FragColor=vec4(0.03,0.06,0.09,a);return;}" +
      "float camDist=length(vWorld-uEye);" +
      "if(uDither>0.5&&camDist<4.2){float fade=clamp((camDist-1.1)/3.1,0.0,1.0);if(fade<bayer(gl_FragCoord.xy))discard;}" +
      "vec3 tex=mix(vec3(1.0),texture2D(uTex,vUv).rgb,uUseTex);vec3 n=normalize(vNormal);vec3 view=normalize(uEye-vWorld);float sun=smoothstep(-0.15,0.85,dot(n,normalize(vec3(-0.4,0.85,-0.35))));" +
      "vec3 ambient=mix(vec3(0.38,0.50,0.66),vec3(0.65,0.77,0.86),n.y*.5+.5);vec3 base=uColor.rgb*tex;" +
      "if(uStyle>0.5&&uStyle<1.5){" +
      "vec2 uvFine=vWorld.xz*0.18;vec2 uvMacro=mat2(0.8,-0.6,0.6,0.8)*vWorld.xz*0.041;" +
      "vec3 gDet=mix(texture2D(uDetailGrass,uvFine).rgb,texture2D(uDetailGrass,uvMacro).rgb,0.45);" +
      "vec3 dDet=mix(texture2D(uDetailDirt,uvFine).rgb,texture2D(uDetailDirt,uvMacro).rgb,0.40);" +
      "vec3 sDet=texture2D(uDetailStone,uvFine*0.85).rgb;" +
      "float beach=1.0-smoothstep(-0.3,1.9,vWorld.y);" +
      "float dry=clamp((tex.r-tex.g)*3.2+beach*0.8,0.0,1.0);" +
      "float slope=clamp((0.87-n.y)*3.6,0.0,1.0);" +
      "float cobble=clamp((min(tex.r,min(tex.g,tex.b))-0.48)*2.8,0.0,1.0);" +
      "vec3 det=mix(mix(gDet,dDet,dry),sDet,max(slope,cobble*0.72));" +
      "base=mix(base,vec3(.93,.86,.64),beach*.75)*mix(vec3(1.0),det*1.45,0.22);" +
      "}" +
      "if(uStyle>4.5&&uStyle<5.5){" +
      "vec3 archDet=texture2D(uDetailStone,(vWorld.xz+vec2(vWorld.y))*0.28).rgb;" +
      "float ao=mix(0.66,1.0,smoothstep(0.0,1.65,vWorld.y-uGroundY))*mix(0.84,1.0,clamp(n.y*0.5+0.5,0.0,1.0));" +
      "base=base*mix(vec3(1.0),archDet*1.75,0.22)*ao;" +
      "}" +
      "vec3 c=base*(ambient+vec3(.55,.44,.28)*sun);float rim=pow(1.0-max(dot(n,view),0.0),2.6);" +
      "if(uStyle>2.5&&uStyle<3.5){c+=vec3(.36,.65,.75)*rim*.18+vec3(1.0,0.28,0.20)*rim*uEnemyRim*0.55;c+=vec3(.10,.15,.18)*pow(max(dot(reflect(-normalize(vec3(-.4,.85,-.35)),n),view),0.0),24.0);}" +
      "if(uStyle>3.5&&uStyle<4.5)c+=vec3(.18,.11,.015)*(1.0+.15*sin(uTime*3.0))+vec3(.9,.65,.2)*pow(max(dot(reflect(-normalize(vec3(-.4,.85,-.35)),n),view),0.0),24.0)*.5;" +
      "if(uStyle>1.5&&uStyle<2.5){float ripple=sin(vWorld.x*.9+uTime*.9)*sin(vWorld.z*.7-uTime*.6);float foam=(1.0-smoothstep(.06,.20,abs(ripple)))*.035;c=vec3(.06,.61,.77)+vec3(.025,.07,.05)*ripple+foam;c+=vec3(.12,.18,.19)*pow(1.0-max(dot(n,view),0.0),3.0);}" +
      "float fog=uFog>0.0?smoothstep(uFog*.75,uFog*1.95,camDist):0.0;gl_FragColor=vec4(mix(c,vec3(.48,.76,.92),fog*.62),uAlpha);}";
    int vs = shader(GL_VERTEX_SHADER, vertex),
      fs = shader(GL_FRAGMENT_SHADER, fragment),
      p = glCreateProgram();
    glAttachShader(p, vs);
    glAttachShader(p, fs);
    glBindAttribLocation(p, 0, "aPosition");
    glBindAttribLocation(p, 1, "aNormal");
    glBindAttribLocation(p, 2, "aUv");
    glLinkProgram(p);
    int[] ok = new int[1];
    glGetProgramiv(p, GL_LINK_STATUS, ok, 0);
    check(ok[0] != 0, "GPU link: " + glGetProgramInfoLog(p));
    glDeleteShader(vs);
    glDeleteShader(fs);
    return p;
  }

  private static int shader(int type, String text) {
    int s = glCreateShader(type);
    glShaderSource(s, text);
    glCompileShader(s);
    int[] ok = new int[1];
    glGetShaderiv(s, GL_COMPILE_STATUS, ok, 0);
    check(ok[0] != 0, "GPU shader: " + glGetShaderInfoLog(s));
    return s;
  }

  private Model load(String filename) throws Exception {
    String key = FlutterInjector.instance()
      .flutterLoader()
      .getLookupKeyForAsset("assets/models/" + filename);
    byte[] data;
    try (
      InputStream in = context.getAssets().open(key);
      ByteArrayOutputStream out = new ByteArrayOutputStream()
    ) {
      byte[] block = new byte[8192];
      int n;
      while ((n = in.read(block)) != -1) out.write(block, 0, n);
      data = out.toByteArray();
    }
    ByteBuffer bin = ByteBuffer.wrap(data).order(ByteOrder.LITTLE_ENDIAN);
    check(
      bin.getInt(0) == 0x46546c67 &&
        bin.getInt(4) == 2 &&
        bin.getInt(8) == data.length,
      "Invalid GLB " + filename
    );
    int jsonLength = bin.getInt(12);
    check(bin.getInt(16) == 0x4e4f534a, "GLB JSON chunk");
    JSONObject json = new JSONObject(new String(data, 20, jsonLength, "UTF-8"));
    int binaryBase = 20 + jsonLength + 8;
    check(bin.getInt(20 + jsonLength + 4) == 0x004e4942, "GLB binary chunk");
    JSONArray meshes = json.getJSONArray("meshes"),
      nodes = json.getJSONArray("nodes"),
      materials = json.getJSONArray("materials");
    int[] imageTextures = new int[0];
    if (json.has("images")) {
      JSONArray images = json.getJSONArray("images");
      JSONArray views = json.getJSONArray("bufferViews");
      JSONArray texDefs = json.optJSONArray("textures");
      JSONArray samplers = json.optJSONArray("samplers");
      imageTextures = new int[images.length()];
      for (int imgIdx = 0; imgIdx < images.length(); imgIdx++) {
        JSONObject image = images.getJSONObject(imgIdx),
          v = views.getJSONObject(image.getInt("bufferView"));
        Bitmap bitmap = BitmapFactory.decodeByteArray(
          data,
          binaryBase + v.optInt("byteOffset", 0),
          v.getInt("byteLength")
        );
        check(bitmap != null, "GLB texture decode");
        glGenTextures(1, ids, 0);
        int texId = ids[0];
        imageTextures[imgIdx] = texId;
        int wrapS = GL_CLAMP_TO_EDGE,
          wrapT = GL_CLAMP_TO_EDGE;
        if (texDefs != null && samplers != null) {
          for (int t = 0; t < texDefs.length(); t++) {
            JSONObject td = texDefs.getJSONObject(t);
            if (td.optInt("source", 0) == imgIdx && td.has("sampler")) {
              JSONObject smp = samplers.getJSONObject(td.getInt("sampler"));
              wrapS = smp.optInt("wrapS", 10497) == 33071
                ? GL_CLAMP_TO_EDGE
                : GL_REPEAT;
              wrapT = smp.optInt("wrapT", 10497) == 33071
                ? GL_CLAMP_TO_EDGE
                : GL_REPEAT;
              break;
            }
          }
        }
        glBindTexture(GL_TEXTURE_2D, texId);
        glTexParameteri(
          GL_TEXTURE_2D,
          GL_TEXTURE_MIN_FILTER,
          GL_LINEAR_MIPMAP_LINEAR
        );
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_MAG_FILTER, GL_LINEAR);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_S, wrapS);
        glTexParameteri(GL_TEXTURE_2D, GL_TEXTURE_WRAP_T, wrapT);
        GLUtils.texImage2D(GL_TEXTURE_2D, 0, bitmap, 0);
        glGenerateMipmap(GL_TEXTURE_2D);
        bitmap.recycle();
      }
    }
    Model m = new Model(meshes.length(), nodes.length());
    m.textures = imageTextures;
    if (json.has("animations")) {
      m.animationCount = json.getJSONArray("animations").length();
    }
    for (int i = 0; i < meshes.length(); i++) {
      JSONArray prim = meshes.getJSONObject(i).getJSONArray("primitives");
      check(prim.length() == 1, "One primitive per generated mesh");
      JSONObject p = prim.getJSONObject(0),
        a = p.getJSONObject("attributes");
      Access positions = access(json, a.getInt("POSITION"), binaryBase),
        normals = access(json, a.getInt("NORMAL"), binaryBase),
        uv = access(json, a.getInt("TEXCOORD_0"), binaryBase),
        ix = access(json, p.getInt("indices"), binaryBase);
      check(
        positions.count <= 65535 && ix.component == 5123,
        "Uint16 model capacity"
      );
      FloatBuffer verts = ByteBuffer.allocateDirect(positions.count * 32)
        .order(ByteOrder.nativeOrder())
        .asFloatBuffer();
      for (int v = 0; v < positions.count; v++) {
        for (int k = 0; k < 3; k++) verts.put(
          bin.getFloat(positions.offset + v * 12 + k * 4)
        );
        for (int k = 0; k < 3; k++) verts.put(
          bin.getFloat(normals.offset + v * 12 + k * 4)
        );
        for (int k = 0; k < 2; k++) verts.put(
          bin.getFloat(uv.offset + v * 8 + k * 4)
        );
      }
      verts.position(0);
      ByteBuffer indices = ByteBuffer.allocateDirect(ix.count * 2).order(
        ByteOrder.nativeOrder()
      );
      for (int v = 0; v < ix.count; v++) indices.putShort(
        bin.getShort(ix.offset + v * 2)
      );
      indices.position(0);
      glGenBuffers(2, ids, 0);
      Mesh mesh = new Mesh();
      mesh.vbo = ids[0];
      mesh.ibo = ids[1];
      mesh.indices = ix.count;
      glBindBuffer(GL_ARRAY_BUFFER, mesh.vbo);
      glBufferData(
        GL_ARRAY_BUFFER,
        positions.count * 32,
        verts,
        GL_STATIC_DRAW
      );
      glBindBuffer(GL_ELEMENT_ARRAY_BUFFER, mesh.ibo);
      glBufferData(
        GL_ELEMENT_ARRAY_BUFFER,
        ix.count * 2,
        indices,
        GL_STATIC_DRAW
      );
      String materialName = materials
        .getJSONObject(p.getInt("material"))
        .getString("name");
      mesh.style = materialName.equals("organic_biome_atlas")
        ? 1
        : materialName.equals("ocean_water")
          ? 2
          : materialName.equals("chest_gold")
            ? 4
            : materialName.equals("contact_shadow")
              ? 6
              : filename.equals("character_rig.glb") ||
                  filename.equals("weapons_and_builds.glb")
                ? 3
                : 0;
      mesh.armor = materialName.equals("armor");
      JSONObject mat = materials
        .getJSONObject(p.getInt("material"))
        .getJSONObject("pbrMetallicRoughness");
      JSONArray color = mat.optJSONArray("baseColorFactor");
      for (int c = 0; c < 4; c++) mesh.color[c] = color != null
        ? (float) color.getDouble(c)
        : 1f;
      if (mat.has("baseColorTexture") && imageTextures.length > 0) {
        int texIdx = mat.getJSONObject("baseColorTexture").getInt("index");
        JSONArray texDefs = json.optJSONArray("textures");
        int srcIdx = texDefs != null
          ? texDefs.getJSONObject(texIdx).optInt("source", 0)
          : texIdx;
        mesh.texture = imageTextures[Math.min(srcIdx, imageTextures.length - 1)];
      } else {
        mesh.texture = 0;
      }
      m.meshes[i] = mesh;
    }
    for (int i = 0; i < nodes.length(); i++) {
      JSONObject n = nodes.getJSONObject(i);
      Node node = new Node();
      node.name = n.getString("name");
      node.mesh = n.optInt("mesh", -1);
      if (n.has("translation")) {
        JSONArray t = n.getJSONArray("translation");
        node.tx = (float) t.getDouble(0);
        node.ty = (float) t.getDouble(1);
        node.tz = (float) t.getDouble(2);
      }
      JSONArray ch = n.optJSONArray("children");
      node.children = new int[ch == null ? 0 : ch.length()];
      for (int k = 0; k < node.children.length; k++) node.children[k] =
        ch.getInt(k);
      m.nodes[i] = node;
      m.names.put(node.name, i);
    }
    return m;
  }

  private static Access access(
    JSONObject json,
    int index,
    int base
  ) throws JSONException {
    JSONObject a = json.getJSONArray("accessors").getJSONObject(index),
      v = json
        .getJSONArray("bufferViews")
        .getJSONObject(a.getInt("bufferView"));
    Access x = new Access();
    x.offset = base + v.optInt("byteOffset", 0) + a.optInt("byteOffset", 0);
    x.count = a.getInt("count");
    x.component = a.getInt("componentType");
    return x;
  }

  private static class Access {

    int offset, count, component;
  }

  private static class Mesh {

    boolean armor;
    int style;
    int vbo, ibo, indices, texture;
    final float[] color = new float[4];
  }

  private static class Node {

    String name;
    int mesh;
    float tx, ty, tz;
    int[] children;
  }

  private static class Model {

    final Mesh[] meshes;
    final Node[] nodes;
    final Map<String, Integer> names = new HashMap<>();
    int[] textures = new int[0];
    int animationCount;

    Model(int meshes, int nodes) {
      this.meshes = new Mesh[meshes];
      this.nodes = new Node[nodes];
    }

    int findNode(String name) {
      Integer i = names.get(name);
      check(i != null, "Missing model node " + name);
      return i;
    }

    void dispose() {
      int[] ids = new int[2];
      for (Mesh m : meshes) {
        ids[0] = m.vbo;
        ids[1] = m.ibo;
        glDeleteBuffers(2, ids, 0);
      }
      if (textures.length > 0) {
        glDeleteTextures(textures.length, textures, 0);
      }
    }
  }

  Map<String, Object> stats() {
    Map<String, Object> stats = new HashMap<>();
    stats.put("glesContextVersion", contextVersion);
    stats.put("hasState", hasState);
    stats.put("frames", frames);
    stats.put("triangles", triangles);
    stats.put("drawCalls", drawCalls);
    stats.put("drawnPoiStructures", drawnPoiStructures);
    stats.put("rigAnimations", rigAnimations);
    stats.put("width", width);
    stats.put("height", height);
    stats.put("renderScale", (double) renderScale);
    stats.put("quality", quality);
    stats.put("nonSkySamples", nonSkySamples);
    stats.put("cornerAlpha", cornerAlpha);
    stats.put("pixelChecksum", pixelChecksum);
    stats.put("lobby", lobby);
    stats.put("benchmark", benchmark);
    stats.put(
      "cpuSubmissionMeanMs",
      frames > 0 ? totalDrawNs / 1e6 / frames : 0
    );
    stats.put("avgFrameMs", (double) avgFrameMs);
    stats.put("p50FrameMs", (double) p50FrameMs);
    stats.put("p95FrameMs", (double) p95FrameMs);
    stats.put("p99FrameMs", (double) p99FrameMs);
    stats.put("avgSubmitMs", (double) avgSubmitMs);
    stats.put("p95SubmitMs", (double) p95SubmitMs);
    stats.put("p99SubmitMs", (double) p99SubmitMs);
    stats.put("lastDrawMs", (double) lastDrawMs);
    stats.put("totalDrawNs", totalDrawNs);
    stats.put("totalTriangles", totalTriangles);
    stats.put("totalDrawCalls", totalDrawCalls);
    return stats;
  }

  long totalFrames() {
    return frames;
  }

  long totalDrawNs() {
    return totalDrawNs;
  }

  long totalTriangles() {
    return totalTriangles;
  }

  long totalDrawCalls() {
    return totalDrawCalls;
  }

  int lastTriangles() {
    return triangles;
  }

  int lastDrawCalls() {
    return drawCalls;
  }

  float lastDrawMs() {
    return lastDrawMs;
  }

  void dispose() {
    if (display == EGL14.EGL_NO_DISPLAY) return;
    if (
      eglContext != EGL14.EGL_NO_CONTEXT && eglSurface != EGL14.EGL_NO_SURFACE
    ) {
      EGL14.eglMakeCurrent(display, eglSurface, eglSurface, eglContext);
      if (island != null) island.dispose();
      if (character != null) character.dispose();
      if (props != null) props.dispose();
      if (weapons != null) weapons.dispose();
      if (bench != null) bench.dispose();
      int[] texIds = { texGrass, texDirt, texStone };
      for (int t : texIds) {
        if (t != 0) {
          ids[0] = t;
          glDeleteTextures(1, ids, 0);
        }
      }
      if (program != 0) glDeleteProgram(program);
    }
    EGL14.eglMakeCurrent(
      display,
      EGL14.EGL_NO_SURFACE,
      EGL14.EGL_NO_SURFACE,
      EGL14.EGL_NO_CONTEXT
    );
    if (eglSurface != EGL14.EGL_NO_SURFACE) EGL14.eglDestroySurface(
      display,
      eglSurface
    );
    if (eglContext != EGL14.EGL_NO_CONTEXT) EGL14.eglDestroyContext(
      display,
      eglContext
    );
    releaseDisplay(display);
    EGL14.eglReleaseThread();
    if (surface != null) surface.release();
    display = EGL14.EGL_NO_DISPLAY;
  }

  private static float smooth(double a, double b, double x) {
    double t = Math.max(0, Math.min(1, (x - a) / (b - a)));
    return (float) (t * t * (3 - 2 * t));
  }

  private static final double[] REGION_CENTERS = {
    0, -55, 85, 35, 65, 100, -85, -65,
  };

  private static float elevation(double x, double z) {
    double r = Math.hypot(x, z),
      h =
        3.5 +
        3.2 * Math.sin(x * .045) * Math.cos(z * .049) +
        1.8 * Math.sin(x * .081 + z * .035);
    h += 5 * smooth(26, 44, x) * (1 - smooth(8, 32, z));
    double river = z + 7 + 7 * Math.sin(x * .045);
    h -= 3.5 * Math.exp((-river * river) / 55);
    h *= smooth(10, 22, r);
    double v = smooth(17, 24, Math.max(Math.abs(x + 27), Math.abs(z - 12)));
    h = h * v + 4 * (1 - v);
    for (int i = 0; i < REGION_CENTERS.length; i += 2) {
      double blend = smooth(
        29,
        39,
        Math.max(
          Math.abs(x - REGION_CENTERS[i]),
          Math.abs(z - REGION_CENTERS[i + 1])
        )
      );
      h = h * blend + 3 * (1 - blend);
    }
    double lake = Math.hypot((x - 32) / 15, (z + 24) / 20);
    double basin = 1 - (1 - smooth(.72, 1.5, lake)) * smooth(18, 24, x);
    h = -2.4 * (1 - basin) + h * basin;
    double bank = smooth(2, 10, Math.abs(z + 40)),
      reach = 1 - smooth(27, 38, Math.abs(x + 85));
    h = h * (1 - reach * (1 - bank)) - 1.5 * reach * (1 - bank);
    double winding = Math.abs(z + 7 + 7 * Math.sin(x * .045));
    double riverBlend =
      (1 - smooth(2, 9, winding)) * (1 - smooth(105, 135, Math.abs(x)));
    double carve =
      riverBlend *
      smooth(18, 30, r) *
      smooth(17, 25, Math.max(Math.abs(x + 27), Math.abs(z - 12))) *
      smooth(-60, -40, x);
    h = h * (1 - carve) - 1.6 * carve;
    double c = smooth(138, 174, r);
    return (float) (h * (1 - c) - 3.5 * c);
  }

  private static float terrainHeight(float x, float z) {
    float x0 = (float) Math.floor(x / 6) * 6,
      z0 = (float) Math.floor(z / 6) * 6,
      u = (x - x0) / 6,
      v = (z - z0) / 6;
    float a = elevation(x0, z0),
      b = elevation(x0 + 6, z0),
      c = elevation(x0, z0 + 6),
      d = elevation(x0 + 6, z0 + 6);
    return u + v <= 1
      ? a + (b - a) * u + (c - a) * v
      : d + (c - d) * (1 - u) + (b - d) * (1 - v);
  }
}
