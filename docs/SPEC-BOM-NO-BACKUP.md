# Backup de Markdown com BOM UTF-8

O backup deve preservar os bytes das notas Markdown em UTF-8 válido, mesmo quando o editor gravou um BOM ou usou CRLF.

- Novas exportações conservam BOM e quebras de linha no campo de conteúdo, sem mudar o esquema JSON.
- A prévia e a importação da própria cópia com `--skip-identical` não indicam conflito e não alteram bytes ou mtime.
- Restaurar em uma pasta vazia reproduz os bytes das notas com e sem BOM.
- Um conteúdo verdadeiramente diferente no mesmo ID continua em conflito. A leitura comum e o tratamento de BOM no envelope JSON não mudam.
