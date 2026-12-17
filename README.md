# Caderno Offline

**Navegação** · [Implementado na primeira versão](#implementado-na-primeira-versão) · [Como executar](#como-executar) · [Testes](#testes) · [Código e estudo](docs/ENGENHARIA_REVERSA.md)

Anotações em Markdown com busca, armazenamento local e exportação.

## Implementado na primeira versão

**Dart — núcleo executável de domínio.** Busca textual em arquivos Markdown locais, ignora links e outros formatos e exporta títulos e nomes das notas em JSON.

## Como executar

Instale Dart SDK 3.5 ou compatível. Não há pacotes externos. Os comandos abaixo partem da raiz do repositório.

```sh
dart run bin/main.dart examples/notas engenharia
```

## Testes

```sh
dart run bin/main.dart --self-test
```

Execute também `dart analyze bin` para verificar o código. O GitHub Actions repete as duas verificações com Dart 3.5.4.

## Arquitetura em um mapa

<!-- gitdiagram:inicio -->
[![GitDiagram — arquitetura interativa](https://gitdiagram.com/juniordev830/caderno-offline/diagram.png)](https://gitdiagram.com/juniordev830/caderno-offline)

[Explorar arquitetura interativa no GitDiagram](https://gitdiagram.com/juniordev830/caderno-offline). A imagem acompanha a versão gerada no serviço; o Mermaid abaixo mantém um mapa local versionado.
<!-- gitdiagram:fim -->

```mermaid
%%{init: {"theme":"base","themeVariables":{"primaryTextColor":"#17243b","lineColor":"#8a72aa","edgeLabelBackground":"#f4f0fa","tertiaryTextColor":"#17243b"},"flowchart":{"curve":"basis","nodeSpacing":24,"rankSpacing":36}}}%%
flowchart TD
    Pessoa["Pessoa no terminal"] --> CLI["bin/main.dart · comandos e argumentos"]
    CLI --> Livro["bin/notebook.dart · busca, edição e backup"]
    Livro -->|lê e grava| Notas["Pasta local de notas Markdown"]
    Livro -->|exporta ou importa| Backup["Backup JSON versionado"]
    CLI -->|filtra e pagina| Saida["Saída no terminal · JSON ou Markdown"]
    classDef blue fill:#e5edff,stroke:#7893c0,color:#17243b
    classDef green fill:#e1f2e8,stroke:#6a9c80,color:#17243b
    classDef peach fill:#faeadb,stroke:#b18b67,color:#17243b
    classDef rose fill:#f6e2ee,stroke:#b483a4,color:#17243b
    class Pessoa,CLI blue
    class Livro green
    class Notas,Backup rose
    class Saida peach
```

A [CLI](bin/main.dart) encaminha os comandos ao [caderno](bin/notebook.dart),
que mantém as notas na pasta indicada. O backup é separado; as consultas
imprimem o resultado sem publicar nada na rede.

## Organização e limites

A interface de linha de comando está em `bin/main.dart`, as operações do caderno em `bin/notebook.dart` e os cenários de teste em `bin/notebook_test.dart`. Os dados de `examples/notas/` são fictícios.

Busca apenas a pasta imediata e ignora maiúsculas, acentos do português e espaços nas pontas do termo. Por exemplo, `programacao` encontra `Programação`.

A proposta completa de evolução está em `ARQUITETURA.md`. As tecnologias propostas nessa arquitetura não devem ser interpretadas como dependências já implementadas.

Licença: ainda não definida.

## Caderno offline ampliado

A busca original foi preservada. A nova classe `Notebook` oferece CRUD de
notas Markdown, títulos, tags, paginação, estatísticas e backup JSON versionado.
Tags no formato `#nome` aceitam de **2 a 32** caracteres ASCII (`A-Z`, `a-z`,
`0-9`, `_` e `-`). Hashtags maiores são ignoradas por completo, sem truncar a
tag e sem gerar resultados incorretos na busca.

```sh
dart run bin/main.dart --self-test
dart run bin/main.dart --notes-list examples/notas
dart run bin/main.dart --notes-list examples/notas --offset 0 --limit 20
dart run bin/main.dart --notes-search examples/notas engenharia
dart run bin/main.dart --notes-tag examples/notas estudo
dart run bin/main.dart --notes-search examples/notas engenharia --offset 0 --limit 20
dart run bin/main.dart --notes-search examples/notas engenharia --tag estudo --limit 20
dart run bin/main.dart --notes-stats examples/notas
dart run bin/main.dart --notes-export examples/notas > backup.json
dart run bin/main.dart --notes-import-preview examples/notas backup.json
dart run bin/main.dart --notes-import examples/notas backup.json
dart run bin/main.dart --notes-create examples/notas nova nota.md
dart run bin/main.dart --notes-update examples/notas nova nota-editada.md
dart run bin/main.dart --notes-read examples/notas nova
dart run bin/main.dart --notes-delete examples/notas nova
```

Para consultar uma nota por ID sem devolver o corpo em JSON, use
`--notes-read PASTA ID --metadata-only`. A saída inclui ID, título, tags e
data de modificação; título e tags ainda podem conter dados privados.
O modo não modifica a nota nem abre as outras notas da pasta.

Use `--notes-read PASTA ID --markdown` para recuperar uma única nota como
Markdown, sem o envelope JSON, preservando BOM UTF-8, CRLF e a presença ou
ausência de quebra de linha final. Redirecione para um arquivo fora do
caderno, por exemplo `> copia-da-nota.md`, sem usar o arquivo original como
destino. Sem a opção, o comando continua retornando JSON.

`--notes-stats` e `--notes-export` abrangem o caderno inteiro: recebem
apenas a pasta e rejeitam opções extras, sem gerar saída parcial.

Em `--notes-stats`, o campo `bytes` soma os bytes UTF-8 armazenados nas
notas Markdown, incluindo a marca BOM quando existir. A consulta não altera
as notas nem lê arquivos de outras extensões.

Busca e tag aceitam `--offset N` (a partir de 0) e `--limit N` (1 a 1000).
Sem opções, retornam até 100 notas em ordem de ID. A listagem, por sua vez,
continua retornando todas as notas sem opções. Ao usar uma ou ambas as opções
de paginação na listagem, o limite padrão é 100, a ordem é por ID e apenas o
conteúdo das notas da página é lido. Uma página além do fim retorna `[]`.

Para listar sem incluir o corpo das notas, acrescente `--metadata-only` **ao
final** do comando `--notes-list`, por exemplo:
`dart run bin/main.dart --notes-list examples/notas --limit 20 --metadata-only`.
A saída ainda inclui IDs, títulos, etiquetas e datas; confira esses campos
antes de compartilhar. O comando mantém a ordenação e a paginação, lê as
notas para obter títulos e etiquetas e não altera seus arquivos.
Como último argumento, `--metadata-only` também funciona em `--notes-search`
e `--notes-tag`, preservando filtros e paginação. A busca ainda lê o corpo
local para encontrar correspondências, mas não o inclui na saída.

Os IDs aceitam apenas letras, números, hífen e underscore. Caminhos com `../`,
links simbólicos e arquivos não Markdown são rejeitados ou ignorados.
A gravação usa arquivo temporário e renomeação atômica. Os comandos de
criação e edição preservam o BOM UTF-8 e as quebras de linha da fonte. O
limite de 1 MB é aplicado ao arquivo original, incluindo o BOM.
A API também rejeita Unicode inválido antes de criar ou atualizar notas,
para não alterar silenciosamente o texto salvo. O backup JSON
verifica todos os registros antes de iniciar a importação e não sobrescreve
notas existentes por padrão. Para conferir a capacidade, criação e importação contam os arquivos de notas sem abrir seu conteúdo. Uma nota ilegível não impede gravar outra, continua contando para o limite e não é sobrescrita. A leitura, a listagem completa e a exportação ainda sinalizam o problema.

**Limitações:** armazenamento local, sem sincronização remota, autenticação
ou criptografia. Até 1 MB por nota e 10 mil notas por caderno; a busca
considera apenas a pasta imediata e ignora maiúsculas, acentos do português e espaços nas pontas do termo.
A importação não oferece transação entre múltiplos arquivos
em caso de falha do sistema operacional.

Os testes incluem busca, CRUD, Unicode, tags, paginação, backup, validação
de entrada e proteção contra travessia de diretórios e links simbólicos.

## Prévia de importação

`--notes-import-preview` informa a quantidade de notas novas e em conflito,
se o total cabe no caderno e se o backup pode ser importado sem sobrescrita.
A prévia não devolve conteúdo nem altera arquivos. A importação real repete as
verificações. Veja a [especificação da prévia](docs/SPEC-PREVIA-IMPORTACAO.md).

Se uma importação foi interrompida, acrescente `--skip-identical` depois do
arquivo de backup na prévia ou na importação. O modo pula notas exatamente
iguais sem alterar seus arquivos e recusa o backup inteiro se algum conteúdo
no mesmo ID for diferente. Feche outros processos de edição antes de retomar.
Veja os [critérios da retomada](docs/SPEC-IMPORTACAO-RETOMAVEL.md).

Novos backups preservam o BOM UTF-8 e as quebras de linha das notas Markdown. A prévia e a
importação recusam conteúdo com Unicode incompleto antes de gravar qualquer nota.
Se uma cópia antiga foi exportada sem o BOM que existia na nota, gere um novo
backup da pasta de origem antes de usar `--skip-identical`. O modo continua
exigindo que os bytes sejam iguais.

## Importação de backup com limite seguro

A opção explícita `overwrite: true` permite substituir notas já existentes, mas **não ignora o máximo de 10.000 notas**. Antes de qualquer escrita, o importador conta os IDs novos e rejeita um backup que estouraria esse teto, preservando os arquivos atuais. Os testes incluem importações com mais de 10 mil IDs, colisões válidas e ausência de gravação parcial quando a quantidade excede o limite.

## Documentação de desenvolvimento

O [guia de validação e evolução](docs/GUIA_DE_VALIDACAO.md) registra o estado atual, os testes e os próximos incrementos deste projeto.

### Links internos e referências reversas (incremento em revisão)

O comando `dart run bin/main.dart --notes-backlinks examples/notas ID` encontra notas que contêm o texto `[[ID]]` apontando para uma nota existente. Ele não segue caminhos arbitrários, não acessa a internet e não modifica arquivos. Esta versão detecta apenas IDs simples e não faz parsing completo de Markdown (referências dentro de blocos de código podem aparecer como links).

Sem opções o comando devolve todas as fontes. Para paginar por ID, use
`dart run bin/main.dart --notes-backlinks examples/notas ID --offset 20 --limit 20`.
O deslocamento conta apenas notas que apontam para o alvo, uma vez por nota.
Ao usar uma opção de paginação, o limite padrão é 100 (máximo de 1000).
A busca ainda verifica se todas as notas são legíveis, mesmo após completar a página.

Execute `dart run bin/main.dart --self-test` para validar também os cenários de backlinks.

### Verificar os links que saem de uma nota

Acrescente `--missing-only` após o ID para listar apenas referências cujo
destino não existe no caderno. Sem destinos ausentes, a saída é `[]`.

Use `dart run bin/main.dart --notes-link-audit PASTA` para conferir links
quebrados no caderno inteiro. A saída mostra quantas notas foram verificadas,
quantas têm links sem destino e quantos pares únicos de origem e destino
estão quebrados. A operação lê as notas, mas não divulga seus nomes ou
conteúdo e não altera arquivos.

Use `dart run bin/main.dart --notes-links PASTA ID` para listar as referências
simples `[[ID]]` da nota de origem. O JSON inclui apenas `id` e `exists`,
sem repetições e na ordem em que os destinos aparecem pela primeira vez.
Uma nota sem referências simples retorna `[]`. Se a origem não existir,
o comando retorna erro sem emitir JSON.

Somente a nota de origem é lida. `exists` indica que o destino é um arquivo
Markdown regular no mesmo caderno, não que seu conteúdo seja válido. Pastas,
links simbólicos e destinos ausentes aparecem com `exists: false`. Como nos
backlinks, o comando não interpreta caminhos, seções, apelidos ou a estrutura
do Markdown; referências simples em blocos de código podem aparecer.

## Código e roteiro de estudo

Como garantir que uma edição incompleta não comprometa a nota armazenada? O [guia de engenharia reversa](docs/ENGENHARIA_REVERSA.md) reúne o mapa dos módulos e uma pergunta técnica baseada no projeto.

Mantido por [João Junior](https://github.com/juniordev830).
