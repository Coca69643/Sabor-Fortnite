# TIMBERFALL — direção de identidade 2.0

Nome adotado por solicitação explícita para a reformulação diurna do jogo.
**Não foi realizada liberação de marca, busca exaustiva ou registro jurídico de
TIMBERFALL nesta etapa.** Antes de distribuição comercial, verificar INPI,
lojas, domínios, registros internacionais e possíveis conflitos de nome.

## Linguagem visual

- Silhueta de escudo/tabuado branco e machado amarelo-ouro.
- Fundo sólido azul-céu #329BDF, sem preto, degradê ou glow.
- Emblema contido na zona segura adaptativa; mipmaps mdpi a xxxhdpi.
- Menu claro de lona/papel, acentos em madeira/ocre, vegetação verde fosca,
  céu luminoso e horizonte quente. Capacete com viseira, colete e mochila anatômicos, sem silhueta de caixas soltas.
- Atlas de biomas de mundo com transições orgânicas e litoral de areia.
- Texturas originais geradas localmente: grama/terra/madeira/pedra/metal/tecido/pele.
- Céu atmosférico, lagoa e campo energético em GLSL, mantendo o dia fosco de base.
- Tipografia Rajdhani embarcada, licença OFL junto aos arquivos.

`tool/generate_icons.py` desenha a geometria original usando Pillow e valida CRC
dos PNGs com a biblioteca padrão. Só escreve em assets/branding e recursos
Android, nunca em ios/. A imagem fonte é timberfall-icon-1024.png.

O nome anterior permanece apenas em identificadores técnicos necessários para
preservar dados/assinatura (canal nativo, chave de perfil e certificado histórico).
Não aparece como nome ou texto visível da aplicação.
