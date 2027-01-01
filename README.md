# Caderno Offline

**Navegação** · [Implementado na primeira versão](#implementado-na-primeira-versão) · [Como executar](#como-executar) · [Testes](#testes) · [Código e estudo](docs/ENGENHARIA_REVERSA.md)

Anotações em Markdown com busca, armazenamento local e exportação.

## Implementado na primeira versão

**Dart — CLI funcional, sem dependências externas.** Busca, edição, etiquetas, paginação, auditoria de referências e backup local de notas Markdown. Não é ainda um aplicativo Flutter.

## Como executar

Instale Dart SDK 3.5 ou compatível. Não há pacotes externos. Os comandos abaixo partem da raiz do repositório. Sucesso retorna código 0; comando inválido ou falha retorna 2.

```sh
dart run bin/main.dart examples/notas engenharia
```

Para experimentar sem editar os exemplos, em Bash:

```sh
demo=$(mktemp -d)
mkdir "$demo/notas" "$demo/restaurado"
printf '# Engenharia\nProgramação #estudo\n' > "$demo/entrada.md"
dart run bin/main.dart --notes-create "$demo/notas" aula "$demo/entrada.md"
dart run bin/main.dart --notes-search "$demo/notas" programacao --tag estudo --metadata-only
dart run bin/main.dart --notes-export "$demo/notas" > "$demo/backup.json"
dart run bin/main.dart --notes-import-preview "$demo/restaurado" "$demo/backup.json"
dart run bin/main.dart --notes-import "$demo/restaurado" "$demo/backup.json"
dart run bin/main.dart --notes-read "$demo/restaurado" aula --markdown
```

A restauração usa uma pasta nova; os arquivos de origem permanecem intactos.
O backup é texto JSON e contém as notas: guarde-o em um local de confiança.

## Candidato CLI local 0.1.0

A receita cria um ZIP determinístico com os três arquivos Dart, o pubspec,
[guia de uso](docs/USO_CANDIDATO.md) e manifesto SHA-256. Não inclui SDK,
notas, backups, exemplos de dados ou credenciais. Execute com Dart 3.5.4
instalado separadamente e Python 3 para construir/testar o pacote:

```sh
mkdir -p build
python3 scripts/package_cli.py build/caderno-offline-0.1.0.zip
python3 tests/test_candidate.py
python3 scripts/benchmark_cli.py
```

O empacotador rejeita fontes não regulares, links simbólicos ou múltiplos
links físicos, limita cada fonte a 2.000.000 bytes e reconfere o conjunto
completo antes de publicar o ZIP temporário por link físico exclusivo.
O destino deve ser novo, em sistema de arquivos que suporte links físicos.
Use checkout e destino confiáveis: não é um snapshot atômico.
O teste extrai dois ZIPs byte a byte iguais, confere os hashes, recusa
sobrescrita e executa criação, consulta, exportação, prévia e restauração
com dados sintéticos. Também compila o código extraído e executa 20 processos
independentes tentando criar o mesmo ID: apenas um pode ter sucesso; a nota
gravada deve corresponder exatamente à entrada vencedora. Não há licença autoral declarada nem autorização de
distribuição comercial. Em Linux e macOS, a CLI usa `chmod 600` nas notas temporárias antes de
publicá-las (criação, edição e importação); se falhar, não publica aquela nota.
Use `umask 077` para backups em diretórios privados; Windows requer ACLs
adequadas. Notas não regravadas conservam suas permissões. O backup permanece em claro.
O SDK Dart tem configuração própria de telemetria; para desativá-la use
`dart --disable-analytics` antes de executar a CLI. Nenhuma nota é enviada
pela aplicação.

Medição local de referência (Linux x86-64, Dart 3.5.4, 24/12/2026):
busca por termo com página de 20 metadados, incluindo inicialização Dart
e leitura/validação das notas, 2 aquecimentos e 5 amostras seriais:

| Notas | Mediana (ms) | Máximo (ms) |
| ---: | ---: | ---: |
| 100 | 519,92 | 586,71 |
| 1.000 | 586,32 | 867,24 |
| 5.000 | 850,77 | 915,87 |

Não é teste de concorrência, uso de memória ou garantia de desempenho.

## Testes

```sh
dart run bin/main.dart --self-test
```

Execute também `dart analyze bin` para verificar o código. O GitHub Actions repete as duas verificações com Dart 3.5.4.

<!-- mapa-arquitetura: referencia-2026-12-17 -->
## Arquitetura em um mapa

```mermaid
flowchart TD
    subgraph MAPA["Fluxo do projeto"]
        A("Pessoa no terminal")
        B("CLI, busca legada, filtros e contagens de busca, backlinks e panorama de links<br/>bin/main.dart")
        C("Validação de notas, seleção e backup 16 MB<br/>bin/notebook.dart")
        G("Bloqueio exclusivo de gravação<br/>.caderno-offline.lock")
        D("Notas Markdown locais<br/>modo 0600 ao gravar em Linux/macOS")
        E("Backup JSON versionado<br/>erros sem trechos das notas")
        F("Saída JSON, contagens ou Markdown<br/>diagnósticos de acesso sem caminho")
        P("Empacotamento de fontes permitidas<br/>scripts/package_cli.py")
        Z("ZIP e SHA-256<br/>coleta estável verificada")
        P -->|"limita leitura, reconfere conjunto e publica exclusivamente"| Z
        A -->|"chama comando"| B
        B -->|"consulta ou atualiza o caderno"| C
        C -->|"lê"| D
        C -->|"reserva antes de alterar"| G
        G -->|"grava ou exclui; libera ao fim"| D
        C -->|"exporta tudo ou seleção; valida e restaura"| E
        B -->|"formata resultados"| F
    end
    classDef entrada fill:#f1f3ff,stroke:#8b80ad,color:#222440;
    classDef resultado fill:#e6f4ea,stroke:#82a993,color:#20362b;
    class A,B,C,G,P entrada;
    class D,E,F,Z resultado;
    style MAPA fill:#e4e8fb,stroke:#9b8cba,color:#232642;
    linkStyle default stroke:#51466e,stroke-width:2px;
```

A [CLI](bin/main.dart) encaminha os comandos ao [caderno](bin/notebook.dart),
que mantém as notas na pasta indicada. O backup é separado; as consultas
imprimem o resultado sem publicar nada na rede.

## Organização e limites

A interface de linha de comando está em `bin/main.dart`, as operações do caderno em `bin/notebook.dart` e os cenários de teste em `bin/notebook_test.dart`. Os dados de `examples/notas/` são fictícios.

Busca apenas a pasta imediata e ignora maiúsculas, acentos do português e espaços nas pontas do termo. Por exemplo, `programacao` encontra `Programação`.

A [arquitetura implementada](ARQUITETURA.md) distingue a CLI atual das possibilidades de evolução móvel.

Licença: ainda não definida.

## Caderno offline ampliado

A busca original foi preservada. A classe `Notebook` oferece criação, consulta, atualização e exclusão (CRUD) de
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

`--notes-stats` e `--notes-export` abrangem o caderno inteiro, sem paginação.
A exportação recebe apenas a pasta; estatísticas aceitam somente a opção
opcional `--summary-only`. Argumentos não reconhecidos são recusados sem saída parcial.

Para recuperar ou compartilhar somente notas explicitamente escolhidas, use
`--notes-export-selected PASTA ID [ID ...]`. O backup mantém o mesmo formato
JSON versionado e pode ser restaurado com os comandos de importação existentes:

```sh
dart run bin/main.dart --notes-export-selected examples/notas aula > selecao.json
```

Informe IDs exatos existentes (inclusive maiúsculas/minúsculas), de 1 a 10.000,
sem duplicar. A ordem da saída é por ID, independentemente da ordem de entrada.
Notas não selecionadas não têm o conteúdo aberto, inclusive quando ilegíveis.
IDs inválidos, ausentes, links, notas selecionadas ilegíveis ou backup acima do
limite recusam toda a exportação, sem JSON parcial. A seleção não inclui
automaticamente destinos de links entre notas; para restaurar um conjunto
autossuficiente, escolha também os destinos necessários. O JSON ainda contém
todo o texto das notas selecionadas; revise antes de compartilhar.

Em `--notes-stats`, o campo `bytes` soma os bytes UTF-8 armazenados nas
notas Markdown, incluindo a marca BOM quando existir. A consulta não altera
as notas nem lê arquivos de outras extensões. Para devolver somente contagens
sem revelar nomes de tags, use:
```sh
dart run bin/main.dart --notes-stats examples/notas --summary-only
```
O JSON inclui `notes`, `bytes`, `distinctTags` (tags diferentes) e
`notesWithTags` (notas com pelo menos uma tag), sem IDs, títulos, corpos
ou rótulos de tags. Tags repetidas não aumentam o total de tags diferentes.
A consulta ainda lê todas as notas e recusa entradas ilegíveis; as contagens
podem revelar atividade, portanto não garantem anonimato.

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
e `--notes-tag`, além de `--notes-backlinks`, preservando filtros e paginação. A busca ainda lê o corpo
local para encontrar correspondências, mas não o inclui na saída.

Para compartilhar apenas a quantidade total de notas correspondentes, use
`--count-only` como último argumento (sem paginação ou `--metadata-only`):
`dart run bin/main.dart --notes-search examples/notas engenharia --tag estudo --count-only`
ou `dart run bin/main.dart --notes-tag examples/notas estudo --count-only`.
O resultado é JSON `{"matches": N}`, sem IDs, títulos, etiquetas ou conteúdo.
A contagem inclui todas as correspondências, mesmo além do limite padrão de 100;
valida todas as notas e não modifica arquivos. Contagens podem revelar atividade.

Os IDs aceitam apenas letras, números, hífen e underscore. Caminhos com `../`,
links simbólicos e arquivos não Markdown são rejeitados ou ignorados.
A pasta do caderno e todos os seus diretórios ancestrais devem ser caminhos
reais, sem links simbólicos. Isso vale também para o comando de busca legado
(`PASTA TERMO`). Selecione a pasta real em vez de um atalho. Essa
checagem não garante proteção contra alterações concorrentes do sistema de arquivos.
As fontes explícitas de Markdown e JSON devem ser arquivos regulares, sem
link simbólico final; FIFO e outros arquivos especiais são recusados antes
da leitura, com diagnóstico que não reproduz o caminho privado. Use fontes
em diretórios confiáveis: a inspeção não impede troca concorrente de caminhos.
Falhas de acesso do sistema de arquivos na CLI (por exemplo, nota ou pasta
sem permissão de leitura) retornam código 2 sem reproduzir caminhos, nomes
privados ou detalhes do sistema operacional. Os diagnósticos próprios de
nota ausente e caderno ocupado permanecem específicos. Revise as permissões
localmente; essa proteção não oculta os dados que o comando foi solicitado a
exibir e não substitui o controle de acesso aos arquivos.
A prévia e importação limitam o JSON inteiro a 16 MB (16.000.000 bytes UTF-8),
incluindo escapes e espaços. A exportação aplica o mesmo teto (inclui a quebra
de linha da CLI), sem emitir JSON parcial. O caderno pode conter mais notas
do que cabem em um único backup; exporte seleções menores com
`--notes-export-selected`, sem mover as notas originais.
O processamento ainda usa memória proporcional ao JSON aceito.
Criação, edição, exclusão e importação reservam um marcador vazio
`.caderno-offline.lock` por criação exclusiva antes de verificar conflitos
ou capacidade. Outra gravação pela CLI no mesmo caderno falha com código 2
sem alterar notas nem remover o marcador; aguarde e tente novamente.
A gravação usa um diretório temporário reservado no mesmo sistema de
arquivos e renomeação atômica. Os comandos de
criação e edição preservam o BOM UTF-8 e as quebras de linha da fonte. O
limite de 1 MB é aplicado ao arquivo original, incluindo o BOM.
A API também rejeita Unicode inválido antes de criar ou atualizar notas,
para não alterar silenciosamente o texto salvo. O backup JSON
verifica todos os registros antes de iniciar a importação e não sobrescreve
notas existentes por padrão. Para conferir a capacidade, criação e importação contam os arquivos de notas sem abrir seu conteúdo. Uma nota ilegível não impede gravar outra, continua contando para o limite e não é sobrescrita. A leitura, a listagem completa e a exportação integral ainda sinalizam o problema; a exportação selecionada permite recuperar outras notas válidas.

**Limitações:** armazenamento local, sem sincronização remota, autenticação
ou criptografia. Até 1 MB por nota e 10 mil notas por caderno; a busca
considera apenas a pasta imediata e ignora maiúsculas, acentos do português e espaços nas pontas do termo.
A importação não oferece transação entre múltiplos arquivos
em caso de falha do sistema operacional. O marcador coordena apenas
instâncias desta versão da CLI/API; editores externos, versões anteriores
e trocas maliciosas de caminhos não são coordenados. Consultas e prévias
continuam sem bloqueio de leitura: não representam uma fotografia transacional.

Após desligamento abrupto, o marcador e um diretório `.caderno-write-*`
podem permanecer. **Nunca** remova o marcador enquanto houver qualquer
instância gravando. Se tiver certeza de que todas pararam, preserve uma
cópia do caderno (inclusive dos temporários), verifique as notas e só então
remova o marcador residual vazio para retomar a operação. Não apague
temporários sem conferir se contêm dados recuperáveis.

Os testes incluem busca, CRUD, Unicode, tags, paginação, backup, validação
de entrada, proteção contra travessia de diretórios e links simbólicos,
bloqueio ocupado, preservação de dados e retomada após liberação.

## Prévia de importação

`--notes-import-preview` informa a quantidade de notas novas e em conflito,
se o total cabe no caderno e se o backup pode ser importado sem sobrescrita.
A prévia não devolve conteúdo nem altera arquivos. Campos JSON repetidos no
mesmo objeto, inclusive nomes equivalentes após decodificar escapes, são
recusados antes de restaurar qualquer nota. Se o JSON estiver malformado,
a prévia e a importação falham com código 2, sem imprimir trechos do backup
no diagnóstico e sem gravar notas. A importação real repete as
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

### Links internos e referências reversas

O comando `dart run bin/main.dart --notes-backlinks examples/notas ID` encontra notas que contêm o texto `[[ID]]` apontando para uma nota existente. Ele não segue caminhos arbitrários, não acessa a internet e não modifica arquivos. Esta versão detecta apenas IDs simples e não faz parsing completo de Markdown (referências dentro de blocos de código podem aparecer como links).

Sem opções o comando devolve todas as fontes. Para paginar por ID, use
`dart run bin/main.dart --notes-backlinks examples/notas ID --offset 20 --limit 20`.
O deslocamento conta apenas notas que apontam para o alvo, uma vez por nota.
Ao usar uma opção de paginação, o limite padrão é 100 (máximo de 1000).
A busca ainda verifica se todas as notas são legíveis, mesmo após completar a página.
Para omitir o corpo das notas de origem, acrescente `--metadata-only` ao final,
por exemplo `--notes-backlinks examples/notas ID --limit 20 --metadata-only`.
IDs, títulos, etiquetas e datas continuam presentes; revise-os antes de compartilhar.

Para compartilhar apenas a quantidade de notas que referenciam um alvo, use
`dart run bin/main.dart --notes-backlinks examples/notas ID --count-only`.
A saída JSON é `{"matches": N}`, sem títulos, IDs, tags, corpo ou datas.
Cada nota de origem conta uma vez, ainda que repita o link; autorreferências
são excluídas e o alvo deve existir. Todas as notas válidas do inventário
são lidas e validadas, sem modificá-las. O modo não aceita paginação nem
`--metadata-only`; contagens ainda podem revelar informações sobre o caderno.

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

`--notes-create PASTA ID FONTE.md --metadata-only` e
`--notes-update PASTA ID FONTE.md --metadata-only` omitem o campo `content`
do recibo JSON, sem alterar o Markdown gravado. IDs, títulos, tags e datas
ainda podem conter informações pessoais. Sem a opção, o recibo mantém o
formato anterior e inclui o conteúdo.

## Código e roteiro de estudo

Como garantir que uma edição incompleta não comprometa a nota armazenada? O [guia de engenharia reversa](docs/ENGENHARIA_REVERSA.md) reúne o mapa dos módulos e uma pergunta técnica baseada no projeto.

Mantido por [João Junior](https://github.com/juniordev830).

### Panorama agregado de links

`dart run bin/main.dart --notes-link-overview PASTA` conta notas, notas ligadas a outra nota existente (entrada ou saída), notas isoladas dessa rede, pares direcionados existentes, autorreferências e pares sem destino. Repetições do mesmo par contam uma vez; autorreferências e links ausentes não tornam uma nota conectada. Valida todas as notas antes de imprimir apenas números em JSON, sem mudar os arquivos. Não interpreta toda a sintaxe Markdown, não garante anonimização e não representa uma fotografia atômica de alterações externas simultâneas.
