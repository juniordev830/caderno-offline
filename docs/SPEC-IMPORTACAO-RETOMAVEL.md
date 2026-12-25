# Retomar importação sem sobrescrita

Se uma importação parar após gravar algumas notas, é possível retomá-la
com o mesmo backup, sem substituir nem tocar arquivos já gravados.

## Critérios de aceitação

- A prévia e a importação aceitam `--skip-identical` de forma explícita.
  Notas existentes com bytes UTF-8 iguais ficam como estão; notas ausentes
  são consideradas novas. A prévia informa quantas serão puladas, sem conteúdo.
- Se um ID existente tiver conteúdo diferente, a importação inteira é
  recusada antes de escrever. A verificação de capacidade e demais validações
  continuam em vigor. O modo não pode ser combinado com sobrescrita.
- Repetir uma importação completa devolve zero novas importações.
  Sem a opção, o comportamento estrito continua igual.
- A importação usa o marcador de gravação exclusivo no caderno, evitando
  conflitos de verificação/gravação entre instâncias desta versão. Use sem
  edição externa simultânea. O sistema não ganha transação de múltiplos
  arquivos nem sincronização. Após interrupção abrupta, confira o caderno
  e siga o procedimento para marcador residual no README antes de retomar.
