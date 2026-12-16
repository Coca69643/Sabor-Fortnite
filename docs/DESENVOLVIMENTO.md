# TIMBERFALL — Android 2.2.0+8

Novidades2.2: [lobby integrado, iluminação tropical, arquitetura e HUD touch](docs/V2.2-ANDROID.md).

Terceira pessoa, planador, combate/loot/construção e ilha diurna.
**Renderer 3D nativo EGL/OpenGL ES**, sobreposto por HUD Flutter. Jogo e lobby
não executam mais projeção/sort de triângulos Dart nem `Canvas.drawVertices` 3D.

> **100% Android.** `ios/` preservado. Nenhum build/compile/test iOS.
> A 2.0 passou no CI mas apresentou clarão/congelamento/crash na descida no telefone
> do usuário. Após a2.1, o usuário confirmou ilha visível e descida sem crash
> no telefone. A2.2 melhora apresentação/toque; isso não vira garantia universal
> de drivers,60FPS ou estabilidade térmica.

## O que mudou

- GLBs binários originais: `island_world`, `character_rig`, `environment_props`,
  `weapons_and_builds`. Python + NumPy + struct + trimesh, hashes/verificação.
- Malhas/UVs/normais/índices Uint16 persistem em VBO/IBO. Vertex shader projeta,
  GPU faz near clipping, z-buffer e interpolação perspective-correct. Framebuffer
  limitado por preset, culling/frustum/LOD/distância. Sem rede em runtime.
- Terreno 64 chunks/3LOD, relevo contínuo, vale/rio-lagoa/praias, atlas UV orgânico.
  Teste compara 24.576 vértices finos com o sampler da física.
- Rig arredondada, capacete/viseira/mochila, dois braços e arma no mesmo espaço de
  grips, pernas independentes, pulo/corrida/planador/recuo/respiração. Mesmo GLB no lobby.
- **Cinco slots**: extrator madeira/pedra/metal com shake/partículas; rifle automático;
  escopeta seis pellets/falloff/recarga de cartucho; sniper90 de dano/5tiros/cooldown1.35s
  e **ADS com projeção 3× real**; kit+40vida/+25proteção/2.5s cancelável.
- Pads relançam/abrem canopy; fenda no topo da torre teleporta ao céu. Grade4m
  acompanha o terreno; destruir apoio faz peças sem sustentação caírem, sem loot grátis.
- Pools limitados; pacote de estado Float32List64KiB, um em voo até60Hz (Baixo30). Geometria
  não atravessa MethodChannel por frame. Codec/simulação ainda alocam — não é zeroGC.
- Baixo/Médio/Alto alteram backing texture (até960×540/1280×720/1600×900), alcance,
  LOD e cadência (Baixo~30Hz). Autoqualidade por Flutter FrameTiming com histerese;
  não mede diretamente o tempo de execução GPU.
- Lifecycle com pausa, descarte e EGL compartilhado ref-counted; erro explícito de
  inicialização/render, sem fallback CPU. Perfil/configurações/persistência mantidos.

### Backend e limites honestos

Mantido **Flutter3.27.4/Dart3.6.2**, JDK17. As versões upstream atuais avaliadas de
flutter_scene/flutter_gl/ANGLE não encaixam todas nesse baseline/ABIs. O backend
adotado é **Android EGL/GLES direto**, não flutter_scene/three_js; não foi adicionada
uma flag FlutterGPU sem suporte. Veja [decisão técnica](docs/PERFORMANCE.md).

Não há garantia de60FPS/zeroGC/RAM constante/sem aquecimento. Sem sombras projetadas,
skinning por pesos/PBR completo; rig usa transformações hierárquicas, com vértices
na GPU. LOD distante aproxima a física e pode mostrar pequenas fissuras de borda.
Não há multiplayer/navmesh global. Regressões Canvas antigas são só testes/ferramentas.
A chave pública é **desenvolvimento**, insegura para loja. Nome de trabalho.

## Android: validar e gerar APK

```sh
python3 -m pip install -r tool/model-requirements.txt
python3 tool/generate_models.py --check
ls -lh assets/models/*.glb
python3 tool/generate_icons.py --check
python3 tool/generate_game_assets.py --check
flutter pub get
dart format --output=none --set-exit-if-changed lib test integration_test
flutter analyze
flutter test
flutter build apk --release
```

Saída: **build/app/outputs/flutter-apk/app-release.apk**.
Actions publica `timberfall-v2.2.0-android`: APK, checksum, assinatura, metadados,
saídas analyze/build/GLBs e benchmark host. `android-gles-smoke-evidence` contém
teste nativo no emulador, stdout/logcat/meminfo/screenshot. Lockfile como artefato.
SDK Android/Flutter não está instalado no sandbox; comandos Flutter executam em CI.

**com.sabor.royale / versionName2.2.0 / versionCode8**, mesma chave fixa
CN=ZERIVOLT Public Development, `signingConfig signingConfigs.debug` no release.
Sem mudança de chaves do perfil. Instalar por cima com `adb install -r` (não limpar
dados/desinstalar). CI verifica assinatura/ID/versão; upgrade físico ainda precisa
ser testado. [Assinatura](android/dev-signing/README.md).

## Evidência de GPU / benchmark real

```sh
# Em Android conectado ou emulador (CI usa SwiftShader):
flutter test integration_test/gpu_smoke_test.dart -d <android-id>
flutter test integration_test/gpu_benchmark_test.dart -d <android-id> --dart-define=GPU_BENCHMARK=true
# Benchmark manual release: uma malha /5.000 triângulos GPU
flutter run --release --dart-define=GPU_BENCHMARK=true
adb logcat -s TIMBERFALL-GPU
```

`benchmark_5000.glb` tem **5.000 triângulos indexados reais/15.000 vértices**.
Teste host transforma essa geometria e produz `HOST-5000-TRIANGLES.json`; não é
medição GPU/FPS. Teste Android separado verifica um drawcall/5.000triângulos via
GLES. `submitMs` é tempo CPU de submissão/swap, **não timer GPU**. Emulador não
comprova desempenho/cura de crash no telefone. Protocolo de Perfetto/GC/temperatura
e coleta do crash em [PERFORMANCE.md](docs/PERFORMANCE.md).

Modelos determinísticos podem ser regerados com `python3 tool/generate_models.py`.
Texturas/ícones/áudio originais usam os scripts Python/Pillow em `tool/`.
Arquitetura, caps, suporte simplificado e limitações: [ARCHITECTURE.md](docs/ARCHITECTURE.md).
