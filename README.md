# ZERIVOLT — Android / Temporada Zero

Arena offline de tiro e construção em terceira pessoa, com identidade própria:
exploradores de cristais numa ilha consumida por uma tempestade elétrica.
**Versão 0.2.0+2.** Sucessor do protótipo Sabor Royale; applicationId preservado
para compatibilidade. Não é afiliado a outras franquias.

> **Escopo atual: somente Android.** O workflow não compila nem testa iOS ou Web.
> A pasta `ios/` foi preservada sem alterações para uma etapa futura.

## Executar e gerar APK

Flutter 3.27.4 / Dart 3.6.2 (baseline fixado no CI), JDK 17 e Android SDK.

```sh
flutter doctor
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

**Saída do build:** `build/app/outputs/flutter-apk/app-release.apk`.
O CI publica uma cópia chamada `zerivolt-v0.2.0-android.apk` com SHA-256,
no artefato `zerivolt-v0.2.0-android`, retido por 14 dias. Para baixar,
abra o run Android do PR em Actions → Artifacts → extraia o ZIP.

O APK release usa **assinatura de desenvolvimento**, não uma chave de loja.
Chaves debug de runners diferentes podem ser diferentes: caso o Android recuse
a atualização por assinatura incompatível, desinstale o APK anterior (isso apaga
o perfil local). Antes de distribuir comercialmente, configurar chave de upload
segura e versionamento/backup do perfil. Nenhuma credencial é versionada.

O ambiente de edição não possui SDK Flutter/Android: análise, testes e compilação
são executados no GitHub Actions. O relatório de entrega/PR aponta o run efetivo;
não confundir o caminho de saída no runner com um APK compilado neste sandbox.

## Identidade

- Nome: **ZERIVOLT**, neologismo ligado a energia e tempestade.
- Ícone original 1024²: cristal alado facetado, raio dourado, halo ciano e
  gradiente azul/violeta, com rim-light e safe zone de ícone adaptativo.
- Mipmaps mdpi/hdpi/xhdpi/xxhdpi/xxxhdpi + foreground/background adaptativos.
- Tipografia Rajdhani embarcada, licença OFL incluída.
- Pesquisa, fontes e ressalva jurídica em [docs/BRAND.md](docs/BRAND.md).
  Pesquisa web preliminar **não é liberação de marca/registro no INPI**.

Regenerar apenas a arte Android, sem tocar em iOS:

```sh
python3 -m venv /tmp/zerivolt-art
/tmp/zerivolt-art/bin/pip install Pillow
/tmp/zerivolt-art/bin/python tool/generate_icons.py
python3 tool/generate_icons.py --check
```

## Recursos desta versão

### Jogo e inteligência
- Sete bots; modo Solo (tempestade 3:40) e Arena Rápida (1:40, zona inicial menor).
- FSM do jogador: Idle, Running, Sprinting, Jumping, Falling, Aiming, Shooting,
  Building, Reloading e Eliminated (terminal).
- FSM dos bots: Patrol, Investigate (tiros próximos), Engage, Strafe, TakeCover
  (cobertura/parede defensiva), Flee, Heal e Eliminated.
- Rifle, escopeta com queda de dano por distância, extrator corpo a corpo
  (coleta materiais perto de árvores/pedras), núcleos de cura/escudo.
- Munição independente por arma, recarga, raycast câmera → alvo → cano,
  dano de escudo, crítico por altura do impacto e raridades cinza/azul/roxo/ouro.
- Construção de paredes/rampas, hologramas, dois materiais, custo 20/peça;
  limite compartilhado de 48 peças, incluindo defesas dos bots.

### Arte, animação, câmera e feedback
- Rig hierárquico procedural: pivôs de ombro/cotovelo/quadril/joelho,
  armadura chanfrada, capacete/visor, mochila e arma. Sem GLB/OBJ.
- Interpolação exponencial de poses/FSM: respiração, passada, inclinação,
  recuo, agachamento aéreo/impacto de aterrissagem, blueprint e recarga.
- Câmera com amortecimento, colisão, ADS, FOV de sprint e shake determinístico.
  Retículo usa o centro do viewport real, mesmo com notch/insets assimétricos.
- Relevo suave no exterior, rampas, ruínas transitáveis, árvores orgânicas
  facetadas, baús brilhantes com abertura, feixes de raridade, nuvens e fog.
- Iluminação direcional flat-shaded calculada na CPU; sombras de contato
  projetadas aproximadas no terreno (não shadow maps).
- Rastros, faíscas, poeira, dissolução e números de dano branco/azul/amarelo.
- Áudio PCM sintetizado em isolate e reproduzido por SoundPool nativo (8 vozes):
  passos, rifle, escopeta, extrator, salto, quebra de escudo, baú, construção,
  cura e alerta de tempestade. Nenhum arquivo sonoro externo ou plugin 3D.

### Lobby e HUD
- Personagem vivo e girável; layout com painéis/botões chanfrados e gradientes.
- Nível/XP/créditos; recompensas de partida (uma vez por término).
- Vestiário com trajes, 3 mochilas e 3 acabamentos de arma em tempo real.
- Loja/Passe de Campo local: 2 trajes resgatáveis por créditos de jogo,
  sem pagamentos, anúncios, servidor ou passe pago.
- Sensibilidade de câmera e ADS, inversão Y, áudio e qualidade (distância,
  sombras e poeira). Configurações, cosméticos, XP e créditos persistem
  via SharedPreferences Android. Fallback em memória em testes/outros targets.
- Joystick + mira + tiro multitoque, ADS, sprint, construção, bússola,
  radar circular com relevo, obstáculos, jogador, bots e tempestade,
  indicador direcional de dano e inventário de 4 slots.

## Controles

Touch: mova à esquerda; arraste a área livre para mirar. **CORRER** e **MIRAR**
são toggles. Segure **ATIRAR/CONSTRUIR**. Toque nos slots para equipar; o slot
de cura usa um núcleo imediatamente, caso vida/escudo não estejam completos.
Baús e drops são ativados por proximidade (2,1 m). A escopeta não é um spread
balístico: neste slice usa hitscan único de dano alto com queda por distância.

| Tecla | Ação |
|---|---|
| WASD / Shift | Andar / sprint |
| Arrastar mouse / Q | Câmera / ADS |
| F / Espaço | Atirar ou construir / salto |
| R / B | Recarga / alternar construção |
| 1, 2 / M | Parede, rampa / material |
| E / Esc | Núcleo de cura / pausa |

## Arquitetura

```text
lib/core/                 # Identidade visual, componentes, perfil/settings
lib/game/fsm/             # Máquina genérica + decisões do jogador e dos bots
lib/game/animation/       # Poses interpoladas e rig hierárquico
lib/game/audio/           # Síntese PCM e ponte Android
lib/game/controllers/     # Regras, simulação, inventário, feedback e IA
lib/game/engine/          # Matemática, raycasts, terreno, câmera, meshes, painter
lib/game/entities/        # Estado do mundo e entidades
lib/game/vfx/             # Partículas e números flutuantes limitados
lib/game/ui/              # Lobby 3D, configurações, radar, bússola e HUD
```

## Limites / checklist antes de um lançamento comercial

Esta é uma **vertical slice em evolução, não um produto comercial pronto**.
O renderer ainda usa ordenação de faces (painter's algorithm), sem z-buffer,
shader GPU customizado, PBR, skinning GPU ou física contínua. Interseções podem
mostrar erros de oclusão; sombras são aproximadas. IA usa navegação local,
não navmesh/A*. Não há multiplayer, explosivos ou sistema de destruição.
O objetivo de 60 FPS **ainda precisa ser medido em aparelhos reais**.

O renderer evita rebuild de widgets por frame; caches de malhas estáticas,
trigonometria de câmera/pivôs pré-calculada, culling por qualidade/distância,
HUD a 10 Hz, partículas limitadas a 160 e números de dano a 20.

Antes de distribuir: medir profile/release em Android de entrada; testar áudio,
notch/gestos/barras imersivas, aquecimento e consumo de bateria; instalação e
retomada; joystick+mira+tiro simultâneos; completar partidas e reabrir app para
validar persistência; auditoria de marca, acessibilidade, assinatura e privacidade.
Detalhes técnicos: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).
