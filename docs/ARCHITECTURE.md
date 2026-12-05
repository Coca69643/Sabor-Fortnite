# ZERIVOLT 1.3 — arquitetura Android

## Plataforma e assinatura

`main.dart`: landscapeLeft/landscapeRight + immersiveSticky. Android usa
sensorLandscape/fullscreen e MainActivity reoculta barras ao recuperar foco.
Gestos do sistema ainda podem revelar barras temporariamente.
`ios/` não foi alterado; nenhum job/comando iOS é executado.

applicationId `com.sabor.royale`, versionCode 3 / versionName 1.3.0. Release usa
signingConfigs.debug, com identidade **pública de desenvolvimento** fixa em
`android/dev-signing/`. Não usar em loja/produção. O CI valida fingerprint tanto
do JKS como do APK final com keytool/apksigner, além de metadados aapt. Compara o
certificado do artefato v2 quando disponível. Não recupera a chave privada do
antigo runner; diferença de assinatura impede atualização do v2 sem essa chave.

## Estado, simulação e FSM

`StateMachine<S>` é Dart puro: transição, hooks, elapsed e guarda terminal.
PlayerFsm resolve morte → aéreo → recarga → construção → tiro → ADS → sprint →
corrida → idle. BotFsm decide patrulha/investigação/combate/strafe/cobertura/fuga/
cura/morte, com histerese. As ações concretas ficam no controller.

Ticker do GameScreen é descartado na saída; dt limitado a 1/30 s. Abaixo de
30 FPS a simulação desacelera, evitando saltos grandes. Pausa/background/foco
limpam inputs. Recompensa retorna MatchReward (XP anterior/ganho e CR), uma vez
por término. Colocação é derivada de sobreviventes no encerramento; dano soma
somente vida+escudo efetivamente retirados. HUD não avança depois do término.

Bot em patrulha escolhe loot não coletado próximo, abre baús por proximidade,
melhora raridade/escudo/reserva de cura. Sofrer dano gera parede defensiva se
houver espaço/orçamento global. Bots sem linha para o jogador podem atacar
outros bots visíveis; morte usa o mesmo pipeline/feed, sem crédito ao jogador.
A navegação continua local (desvio/salto), não há navmesh/A*.

## Armas, depósitos e peças

Snapshot de câmera compartilhado por aiming/render. Primeiro raio define o alvo;
os raios do cano impedem atravessar cobertura colada à câmera. Rifle 1 raio;
escopeta 8 pellets distribuídos num cone, com queda de dano. Cada pellet disputa
obstáculo/cabeça/corpo mais próximo; dano agregado por vítima por cartucho.
WeaponStats centraliza dano/cadência por raridade; carregadores separados.
HeadshotMarker só é dourado quando ao menos um impacto confirmado é na cabeça.

Extrator usa raycast frontal curto contra superfície mais próxima, um tipo de
recurso por impacto. Map de contagem por depósito limita rendimento e remove
prop após 6 golpes (árvore) / 8 demais. Animação de golpe usa recoil no braço e
mesh da ferramenta. Recursos madeira/pedra/Volt-Metal pagam 20/peça.
Parede/rampa/piso usam a mesma geometria de colisão/preview. Validação rejeita
sobreposição vertical/horizontal, bot próximo, borda da ilha, falta de material
e limite compartilhado 48. Rampas usam prisma triangular e piso inclinado;
plataformas usam topo caminhável. Sem física contínua ou snapping de grade.

## Ilha e renderização

IslandPois contém receitas determinísticas de POIs, sem depender de widgets/FSM.
Vila Solar: paredes, rampas até lajes. Bosque: árvores/rochas musgosas. Torre:
pilares e cristais duplos flutuantes, loot Épico/Lendário. Lagoa: bacia rasa,
superfície translúcida e ponte com rampas. Bases de colisão e visual compartilham
terrainHeight; pads planos permitem acesso contínuo aos telhados/pontes.

Canvas recebe faces em perspectiva, clipping near e ordenação por profundidade.
Luz direcional por normal na CPU; fog por distância. Sombras projetadas no
terreno usam camadas transparentes de borda gradativa, não shadow maps. Nuvens
low-poly world-space derivam posição do tempo; relâmpagos limitados ao anel de
tempestade. Água usa faces translúcidas, sem refração/natação.

ActorPose interpola via 1-exp(-rate*dt); RigNode transforma pivôs/filhos. Rigid
skinning procedural, não bones/GLB importados. Cache de meshes estáticas é
limpo quando obstáculos são removidos. Culling por qualidade/distância; qualidade
baixa desliga sombras ambientais/nuvens volumétricas/poeira, não muda regras.
HUD ValueNotifier separado a 10 Hz, RepaintBoundary/Listenable para mundo,
partículas <=160, números <=20, feed <=4 eventos com duração 6 s.

O renderer não tem z-buffer: faces intersectantes e overlays de partículas podem
ocluir incorretamente. Cache/limites não equivalem a medição de performance.
60 FPS precisa ser validado em hardware; adotar depth buffer/instancing se os
perfis excederem 16,67 ms.

## Interface mobile

Lobby é escalado em landscape; scroll só na seleção, descrição da tempestade e
PRONTO fixados fora dele. Pausa tem duas colunas para controles de volume/
sensibilidade e ações. Sem instrução de teclado na UI. Touch possui dono de
ponteiro por controle. Retículo/feedback fora de SafeArea coincidem com o centro
do renderer mesmo com notch assimétrico. Câmera de exploração afasta/elevada
para manter pés acima do inventário; colisão pode aproximar em cobertura.

## Persistência e áudio

PlayerProfile usa shared_preferences e JSON versionado (`zerivolt.profile.v3`).
Campos validados/clampados; nível é derivado de XP; posse e itens equipados,
CR e settings persistem. Ausência da chave v3 consulta MethodChannel nativo v2
uma vez e copia os dados. A ponte legada permanece só para migração. Não é
armazenamento seguro/anticheat e não há economia online. Desinstalar pode apagar
os dados; migração não contorna incompatibilidade de assinaturas Android.

AudioManager gera WAV 16-bit/22.05 kHz em isolate. MethodChannel transfere ao
SoundPool Android (8 vozes); cache temporário removido após load. Volume mestre
multiplica cada som, respeitando mute. Pausa interrompe streams, dispose libera
recursos; sem ducking/foco avançado ou espacialização 3D.

## CI e testes

Workflow Android-only Ubuntu/JDK17/Flutter3.27.4: ícones, certificado, dependências,
format, flutter analyze, flutter test e comando exato flutter build apk --release.
Só publica após confirmar APK/metadados/assinatura. tool/ci_run.sh mantém exit code
e expõe diagnósticos via Checks API. Testes cobrem FSM, matemática, UI, migração/
persistência, depósitos finitos, três materiais/piso, cone/cadência, câmera,
headshot, POIs/percursos e bots/kill feed. Testes de widget/unidade não substituem
instalação e avaliação visual/desempenho em Android real.
