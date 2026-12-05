# ZERIVOLT — Ilha do Eco / Temporada Zero

Arena offline de tiro e construção em terceira pessoa. Identidade original de
exploradores de cristais numa tempestade elétrica. **Versão 1.3.0+3 (v3).**
Android applicationId preservado: **`com.sabor.royale`**.

> **Somente Android.** Nenhum build/teste iOS é executado; `ios/` permanece intacto.
> Protótipo procedural em evolução, não um produto comercial pronto.

## APK e validação

Flutter 3.27.4 / Dart 3.6.2, JDK 17, Android SDK:

```sh
flutter pub get
flutter analyze
flutter test
flutter build apk --release
```

Saída obrigatória: **`build/app/outputs/flutter-apk/app-release.apk`**.
O workflow Android publica `zerivolt-v1.3.0-android`, contendo:
- `zerivolt-v1.3.0-android.apk` e `SHA256SUMS.txt`;
- `SIGNING.txt` e `APK-METADATA.txt` (certificado, applicationId e versões verificados);
- `UPGRADE-COMPATIBILITY.txt` (comparação com o v2, se o artefato existir);
- aviso de assinatura pública de desenvolvimento.

Baixe em Actions → run aprovado do PR → Artifacts → extraia o ZIP (retenção 14 dias).
O SDK não está instalado no sandbox de edição: a análise/testes/build reais
acontecem no CI Android, não confundir o caminho no runner com arquivo local.
O lockfile resolvido pelo Flutter também é disponibilizado como artefato.

### Instalar por cima: limitação importante

Release mantém **`signingConfig = signingConfigs.debug`**, agora apontando para
uma **chave pública fixa de DESENVOLVIMENTO**, incluída em `android/dev-signing/`.
Não é preciso configurar keystore externo/secrets para os APKs de teste.
Nome/ID + versionCode crescente + MESMO certificado permitem futuras atualizações.
**Não regenerar essa chave. Qualquer pessoa pode usá-la: NÃO é segura para uma loja
ou distribuição confiável.** Consulte [aviso de assinatura](android/dev-signing/README.md).

O v2 usou uma chave debug de runner efêmero. Se o certificado do APK instalado
for diferente, **não existe ajuste de Gradle que permita atualizar sem a chave
privada original**. O CI registra a comparação, sem prometer uma atualização
impossível. Não desinstale se precisar preservar o perfil existente. A migração
v2→v3 só preserva dados quando o Android permite a atualização assinada.

## Novidades v3

### Mobile e identidade
- Pausa sem instruções de teclado: guia touch discreto e sliders rápidos de
  volume/sensibilidade lado a lado com as ações.
- Lobby: descrição da tempestade e PRONTO fixados fora da rolagem. Rodapé apenas
  **ILHA DO ECO • TEMPORADA ZERO**.
- Câmera de exploração mais afastada/elevada, pernas acima do inventário na
  composição padrão; ADS e câmera junto à cobertura continuam intencionais.
- Ícone original 1024², cristal alado/raio dourado, mipmaps e adaptativos Android;
  fonte Rajdhani embarcada/OFL. [Pesquisa de marca](docs/BRAND.md) é preliminar,
  **não constitui liberação jurídica/INPI**.

### Quatro pontos de interesse
- **Vila Solar**: casas com entrada, rampas externas contínuas até telhados transitáveis.
- **Bosque Antigo**: árvores densas, rochas com musgo e baú entre a vegetação.
- **Torre Zerivolt**: pilares centrais, cristais flutuantes pulsantes e baús
  garantidos Épico/Lendário na geração (rivais também podem saqueá-los).
- **Lagoa Cristalina**: superfície translúcida ondulante, fundo e ponte com rampas.
  Água é cenário raso, sem natação/refração física.

### Extração e construção
- Equipe **EXTR**, aproxime-se e segure **EXTRAIR**, apontando para uma superfície.
  Impacto frontal até 3,2 m, golpe de braço/ferramenta, partículas e depósito finito.
- Árvores rendem madeira; rochas/alvenaria, pedra; paredes/estruturas, Volt-Metal.
  Só o depósito realmente atingido fornece recurso, não todos os recursos juntos.
- Três contadores acima do inventário; **Parede / Rampa / Piso**, seleção de material,
  custo de 20 por peça. Preview azul válido / vermelho inválido; colisão e limite
  compartilhado de 48 construções, incluindo defesas de bots.

### Combate e IA
- Rifle automático rápido de médio alcance; escopeta lança **8 raios/pellets**
  em cone real por cartucho, com queda de dano pela distância.
- Comum/Raro/Épico/Lendário alteram **dano e intervalo entre tiros** reais.
- Volumes separados de cabeça/corpo; X rápido branco, dourado somente em headshot;
  números flutuantes e total de dano efetivamente aplicado (sem overkill).
- Feed limitado/temporário de mortes do jogador, bots entre si e tempestade.
- Sete bots, FSM tática, audição, busca ativa de loot/baús, defesa de parede ao
  sofrer dano, combate entre bots com linha de visão e recuperação finita.
- Solo (tempestade 3:40) e Arena Rápida (1:40). Cura, escudo, munição independente
  por arma e drops por proximidade. Sem multiplayer/servidor.

### Atmosfera, progressão e resultados
- Rig hierárquico procedural, poses interpoladas, recuo/aterrissagem/blueprint.
- Sombras projetadas com três camadas suaves para atores/props/drops;
  nuvens volumétricas low-poly em movimento e relâmpagos na borda da tempestade.
- Áudio PCM gerado em isolate/SoundPool Android, volume real aplicado ao mix.
- **shared_preferences**: XP/nível derivado/CR, posse e equipamentos, volume,
  sensibilidades, inversão Y e qualidade. Migração única do JSON nativo v2.
- Tela de vitória/eliminado: colocação #/8, eliminações, dano, recompensa CR e
  barra XP animada; recompensa concedida uma única vez por partida.
- Vestiário/loja local por créditos, sem dinheiro real/anúncios/passe pago.

## Controles touch

Mova no joystick esquerdo; arraste a área livre para mirar. **CORRER/MIRAR** são
toggles. Segure **ATIRAR/EXTRAIR/CONSTRUIR**; toque no inventário para equipar.
**CURA** usa um núcleo imediatamente se útil. Baús/drops ativam a até 2,1 m.
No modo construção escolha peça e **MAT.** para alternar madeira/pedra/Volt-Metal.
Back do Android pausa. Orientação sensorLandscape + immersiveSticky.

## Arquitetura e limites

Módulos em `lib/game/{fsm,animation,audio,controllers,engine,entities,vfx,ui}` e
`lib/core/`. Geometria 100% por código, sem arquivos GLB/OBJ ou engine externa.
Detalhes: [docs/ARCHITECTURE.md](docs/ARCHITECTURE.md).

Renderer Canvas/CPU com near clipping e painter's algorithm, **sem z-buffer**:
interseções/água/partículas podem ter oclusão imperfeita. Sombras são aproximadas,
não shadow maps; IA usa navegação local, não navmesh. Depósitos/peças podem ser
removidos pelo extrator, mas não há física avançada de destruição.

Culling/cache, HUD a 10 Hz, partículas limitadas a 160, números a 20. **60 FPS não
foi aferido em aparelho.** Antes de publicar: medir profile/release em Android de
entrada; validar instalação/atualização, áudio, multitoque, notch, retomada,
aquecimento e persistência após encerrar/reabrir; adotar assinatura privada
segura e revisar marca, acessibilidade e privacidade.
