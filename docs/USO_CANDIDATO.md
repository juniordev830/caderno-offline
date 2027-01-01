# Caderno Offline — candidato CLI 0.1.0

Candidato local em código-fonte Dart 3.5.4, sem pacotes externos. Não contém
SDK, notas, exemplos de dados, backups, credenciais ou executáveis. Ainda
não existe licença autoral declarada: não é autorização de distribuição
comercial. O Dart SDK é instalado separadamente pelo operador.
A construção a partir do checkout recusa fontes não regulares, aliases físicos
ou mudanças detectadas por identidade, tamanho e metadados durante a leitura.
Cada fonte é limitada a 2.000.000 bytes; o conjunto é reconferido antes da
publicação exclusiva de um ZIP temporário por link físico. O destino precisa
ser novo e estar em sistema de arquivos que suporte links físicos.
Use checkout e destino confiáveis; esta verificação não bloqueia escritores
externos nem garante um snapshot atômico das fontes.

Extraia em diretório novo. Confira o SHA-256 de cada entrada, por exemplo,
no Linux: `sha256sum -c SHA256SUMS`. O manifesto verifica integridade,
não autenticidade. Desative a telemetria do SDK com `dart --disable-analytics`. Execute `dart analyze bin` e
`dart run bin/main.dart --self-test`.

## Uso e privacidade

Use uma pasta real (sem links simbólicos), privada e exclusiva para notas.
Forneça fontes Markdown e JSON regulares, sem link simbólico final ou
FIFO; diagnósticos de abertura das fontes não mostram caminhos privados.
Use diretórios confiáveis e backups que caibam na memória local.
Em Unix, antes de criar notas e backups, restrinja permissões:

```sh
umask 077
demo=$(mktemp -d)
mkdir "$demo/notas" "$demo/restaurado"
printf '# Aula fictícia\nExemplo #estudo\n' > "$demo/entrada.md"
dart run bin/main.dart --notes-create "$demo/notas" aula "$demo/entrada.md" --metadata-only
dart run bin/main.dart --notes-search "$demo/notas" exemplo --metadata-only
dart run bin/main.dart --notes-export "$demo/notas" > "$demo/backup.json"
dart run bin/main.dart --notes-import-preview "$demo/restaurado" "$demo/backup.json"
dart run bin/main.dart --notes-import "$demo/restaurado" "$demo/backup.json"
dart run bin/main.dart --notes-read "$demo/restaurado" aula --markdown
```

No Windows, configure ACLs privadas para a conta do operador. A aplicação
não criptografa notas/backup. Em Linux e macOS, o comando `chmod` deve estar
disponível: notas regravadas ou novas recebem modo 0600 antes da publicação;
notas não regravadas permanecem intactas.
A prévia, importação e exportação limitam o JSON inteiro a 16 MB,
incluindo escapes e quebra de linha da CLI. Para exportar apenas uma seleção
ou recuperar notas válidas de um caderno com outras ilegíveis, use
`--notes-export-selected PASTA ID [ID ...]`, fornecendo IDs existentes exatos,
sem repetir. Exemplo: `dart run bin/main.dart --notes-export-selected "$demo/notas" aula`.
O formato JSON permanece compatível com prévia e importação, a seleção não
abre outras notas nem segue links internos automaticamente e não modifica
originais. Não há JSON parcial em caso de erro.
Use `--notes-backlinks PASTA ID --metadata-only` para listar referências
reversas sem o corpo das notas de origem (IDs, títulos, etiquetas e datas
continuam presentes). A opção final também aceita paginação.
Use `--notes-stats PASTA --summary-only` para devolver apenas contagens
de notas, bytes, tags distintas e notas com tags, sem seus rótulos.
A consulta ainda lê todas as notas; contagens podem revelar atividade.
Em buscas por termo ou tag, acrescente `--count-only` ao final para obter
apenas o total JSON `{"matches": N}`, incluindo resultados além de 100, sem
paginação ou metadados. Pode combinar termo e `--tag`; não modifica notas.
`--notes-create PASTA ID FONTE.md --metadata-only` e
`--notes-update PASTA ID FONTE.md --metadata-only` omitem o campo `content`
do recibo JSON, sem alterar o Markdown gravado. IDs, títulos, tags e datas
ainda podem conter informações pessoais. Sem a opção, o recibo mantém o
formato anterior e inclui o conteúdo.

O backup JSON e metadados podem conter informações pessoais; não compartilhe
sem revisar. Não redirecione saída para os originais ou backup existente.
Use armazenamento protegido e retenção adequada. Execute apenas em árvore
confiável sem editores externos concorrentes. A CLI reserva o marcador
vazio `.caderno-offline.lock` durante cada mutação; outra gravação falha com
código 2 e pode ser repetida após a primeira terminar. Consultas e prévias
não são fotografias transacionais. Em desligamento abrupto o marcador e
diretórios `.caderno-write-*` podem sobrar: confirme que todas as gravações
pararam, preserve uma cópia de notas e temporários, confira os dados e só
remova o marcador vazio residual quando não houver escritor ativo. Não
apague temporários sem conferir recuperação. Uma falha durante a importação
pode deixar restauração parcial. Retome com `--skip-identical` após prévia;
essa opção recusa conflitos de conteúdo. Tanto prévia quanto importação
recusam campos JSON repetidos antes de gravar, mesmo com nomes escapados
equivalentes; o diagnóstico não revela os valores.

Atualização: extraia nova versão em outra pasta; valide em caderno fictício.
Conserve os originais, o backup verificado e a versão anterior para reversão.
Nenhuma migração de formato é necessária para essa receita.

Para contar apenas notas que apontam para um alvo existente, use `--notes-backlinks PASTA ID --count-only` (JSON `{"matches": N}`, sem paginação, sem autorreferências e sem dados das notas).

Panorama agregado (somente contagens): `dart run bin/main.dart --notes-link-overview PASTA`. Pares existentes entre notas distintas contam ligações direcionadas, autorreferências e referências ausentes são separados. Não imprime conteúdo nem IDs.
