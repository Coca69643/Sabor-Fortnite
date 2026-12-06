# TIMBERFALL 1.5 — arquitetura Android

## Rasterização texturizada e GLSL

`Face3` carrega material e UVs explícitos ou mapeamento planar em object space.
`RigNode.bake` congela UVs antes de transformar cada osso, evitando texturas que
escorregam quando o personagem se move. Cabeça tem UVs esféricos. O renderer
recorta geometria e interpola UVs nas interseções com o near plane; triangula
polígonos em leques e envia posições/UVs/cores a **Canvas.drawVertices**.
ImageShader repetido modula PNGs reais com iluminação/névoa por face.

`RenderResources.load` decodifica sete PNGs e carrega três FragmentPrograms uma
vez por GameScreen, reutilizados entre partidas. `paint` não faz IO nem cria
shaders. Uniforms se atualizam pelo snapshot da câmera e tempo da simulação.
- sky.frag: gradiente atmosférico, luz solar e noise procedural de nuvens;
- water.frag: raio de tela intersecta plano da lagoa, ondas/normal/especular;
- storm.frag: raio intersecta cilindro da zona, faixas/células energéticas.
Efeitos produzem cores premultiplicadas; máscara geométrica continua seguindo
o mundo. Ausência de suporte usa vertices coloridos, sem derrubar a partida.

`RenderLayers` separa ground de `SceneEntity(anchor, faces)`. `paintPasses` retorna
SEMPRE todo solo/trilhas/água primeiro, depois entidades ordenadas por distância.
Faces se ordenam dentro de cada objeto. Somente materiais **consecutivos** são
agrupados em um drawVertices, sem reordenar transparências por textura. Malhas
estáticas ficam em cache; cache de obstáculos destruídos é limpo. Tremor modifica
cópias visuais, não a colisão. Partículas limitadas a 64, 20 números flutuantes,
48 construções; projéteis expiram em 36 m, máximo de seis por disparo.

Projeção/clipping/rig/sort ainda são CPU. Canvas rasteriza e GLSL executa na GPU.
**Não há z-buffer, UV perspective-correct, skinning GPU ou oclusão perfeita.**
UVs são afins por triângulo; perspectiva próxima pode distorcer. Terreno nunca
apaga pernas nem bases, mas interseções de entidades têm ordenação aproximada.

## Superfície física e construção

Terreno de células de 6 m, duas diagonais por célula. `terrainHeight` interpola
baricentricamente os MESMOS vértices de `_makeTerrain`, não outra aproximação de
função curva. Posições dos atores representam pés; obstáculos representam base.
`floorAt` inclui lajes/rampas. Prisma triangular para raycast da rampa e plano
inclinado para movimento: subir altera Y sem teleporte. Lajes não têm borda
inflada que trave rampa→telhado. Mesh apoiado é alinhado ao menor vértice da pose.

Preview de construção usa grade de 4 m e orientação em quadrantes de 90°.
Validação verifica ocupação, bordas, bots, materiais e limite compartilhado.
Parede/rampa/piso custam 20 recursos. HP é uma tabela por identidade de obstáculo,
compartilhada por balas/extrator, com resistência maior de pedra/metal. Remoção
atualiza colisão, raycast e render; não são apenas decalques. Depósitos têm
quantidade finita proporcional a HP restante; peças reconstruídas custam recurso.

## Movimento, animação e combate

Match normal começa 42 m acima do spawn, glider com deslocamento de 10,5 m/s e
descida de 4,8 m/s. Pousa no piso real sem dano de queda. Armas/construção/kit
bloqueados no ar. Testes terrestres optam explicitamente por aerialDrop:false.
Câmera de ombro enquadra corpo no terço inferior esquerdo, com ADS moderado;
colisão/smoothing/recuo compartilham snapshot entre tiro e desenho.

Yaw do torso/cabeça/arma segue mira. `legsYaw` segue velocidade horizontal real
com wrapAngle/interpolação exponencial, compensado no RigNode de quadril.
Hierarquia: peito/abdome/pouches/mochila, capacete/viseira, ombro→braço→cotovelo→
antebraço→palma/dedos/arma, quadril→coxa→joelho→canela→bota. `ActorPose` mistura
passada, respiração, lean, recoil, reload, blueprint e pouso. Extrator/rifle/
escopeta/kit têm malhas distintas, sem GLB/OBJ ou assets de terceiros.

Rifle: hitscan até 70 m, bloom cresce no automático e recupera ao soltar tiro;
ADS reduz dispersão. Escopeta: seis trajetórias simultâneas em cone a 180 m/s,
colisão por segmento varrido com obstáculos/cabeça/corpo, alcance 36 m e falloff.
Dano registra somente HP+escudo efetivamente consumidos. Recarga do rifle 1,65 s;
escopeta insere 1 cartucho a cada 0,62 s, cancelável por tiro/troca de slot.
Kit: canalização 2,5 s com progresso HUD; movimento/dano/troca interrompem sem
consumo. Cura +40HP/+25escudo e gasto só ao concluir.

## IA independente dos widgets

Sete BotFsms tipados: patrol, seekLoot, openChest, investigate, engage, strafe,
takeCover, flee, heal, evadeStorm, eliminated. Evacuar tempestade tem prioridade
sobre loot/combat. Busca pontua proximidade/baús e ignora loot fora da zona.
Abertura exige 0,8 s perto do baú; FSM interrompe em combate. Raridade/arma mudam
após loot e afetam dano/cadência. Cobertura usa árvores/rochas/obstáculos, parede
defensiva ao sofrer dano, side-step e pulo para destravar. Sem navmesh/pathfinding
global; ainda pode prender-se em construções complexas. Bots combatem entre si.

## Áudio e persistência

`tool/generate_game_assets.py`: Pillow para sete PNGs 128²; stdlib para onze WAVs
mono PCM16/22050Hz com envelope/fade, seed fixa. `--check` não exige Pillow:
valida CRC, cabeçalhos, parâmetros WAV, SHA-256, pubspec e shaders. Nenhum download
em runtime. `AudioManager`: audioplayers AudioPool lowLatency para assets; volume,
mute, máximo três vozes por efeito, pausa e dispose. Falhas de plugin/dispositivo
são isoladas. Ponte Android antiga permanece apenas para migração de preferências.

shared_preferences mantém `zerivolt.profile.v3` e canal de migração
`zerivolt/platform`, sem renomear identificadores internos que perderiam dados.
XP/nível/CR/skins/settings locais; nenhuma duplicação de banco. Pós-partida com
colocação, eliminações, dano, XP/CR, barra de nível. Recompensa concedida uma única
vez. Ticker pausa no background; orientação sensorLandscape/immersiveSticky.

## CI e validação

applicationId com.sabor.royale; 1.5.0+5; signingConfigs.debug com keystore fixo
público de desenvolvimento, inalterado. Não é assinatura segura de produção.
CI Ubuntu/JDK17/Flutter3.27.4 valida ícone, PNG/WAV/GLSL, certificado, format,
flutter analyze, flutter test e **flutter build apk --release**. Empacotamento
confirma caminho build/app/outputs/flutter-apk/app-release.apk, ID/versões e
fingerprint; compara certificado com 1.4 anterior quando disponível. `ios/`
preservado sem comando de compilação/teste iOS.

Testes novos exercitam drop/pouso, seis projéteis, recarga por cartucho,
kit/cancelamento, bloom, snap/rampa física, HP destrutível, UVs nas articulações,
prioridade da tempestade e carregamento/render dos sete PNGs/três shaders reais.
Permanecem regressões de física/solo/panturrilhas, câmera/pernas, FSM, perfil e HUD.
Isso NÃO mede 60 FPS, latência física do áudio, atualização no aparelho nem
persistência após force-stop. Validar esses pontos em Android real antes de loja.
