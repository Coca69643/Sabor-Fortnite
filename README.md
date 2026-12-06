# TIMBERFALL — Android 2.0.0+6

Terceira pessoa com planador, combate, loot, construção destrutível e ilha diurna.
Esta atualização substitui o renderer que reconstruía listas de faces por um
núcleo numérico de buffers persistentes, culling e chunks com LOD.

> **100% Android.** `ios/` intacto, nenhum comando de build/compile/test iOS.

## Engenharia da 2.0

- **TypedData pré-alocados** para clipping, projeção, triângulos visíveis,
  profundidades, cores/UVs e índices. Staging reutilizável de 32/256 triângulos
  enviado por `Vertices.raw` + `Canvas.drawVertices`. Overflow limitado e observável, sem resize.
- **Pools fixos**: 64 partículas, 20 números, 48 projéteis, 96 rastros. Slots
  reciclados, posições mutáveis e descarte sob saturação. Dígitos pré-layoutados.
- **Culling** de esfera/frustum/near, distância/LOD e backface antes de projetar
  e ordenar. Objetos invisíveis não têm esqueleto animado nem vértices projetados.
- **64 chunks de terreno**, três LODs 3/6/12 m, bordas compartilhadas e skirts.
  Heightmap contínuo com colinas, vale, platô, lagoa e costa cercada por oceano.
  Física usa os mesmos triângulos canônicos de 3 m da região próxima.
- **Atlas orgânico de biomas** com mistura UV offline de grama/terra/areia/rocha,
  sem random color por quadrado ou montanhas-cônes no horizonte. Iluminação
  solar/sky-wrap/AO pré-calculada na malha estática.
- **Personagens anatômicos**, capacete/viseira, colete/mochila, braços de suporte,
  pernas/joelhos/botas: esqueleto de 18 pivôs e geometria persistente, não caixas
  reconstruídas por frame. Modelos simplificados ao longe; mesmo núcleo no lobby.
- **Passo fixo 60 Hz**, até cinco substeps/catch-up com descarte controlado de
  atraso. HFSM com locomoção/ação separadas e bots táticos desacoplados de widgets.
- **Autoqualidade por FrameTiming** com histerese: ajusta LOD/distância/complexidade
  sem alterar o preset persistido. Não reduz a resolução física do framebuffer.

## Limites importantes

**Não é zero-allocation global nem garantia universal de 60 FPS.** O núcleo de
triângulos reusa buffers; Flutter exige um `Vertices` imutável por submissão.
A simulação/câmera legadas, eventos e framework ainda alocam. Nenhuma promessa de
GC impossível ou “Perfect” performance. Ver a auditoria explícita e protocolo
em **[docs/PERFORMANCE.md](docs/PERFORMANCE.md)**.

Render continua CPU-projected/Canvas GPU, sem z-buffer, skinning GPU ou UV
perspective-correct. Ordenação de objetos intersectantes/transparências é
aproximada; LOD distante aproxima a colisão canônica sem mudar a física. Biomas
são misturados no atlas, não splatting GPU dinâmico. Sem rim light fisicamente
dependente da câmera, sombras projetadas, natação, multiplayer ou navmesh global.

**FPS, pausas GC, aquecimento e áudio não foram aferidos em aparelho Android.**
Há contadores, testes e microbenchmark numérico no host CI; isso não comprova
FPS mobile. A assinatura pública é de desenvolvimento e não serve para produção.
TIMBERFALL é nome de trabalho sem liberação jurídica de marca.

## Gameplay preservado

- Planador dirigível a partir de 42 m; câmera de ombro/corpo inteiro, pernas
  orientadas independentemente, joystick e quatro slots touch compactos.
- Rifle automático com bloom/ADS; escopeta de seis projéteis simultâneos com
  colisão varrida/falloff, recarga um cartucho por vez; extrator destrutível.
- Kit +40 vida/+25 proteção com barra de 2,5 s, cancelável sem gasto.
- Parede/Rampa/Piso, grade de 4 m/90°, HP por material e rampas com Y físico.
- Baús Comum/Raro/Épico/Lendário, sete bots buscando loot/cobertura e fugindo da
  tempestade. Hitmarker X, números de dano, direção de dano e kill feed.
- Vila Solar com interiores/telhado inclinado e terraço, Bosque Antigo, torre de
  vigia e lagoa com ponte. Céu, água e tempestade GLSL; WAVs via audioplayers.
- shared_preferences: nível/XP/CR/skins/configurações, incluindo qualidade;
  pós-partida com colocação, eliminações, dano e recompensa única.
- Pausa com mapa touch, sensibilidade/volume; sensorLandscape/immersiveSticky.

Ordem estrita: céu → **todo solo/água** → entidades inteiras far-to-near →
feedback → HUD. Terreno nunca repinta pernas/construções. Luz/normals/UVs de
objetos estáticos compiladas no início ou em evento de build, fora de paint.

## APK e atualização por cima da 1.5

- applicationId **com.sabor.royale**, versionName **2.0.0**, versionCode **6**.
- Mesmo keystore fixo e `signingConfig = signingConfigs.debug` no release.
- CI verifica fingerprint pinado e compara com o APK 1.5 quando disponível.
- Chaves de perfil/migração inalteradas; não exige desinstalar versão assinada
  pela mesma chave. Instalação física e persistência após force-stop pendentes.
- Chave pública insegura para loja. APK histórico 0.2 com outra chave continua
  incompatível. Ver [assinatura](android/dev-signing/README.md).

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

Saída obrigatória: **build/app/outputs/flutter-apk/app-release.apk**.
CI real Android confirma existência/assinatura/ID/versão e publica
**timberfall-v2.0.0-android** com APK, SHA256SUMS, SIGNING, APK-METADATA,
UPGRADE-COMPATIBILITY e diagnóstico de microbenchmark do host. Extraia o ZIP em
Actions → run aprovado → Artifacts. Retenção 14 dias. Lockfile resolvido como
artefato separado; SDK Flutter/Android não está instalado no sandbox de edição.

Assets originais, determinísticos e sem download em runtime:

```sh
python3 -m venv /tmp/timberfall-art
/tmp/timberfall-art/bin/pip install Pillow
/tmp/timberfall-art/bin/python tool/generate_game_assets.py
/tmp/timberfall-art/bin/python tool/generate_icons.py
```

Sete tiles 128² + atlas 1024², onze WAVs PCM e três shaders registrados.
`assets/game-assets.json` valida SHA-256; `--check` usa só stdlib, sem Pillow.

Detalhes: [arquitetura](docs/ARCHITECTURE.md) e [performance](docs/PERFORMANCE.md).
