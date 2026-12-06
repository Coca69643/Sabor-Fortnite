# TIMBERFALL — combate tático diurno

**Android 1.5.0+5.** Terceira pessoa, ilha ensolarada e construção em madeira,
pedra e ferragem. Esta versão adiciona texturas UV reais, efeitos GLSL e novas
mecânicas; não é apenas uma troca de cores. TIMBERFALL é nome de trabalho, sem
liberação jurídica de marca.

> Escopo **100% Android**. `ios/` preservado; nenhum build/compile/test iOS.

## Mudanças da 1.5

- Sete PNGs originais de 128×128: grama, terra, madeira, pedra, metal, tecido e
  pele. Geometria rasterizada com **Canvas.drawVertices + ImageShader + UVs**,
  incluindo UVs preservados nas articulações e interpolados no near clipping.
- Três **FragmentProgram GLSL nativos Flutter**: céu atmosférico com nuvens
  animadas, água com ondas/reflexo especular e campo energético da tempestade.
  Água/tempestade reconstroem posições por raios da câmera, não são imagens
  estáticas. Recursos carregados uma vez fora de `paint`; fallback seguro.
- Capacete/viseira, peito segmentado, mochila, braços/cotovelos/palmas/dedos,
  pernas/joelhos/botas articulados. Extrator, rifle e escopeta com modelos
  diferentes, anexados à mão e animados por pivôs.
- Partida começa a 42 m com planador dirigível pelo joystick, até pousar em
  terreno/telhado. Extração, armas e construção bloqueadas durante a descida.
- Rifle automático com bloom progressivo/recuperação, menor dispersão em ADS.
  Escopeta lança **seis projéteis simultâneos em cone**, com segmentos varridos
  antitunneling, alcance/falloff e dano alto de perto. **Recarga por cartucho**;
  tiro interrompe recarga se houver munição. Trocar de slot cancela recarga.
- Kit de vida/proteção exige **2,5 s**, com barra. Movimento, dano ou troca de
  slot interrompem sem gastar o kit. Consumo/recompensa só na conclusão.
- Parede/rampa/piso com snap de 4 m e rotação de 90°, HP por material,
  destrutíveis tanto por tiros como pelo extrator. Rampas alteram Y de verdade.
  Depósitos finitos; impacto faz o alvo vibrar e solta partículas curtas.
- Sete bots com FSM: buscar loot, abrir baú (0,8 s), combater, strafe, cobertura,
  defesa de parede, cura e evacuação prioritária da zona. Melhores armas/raridades
  modificam combate. Navegação local, não navmesh.
- Onze WAVs PCM originais curtos, incluindo rifle, escopeta grave, metal do
  extrator, confirmação de acerto, baú e construção. **audioplayers** com pools
  de baixa latência, volume/mute e fallback em caso de falha de plugin/dispositivo.
- Hitmarker X, dano flutuante azul/branco/dourado, direção do dano e kill feed.
  Persistência real via shared_preferences preservada: XP/nível/CR, skins e
  ajustes. Pós-partida com colocação, eliminações, dano, XP e CR; prêmio único.

## Instalação por cima da 1.4

- Mesmo **`com.sabor.royale`** e `signingConfig = signingConfigs.debug`.
- `versionName = "1.5.0"`, `versionCode = 5` (anterior: 4).
- Keystore fixo de desenvolvimento preservado, sem regeneração. CI verifica o
  fingerprint pinado e compara com o APK 1.4 anterior quando disponível.
- Chaves internas de perfil/migração inalteradas. Não precisa desinstalar uma
  versão anterior assinada pela mesma chave; instalação física não foi testada.
- A chave é **pública de desenvolvimento**, insegura para produção/loja. Ver
  [android/dev-signing/README.md](android/dev-signing/README.md). O APK histórico
  0.2 com assinatura efêmera diferente continua incompatível.

## Validar e compilar

Flutter 3.27.4 / Dart 3.6.2, JDK17 e Android SDK:

```sh
python3 tool/generate_icons.py --check
python3 tool/generate_game_assets.py --check
flutter pub get
dart format --output=none --set-exit-if-changed lib test
flutter analyze
flutter test
flutter build apk --release
```

Saída obrigatória: **`build/app/outputs/flutter-apk/app-release.apk`**.
CI Android executa os comandos reais e publica o ZIP **`timberfall-v1.5.0-android`**
com APK, SHA256SUMS, SIGNING, APK-METADATA e UPGRADE-COMPATIBILITY. Baixe em
Actions → run aprovado → Artifacts; extraia o APK. Retenção de 14 dias.
O SDK não está instalado no sandbox de edição; compilação acontece no runner.
O lockfile resolvido pelo Flutter é publicado como artefato separado.

Regenerar assets locais (Pillow apenas como ferramenta de desenvolvimento):

```sh
python3 -m venv /tmp/timberfall-art
/tmp/timberfall-art/bin/pip install Pillow
/tmp/timberfall-art/bin/python tool/generate_game_assets.py
/tmp/timberfall-art/bin/python tool/generate_icons.py
```

PNG/WAV determinísticos, sem downloads em runtime. O manifesto
`assets/game-assets.json` permite validar integridade com biblioteca padrão Python.

## Ordem visual e controles

Céu → **todo solo/trilhas/água** → entidades inteiras far-to-near → feedback → HUD.
`RenderLayers.paintPasses` mantém esse contrato, inclusive com texturas. Terreno
usa os mesmos triângulos e interpolação baricêntrica da colisão. Testes cobrem
panturrilhas visíveis no plano/encosta e pés apoiados sem afundar.

Corpo inteiro no terço esquerdo-inferior na câmera padrão, centro de mira livre.
Tronco mira com a câmera; pernas seguem suavemente o movimento independente.
Joystick esquerdo move/dirige planador; arraste área livre para mirar; segure tiro
ou extração. Corrida/ADS são toggles. Quatro slots compactos; cura inicia no
slot 4 se útil. Construção tem seletor de peça/material. Botões touch só com
ícones e rótulos de acessibilidade. Pausa tem mapa touch, volume/sensibilidade,
sem instruções de teclado. Android sensorLandscape + immersiveSticky.

Vila Solar/telhados, Bosque Antigo, Torre do Vigia de madeira e Lagoa Cristalina
com ponte permanecem. Solo e Arena Rápida; sem multiplayer nem GLB/OBJ externos.
Ícone original branco/dourado em azul #329BDF, preservado nesta atualização.

## Limites conhecidos

Projeção, clipping, animação e ordenação ainda são CPU. Rasterização texturizada
e fragment effects usam GPU, mas **não é engine 3D com z-buffer/skinning GPU**.
UVs interpolam afim por triângulo (não perspective-correct); superfícies próximas
podem distorcer. Objetos intersectantes/transparências têm ordenação aproximada.
A separação do terreno é intencional para jamais apagar pernas/construções.
Água não tem natação/refração física; nuvens são efeito procedural, não volumetria.

**60 FPS não foi aferido em aparelho.** Há cache de malhas estáticas, shaders
persistentes, batching consecutivo por material, culling por qualidade/distância
e limites de partículas/projéteis/construções. Antes de distribuir: medir CPU/raster,
aquecimento e áudio em Android de entrada, validar atualização sem desinstalar,
persistência após encerrar/reabrir, multitoque, notch e retomada. Assinatura
privada e revisão jurídica/acessibilidade/privacidade são necessárias para produção.

Detalhes: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).
