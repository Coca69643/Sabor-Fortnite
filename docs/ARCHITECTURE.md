# Arquitetura e decisões

## Fluxo

`main.dart` aguarda orientação/tela cheia → `SaborRoyaleApp` → menu →
`GameScreen` (dono do `Ticker`) → `GameController.update(dt)` → estado do mundo.

- `core/`: bootstrap visual, tema, menu e sensibilidade da sessão.
- `game/entities/`: atores, bots, obstáculos, drops e rastros; sem widgets.
- `game/engine/math3d.dart`: vetores, rotação e interseções.
- `game/engine/world.dart`: geração determinística, colisão, piso e tempestade.
- `game/engine/camera.dart`: câmera sobre o ombro e prevenção de clipping em obstáculos.
- `game/engine/mesh.dart`: malhas procedurais flat-shaded.
- `game/engine/renderer.dart`: perspectiva, recorte no near plane, fog e desenho.
- `game/controllers/`: movimentação, gravidade, IA, combate, loot, construção e resultado.
- `game/ui/`: ciclo de vida, HUD, radar e controles com propriedade de ponteiro.

## Renderização

O `CustomPainter` usa projeção perspectiva 3D real (X/Z chão, Y vertical).
Cada face é transformada para o referencial da câmera, recortada em Z=0,18 e
ordenada de trás para frente antes do desenho no Canvas. Não há WebView,
WebGL, engine de terceiros, arquivos de modelo ou carregamento remoto.
O Canvas é processado pelo backend disponível no Flutter (normalmente
Impeller no mobile compatível); a transformação/ordenação é feita na CPU.

O painter recebe o `ChangeNotifier` da simulação em `repaint`, sem reconstruir
a árvore de widgets a cada frame. Terreno e malhas de obstáculos são armazenados
em cache. O HUD possui notificador separado, atualizado em 10 Hz e nas ações.
Há culling por distância/tela e limite de 48 peças construídas.

**Limite intencional:** painter's algorithm não substitui um z-buffer. Faces
que se cruzam, rampas, paredes translúcidas e a câmera muito próxima podem
apresentar artefatos de ordenação. Não é um renderer de produção. Não há
sombras dinâmicas, iluminação PBR, física contínua ou rede multiplayer.

## Simulação e combate

- `dt` limitado a 1/30 s para evitar saltos ao retomar/engasgar; sob menos de
  30 FPS o tempo de simulação fica mais lento. Pausa e perda de foco suspendem
  ações, bots e tempestade. O `Ticker` é descartado ao sair.
- Movimento com normalização diagonal e colisão deslizante nos eixos X/Z.
  Rampas têm piso inclinado e raycast contra prisma triangular. Caixas/paredes
  possuem piso superior para aterrissagens. Árvores usam tronco como colisor;
  pedras usam volume conservador em caixa para colisão.
- Tiros hitscan: primeiro raio da câmera busca o ponto sob a mira; segundo raio
  parte do cano e confirma obstruções/dano. Os rastros são apenas visuais.
- Bots: patrulha → perseguição (32 m) → disparo com linha de visão (29 m).
  Desvio lateral/salto básico ao travar; sem navmesh/A*. A tempestade força o
  retorno ao centro e também elimina bots. Não atiram uns nos outros.
- Vitória: nenhum bot vivo. Derrota: vida zero. Simulação encerrada no resultado.
- Drops são coletados a 2,1 m; cura/escudo ficam no chão quando não necessários.
- Construção: 20 de madeira/pedra; prévia ciano/vermelha, validação de espaço,
  colisão e bloqueio de tiros imediatos. Peças não têm dano/destruição neste MVP.

## Evolução sugerida

Medir primeiro em aparelhos Android/iOS reais em profile/release. Se o tempo
CPU de projeção/sort exceder o orçamento de 16,67 ms, migrar apenas o renderer
para uma API com depth buffer/instancing, mantendo entidades e simulação.
Depois: spatial hash, navmesh, pooling de vértices, áudio, animações e persistência.
