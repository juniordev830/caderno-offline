# Prévia de importação de notas

Antes de restaurar um backup JSON v1, é útil saber se ele cabe no
caderno e se conflita com notas existentes.

- `--notes-import-preview PASTA BACKUP` valida a entrada com as mesmas
  regras da importação e retorna apenas contagens de notas totais, novas
  e em conflito, mais a decisão de capacidade e permissão para importar.
- Um backup bem formado com colisões ou acima da capacidade resulta em
  `can_import: false`. Arquivo ou esquema inválido continua sendo erro.
  JSON malformado não deve divulgar trechos da entrada em mensagens de
  erro, inclusive na importação real; o diagnóstico não inclui a fonte
  da exceção do decodificador. Campos repetidos no mesmo objeto JSON
  (inclusive nomes idênticos após decodificação dos escapes) são inválidos.
  Repetir nomes de campos em objetos distintos continua permitido.
- A prévia não grava nada nem mostra IDs ou texto de notas. Não é uma
  reserva: a importação efetiva obtém o marcador exclusivo de gravação
  e repete a validação no estado atual. Se outra instância estiver
  gravando, a importação falha sem escrever; a prévia não bloqueia leitores.
- O fluxo existente de importação mantém sua política de não substituir
  notas por padrão. A opção de biblioteca para substituição explícita
  também mantém a semântica anterior.
