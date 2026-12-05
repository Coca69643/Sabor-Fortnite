# TIMBERFALL — combate tático diurno

**Android 1.4.0+4.** Ilha ensolarada, combate em terceira pessoa e construção em
madeira, pedra e ferragem. Direção visual fosca: céu azul, horizonte quente,
gramado natural, terra ocre, lona e madeira. Sem halos, cristais neon ou fundos
pretos/roxos de interface. Nome escolhido para esta reformulação; não constitui
liberação jurídica de marca.

> Escopo **100% Android**. `ios/` permanece intacto e nenhum comando de build,
> compile ou teste iOS faz parte desta etapa.

## APK e instalação por cima da 1.3.0

- applicationId mantido: **`com.sabor.royale`**.
- `versionName = "1.4.0"`, `versionCode = 4` (anterior: 3).
- Release continua com **`signingConfig = signingConfigs.debug`**.
- O arquivo de chave e o certificado da 1.3.0 foram preservados, não regenerados.
- O CI valida ID/versões e fingerprint do APK, e compara o certificado com o
  artefato anterior da 1.3.0 quando disponível. Divergência interrompe a publicação.
- Perfil/XP/itens/configurações mantêm suas chaves internas de persistência e a
  ponte de migração. A troca do nome exibido não apaga dados.

Instale o APK novo como atualização do **APK 1.3.0 publicado nesta branch**.
Não é necessário desinstalar nem configurar keystore/secrets externos.
Instalação física/retomada em aparelho ainda precisam de validação. Um APK
assinado por terceiros com outra chave não é compatível, independentemente do nome.

A identidade de assinatura é **pública de desenvolvimento**. Qualquer pessoa pode
usá-la; NÃO é segura para uma loja ou distribuição confiável. Detalhes históricos
em [android/dev-signing/README.md](android/dev-signing/README.md). A incompatibilidade
do antigo APK 0.2.0, feito com chave efêmera, não foi e não pode ser contornada.

## Validar e compilar

Flutter 3.27.4 / Dart 3.6.2, JDK 17 e Android SDK:

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

Saída: **`build/app/outputs/flutter-apk/app-release.apk`**.
O CI publica o ZIP **`timberfall-v1.4.0-android`**:
- `timberfall-v1.4.0-android.apk` e `SHA256SUMS.txt`;
- `SIGNING.txt`, `APK-METADATA.txt` e `UPGRADE-COMPATIBILITY.txt`;
- aviso de assinatura de desenvolvimento.

Baixe em Actions → run aprovado → Artifacts; extraia o APK. Retenção 14 dias.
O SDK Flutter/Android não está instalado no sandbox de edição: análise/testes e
build reais são executados no CI Android. O caminho acima é confirmado no runner.
O lockfile resolvido pelo Flutter é publicado separadamente.

## Correção do solo e renderização

1. Céu e montanhas distantes.
2. **Todo terreno e água como base absoluta**, nunca misturados ao sort dos atores.
3. Entidades completas ordenadas da mais distante à mais próxima da câmera.
4. Feedback de combate discreto e HUD.

`RenderLayers.paintPasses` torna essa ordem explícita/testável. Faces internas
continuam ordenadas dentro de cada objeto, mas uma face gigante do terreno não
pode mais cobrir pés, pernas ou paredes. Física e desenho usam **os mesmos
triângulos de solo e interpolação baricêntrica**. O mesh de um ator apoiado tem
seu menor vértice alinhado à altura física de seus pés, inclusive em poses.
Testes incluem ordem de passes, planos de terreno e comparação de pixels das
duas panturrilhas em solo plano e encosta.

Iluminação por luminosidade de face e névoa atmosférica suave. Sem sombras
dinâmicas/projetadas multicamada, feixes luminosos ou partículas ambientais
contínuas. Partículas curtas permanecem apenas para feedback de ação/impacto.

## Câmera, movimento e HUD

- Over-the-shoulder: corpo inteiro no terço esquerdo-inferior na composição
  padrão, inclusive ADS moderado. Centro livre para `+`.
- Tronco/arma acompanham a mira; quadril/pernas têm orientação própria,
  interpolada por caminho angular mais curto na direção real do joystick.
- Joystick e botões **somente com ícones**, mantendo rótulos de acessibilidade.
- Quatro slots compactos na base; munição pequena ao lado. Sem caixas de
  munição/raridade ou três contadores enormes no meio da tela.
- Recursos e seletor de peça aparecem discretamente no modo construção.
- Pausa: mapa touch, volume e sensibilidade, sem instruções de teclado.

Mova no joystick esquerdo; arraste a área livre para mirar. Corrida e ADS são
toggles. Segure tiro/extração/construção. Cura é imediata quando útil. Baús/drops
ativam por proximidade; no modo construção selecione Parede/Rampa/Piso e material.
Back do Android pausa. sensorLandscape + immersiveSticky preservados.

## Ilha e sistemas mantidos

- Vila Solar com casas e rampas até telhados transitáveis; Bosque Antigo com
  árvores e rochas musgosas; **Torre do Vigia em madeira**, sem cristais;
  Lagoa Cristalina com água e ponte/rampas.
- Sete bots, Solo/Arena Rápida, busca de loot, defesa de parede, combate entre
  bots, cura finita, tempestade representada por vento/poeira fosca.
- Rifle, escopeta de oito pellets com falloff, raridade alterando dano/cadência,
  volumes de cabeça/corpo, hitmarker e feed de mortes.
- EXTR com depósitos finitos, três recursos, Parede/Rampa/Piso e custo de 20/peça.
- shared_preferences: XP/nível/CR, itens e ajustes; pós-partida com colocação,
  dano efetivo, XP animado e recompensa única por partida.
- Rig e geometria inteiramente procedurais. Sem GLB/OBJ externos.

## Ícone Android

Marca geométrica original: escudo/tabuado branco cruzado por machado dourado em
azul-céu sólido, com respiro para máscaras adaptativas. Sem blur, gradiente ou glow.
Fonte: `assets/branding/timberfall-icon-1024.png`; mipmaps e foreground/background
adaptativos para mdpi até xxxhdpi. Regeneração Android-only:

```sh
python3 -m venv /tmp/timberfall-art
/tmp/timberfall-art/bin/pip install Pillow
/tmp/timberfall-art/bin/python tool/generate_icons.py
python3 tool/generate_icons.py --check
```

## Limites conhecidos

Renderização Canvas/CPU sem z-buffer: a ordem estrita resolve o **solo desenhado
por cima de entidades**, mas interseções entre objetos grandes e transparentes
ainda podem apresentar oclusão aproximada. Câmera evita atravessar obstáculos;
colada à cobertura pode aproximar o enquadramento. IA usa navegação local, não
navmesh. Água não tem natação/refração física. Sem multiplayer.

**60 FPS não foi aferido em aparelho.** Antes de publicar: medir CPU/raster em
Android de entrada, validar instalação de atualização e persistência real,
multitoque, áudio, notch, retomada e aquecimento. Adotar assinatura privada para
produção e revisar marca, acessibilidade e privacidade.

Detalhes: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).
