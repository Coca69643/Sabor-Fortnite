# TIMBERFALL 1.4 — arquitetura Android

## Composição estrita do renderer

`RenderLayers` separa `ground` de `SceneEntity(anchor, faces)`.
`paintPasses(camera)` SEMPRE retorna o solo primeiro, seguido por entidades
ordenadas por profundidade do ponto de referência. `WorldRenderer` só consome
esse iterador; não existe uma lista global que misture terreno e atores.
Dentro de cada passe, near clipping + ordenação das faces continuam necessários
para desenhar a geometria 3D local. Pés, pernas e bases de construções nunca são
apagados por uma face de terreno desenhada posteriormente.

Céu/nuvens de fundo → solo triangulado e água → entidades far-to-near → rastros e
números → HUD. A torre passou a ser madeira sólida. Sem cristais, halos, feixes de
raridade, glow, sombras projetadas em camadas ou nuvens volumétricas custosas.
O volume vem de luz solar por normal de face (topos claros, laterais médias,
faces inferiores escuras), com névoa de horizonte natural.

## Um único piso matemático

A ilha usa células de 6 m com duas diagonais fixas por célula. `terrainHeight`
interpola os valores dos três vértices por coordenadas baricêntricas, escolhendo
o MESMO triângulo usado em `_makeTerrain`. Assim, colisão e rasterização não
usam duas aproximações diferentes de uma função curva. Pads de vila/ponte são
amostrados pela mesma superfície.

Posições de atores representam os pés; obstáculos representam o centro da base.
`floorAt` inclui lajes e rampas transitáveis. Rampas usam prisma triangular para
raios e plano inclinado para locomoção. Lajes finas não têm borda inflada pelo
raio do ator, evitando travar a passagem rampa→telhado. O mesh apoiado é corrigido
para que seu menor vértice fique na altura dos pés, mesmo com pose de agachamento.

A correção é de composição + superfície, NÃO um z-buffer. Objetos mutuamente
intersectantes ainda têm ordenação aproximada por objeto; não prometer oclusão
perfeita de paredes cruzadas/água. A separação intencional impede que o terreno
oculte partes de entidades, inclusive ao lado de uma elevação.

## Câmera e rig

A câmera de exploração usa deslocamento de ombro lateral 3 m, recuo 7,8 m e
altura acima da âncora. ADS usa aproximação moderada para continuar mostrando o
corpo. Tests verificam os vértices do personagem em 16:9 e landscape alongado,
fora do centro da mira e acima do inventário. Colisão/amortecimento/shake
compartilham o mesmo snapshot para render e tiro; cobertura próxima pode reduzir
o recuo e portanto alterar o enquadramento, em vez de atravessar a parede.

`Actor.yaw` orienta tronco, cabeça e arma para a mira. `Actor.legsYaw` é separado:
controller deriva o alvo da velocidade real de movimento, usa `wrapAngle` para o
caminho angular mais curto e interpolação exponencial independente do FPS.
Na imobilidade, pés acompanham gradualmente o tronco, sem snap instantâneo.
RigNode do quadril compensa `legsYaw-yaw` dentro da árvore do torso; ombros e arma
não herdam a rotação do quadril. O mesmo mecanismo é usado por bots.

PlayerFsm/BotFsm permanecem independentes de widgets. `ActorPose` mistura passada,
respiração, lean, recuo, recarga, blueprint e aterrissagem. RigNode faz rigid
skinning procedural por pivôs, sem bones/GLB importados ou skinning GPU.

## Interface solar

Theme light, papel/lona claros, madeira/ocre e tinta escura. Os controles touch
são círculos foscos, sem legendas visuais redundantes; `Semantics.label` preserva
acessibilidade. Quatro slots baixos, munição lateral e recurso somente ao
construir. O corredor do personagem e o retículo ficam livres.
Lobby mantém descrição da tempestade e PRONTO fora da rolagem. Pausa tem mapa
touch e sliders. Android mantém sensorLandscape, fullscreen e immersiveSticky;
retículo e indicador de dano fora de SafeArea compartilham o centro real do
renderer, inclusive com notch assimétrico.

## Sistemas preservados

Ticker limitado a 1/30 s, simulação pausada no background/foco, recompensa uma vez
por fim de partida. Rifle e escopeta têm munição independente; escopeta de oito
pellets, volumes separados cabeça/corpo, dano efetivo sem overkill e cadência por
raridade. Depósitos finitos por EXTR e consumo de 20 recursos por construção,
limite compartilhado de 48 peças. Bots buscam loot/baús, constroem defesa, usam
linha de visão e podem eliminar outros bots sem crédito ao jogador.

`shared_preferences` mantém as chaves da 1.3.0 e JSON validado, inclusive
`zerivolt.profile.v3` e ponte `zerivolt/platform` só como identificadores internos
de compatibilidade. Nome exibido TIMBERFALL não muda essas chaves nem o pacote
Android. XP/nível derivado/CR/itens/configurações continuam locais, sem anticheat.
Áudio PCM em isolate/SoundPool, volume mestre/mute e descarte nativo preservados.

## Assinatura, plataforma e CI

applicationId `com.sabor.royale`, versão 1.4.0+4. Release mantém
`signingConfigs.debug`. Mesmos bytes do keystore/certificado da 1.3.0; não
regenerar. Chave deliberadamente pública de desenvolvimento, inadequada para
loja/produção. CI compara certificado do APK anterior 1.3.0 quando disponível,
verifica fingerprint pinado, ID e versões. Dados permanecem no mesmo sandbox
Android durante atualização compatível; desinstalar não é necessário.

`ios/` preservado byte a byte, nenhum comando de build/compile/test iOS.
Workflow Ubuntu/JDK17/Flutter3.27.4: valida ícones/CRC/certificado, format,
flutter analyze, flutter test e comando exato flutter build apk --release.
Confirma `build/app/outputs/flutter-apk/app-release.apk` antes de publicar artefato,
checksum e relatórios. `tool/ci_run.sh` expõe falhas como anotações da Checks API.

Novas regressões: ordem absoluta do solo, plano físico idêntico ao triângulo
visual, menor vértice apoiado, pixels das panturrilhas em plano/encosta, corpo
inteiro no terço esquerdo, strafe e rotação de pés sem snap, HUD sem legendas/caixas.
Isso não equivale a teste físico em Android. Medir CPU/raster, 60 FPS, aquecimento,
multitoque, instalação por cima e persistência após encerrar/reabrir em aparelho.
