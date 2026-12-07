# TIMBERFALL 2.1 — arquitetura Android

## Renderer nativo de verdade

`GameScreen`/`LobbyCharacter` contêm `GpuScene`, não `WorldRenderer`/CustomPaint 3D.
Flutter desenha UI/HUD/feedback 2D sobre uma `Texture` produzida por EGL/OpenGL ES.
`TimberGpuPlugin.java` registra `timberfall/gpu`, cria SurfaceTexture e HandlerThread;
`TimberRenderer.java` lê GLB 2.0 local, cria VBO/IBO/texturas e shaders GLSL, usa
projeção matricial, clipping/depth/backface na GPU e mantém arrays de pose/frustum.
Não há ordenação de triângulos/projeção Dart no caminho de jogo nem no lobby.

Protocolo de estado em `GpuScenePacket`: Float32List fixo 16.384 posições, cabeçalho
24; atores 16 floats, obstáculos 12, loot/partícula/rastro seis cada. Caps: 9 atores,
384 obstáculos (incluindo debris/preview), 96 loot, 64 partículas, 96 rastros. Header
2107 identifica formato. Native valida tamanho, contagens e valores finitos antes
de consumir. Um pacote em voo a 30 Hz, feedback de erro por MethodChannel. Não é
FFI allocation-free: cópias do codec são limitadas mas reais.

GLBs gerados por `tool/generate_models.py`, validados por NumPy/trimesh/struct,
manifestados por SHA-256. `island_world`: 64×3 LODs e atlas UV; `character_rig`:
hierarquia nomeada + clips Run/Jump/Glide; `environment_props`: árvores/rochas,
casas/torre/baú/pad/fenda; `weapons_and_builds`: ferramentas/armas/builds separados.
Runtime usa hierarquia e poses paramétricas equivalentes, não AnimationMixer.
Paredes/portas/rampas/casas são desenhadas a partir dos mesmos colliders que a
física usa, com instâncias dos modelos básicos; não duplica a casa-template visual.

Arma e mãos estão em coordenadas medidas do peito, compartilham recoil; joelhos e
coxas usam gait e yaw independente. Canopy visível só ao planar. Presets mudam
framebuffer, alcance, cadência e LOD. Falha GLES apresenta erro, nunca volta ao
renderer CPU silenciosamente. Lifecycle/dispose cuidam de ticker/callbacks,
VBO/IBO/textura/programa/EGL/Surface/thread; display EGL compartilhado é ref-counted.

`renderer.dart`, `frame_buffers.dart`, `buffered_actor.dart`, `terrain_chunks.dart`
e helpers Canvas antigos continuam apenas para regressão/ferramentas históricas.
Testes desses arquivos não são evidência da GPU atual. `previewMesh` é getter
legado sob demanda; o caminho nativo envia apenas transform da peça preview.

## Física e jogabilidade

`Terrain` mantém lattice canônico 65²/3 m; height é interpolação baricêntrica,
igual aos vértices GLB finos. Colinas/vale/platô/lagoa/costa. Props/bots/loot/builds
usam esse piso. LOD distante aproxima visual sem alterar colisões.

Controller em passos fixos 1/60, até cinco por update; excedente contado/descartado.
HFSM separa locomoção e ação; bots têm FSM própria. HUD notifica separado. GPU
precisa estar pronta antes do ticker iniciar simulação da queda. Simulação pode
rodar 60 Hz com rendering30 no preset Baixo; estado interpola a câmera na simulação,
mas não faz interpolação de snapshots no renderer nativo (limitação de suavidade).

Cinco slots: extrator finito madeira/pedra/metal; rifle automático/bloom; escopeta
seis pellets varridos com falloff/recarga por cartucho; sniper cinco tiros próprios,
90 dano base, cooldown1.35s e focalScale2.82 contra baseline.94 = **3× real**; kit
+40 vida/+25 shield/2.5s cancelável. Pools partículas/projéteis/rastros/debris fixos.

Builds grade4m/90°, terreno/rampas/pisos sustentam o Y. Destruir apoio executa busca
de suporte ancorada ao terreno/estáticos, propaga para cima; ciclos flutuantes não
se auto-sustentam. Sem suporte: remove colisão, anima queda em pool48 até impacto
ou1.5s, sem dar recursos. É modelo simplificado de suporte AABB, não solver físico.

Pads (-12,4)/(12,-6) relançam com velocidade24 e abrem canopy; gravidade reduz
subida antes de descer4.8m/s. Fenda no topo da torre manda de volta a42m, com
cooldown e reset de câmera. Loot/HUD/persistência/progressão/áudio mantidos.

## Android, validação e limites

com.sabor.royale /2.1.0/code7, mesma chave pública de desenvolvimento e signing debug.
Flutter3.27.4, sem alteração em ios/. Não usa flags de engine não suportadas nem
upgrades silenciosos. A implementação usa **EGL/GLES direto, não wrapper three_js**;
razões e limitações em [PERFORMANCE.md](PERFORMANCE.md).

CI executa modelos/hashes, format, analyze, testes, **flutter build apk --release**,
metadados/certificado e smoke Android em emulador. Esse teste nativo verifica os
caminhos de shader/GLB/lifecycle que testes Flutter host não conseguem executar.
Ainda não substitui logs/reteste do telefone afetado nem prova FPS/GC/termal.
