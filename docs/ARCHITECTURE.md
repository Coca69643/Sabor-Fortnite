# TIMBERFALL 2.0 — arquitetura Android

## Dados e renderer

Recipes de geometria (`Meshes`, POIs) alocam durante setup/eventos de mundo.
`MeshBuffer.compile` triangula, congela UVs, calcula normais e iluminação/AO,
remove degenerados e grava SoA tipado. Dados estáticos não são recalculados em
paint. Novas construções são compiladas no listener de eventos do controller.

`WorldRenderer` possui arenas `FrameBuffers`, `UploadPage`, jobs fixos, chunks,
modelos anatômicos e dígitos de dano. Em paint, percorre índices sem criar listas
de faces, Offsets por vértice ou comparadores/lambdas de sort. Frustum/esfera e
distância escolhem os objetos/LOD antes de gerar pose/projetar; normais descartam
backfaces antes do near clipping. Clipping interpola UVs em scratch persistente.
Sort usa índices Uint16List e profundidade Float32List, não objetos triângulo.

Todo terreno primeiro, água depois, entidades completas ordenadas por referência,
feedback/HUD por último. A ordenação local de faces não mistura solo e atores.
`RenderLayers` segue como contrato de referência/teste; o hot path implementa
passes explicitamente em jobs persistentes. Rasterização usa `Vertices.raw` com
páginas de 32/256 triângulos e drawVertices; slots excedentes degenerados.

Flutter exige um Vertices imutável por envio. Portanto não há zero-allocation
global, z-buffer, perspective-correct UV ou GPU skinning. Contadores e limitações
completas: [PERFORMANCE.md](PERFORMANCE.md). Não inferir FPS mobile do CI.

## Terreno e física

`Terrain` pré-amostra heightmap em Float64List 65×65 (3 m, extensão ±96 m).
`height(x,z)` usa interpolação baricêntrica nos mesmos dois triângulos por célula.
Superfície contínua, colinas/vale/platô/lagoa e costa descendente para oceano.
`GameWorld.terrainHeight` delega exclusivamente a esse sampler. Props/baús/bots
são posicionados no sampler; movimento/gravity/floorAt e preview usam-no também.

`TerrainChunks`: 64 chunks de 24 m com LOD 3/6/12 m pré-compilado. Vizinhos têm
vértices de borda idênticos no mesmo LOD; skirts fecham a transição entre LODs.
Nas proximidades, todos presets usam a malha canônica; LOD distante aproxima o
visual sem alterar física. Vertex lighting, sky-wrap e AO estáticos; biomas
misturados em atlas UV original de mundo, sem custo de splat dinâmico por pixel.

Rampas usam plano inclinado na locomoção e cinco semiespaços no raycast. Ray-box
usa scalars por eixo, sem listas/vetores por interseção. Amostragem de terreno
nos raios usa coordenadas escalares, não instancia um Vec3 para cada amostra.
Construção em grade 4 m/90°, custo 20/peça, 48 peças, HP por material, extração
finita e prevenção de duplicação por desmontar construções próprias.

## Atores e FSM

`BufferedActor` compila primitivas arredondadas para cabeça/capacete/visor,
colete/mochila, braços/antebraços/palmas, coxas/joelhos/canelas/botas e modelos
separados das armas. O suporte esquerdo alcança o fore-end, direita possui arma.
18 pivôs parentais, matrizes Float64List e MeshBuffer persistentes por LOD.
Atualização numérica, alinhamento das solas ao piso físico; sem reconstruir
RigNode/Meshes.actor/listas por frame. Os recipes antigos continuam disponíveis
para testes e ferramentas; jogo e lobby usam o renderer novo.

`PlayerFsm` separa locomotion (grounded/locomotion/sprinting/airborne/gliding/death)
e ação (none/ADS/combat/build/reload), com estado legado para blends de animação.
Eliminação é terminal. Bots usam FSM de patrulha/loot/baú/investigação/combate/
strafe/cobertura/fuga/cura/evacuação da tempestade; sinais escalares no hot path.
FSM não importa widgets nem precisa de setState para cada transição.

Controller acumula delta externo e roda passos de 1/60 s, máximo cinco por frame.
Descarta atraso excedente para evitar espiral após travamentos/retomada. Testes
verificam mesma simulação com entradas 30/60/120 Hz. Isso não é lockstep de rede.
Notifica render uma vez por update externo; HUD tem ValueNotifier independente.

Rifle hitscan/bloom, seis pellets varridos, recarga por cartucho, kit temporizado,
drop com planador, hitmarker/dano/feed e pós-partida continuam. Pools de VFX,
projéteis e rastros são fixos, slots reciclados, saturação descarta efeitos.
Persistência shared_preferences mantém identificadores internos da 1.5/1.4.

## Qualidade, lifecycle, assets

`QualityScaler` recebe FrameTiming do SchedulerBinding; média móvel/histerese
ajustam a penalidade transitória do preset, alcance/LOD e complexidade. Não muda
o preset salvo nem framebuffer nativo. Callbacks/ticker/renderer liberados em
dispose; pausa limpa input e reseta acumulador. sensorLandscape/immersiveSticky.

`RenderResources` carrega oito imagens, três FragmentPrograms e ImageShaders uma
vez por tela, reutiliza nas partidas. Uniforms escalares atualizados sem criar
listas por frame. Water/sky/storm têm fallback quando driver falha. Sem IO em
paint. AudioManager usa WAVs locais/pools audioplayers, volume/mute/pausa segura.

Geradores determinísticos Python/Pillow + stdlib, SHA-256 e CRC/WAV checks, sem
modelos GLB/OBJ nem rede em runtime. Atlas de biomas é gerado offline; não
confundir essa técnica com splatting dinâmico por shader.

## Android e validação

com.sabor.royale, 2.0.0+6, signingConfigs.debug com mesmo keystore público de
desenvolvimento; inseguro para produção. `ios/` preservado sem comandos iOS.
CI Ubuntu/Flutter3.27.4/Dart3.6.2/JDK17: valida assets/certificado/format/analyze/
testes e comando exato flutter build apk --release. Package confere caminho
build/app/outputs/flutter-apk/app-release.apk, ID/versões/certificado e compara
com APK 1.5 quando disponível. PR continua aberto, sem merge automático.

Regressões de buffers/culling/pools/HFSM/tempo fixo/qualidade/chunks/solas somadas
às anteriores de gameplay/câmera/panturrilhas/UI/shared_preferences. Microbenchmark
de projeção no host não mede FPS, raster, pausas GC ou aquecimento em Android.
