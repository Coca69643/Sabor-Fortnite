# Sabor Royale

Protótipo **offline, single-player com 7 bots**, em Flutter. Visual low-poly
original, geometrias inteiramente procedurais e câmera 3D em terceira pessoa.
Inspirado no gênero battle royale/construção; não é afiliado à Epic Games e
não usa assets de Fortnite.

## Requisitos e execução

- Flutter **3.27+** / Dart **3.6+** (recomendado: canal stable).
- Android SDK + JDK 17 para Android; macOS + Xcode para iOS (13+).
- Rede normal para baixar SDK/dependências no primeiro build.

```sh
flutter doctor
flutter pub get
flutter devices
flutter run -d <id-do-dispositivo> --release
```

Não é necessário `flutter create .`: os projetos Android, iOS e Web já estão
incluídos. O SDK gera os arquivos locais/registradores de plugins no primeiro
`pub get`/build. Não há dependências 3D nativas ou assets de jogo para baixar.
Os ícones de launcher são pequenos PNGs procedurais; não são modelos do jogo.

```sh
flutter analyze
flutter test
flutter build apk --debug
# No macOS:
flutter build ios --simulator --debug
```

Android usa assinatura debug apenas para desenvolvimento. Configure assinatura
e bundle/application IDs próprios antes de publicar. iOS em aparelho físico
exige selecionar sua equipe de assinatura no Xcode.

### Web para inspeção

```sh
flutter run -d web-server --web-hostname 0.0.0.0 --web-port 8080
```

A lógica de jogo é a mesma. Em navegadores, orientação/tela cheia dependem das
permissões do browser; use uma janela em paisagem. A garantia nativa é feita
com `SystemChrome`, `sensorLandscape` no Android e orientations no Info.plist
do iOS (incluindo iPad com tela cheia). Sistemas/janelas que ignoram pedidos
de orientação continuam sujeitos às restrições da plataforma.

## O que está implementado

- Menu, ajuste de sensibilidade da sessão, pausa e reinício/fim de partida.
- Orientação `landscapeLeft` + `landscapeRight` e `immersiveSticky` no bootstrap.
- Terreno colorido, árvores, pedras, caixas, paredes, rampas e neblina de distância.
- Câmera sobre o ombro com rotação 360°, movimento, corrida e salto com gravidade.
- Rifle hitscan com obstrução, rastros, confirmação de acerto, 30 tiros/carregador,
  reserva inicial de 120 e recarga de 1,65 s.
- 7 bots com patrulha, detecção, perseguição, linha de visão e disparos.
- Tempestade translúcida: espera 20 s, fecha de 73 m a 8 m em 200 s,
  causa 8 de dano/s no jogador (escudo antes da vida) e 10 nos bots.
- Construção de paredes/rampas com madeira/pedra coletável, custo 20/peça,
  prévia de posicionamento e colisão. Limite de 48 peças.
- Drops por proximidade: **verde** +40 vida, **azul** +50 escudo,
  **amarelo** +45 munições, **marrom** +60 madeira, **cinza** +60 pedra.
- HUD multitoque com joystick, mira, vida/escudo, radar, vivos e timer.

## Como jogar

**Touch:** joystick esquerdo para andar/correr (inclinação controla a velocidade);
arraste a área livre à direita para mirar. Segure **Atirar** para fogo automático.
Use **Pular**, **Recarregar** e **Construir**. No modo construção, escolha
**Parede/Rampa**, troque **Material** e pressione o botão principal para colocar.
Drops são coletados automaticamente por proximidade. Elimine os bots ou
sobreviva até serem consumidos pela tempestade.

| Teclado (apoio de teste) | Ação |
|---|---|
| WASD | Movimentar |
| Arrastar com mouse | Mirar |
| F (segurar) | Atirar / construir |
| Espaço | Pular |
| R | Recarregar |
| B | Alternar combate/construção |
| 1 / 2 | Parede / rampa |
| M | Madeira / pedra |
| Esc | Pausar / continuar |

## Estrutura

```text
lib/
  main.dart
  core/                   # App, menu, configurações e tema
  game/
    engine/               # Matemática 3D, câmera, mundo, meshes e renderer
    entities/             # Estado dos atores, obstáculos, drops e rastros
    controllers/          # Simulação e regras da partida
    ui/                   # HUD, radar, multitoque e ciclo de vida
```

Detalhes e limites: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

## Validação e desempenho — status honesto

Este ambiente de implementação **não possui Flutter/Dart, Android SDK ou Xcode**.
Foi possível validar a sintaxe com uma versão WASM do `dart_style`, os arquivos
XML/plist/JSON e o patch Git. **Não foram executados `flutter analyze`, testes,
builds nativos ou medição de FPS aqui.** A configuração de CI está preparada
para análise, testes, APK debug, Web e build de simulador iOS; só executará
quando as alterações forem enviadas ao GitHub.

Os testes cobrem matemática/raycast, munição, movimento, salto, construção,
rampas, tempestade, coleta, pausa, vitória/derrota e navegação básica do HUD.
Eles foram escritos, mas precisam ser executados em uma instalação Flutter.
`pubspec.lock` deverá ser gerado pelo primeiro `flutter pub get` e versionado
após resolver as dependências no SDK escolhido.

**60 FPS é uma meta, não um resultado medido.** O renderer usa cache de malhas,
culling e `CustomPainter(repaint:)` isolado em `RepaintBoundary`; o HUD atualiza
em 10 Hz. Não há rebuild global por frame. Para validar em hardware:

```sh
flutter run --profile -d <id-do-dispositivo>
```

No DevTools, avalie frames UI/raster contra 16,67 ms em aparelhos de entrada,
com todos os bots, tempestade e 48 construções. Faça uma partida completa,
alterne pausa/background e teste joystick + mira + tiro simultaneamente.
Ordenação de faces por profundidade e IA sem navegação avançada são os
principais compromissos deste protótipo; não é uma engine 3D de produção.

## Créditos técnicos

Scaffolding nativo baseado nos templates BSD do Flutter 3.27.4; wrapper Gradle
oficial 8.10.2 (Apache-2.0). Veja [docs/licenses](docs/licenses).
