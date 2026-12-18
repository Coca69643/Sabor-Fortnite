# Regras de Versão para Agentes (`AGENTS.md`)

Leia este arquivo antes de iniciar qualquer tarefa neste repositório.

## 1. O que é uma versão

- A contagem começa em `0.1.0` e avança sempre de 1 em 1 no último número: `0.1.0`, `0.1.1`, `0.1.2`, `0.1.3`… Nunca pule de `0.1.X` para `0.2.0` ou `1.0.0`.
- O número inteiro depois do `+` em `pubspec.yaml` (ex.: `0.1.0+13`) é o `versionCode` do Android. Ele sobe exatamente `+1` a cada nova versão lançada e nunca pode diminuir, para permitir instalar o APK por cima da versão anterior no celular.

## 2. Quando a versão sobe

- Uma versão só é lançada quando entra na `main` (merge), momento em que o workflow cria a tag `v0.1.X` e a Release oficial com `Timberfall.apk`.
- Um mesmo PR aberto pode reunir vários pedidos e vários commits. Enquanto o PR não entrar na `main`, todos contam como a mesma versão em aberto: cada mudança nova entra apenas como item adicional no changelog dessa versão, sem alterar o número.
- **Antes de mexer no número**: consulte a última tag `v0.*` (`git fetch --tags && git tag -l 'v0.*'`) e o `pubspec.yaml` da branch atual:
  - Se a versão do `pubspec.yaml` **ainda não tem tag `v0.*`**, ela já é a versão aberta: mantenha o número e só acrescente no changelog.
  - Se a versão do `pubspec.yaml` **já tem tag `v0.*`**, abra a próxima (`0.1.<última+1>+<versionCode_da_main+1>`) e adicione uma nova seção no topo do changelog.

## 3. Onde a versão mora

- A versão é definida em um único lugar: `pubspec.yaml` (`version: 0.1.X+N`), acompanhada pelo título e pelo topo do changelog em `README.md`.
- `android/app/build.gradle`, `tool/package_android.sh` e `.github/workflows/flutter.yml` leem automaticamente do `pubspec.yaml` e do `README.md`. Nunca volte a fixar números de versão manualmente nesses arquivos.
- Não altere `applicationId` (`com.sabor.royale`) nem a chave de assinatura em `android/dev-signing/`.

## 4. Formato de PR, `README.md` e Release

- Título do PR, título `# ...` do `README.md`, entrada mais recente do changelog (`### v0.1.X — Nome (AAAA-MM-DD)`) e título da Release devem bater exatamente no formato:
  `v0.1.X — Nome`
  onde `Nome` descreve a mudança principal em **2 a 4 palavras**. Se entrarem mais mudanças no mesmo PR, o nome pode ser ajustado desde que PR, `README.md` e Release continuem iguais.
- É proibido usar termos como `"versão não oficial"`, `"não oficial"`, `"rascunho"`, `"draft"` ou `"Passo"` em títulos de PR, `README.md` ou Release.
- O `README.md` mantém apenas, nesta ordem: número e nome da versão, `## O que é o jogo` (somente o que existe no código, sem texto técnico), link `Baixar APK mais recente` (`https://github.com/Coca69643/Sabor-Fortnite/releases/latest/download/Timberfall.apk`) e `## Changelog` com data `AAAA-MM-DD` em português simples. Notas técnicas ficam em `docs/DESENVOLVIMENTO.md`.
- No `## Changelog`, a data `AAAA-MM-DD` da versão em aberto deve ser a **data do último commit do PR**, e os itens devem falar **somente do que mudou no jogo** (sem mudanças de README/repositório e sem prometer comportamento não testado).

## 5. O que o CI confere (`tool/check_version.py`)

- `pubspec.yaml`, metadados reais do APK (`versionName`, `versionCode` e `com.sabor.royale`), título do `README.md`, topo do changelog e título do PR precisam coincidir.
- Em PRs, a versão precisa ser a próxima após a maior tag `v0.*` (`0.1.0` se não houver nenhuma) e o número após `+` precisa ser exatamente o `versionCode` da `main` + 1.
- No push para a `main`, o job separado de Release falha sem sobrescrever nada caso a tag ou Release já exista.
