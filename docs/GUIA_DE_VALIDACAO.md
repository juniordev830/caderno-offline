# Caderno Offline: guia técnico

## Escopo real

CLI Dart de busca em Markdown local e exportação; ainda sem interface Flutter.

## Arquivos relacionados

`bin/main.dart`, `examples/notas/`, `pubspec.yaml` e `ARQUITETURA.md`.

## Procedimento de validação

`dart run bin/main.dart examples/notas engenharia` e `dart run bin/main.dart --self-test`.

Se algo não puder ser executado, registrar como pendente, sem afirmar sucesso. Preservar resultados reais de CI vinculados aos commits relevantes.

## Casos para revisão

Cobrir caminhos fora da pasta permitida, arquivos não Markdown, Unicode, notas vazias e serialização JSON segura.

Para revisar privacidade, use um backup artificial com um identificador
fictício no texto de uma nota e quebre a sintaxe propositalmente. A prévia
e a importação devem retornar código 2, sem saída JSON nem o trecho de
texto no diagnóstico. Compare os bytes do caderno e do backup antes e
depois. O self-test inclui essa regressão para sintaxe inválida e JSON
truncado, além do erro no uso direto da classe Notebook.

Em Linux com usuário sem privilégios de root, o self-test prepara nota e
pasta fictícias temporariamente sem permissão de leitura, exercita as
consultas e exportações da CLI, verifica código 2, stdout vazio e ausência
de caminhos privados no stderr, e restaura as permissões antes de comparar
os bytes originais. O teste de candidato repete essa proteção no executável
AOT extraído do ZIP. Em plataformas sem essa condição o caso é omitido,
não contado como aprovado.

Para concorrência e integridade, execute `python3 tests/test_candidate.py`.
O teste compila o código extraído do ZIP e tenta criar um ID único com 20
processos independentes; somente a entrada do vencedor deve persistir
com código 0. Os demais devem retornar código 2, sem resíduos de bloqueio
ou temporários depois da execução. Testa também a recusa de alteração
enquanto o marcador existe e a retomada depois da liberação. O self-test
inclui operações recusadas, limpeza após entrada inválida e marcador
simbólico sem alteração do alvo. Use somente dados fictícios.
O marcador não protege de editores externos, versões antigas ou ataques
concorrentes ao sistema de arquivos; interrupções abruptas exigem conferência
e recuperação manual conforme README.

Valide a opção final `--metadata-only` em backlinks: mesmos resultados e
paginação, sem corpo das notas; flags repetidas ou fora de posição e notas
ilegíveis continuam rejeitadas, sem saída parcial.

## Próxima evolução

Manter notas pessoais fora do Git; para sincronização futura, definir limites de armazenamento e conflitos.

## Para submeter uma mudança

- [ ] Especificar problema e comportamento esperado.
- [ ] Anexar evidência de teste ou reprodução real.
- [ ] Revisar acessibilidade, privacidade e licenças quando aplicável.
- [ ] Submeter em branch separada e revisar antes de merge.
