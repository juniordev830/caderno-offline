# Arquitetura implementada — Caderno Offline

## Objetivo e stack atual

CLI Dart 3.5+ sem dependências externas. Armazena notas Markdown locais, busca
texto e etiquetas, verifica referências simples e organiza cópias de segurança.
Flutter e Drift foram considerados para uma evolução móvel, mas não fazem
parte da implementação atual.

## Componentes e responsabilidades

| Arquivo | Responsabilidade |
| --- | --- |
| [bin/main.dart](bin/main.dart) | Argumentos, busca legada, paginação, saída JSON/Markdown e códigos de saída |
| [bin/notebook.dart](bin/notebook.dart) | Regras de ID, tags e links, leitura limitada, CRUD, exportação, validação e prévia/importação |
| [bin/notebook_test.dart](bin/notebook_test.dart) | Cenários de domínio com arquivos temporários |
| [examples/notas](examples/notas) | Notas fictícias para uma primeira execução |

O [mapa do README](README.md#arquitetura-em-um-mapa) representa esse fluxo.
Não existe servidor ou banco de dados: a pasta de notas é a fonte de verdade.

## Formato e invariantes

Cada nota gerenciada é um arquivo `ID.md`, até 1.000.000 bytes, em UTF-8;
o ID contém 1–80 caracteres ASCII (letras/dígitos, hífen e underscore,
iniciando com letra ou dígito). O caderno permite até 10.000 notas.
A busca legada também aceita arquivos com extensão Markdown em maiúsculas.
O backup JSON versionado conserva conteúdo e IDs, inclusive BOM e quebras de
linha. A exportação integral ou por seleção explícita de IDs compartilha o
mesmo serializador, ordenação e teto de 16 MB. A seleção valida o inventário
de nomes e só abre o conteúdo das notas solicitadas; não expande referências
internas nem cria uma fotografia transacional. O importador valida o conjunto
antes de gravar e, por padrão, não
substitui notas existentes. A opção explícita de retomada pula notas idênticas.
As fontes externas explícitas Markdown/JSON são verificadas como arquivos
regulares antes da abertura, recusando links finais e arquivos especiais.
Falhas de abertura de fontes explícitas têm diagnóstico sem caminho; backups
são lidos em memória e as verificações não isolam pais hostis. A fronteira da
CLI também converte exceções de acesso com caminho ou erro do sistema
operacional em diagnóstico genérico, preservando os erros próprios sem
caminho. Clientes diretos de Notebook devem cuidar dos seus próprios logs.
Erros de sintaxe JSON são convertidos em um diagnóstico sem a fonte da
exceção, antes de qualquer gravação, tanto na prévia quanto na importação.

## Integridade e limites

Cada mutação reserva `.caderno-offline.lock` (arquivo vazio criado
exclusivamente) antes de verificar conflitos e capacidade. Escritores desta
versão falham sem alterar dados quando o marcador já existe; a operação dona
do marcador o remove no final, inclusive ao recusar entradas inválidas. A
gravação reserva um diretório temporário imprevisível dentro do caderno e
renomeia o arquivo para o destino. Isso protege a nota individual, mas não
constitui transação de toda a importação nem coordena editores externos,
versões antigas ou leitores. Uma interrupção abrupta pode deixar marcador e
temporários; siga a recuperação conservadora no README. Pastas e
ancestrais simbólicos são recusados; isto não garante proteção contra trocas
concorrentes no sistema de arquivos. A saída padrão pode conter dados privados;
use projeções de metadados ou contagens quando apropriado. Não há autenticação,
criptografia ou transmissão remota.

## Validação e evolução

Execute `dart analyze bin` e `dart run bin/main.dart --self-test` da raiz.
O CI usa Dart 3.5.4. O guia de validação e os exemplos do README descrevem os
cenários reproduzíveis. Interface móvel, sincronização e criptografia permanecem
possibilidades futuras, não capacidades comprovadas.

O panorama de links agrega pares direcionados únicos por origem, separando autorreferências e destinos ausentes; a união de origens e destinos existentes distintos determina notas conectadas. A CLI não emite IDs ou conteúdo nesse comando.
