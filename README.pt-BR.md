![Vicemon](images/cover.png)

# Vicemon (beta)

[English](README.md) | **Português**

---
☕ **[ME PAGUE UM CAFÉ](https://buymeacoffee.com/marcelohcoe)**

Se você gosta do Vicemon, pode me pagar um café para apoiar o meu trabalho. É opcional: o mod é grátis, sempre vai ser, e doar não libera nada a mais.

---

Encontre, capture e batalhe com criaturas originais em Leonida. O mod é gratuito e está em beta.

Qualquer ajuda ou colaboração é bem-vinda: erros, ideias, traduções, criaturas, arte e código. Ao relatar um erro, diga o que estava fazendo e anexe o `vise.log`.

| Batalha | Menu da batalha |
|:---:|:---:|
| ![Batalha](images/battle.jpg) | ![Menu da batalha](images/battle-menu.jpg) |

| Roda de criaturas | Nome, nível e vida no mundo | Mira |
|:---:|:---:|:---:|
| ![Roda de criaturas](images/wheel.jpg) | ![Um Trovorn selvagem](images/tags.jpg) | ![Mira](images/aim.jpg) |

![Todas as páginas do app Vicemon (prévia da interface)](images/app.png)

## Instalar

1. Tenha o GTA VI 1.0.2.1 e o [VISE](https://github.com/letilav0/VISE) com o plugin `vise-luau.asi`, e `enable_luau_watch = true` no `vise.ini`.
2. Faça uma cópia do seu save.
3. Baixe o zip da [última versão](../../releases/latest) e extraia.
4. Copie a pasta `scripts` para a pasta onde fica o `vise.ini`. Se o Windows perguntar sobre `world_nav.luau` ou `npc_director.luau`, mantenha os que você já tem.
5. Abra o jogo e carregue o modo história.

Para atualizar, copie a pasta `scripts` nova por cima, mas mantenha o seu `vicemon_custom.json`.

## Como jogar

| Ação | Controle | Teclado |
| --- | --- | --- |
| Pegar ou guardar o Frasco Lume | LB/L1 + seta para baixo | K |
| Mirar e arremessar: segure para ver o arco, solte para arremessar | X / Quadrado | X |
| Mirar como na granada: segure para ver o arco e ataque para arremessar | LT/L2 + RT/R2 | Botão direito + esquerdo do mouse |
| Chamar de volta, com o animal no chão | RT/R2 (ou X / Quadrado) | Botão esquerdo do mouse (ou X) |
| Próxima criatura ou a anterior | setas esquerda e direita | setas esquerda e direita |
| Roda de criaturas | segure a seta esquerda ou direita, aponte com o analógico direito e solte (LT / RT: página) | segure a seta esquerda ou direita, aponte com W A S D e solte (Q / E: página) |
| Menu da batalha | setas, A / X (PlayStation) e B / Círculo | setas, Enter e Backspace |
| Mostrar as coordenadas de onde você está | | F7, com o frasco na mão |

- O arco fica verde e mostra o nome quando vai acertar um animal que pode batalhar. Ele conhece o chão, muros baixos, pessoas e animais. Paredes altas ele não vê: o frasco bate nelas e para ali.
- Acertou um animal: começa a batalha. Acertou o mapa ou uma pessoa: a criatura fica no chão.
- Neon vence Mangue, Mangue vence Tempestade, Tempestade vence Neon.
- Quanto menos vida a criatura selvagem tem, maior a chance do "Jogar frasco vazio".
- Fora da batalha, tiro, soco e carro tiram a vida da criatura selvagem. Com menos vida fica mais fácil capturar. Se a vida acabar, ela morre e não dá mais para capturar.
- As criaturas selvagens são os animais do próprio jogo, e reagem como o jogo manda.
- Animais de missões e de outros mods (os do Paws & Found, por exemplo) não entram em batalha.

## App no celular

Na tela inicial do celular, aperte para baixo na última fileira: o Vicemon aparece na página seguinte. Para voltar, aperte para cima na primeira fileira. Com o celular aberto, o mesmo comando do frasco (LB/L1 + seta para baixo, ou K) abre o app direto.

- **Coleção:** suas criaturas, com vida, experiência, atributos e golpes. Escolha qual vai no frasco.
- **Diário:** todas as criaturas dos JSON. Ele lembra onde você viu cada uma, e o botão marca no mapa o lugar mais próximo (aperte de novo para tirar).
- **Tipos:** vantagens, fraquezas e todos os golpes de cada tipo, com força e precisão. Inclui os golpes do seu JSON.
- **Ajustes:** liga e desliga o nome, o nível e a vida em cima das suas criaturas e das selvagens.

| Ação | Controle | Teclado |
| --- | --- | --- |
| Mover | setas | setas |
| Trocar de aba | LB / RB ou setas para os lados | Q / E ou setas para os lados |
| Escolher | A / X (PlayStation) | Enter |
| Voltar | B / Círculo | Backspace |

## Criar as suas criaturas (JSON)

Pasta: `scripts\.data`

- `vicemon_custom.json`: é o seu. Escreva aqui.
- `vicemon_base.json`: as 6 que já vêm, a lista de golpes, as regiões e os ajustes. Serve de exemplo.

O mod lê os dois quando o jogo abre. Se o mesmo `id` estiver nos dois, vale o seu. Exemplo completo:

```json
{
  "moves": [
    { "id": "bico_turbo", "name": "Bico Turbo", "type": "storm", "power": 55, "accuracy": 92 }
  ],
  "regions": [
    { "id": "minha_praia", "x": -3066, "y": -3686, "radius": 400 }
  ],
  "creatures": [
    {
      "id": "patonauta",
      "name": "Patonauta",
      "model": "crb_duck_pekinamerican_m_00",
      "image": "patonauta.png",
      "type": "storm",
      "color": [255, 220, 90],
      "hp": 55, "attack": 52, "defense": 45, "speed": 66,
      "capture_difficulty": 4,
      "moves": [
        { "level": 1, "move": "scuffle" },
        { "level": 4, "move": "bico_turbo" }
      ],
      "spawn": { "regions": ["minha_praia"], "time": "day", "chance": 25, "level_min": 2, "level_max": 6 }
    }
  ]
}
```

### Campos da criatura

| Campo | O que é |
| --- | --- |
| `id` | Nome interno, sem espaços. Não mude depois de capturar uma, ou ela some da coleção até o `id` voltar. |
| `name` | Nome do mascote. Pode ser um texto ou `{ "pt": "...", "en": "..." }`. |
| `model` | Nome de um animal que o jogo já tem (lista em `scripts\lib\vicemon_animals.luau`). Pode ser uma lista: usa o primeiro que existir. |
| `image` | PNG quadrado (512 x 512 fica bom) na pasta `scripts\vicemon_ui`. Sem imagem, aparece um círculo com a cor da criatura. |
| `type` | `neon`, `storm`, `mangrove` ou `wild`. |
| `color` | Cor da luz: vermelho, verde e azul, de 0 a 255. |
| `hp`, `attack`, `defense`, `speed` | Força no nível 1. As que já vêm ficam entre 24 e 92. |
| `capture_difficulty` | De 1 (fácil) a 10 (muito difícil). |
| `moves` | Golpe e nível em que aprende. Usa os 4 mais recentes. |
| `spawn.regions` | Lista de regiões, ou `["any"]` para o mapa todo. |
| `spawn.time` | `any`, `day` (6h às 20h) ou `night`. |
| `spawn.chance` | Peso no sorteio: 20 aparece o dobro de 10. Com 0, não aparece sozinha. |
| `when_hurt` | Opcional. `fight` (ataca você) ou `flee` (foge) quando é ferida fora da batalha. Sem isso, o tipo de animal decide. |
| `matches` | Opcional. Começo do nome de outros animais do jogo que viram esta criatura quando você acerta neles, como `["crb_duck_"]`. |
| `evolves_to`, `evolves_at` | Opcional. `id` da criatura em que se transforma, e o nível. |

### Golpes

`power` de 0 a 200, `accuracy` de 1 a 100. Opcional: `effect` (`heal`, `attack_up`, `defense_up`, `attack_down`, `defense_down`) com `amount` em %.

### Criaturas criadas pelo mod

Estão desligadas por enquanto: as selvagens são os animais do próprio jogo, com o movimento deles. Para ligar, ponha `"settings": [{ "id": "main", "create_wild": true }]` no `vicemon_custom.json`. Só assim valem as regiões, `spawn.time`, `spawn.chance` e `when_hurt`. O nível mínimo e o máximo valem sempre.

### Regiões que já existem

`vice_city`, `keys`, `south_coast`, `grassrivers`, `port_gellhorn`, `west_coast`, `kalaga`. São círculos aproximados. Uma região sua pode ter `name`, que aparece no Diário. Para criar uma, vá até o lugar, aperte F7 com o frasco na mão e use o x e o y que aparecem.

### Limites

- **Modelo 3D novo ainda não funciona.** O campo `model` só aceita animais do jogo. O VISE converte objetos parados, mas não achei um caminho pronto para um animal novo com esqueleto e animação.
- Cada arquivo aceita até 64 KB, com uns 1.000 valores ao todo: cerca de 25 criaturas.
- Vírgula ou aspas fora do lugar fazem o arquivo inteiro ser ignorado, e o jogo avisa na tela. Um erro numa criatura só tira aquela criatura. O motivo fica no `vise.log`, nas linhas "Vicemon: JSON".

## Créditos

VISE e o kit de interface (MIT), phone-kit de dazacode (MIT), fonte Roboto (Apache 2.0), nomes de animais de DurtyFree/gta-vi-data-dumps, coordenadas de referência do exemplo leonida_tour do VISE (MIT). Criaturas, nomes, golpes, textos e desenhos: originais deste mod.
