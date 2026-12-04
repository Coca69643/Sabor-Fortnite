# ZERIVOLT 0.2 — arquitetura Android

## Plataforma preservada

`main.dart`: landscapeLeft/landscapeRight e immersiveSticky antes de runApp.
Android: sensorLandscape, themes fullscreen e MainActivity reoculta barras ao
recuperar foco (WindowInsetsController em API 30+, flags imersivas nas anteriores).
Gestos do sistema podem revelar barras transitoriamente; sistemas/janelas que
ignoram orientação continuam sujeitos às restrições Android.

Nenhuma alteração em `ios/`; nenhum job, comando de build ou teste iOS nesta etapa.
O método nativo de áudio/perfil é Android-only; outra plataforma terá fallback
silencioso/em memória até receber sua implementação futura.

## Estado e FSM

`StateMachine<S>` é Dart puro: transição, enter/exit hooks, elapsed, contador e
guarda de estado terminal. PlayerFsm resolve prioridades de sinais da simulação:
morte → aéreo → recarga → construção → tiro → ADS → sprint → corrida → idle.
A FSM alimenta o rig; não é uma etiqueta de UI. BotFsm decide as ações realmente
executadas no controller, com histerese para cobertura/strafe, audição com prazo,
linha de visão, busca de obstáculos, parede defensiva limitada e cura finita.

As FSMs não conhecem widgets/renderização/áudio. `ActorPose` recebe estado,
velocidade e chão, e interpola parâmetros usando `1-exp(-rate*dt)`. `RigNode`
aplica transformações em torno de pivôs e propaga para os filhos; base de rotação
é pré-calculada por nó. Isto é rigid skinning procedural, não bones importados
nem um blend de malha GPU. Movimento angular pequeno usa lerp amortecido,
não slerp de quaternions.

## Simulação

Ticker pertence ao GameScreen e é descartado na saída. dt é limitado a 1/30 s;
abaixo de 30 FPS a simulação desacelera, evitando saltos grandes. Pausa/foco
limpam inputs e áudio; background não dá recompensa. Recompensa só uma vez por
fim de partida. Perfil persiste via JSON validado + SharedPreferences nativo.
Não é armazenamento criptografado/anticheat e não há economia online.

Hitscan usa o snapshot da câmera que o renderer também usa. O segundo raio sai
do cano para não atravessar cobertura junto à câmera. Dano crítico por altura;
a escopeta aplica falloff, sem múltiplos pellets neste slice. Rifle/escopeta têm
carregadores separados e reserva compartilhada. Parede/rampa têm colisão,
mas não são destrutíveis. Cura é instantânea e limitada por núcleos coletados.

Relevo exterior usa a mesma função em desenho, piso, radar e raycast; centro é
plano para legibilidade. Raio/terreno usa marcha de .5 m com bisseção no contato.
Rampas usam prisma triangular. Obstáculos/pedras têm volumes conservadores.
Ruínas têm entradas abertas e rampas; não há navmesh, bots podem enroscar em
arranjos patológicos de peças. Desvio local/salto não é navegação de produção.

## Renderização / desempenho

Canvas recebe faces 3D em perspectiva, near clipping e ordenação por profundidade.
Luz direcional usa normais de face na CPU; fog mistura cores por distância.
Sombras de contato são polígonos projetados no piso, não shadow maps. Sky/clouds
são um fundo atmosférico com parallax. A qualidade muda distância de culling,
sombras ambientais e poeira. Baixa não muda regras/colisão.

Malhas estáticas em cache, bases trigonométricas da câmera/rig em cache por
snapshot, RepaintBoundary para mundo, repaint Listenable em vez de setState
por frame; HUD tem ValueNotifier separado a 10 Hz. Controles têm dono de
ponteiro independente. Retículo e arco de dano ficam fora do SafeArea para
coincidir com o centro real do renderer em aparelhos com recorte assimétrico.

Partículas/números são overlays projetados sem depth test; podem aparecer sobre
uma borda de cobertura. Face sorting pode falhar em polígonos intersectantes.
O próximo salto de engine deve adicionar depth buffer/instancing caso as
medições mostrem orçamento CPU/raster acima de 16,67 ms. 60 FPS não foi aferido.

## Áudio nativo

AudioManager sintetiza WAV 16-bit/22.05 kHz num isolate uma vez. MethodChannel
transfere bytes ao Android; SoundPool carrega via cache temporário, remove arquivos
após load e limita mix a 8 streams. Tiros/passos não fazem IO/decodificação por
frame. onPause interrompe streams; dispose libera SoundPool. Falhas de canal
não impedem jogo. A implementação não inclui ducking/audio focus avançado ou
spatialization 3D; distância controla volume dos bots.

## CI e verificação

Workflow único Ubuntu/Android, Flutter 3.27.4 e JDK 17. Valida ícones, formata,
analisa, testa e executa `flutter build apk --release`. Só depois publica APK e
checksum. Assinatura de desenvolvimento. tool/ci_run.sh preserva exit code e
expõe diagnóstico via Checks API quando o CDN de logs é inacessível.
