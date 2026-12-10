# TIMBERFALL 2.1 — GPU, evidência e limites

## Mudança real e diagnóstico

O APK 2.0 passou no CI, mas **falhou no Android do usuário** durante a descida
inicial de 42 m: clarão branco, congelamento e encerramento. Sem `logcat`, não
é possível atribuir isso com certeza a OOM, triangulação, driver ou ANR.
A 2.1 remove o caminho de projeção/sort/`drawVertices` do jogo **e do lobby**.
Isso elimina aquela classe de carga/limitação, mas não comprova cura no aparelho.

`GpuScene` → MethodChannel → `TimberGpuPlugin` → EGL → OpenGL ES 2 → Flutter Texture.
`TimberRenderer.java` carrega os quatro GLBs binários; posições, normais, UVs e
índices Uint16 são enviados uma vez para VBO/IBO `GL_STATIC_DRAW`. O vertex shader
faz projeção/perspectiva; GPU faz clipping homogêneo (near .20 m/far 260 m),
z-buffer e UV perspective-correct. Backfaces via GLES; frustum/esferas e distância
por objeto no lado nativo. Nenhuma triangulação/reupload de geometria por frame.

### Escolha de backend (desvio explícito de biblioteca)

Mantido Flutter **3.27.4 / Dart 3.6.2**, igual ao CI/base Android existente.
O upstream atual de flutter_scene exige Dart 3.10; flutter_gl antigo limita
Dart <3; a combinação ANGLE atual avaliada exige Dart >=3.8.1 e restringe o
plugin ARM64. **Não adicionamos essas dependências incompatíveis nem uma flag
EnableFlutterGPU sem engine compatível.** Em vez de atualizar SDK/NDK e perder
ABIs durante a correção, usamos EGL/GLES Android diretamente, sem `.so` externo.
Portanto, é GPU nativa, mas **não** a biblioteca flutter_scene/flutter_gl/three_js
sugerida. Nenhum plugin/arquivo iOS foi modificado.

## Memória e limites reais

- GLBs originais produzidos em Python (`numpy`, `struct`, `trimesh`). Manifesto
  registra hashes/tamanhos/triângulos; validator independente verifica índices,
  geometria finita e cenas. Textura de terreno embutida no GLB, sem rede em runtime.
- 64 chunks e LOD 3/6/12 m. Região próxima segue a malha física de 3 m; teste
  verifica **24.576 vértices** contra `Terrain.height` em precisão Float32.
  Distante é aproximação; ainda pode haver pequenas fissuras entre LODs diferentes
  (os GLBs atuais não incluem skirts). Não altera física entre presets.
- Java: arrays de matrizes de rig, frustum e estado pré-alocados; VBOs persistentes;
  não cria FloatBuffers/ByteBuffers por triângulo/quadro. Parser/JSON e staging
  direct buffers alocam **no carregamento**, depois ficam elegíveis para GC.
- Dart: Float32List fixo de 16.384 valores (64 KiB), máximo nove atores, 384 props,
  96 loot, 64 partículas, 96 rastros. Índices Uint16 persistentes nos GLBs/GPU.
  Um pacote em voo, até 30 Hz; callback só libera próximo envio após consumo.
  Transporta **estado**, nunca triângulos nem coordenadas projetadas.
- Codec/MethodChannel copia até 64 KiB, aloca Map/Future e wrappers NIO por pacote.
  Vec3/câmera/simulação/Flutter/áudio ainda alocam. **Não é zero-allocation** e
  identidade do buffer não prova ausência de GC/stutter no app inteiro.
- Áudio lowLatency agora chama explicitamente o stop após o WAV: AudioPool não
  recebe onPlayerComplete de SoundPool. Antes, remover só o handle deixava
  AudioPlayers/updaters crescendo por disparo. Corrigido por inspeção de código;
  não é evidência de que essa fosse a causa do crash original no telefone.
- EGL dedicado por cena; display compartilhado com contagem de referências para
  não destruir contexto da partida ao fechar lobby. Máximo duas cenas transitórias.
  Dispose libera VBOs/IBOs/texturas/programa/EGL/Surface/SurfaceTexture/thread.
  Lifecycle pausa envio/render; erro de GPU produz mensagem em vez de fallback CPU.
- Jogo aguarda criação da GPU antes de simular a queda. Baixo limita envio/render
  visual a ~30 Hz; simulação continua fixa 60 Hz com catch-up máximo de cinco.

## Presets efetivos

| Preset efetivo | Backing texture máx. | Cadência alvo | Alcance props / solo em terra |
|---|---:|---:|---:|
| Alto | 1600×900 | ~60 Hz | 110 / 155 m |
| Médio | 1280×720 | ~60 Hz | 85 / 115 m |
| Baixo | 960×540 | ~30 Hz | 60 / 85 m |

Aspecto preservado, sem supersampling além do tamanho físico solicitado (DPR incluído). Frustum,
LOD de terreno/árvores e redução de detalhes de atores complementam framebuffer.
Redimensionamento no máximo uma vez por segundo. Descida mantém silhueta da ilha.
`QualityScaler` usa **Flutter FrameTiming**, não tempo GPU nativo: não é um
regulador completo de gargalo GLES. Preset salvo não é alterado pela penalidade.

Iluminação difusa matte no fragment shader, textura UV orgânica de biomas.
Sem sombras projetadas, skinning por pesos na GPU, rimlight físico ou PBR completo.
A rig é hierarquia de objetos: CPU atualiza matrizes de poucos nós; **GPU transforma
os vértices**, não é projeção manual Dart. Corrida/joelho/pernas independentes,
pulo/planador/recuo/respiração. Braços/arma compartilham o espaço do peito/grips;
reload ainda não tem animação completa de troca de carregador.

## Benchmark e testes sem confundir escopos

Removido `HOST-PROJECTION-BENCHMARK.json` de dois triângulos. Seu teste numérico
legado continua só como teste de buffer; não sustenta alegação de desempenho.

1. `benchmark_5000.glb`: **5.000 triângulos indexados reais / 15.000 vértices**.
2. `flutter test`: transforma os 15.000 vértices por 120 iterações no host, gera
   `HOST-5000-TRIANGLES.json`. **Não renderiza GPU, não mede FPS Android.**
3. Android: `flutter run --release --dart-define=GPU_BENCHMARK=true` renderiza
   exatamente esse GLB, um draw call/5.000 triângulos, na GPU GLES do aparelho.
   `adb logcat -s TIMBERFALL-GPU`: vendor/renderer/version, frames, tris, draws,
   resolução e `submitMs` (**CPU submission + swap**, não timer GPU).
4. CI Android emulator: `gpu_smoke.sh` executa GLES real via SwiftShader no
   emulador, atravessa duas descidas de 42 m, pausa/retorno/lobby/dispose/presets;
   execução separada renderiza os 5.000 triângulos. Upload de stdout, logcat,
   meminfo e screenshot. Readback de 25 pixels só em debug/benchmark para verificar
   saída não-vazia; release normal não faz readback. Aprovação só significa que esse cenário passou nesse
   emulador; **não reproduz SoC, driver, memória ou temperatura do telefone**.
5. Testes host verificam slots/sniper 3×, física/GLB, rig, pools/estado limitado,
   jump pad, fenda, colapso estrutural, persistência e regressões anteriores.

## Protocolo ainda obrigatório no telefone afetado

Instalar por cima (`adb install -r`, nunca limpar dados), conferir perfil e
configurações, repetir PRONTO/descida dez vezes. Capturar `adb logcat -v threadtime`
desde antes do lobby; em caso de crash, preservar `AndroidRuntime`, `ActivityManager`,
`libc`, `EGL`, `TIMBERFALL-GPU` e causa de morte do processo. Depois medir 10–15 min
por preset com Perfetto/DevTools e `dumpsys meminfo`: frame pacing p50/p95/p99,
RAM/PSS/GC/ANR, bateria/temperatura e throttling. Comparar antes/depois.

**Sem esses dados, não afirmar crash resolvido no aparelho, 60 FPS estáveis,
RAM constante global, zero GC ou ausência de aquecimento.** Nenhum comando iOS.
