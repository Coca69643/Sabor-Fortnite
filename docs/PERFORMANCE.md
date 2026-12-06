# TIMBERFALL 2.0 — contrato de desempenho e limites

## O que mudou de fato

- `FrameBuffers`: Float32List de posições/UV/depth, Uint32List de cores,
  Uint16List de índices e Uint8List de materiais. Arena fixa de 16.384 triângulos,
  scratch de clipping Float64List de quatro vértices. Overflow incrementa contador
  e descarta o excedente; não cresce memória nem lança resize durante combate.
- `UploadPage`: staging persistente, páginas de 256 triângulos e views pequenas
  de 32 pré-criadas. Int32List para cores exigidas por `Vertices.raw`, Uint32List
  compartilha os mesmos bytes. Índices Uint16List e Paint reutilizados. Padding
  degenerado evita criar sublist views por frame. Somente materiais consecutivos
  são agrupados, sem quebrar a ordem de transparência.
- `BufferedActor`: primitivas anatômicas e armas compiladas no início da partida.
  Skeleton de 18 pivôs, matrizes Float64List, posições/normais/UVs reescritas em
  MeshBuffer fixo. Não executa `Meshes.actor`/RigNode/listas de faces por frame.
  Duas geometrias (próxima/distante) por ator. Lobby usa o mesmo núcleo.
- Efeitos: pools fixos de 64 partículas, 20 números, 48 projéteis e 96 rastros.
  Posições/velocidades mutáveis pré-criadas. Reciclagem por troca de slots; ao
  saturar, descarta, não faz fallback para `new`. Números usam 30 dígitos
  TextPainter pré-layoutados, não constroem parágrafo a cada paint.
- `CullPipeline`: esfera conservadora nos planos do frustum/near, distância e
  LOD antes de animar/projetar objetos; normais contra câmera antes da projeção
  e sort de triângulos. Esferas que cruzam o near plane NÃO são cortadas cedo.
  Triângulos degenerados são removidos ao compilar malhas.
- 64 chunks de 24 m, LODs de 3/6/12 m, skirts para fechar junções. Região próxima
  usa a malha canônica em todos os presets. Distância/LOD/complexidade de atores
  e vegetação diminuem em Baixo. Não há antigas montanhas-cône de horizonte.
- `QualityScaler`: usa build/raster `FrameTiming`, média móvel, janelas de 2 s,
  duas janelas ruins para reduzir e seis boas para recuperar. Preset salvo
  permanece intacto; penalidade transitória não modifica shared_preferences.
- Física usa tabela pré-amostrada de alturas, com interpolação baricêntrica.
  Ray-box/ray-ramp deixam de criar listas de eixos/planos ou vetores por teste.
- Simulação a 60 Hz determinística, no máximo cinco passos de catch-up. Tempo
  excedente descartado e contado, em vez de espiral de processamento após pausa.
  Notificação de render uma vez por atualização externa; HUD continua separada.
  Sinais FSM passados como escalares no hot path, sem criar pacotes de sinais.

## NÃO afirmar zero alocações / GC impossível

A exigência literal de **100% de zero allocation em todo update/paint e GC nunca
causar stutter não foi atingida**. `Canvas.drawVertices` não expõe um vertex buffer
GPU mutável: `Vertices.raw` cria um objeto Dart/native imutável por submissão.
O projeto continua em Flutter Canvas, não migrou para plugin renderer nativo.

O núcleo numérico mantém a identidade/capacidade dos buffers e não cria vetores,
Offsets, faces ou listas por triângulo. Entretanto, ainda existem alocações na
simulação legada (Vec3/câmera, eventos de loot/build/kill feed), Futures do áudio,
internos de ChangeNotifier/Flutter e submissões `Vertices`. Compilação de novas
construções ocorre em evento de simulação, fora de paint, não é zero-allocation.
Assets, shaders, layout e imagens também alocam durante inicialização.

Não houve medição de allocation tracing/GC em aparelho. Testar identidade dos
buffers NÃO prova que o isolate inteiro não aloca. Não chamar esta implementação
de “Perfect Garbage”, “Perfect Culling” ou garantia universal de 60 FPS.

O autoscaler é de **qualidade geométrica/distância/LOD**. Não há redução física da
resolução do framebuffer. Fazer isso com readback `toImage` por frame seria um
regresso no objetivo de mobile/GC; exige uma API de render target persistente.

## Terreno, texturas e iluminação

A altura canônica é contínua e piecewise linear em lattice de 3 m. Colinas, vale,
platô da vila, lagoa e costa descendo ao oceano. Atores/props/loot/build usam o
mesmo sampler. Nas proximidades, mesh e física coincidem (precisão Float32).
LOD distante é uma aproximação; não alterar colisão quando preset muda. Skirts
ocultam pequenas diferenças nas bordas; não prometemos identidade geométrica
entre LOD 12 m distante e triângulos físicos de 3 m.

Atlas de biomas 1024² original: grama/terra/pedra/areia são misturadas em UV de
mundo durante geração offline, com ruído orgânico e transições contínuas. Evita
múltiplas amostras de textura + branch por pixel em celulares de entrada. Não é
splatting dinâmico por GPU. Luz solar/sky-wrap e AO da base pré-calculados nos
vértices estáticos. Não há rim light fisicamente view-dependent nem sombras
projetadas, pois não foram adicionados passes caros sob uma alegação de custo zero.

## Diagnóstico que existe

`WorldRenderer`: `culling.tested/frustumRejected/distanceRejected/backfaces/projected`,
`visibleChunks`, `lodTriangles`, `upload.drawCalls`, `buffers.overflow` e anel de
240 amostras `cpuMicros`. Esses tempos medem preparação/submissão CPU de paint,
NÃO tempo final de raster GPU. `QualityScaler.averageMs` vem do Flutter FrameTiming.
Pools expõem `capacity`, `length` e `dropped`; controller expõe `simulationSteps`
e `droppedSteps`. Contadores não criam strings a cada frame.

CI testa culling/near clipping/UV/overflow, identidade de buffers por 600 frames,
pools, continuidade de chunks/LOD, timestep em 30/60/120 Hz, HFSM, soles e
histerese. Um microbenchmark do núcleo projeção/sort roda no host Ubuntu e gera
`HOST-PROJECTION-BENCHMARK.json` no artefato. NÃO é benchmark Android/FPS global.
Regressões anteriores de combate/HUD/persistência e panturrilhas continuam.

## Protocolo necessário em Android real (pendente)

1. Dispositivo de entrada, intermediário e topo; registrar SoC, RAM, Android,
   resolução/refresh, bateria e temperatura inicial. Usar build profile/AOT,
   nunca inferir performance release a partir de debug no emulador.
2. Rodar 10 minutos por preset: lobby, descida com ilha à vista, vila/floresta,
   sete bots combatendo, seis pellets, partículas, build/destruição e tempestade.
3. Capturar DevTools Performance + Memory/Allocation Trace e Perfetto. Registrar
   build/raster p50/p95/p99, missed frames, tamanho e pausas de GC, memória estável,
   temperatura e throttling; medir novamente após 15 minutos.
4. Para 60 Hz, orçamento total de frame é 16,67 ms; perseguir p95 build/raster
   abaixo de 13 ms para margem. Sem números coletados, não divulgar “60 FPS fixos”.
5. Validar autoqualidade sob sobrecarga e recuperação sem oscillação; background,
   retorno, multitoque, notch, atualização por cima e preferências após force-stop.
6. Se alocações residuais não atenderem ao orçamento, próximo passo é migrar
   simulação para componentes SoA e avaliar renderer nativo com buffers GPU
   persistentes, não mascarar GC via coleta forçada durante combate.

Nenhum teste/compile/build iOS faz parte deste protocolo. `ios/` preservado.
