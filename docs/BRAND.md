# ZERIVOLT — identidade da versão Android 0.2

Nome adotado no produto: **ZERIVOLT**, pronúncia sugerida “zéri-volt”.
Neologismo que evoca energia e velocidade sem reaproveitar nomes de franquias.
Tema: exploradores de cristais numa ilha tomada por uma tempestade elétrica.
Paleta: azul-noite, ciano elétrico, violeta e ouro quente. Emblema: cristal
facetado alado cortado por uma descarga dourada; arte original gerada em Pillow.

## Pesquisa exploratória (04/12/2026)

Referências de concisão/ritmo: T3 Arena, Bullet Echo e Farlight 84 — referências
de naming, não fontes de assets ou logos. [1](https://www.pocketgamer.com/android/best-battle-royale-games-android/)

A primeira candidata, Veltraz, foi descartada: há usos comerciais e registro
publicado em outra categoria. [2](https://veltraz.com/)
[3](https://app.jumbomark.com/tmgs/2610420/list?page=4)

A busca web exata por “Zerivolt” não revelou um jogo homônimo nos resultados
retornados; apareceu uma discussão técnica sem relação com jogos.
[4](https://it.hobby.fai-da-te.narkive.com/sxyA4ddS/balun-passivi)
**Isso NÃO comprova disponibilidade jurídica.** Antes de publicar/comercializar,
consultar INPI, lojas, domínios e registros internacionais nas classes relevantes
com profissional de propriedade intelectual. Não se reivindica marca registrada.

## Geração reproduzível do ícone (somente Android)

`python3 -m pip install Pillow && python3 tool/generate_icons.py`

Fonte 1024²: `assets/branding/zerivolt-icon-1024.png`. Legacy mipmaps em cinco
densidades; foreground transparente com safe zone e background vetorial em
`mipmap-anydpi-v26/ic_launcher.xml`. Nenhum arquivo em `ios/` é alterado.
