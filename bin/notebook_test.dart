import 'dart:convert';
import 'dart:io';
import 'notebook.dart';

int runNotebookTests() {
  var passed = 0;
  void ensure(bool condition, String description) {
    if (!condition) throw StateError(description);
  }
  void fails(void Function() action) {
    var failed = false;
    try {
      action();
    } catch (_) {
      failed = true;
    }
    ensure(failed, 'Operação inválida deveria falhar');
  }
  void scenario(String name, void Function() action) {
    final temp = Directory.systemTemp.createTempSync('notebook-test-');
    try {
      action();
      passed++;
    } catch (error) {
      throw StateError('Cenário ' + name + ' falhou: ' + error.toString());
    } finally {
      temp.deleteSync(recursive: true);
    }
  }
  Directory fresh() => Directory.systemTemp.createTempSync('notebook-case-');
  void withBook(void Function(Notebook, Directory) action) {
    final folder = fresh();
    try {
      action(Notebook(folder), folder);
    } finally {
      if (folder.existsSync()) folder.deleteSync(recursive: true);
    }
  }

  scenario('criação e atualização rejeitam substitutos Unicode isolados', () => withBook((book, folder) {
    final source = File('${folder.path}/origem.md');
    final original = '# Coração 😃';
    book.create('origem', original);
    final originalBytes = source.readAsBytesSync();
    for (final codeUnit in [0xD800, 0xDFFF]) {
      final invalid = String.fromCharCode(codeUnit);
      fails(() => book.create('nova', invalid));
      fails(() => book.update('origem', invalid));
      ensure(!File('${folder.path}/nova.md').existsSync(), 'Nota inválida foi criada');
      ensure(base64Encode(source.readAsBytesSync()) == base64Encode(originalBytes),
          'Atualização inválida modificou bytes existentes');
    }
    ensure(book.update('origem', '$original �').content == '$original �',
        'O caractere literal de substituição e o emoji são Unicode válido');
  }));
  scenario('criação e leitura', () => withBook((book, folder) {
    final note = book.create('aula', '# Aula\nConteúdo');
    ensure(note.id == 'aula', 'ID incorreto');
    ensure(book.read('aula').content == '# Aula\nConteúdo', 'Leitura incorreta');
    ensure(folder.listSync().length == 1, 'Arquivo não criado');
  }));

  scenario('gravações Unix publicam notas privadas', () => withBook((book, folder) {
    if (!(Platform.isLinux || Platform.isMacOS)) return;
    final file = File('${folder.path}/privada.md');
    book.create('privada', '# Nota fictícia');
    ensure(file.statSync().mode & 0x1ff == 0x180, 'Criação deve usar 0600');
    book.update('privada', '# Nova nota fictícia');
    ensure(file.statSync().mode & 0x1ff == 0x180, 'Atualização deve usar 0600');
    book.importJson('{"version":1,"notes":[{"id":"importada","content":"Fictícia"}]}');
    ensure(File('${folder.path}/importada.md').statSync().mode & 0x1ff == 0x180,
        'Importação deve usar 0600');
  }));

  scenario('título Markdown', () => withBook((book, folder) {
    ensure(book.titleFor('x', '\n## Um título\ntexto') == 'Um título', 'Título');
  }));

  scenario('título vazio usa ID', () => withBook((book, folder) {
    ensure(book.titleFor('x', '\n  \n') == 'x', 'Fallback');
  }));

  scenario('título longo é truncado', () => withBook((book, folder) {
    ensure(book.titleFor('x', '# ' + List.filled(150, 'a').join()).length == 120, 'Tamanho');
  }));

  scenario('título com emoji não é cortado no meio do caractere', () =>
      withBook((book, folder) {
    final source = '# ' + List.filled(119, 'a').join() + '😀 fim';
    final title = book.titleFor('emoji', source);
    ensure(title.endsWith('😀'), 'Emoji foi cortado no meio');
    ensure(title.runes.length == 120, 'Limite em caracteres Unicode');
    ensure(utf8.decode(utf8.encode(title)) == title, 'UTF-8 inválido após corte');
  }));

  scenario('tags são únicas e ordenadas', () => withBook((book, folder) {
    ensure(book.extractTags('#zeta #alfa #zeta').join(',') == 'alfa,zeta', 'Tags');
  }));

  scenario('tags acima de 32 caracteres não geram falsos positivos', () =>
      withBook((book, folder) {
    final valid = List.filled(32, 'a').join();
    final tooLong = valid + 'b';
    book.create('longa', '#${tooLong}');
    book.create('valida', '#${valid}! #ok #abc_def #abc-def');

    ensure(book.read('longa').tags.isEmpty,
      'Uma tag de 33 caracteres não pode ser truncada para 32');
    final tags = book.read('valida').tags;
    ensure(tags.contains(valid), 'Uma tag de 32 caracteres deve ser aceita');
    ensure(tags.contains('ok') && tags.contains('abc_def') &&
      tags.contains('abc-def'), 'Tags com pontuação delimitadora e símbolos válidos');
    ensure(book.search('', tag: valid).single.id == 'valida',
      'Busca por tag não deve incluir nota com hashtag longa');
    ensure(book.search('', tag: tooLong).isEmpty,
      'Tag acima do limite não deve ser indexada');
  }));

  scenario('busca ignora maiúsculas', () => withBook((book, folder) {
    book.create('a', '# Aula\nENGENHARIA');
    ensure(book.search('engenharia').length == 1, 'Busca');
  }));

  scenario('busca por título', () => withBook((book, folder) {
    book.create('a', '# Programação');
    ensure(book.search('programação').length == 1, 'Título');
  }));

  scenario('busca ignora acentos em Unicode composto e decomponível', () => withBook((book, folder) {
    book.create('a', '# Programação\nOraça\u0303o e lições.');
    final found = book.search('PROGRAMACAO').single;
    ensure(found.title == 'Programação', 'Título mantém os acentos');
    ensure(book.search('oracao').single.id == 'a', 'Busca em conteúdo decomposto');
  }));

  scenario('busca por tag', () => withBook((book, folder) {
    book.create('a', '# Aula\n#estudo');
    book.create('b', '# Outra\n#trabalho');
    ensure(book.search('', tag: 'ESTUDO').single.id == 'a', 'Tag');
  }));

  scenario('busca combinada', () => withBook((book, folder) {
    book.create('a', '# Aula\n#estudo Python');
    book.create('b', '# Aula\n#trabalho Python');
    ensure(book.search('python', tag: 'estudo').length == 1, 'Combinação');
  }));

  scenario('listagem paginada lê apenas o conteúdo da página', () => withBook((book, folder) {
    book.create('z', '# Última nota');
    book.create('a', '# Primeira nota');
    File('${folder.path}/x.md').writeAsBytesSync([0xC3, 0x28]);
    ensure(book.listPage(limit: 1).single.id == 'a', 'Primeira página por ID');
    ensure(book.listPage(offset: 2, limit: 1).single.id == 'z', 'Última página por ID');
    ensure(book.listPage(offset: 3).isEmpty, 'Página após o fim do caderno');
    fails(() => book.listPage(offset: 1, limit: 1));
    fails(() => book.list());
    fails(() => book.listPage(offset: -1));
    fails(() => book.listPage(limit: 0));
    fails(() => book.listPage(limit: 1001));
  }));

  scenario('paginação determinística', () => withBook((book, folder) {
    book.create('c', 'teste');
    book.create('a', 'teste');
    book.create('b', 'teste');
    ensure(book.search('teste', offset: 1, limit: 1).single.id == 'b', 'Página');
    ensure(book.search('teste', offset: 99).isEmpty, 'Página vazia');
  }));

  scenario('paginação conta só correspondências no meio de outras notas', () =>
      withBook((book, folder) {
    book.create('e', 'Ação #estudo');
    book.create('d', 'Ação #trabalho');
    book.create('c', 'Ação #estudo');
    book.create('b', 'Outro assunto #estudo');
    book.create('a', 'Ação #estudo');
    final page = book.search('acao', tag: 'ESTUDO', offset: 1, limit: 2);
    ensure(page.map((note) => note.id).join(',') == 'c,e', 'Página filtrada');
    ensure(book.search('acao', tag: 'estudo', offset: 3).isEmpty,
      'Não deve haver quarta correspondência');
  }));

  scenario('página preenchida não esconde nota ilegível', () =>
      withBook((book, folder) {
    book.create('a', 'teste');
    File(folder.path + '/z.md').writeAsBytesSync([0xFF]);
    fails(() => book.search('teste', limit: 1));
  }));

  scenario('paginação inválida falha', () => withBook((book, folder) {
    fails(() => book.search('x', offset: -1));
    fails(() => book.search('x', limit: 0));
    fails(() => book.search('x', limit: 1001));
  }));

  scenario('busca vazia falha', () => withBook((book, folder) {
    fails(() => book.search('  '));
  }));

  scenario('listagem ordenada', () => withBook((book, folder) {
    book.create('z', 'z');
    book.create('a', 'a');
    ensure(book.list().map((n) => n.id).join(',') == 'a,z', 'Ordem');
  }));

  scenario('atualização substitui conteúdo', () => withBook((book, folder) {
    book.create('a', 'antigo');
    book.update('a', 'novo');
    ensure(book.read('a').content == 'novo', 'Atualização');
  }));

  scenario('atualização exige nota existente', () => withBook((book, folder) {
    fails(() => book.update('ausente', 'novo'));
  }));

  scenario('exclusão remove arquivo', () => withBook((book, folder) {
    book.create('a', 'teste');
    book.delete('a');
    ensure(book.list().isEmpty, 'Exclusão');
    fails(() => book.delete('a'));
  }));

  scenario('ID duplicado é rejeitado', () => withBook((book, folder) {
    book.create('a', 'primeiro');
    fails(() => book.create('a', 'segundo'));
    ensure(book.read('a').content == 'primeiro', 'Sobrescrita');
  }));

  scenario('travessia de diretório é bloqueada', () => withBook((book, folder) {
    fails(() => book.create('../escape', 'perigoso'));
    fails(() => book.create('sub/a', 'perigoso'));
    fails(() => book.read('../escape'));
  }));

  scenario('IDs vazios e com espaços são rejeitados', () => withBook((book, folder) {
    fails(() => book.create('', 'x'));
    fails(() => book.create('com espaço', 'x'));
  }));

  scenario('nota maior que 1 MB é rejeitada', () => withBook((book, folder) {
    fails(() => book.create('a', List.filled(1000001, 'x').join()));
    ensure(book.list().isEmpty, 'Arquivo parcial');
  }));

  scenario('byte NUL é rejeitado', () => withBook((book, folder) {
    fails(() => book.create('a', 'abc\u0000def'));
  }));

  scenario('estatísticas contam os bytes efetivos, incluindo BOM', () =>
      withBook((book, folder) {
    final raw = File(folder.path + '/pontuacao.md')
      ..writeAsBytesSync(utf8.encode('\uFEFF# Coração 😃\r\n#estudo\r\n'));
    final regular = File(folder.path + '/regular.md')
      ..writeAsStringSync('Outra nota #estudo');
    File(folder.path + '/ignorado.txt').writeAsStringSync('ignorar');
    final original = base64Encode(raw.readAsBytesSync());
    final stats = book.stats();
    ensure(stats['notes'] == 2, 'Quantidade incorreta');
    ensure(stats['bytes'] == raw.lengthSync() + regular.lengthSync(),
      'Contagem deve incluir BOM, CRLF e caracteres UTF-8 multibyte');
    ensure((stats['tags'] as Map)['estudo'] == 2, 'Tags devem ser preservadas');
    ensure(base64Encode(raw.readAsBytesSync()) == original, 'A consulta alterou a nota');
  }));

  scenario('estatísticas contam notas e tags', () => withBook((book, folder) {
    book.create('a', '#aula #estudo');
    book.create('b', '#estudo');
    final stats = book.stats();
    ensure(stats['notes'] == 2, 'Quantidade');
    ensure((stats['tags'] as Map)['estudo'] == 2, 'Frequência');
  }));

  scenario('importação pode retomar notas idênticas sem alterar arquivos',
      () => withBook((book, folder) {
    const original = '# Nota fictícia\nTexto';
    book.create('igual', original);
    final sameFile = File(folder.path + '/igual.md');
    sameFile.setLastModifiedSync(DateTime.utc(2001, 1, 2));
    final stamp = sameFile.lastModifiedSync();
    final backup = jsonEncode({
      'version': 1,
      'notes': [
        {'id': 'igual', 'content': original},
        {'id': 'nova', 'content': '# Outra nota fictícia'},
      ],
    });

    fails(() => book.importJson(backup));
    ensure(!File(folder.path + '/nova.md').existsSync(), 'Modo padrão continua estrito');
    final preview = book.previewImportJson(backup, skipIdentical: true);
    ensure(preview['total_notes'] == 2 && preview['new_notes'] == 1 &&
      preview['identical_skipped'] == 1 && preview['conflicts'] == 0 &&
      preview['can_import'] == true, 'Prévia distingue iguais e ausentes');
    ensure(!File(folder.path + '/nova.md').existsSync(), 'Prévia não grava');
    ensure(book.importJson(backup, skipIdentical: true) == 1, 'Grava só a nota nova');
    ensure(book.importJson(backup, skipIdentical: true) == 0, 'Repetir não grava');
    ensure(sameFile.lastModifiedSync() == stamp, 'Nota igual não foi regravada');
    ensure(book.read('nova').content == '# Outra nota fictícia', 'Restaurou o conteúdo');
    fails(() => book.importJson(backup, overwrite: true, skipIdentical: true));
  }));

  scenario('retomada recusa todo o backup se houver conteúdo diferente',
      () => withBook((book, folder) {
    book.create('igual', 'mesmo texto');
    book.create('mudou', 'texto atual');
    final backup = jsonEncode({
      'version': 1,
      'notes': [
        {'id': 'nova', 'content': 'ausente'},
        {'id': 'igual', 'content': 'mesmo texto'},
        {'id': 'mudou', 'content': 'texto antigo'},
      ],
    });
    final preview = book.previewImportJson(backup, skipIdentical: true);
    ensure(preview['identical_skipped'] == 1 && preview['conflicts'] == 1 &&
      preview['can_import'] == false, 'Conteúdo diferente continua em conflito');
    fails(() => book.importJson(backup, skipIdentical: true));
    ensure(!File(folder.path + '/nova.md').existsSync(), 'Conflito não grava nada');
    ensure(book.read('mudou').content == 'texto atual', 'Conflito não sobrescreve');
  }));

  scenario('exportação JSON é versionada', () => withBook((book, folder) {
    book.create('a', '# Nota');
    final backup = jsonDecode(book.exportJson()) as Map;
    ensure(backup['version'] == 1, 'Versão');
    ensure((backup['notes'] as List).length == 1, 'Conteúdo');
  }));

  scenario('backup limita bytes JSON incluindo escapes e preserva originais', () => withBook((book, folder) {
    const limit = 16000000;
    final source = File('${folder.parent.path}/${folder.uri.pathSegments.where((s) => s.isNotEmpty).last}-backup.json');
    try {
      final valid = '{"version":1,"notes":[]}';
      final exact = valid.padRight(limit);
      source.writeAsStringSync(exact);
      ensure(Notebook.readBackupSource(source).length == limit, 'Limite inclusivo');
      ensure(book.previewImportJson(exact)['can_import'] == true, 'Prévia no limite');
      final tooLarge = exact + ' ';
      source.writeAsStringSync(tooLarge);
      fails(() => Notebook.readBackupSource(source));
      fails(() => book.previewImportJson(tooLarge));
      fails(() => book.importJson(tooLarge));
      ensure(folder.listSync().isEmpty, 'Backup acima do limite gravou notas');
      final content = List.filled(1000000, '\u0001').join();
      for (var id = 0; id < 3; id++) {
        File('${folder.path}/note$id.md').writeAsStringSync(content);
      }
      fails(() => book.exportJson());
      for (var id = 0; id < 3; id++) {
        ensure(File('${folder.path}/note$id.md').readAsStringSync() == content,
          'Exportação alterou original');
      }
    } finally {
      if (source.existsSync()) source.deleteSync();
    }
  }));

  scenario('prévia distingue notas novas e conflitos sem gravar', () =>
      withBook((book, folder) {
    book.create('aula', '# Original');
    final backup = jsonEncode({'version': 1, 'notes': [
      {'id': 'aula', 'content': '# Outra versão'},
      {'id': 'nova', 'content': '# Nova'},
    ]});
    final preview = book.previewImportJson(backup);
    ensure(preview.length == 5 && preview['total_notes'] == 2 &&
      preview['new_notes'] == 1 && preview['conflicts'] == 1 &&
      preview['within_capacity'] == true && preview['can_import'] == false,
      'Contagens ou decisão incorretas');
    ensure(book.read('aula').content == '# Original' &&
      folder.listSync().length == 1, 'Prévia gravou alterações');
    fails(() => book.importJson(backup));
  }));

  scenario('prévia aprova backup novo sem alterar a pasta', () =>
      withBook((book, folder) {
    final backup = jsonEncode({'version': 1, 'notes': [
      {'id': 'nova', 'content': '# Nova'},
    ]});
    ensure(book.previewImportJson(backup)['can_import'] == true, 'Backup inviável');
    ensure(folder.listSync().isEmpty, 'Prévia gravou alterações');
    ensure(book.importJson(backup) == 1, 'Importação divergiu da prévia');
    fails(() => book.previewImportJson('{"version":2,"notes":[]}'));
  }));

  scenario('importação restaura Unicode', () => withBook((book, folder) {
    book.create('cafe', '# Café\nAção');
    final backup = book.exportJson();
    book.delete('cafe');
    ensure(book.importJson(backup) == 1, 'Importação');
    ensure(book.read('cafe').content.contains('Café'), 'Unicode');
  }));

  scenario('importação recusa sobrescrever por padrão', () => withBook((book, folder) {
    book.create('a', 'original');
    fails(() => book.importJson(book.exportJson()));
    ensure(book.read('a').content == 'original', 'Preservação');
  }));

  scenario('importação permite sobrescrita explícita', () => withBook((book, folder) {
    book.create('a', 'original');
    final backup = jsonEncode({'version': 1, 'notes': [
      {'id': 'a', 'content': 'atualizado'}
    ]});
    ensure(book.importJson(backup, overwrite: true) == 1, 'Importação');
    ensure(book.read('a').content == 'atualizado', 'Sobrescrita');
  }));

  scenario('importação inválida não cria notas', () => withBook((book, folder) {
    fails(() => book.importJson('{"version":2,"notes":[]}'));
    ensure(book.list().isEmpty, 'Estado alterado');
  }));

  scenario('erro de sintaxe do backup não divulga texto da nota', () => withBook((book, folder) {
    book.create('anterior', '# Nota original');
    const malformed = '{"version":1,"notes":[{"id":"nova","content":"TEXTO_PRIVADO_FICTICIO"} INVALIDO]}';
    final original = base64Encode(File('${folder.path}/anterior.md').readAsBytesSync());
    for (final operation in [book.previewImportJson, book.importJson]) {
      var rejected = false;
      try {
        operation(malformed);
      } on FormatException catch (error) {
        rejected = true;
        ensure(error.source == null && error.toString().contains('Backup JSON inválido') &&
            !error.toString().contains('TEXTO_PRIVADO_FICTICIO'), 'Diagnóstico divulgou conteúdo');
      }
      ensure(rejected, 'Backup malformado foi aceito');
      ensure(folder.listSync().length == 1 &&
          base64Encode(File('${folder.path}/anterior.md').readAsBytesSync()) == original,
          'Operação alterou o caderno');
    }
  }));

  scenario('backup selecionado recupera conteúdo exato sem abrir outras notas', () =>
      withBook((book, folder) {
    final content = '\uFEFF# Aula fictícia 😃\r\n[[destino]]';
    final original = book.create('origem', content);
    book.create('destino', 'Texto fictício não selecionado');
    final broken = File(folder.path + '/ilegivel.md')..writeAsBytesSync([0xff]);
    Link(folder.path + '/alias.md').createSync(folder.path + '/origem.md');
    Directory(folder.path + '/pasta.md').createSync();
    final exported = book.exportJson(selectedIds: ['origem']);
    ensure(jsonEncode(jsonDecode(exported)) == jsonEncode({
      'version': 1,
      'notes': [{'id': 'origem', 'content': content}],
    }), 'Backup deve manter os bytes e não incluir destinos dos links');
    for (final ids in <List<String>>[
      [], ['origem', 'origem'], ['origem', 'ausente'], ['ORIGEM'],
      ['origem', '../fora'], ['origem', 'alias'], ['origem', 'pasta'],
      ['origem', 'ilegivel'],
    ]) {
      fails(() => book.exportJson(selectedIds: ids));
    }
    fails(() => book.exportJson());
    ensure(book.read('origem').modifiedAt == original.modifiedAt &&
      book.readMarkdown('origem') == content && broken.readAsBytesSync().single == 0xff,
      'Exportação e rejeições devem preservar arquivos e data de modificação');
  }));

  scenario('backup com ID duplicado é rejeitado', () => withBook((book, folder) {
    final backup = jsonEncode({'version': 1, 'notes': [
      {'id': 'a', 'content': 'um'}, {'id': 'a', 'content': 'dois'}
    ]});
    fails(() => book.importJson(backup));
    ensure(book.list().isEmpty, 'Importação parcial');
  }));

  scenario('backup com caminho malicioso é rejeitado', () => withBook((book, folder) {
    final backup = jsonEncode({'version': 1, 'notes': [
      {'id': '../escape', 'content': 'malicioso'}
    ]});
    fails(() => book.importJson(backup));
    ensure(book.list().isEmpty, 'Arquivo criado');
  }));

  scenario('backup com nota inválida não importa parcialmente', () =>
      withBook((book, folder) {
    final backup = jsonEncode({'version': 1, 'notes': [
      {'id': 'a', 'content': 'válido'}, {'id': 'b', 'content': 123}
    ]});
    fails(() => book.importJson(backup));
    ensure(book.list().isEmpty, 'Importação parcial');
  }));

  scenario('backup respeita limite inclusive com overwrite', () => withBook((book, folder) {
    book.create('original', 'conteúdo intocado');
    final entries = List.generate(Notebook.maxNotes, (i) => {
      'id': 'new-$i', 'content': 'nota'
    });
    final backup = jsonEncode({'version': 1, 'notes': entries});
    final preview = book.previewImportJson(backup);
    ensure(preview['within_capacity'] == false && preview['can_import'] == false,
      'Prévia ignorou o limite de notas');
    fails(() => book.importJson(backup, overwrite: true));
    ensure(book.read('original').content == 'conteúdo intocado',
      'A importação inválida alterou a nota original');
    ensure(book.list().length == 1, 'Importação parcial de arquivo acima do limite');
  }));

  scenario('backup com overwrite só substitui IDs existentes', () => withBook((book, folder) {
    book.create('a', 'antigo');
    final backup = jsonEncode({'version': 1, 'notes': [
      {'id': 'a', 'content': 'novo'},
      {'id': 'b', 'content': 'adicionado'}
    ]});
    ensure(book.importJson('\uFEFF' + backup, overwrite: true) == 2,
      'Contagem de notas importadas');
    ensure(book.list().length == 2, 'Contagem de notas após merge');
    ensure(book.read('a').content == 'novo', 'Colisão não substituída');
  }));

  scenario('criação e importação não reabrem notas sem relação', () =>
      withBook((book, folder) {
    final broken = File(folder.path + '/ilegivel.md')
      ..writeAsBytesSync([0xFF, 0xFE, 0xFF]);
    final initialBytes = broken.readAsBytesSync();
    ensure(book.create('nova', '# Nova').content == '# Nova',
      'A nota inválida não deve bloquear nova gravação');
    final backup = jsonEncode({'version': 1, 'notes': [
      {'id': 'restaurada', 'content': '# Restaurada'}
    ]});
    ensure(book.importJson(backup) == 1, 'A restauração foi bloqueada');
    ensure(book.read('restaurada').content == '# Restaurada', 'Nota não restaurada');
    fails(() => book.list());
    fails(() => book.create('ilegivel', 'não sobrescrever'));
    final collision = jsonEncode({'version': 1, 'notes': [
      {'id': 'ilegivel', 'content': 'não sobrescrever'}
    ]});
    fails(() => book.importJson(collision));
    ensure(broken.readAsBytesSync().join(',') == initialBytes.join(','),
      'Nota inválida existente foi modificada');
  }));

  scenario('pasta ausente é rejeitada', () => withBook((book, folder) {
    folder.deleteSync();
    fails(() => book.list());
    fails(() => book.create('a', 'texto'));
  }));

  scenario('links simbólicos não são lidos', () => withBook((book, folder) {
    final external = File(folder.path + '/real.txt')..writeAsStringSync('segredo');
    Link(folder.path + '/alias.md').createSync(external.path);
    ensure(book.list().isEmpty, 'Link incluído na listagem');
    fails(() => book.read('alias'));
  }));

  scenario('arquivo não Markdown é ignorado', () => withBook((book, folder) {
    File(folder.path + '/nota.txt').writeAsStringSync('texto');
    ensure(book.list().isEmpty, 'Extensão indevida');
  }));

  scenario('backlinks por ID existente', () => withBook((book, folder) {
    book.create('destino', '# Página alvo');
    book.create('um', 'Veja [[destino]] no caderno.');
    book.create('dois', '[[destino]] e novamente [[destino]]');
    book.create('tres', 'Um texto sem referência.');
    ensure(book.backlinks('destino').map((n) => n.id).join(',') == 'dois,um',
      'Fontes de backlink incorretas');
  }));

  scenario('backlinks não consideram caminhos arbitrários', () => withBook((book, folder) {
    book.create('destino', '# alvo');
    book.create('fora', '[[../destino]] e [[destino/arquivo]]');
    ensure(book.backlinks('destino').isEmpty, 'Links inseguros não são válidos');
    fails(() => book.backlinks('../destino'));
    fails(() => book.backlinks('ausente'));
  }));

  scenario('links de saída verificam só arquivos regulares', () => withBook((book, folder) {
    book.create('source', '[[alias]] [[folder]] [[target]] [[target]] [[source]] [[../target]] [[target#seção]]');
    final target = File(folder.path + '/target.md')..writeAsBytesSync([0xC3, 0x28]);
    Link(folder.path + '/alias.md').createSync(target.path);
    Directory(folder.path + '/folder.md').createSync();
    final links = book.outgoingLinks('source');
    ensure(links.map((item) => item.id).join(',') == 'alias,folder,target,source',
      'IDs devem ser simples, únicos e na ordem da primeira ocorrência');
    ensure(links.map((item) => item.exists).join(',') == 'false,false,true,true',
      'Só arquivos Markdown regulares devem contar como existentes');
    ensure(target.readAsBytesSync().join(',') == '195,40', 'Destino não deve ser modificado');
    fails(() => book.outgoingLinks('missing'));
    fails(() => book.outgoingLinks('alias'));
  }));

  scenario('pasta com ancestral simbólico é rejeitada', () => withBook((book, folder) {
    final target = Directory(folder.path + '/real')..createSync();
    final notes = Directory(target.path + '/notes')..createSync();
    File(notes.path + '/existente.md').writeAsStringSync('# Fora da pasta escolhida');
    final alias = Link(folder.path + '/alias')..createSync(target.path);
    final nestedBook = Notebook(Directory(alias.path + '/notes'));
    fails(() => nestedBook.list());
    fails(() => nestedBook.create('nova', '# Nova'));
    ensure(!File(notes.path + '/nova.md').existsSync(),
        'A pasta ancestral simbólica não deve permitir gravação fora do caminho escolhido');
  }));

  scenario('bloqueio de gravação respeita outra execução e libera ao finalizar', () => withBook((book, folder) {
    final marker = File(folder.path + '/.caderno-offline.lock');
    final existing = File(folder.path + '/existente.md');
    book.create('existente', '# Original fictício');
    final original = existing.readAsBytesSync();
    final backup = jsonEncode({'version': 1, 'notes': [
      {'id': 'nova', 'content': '# Nova nota'}
    ]});
    marker.createSync(exclusive: true);
    fails(() => book.create('nova', '# Outra'));
    fails(() => book.update('existente', '# Outra'));
    fails(() => book.delete('existente'));
    fails(() => book.importJson(backup));
    ensure(marker.existsSync() && marker.lengthSync() == 0,
        'O bloqueio alheio deve permanecer intacto');
    ensure(base64Encode(original) == base64Encode(existing.readAsBytesSync()),
        'Gravações recusadas alteraram nota existente');
    ensure(!File(folder.path + '/nova.md').existsSync(), 'Nota concorrente foi criada');
    ensure(book.previewImportJson(backup)['can_import'] == true,
        'A prévia continua sendo somente leitura');
    marker.deleteSync();
    fails(() => book.update('naoexiste', '# Não existe'));
    ensure(!marker.existsSync(), 'A falha deve liberar o bloqueio próprio');
    fails(() => book.importJson('{invalid'));
    ensure(!marker.existsSync(), 'Backup inválido deixou bloqueio');
    ensure(book.importJson(backup) == 1, 'Importação após liberar o bloqueio falhou');
    ensure(!marker.existsSync(), 'A importação deve liberar o bloqueio');
    ensure(folder.listSync().every((entry) => !entry.path.contains('.caderno-write-')),
        'Diretório temporário não foi removido');
  }));

  scenario('bloqueio simbólico nunca toca o destino', () => withBook((book, folder) {
    final file = File(folder.path + '/fixture.txt')..writeAsStringSync('original');
    final marker = Link(folder.path + '/.caderno-offline.lock')..createSync(file.path);
    fails(() => book.create('nova', '# Outra'));
    ensure(marker.existsSync() && file.readAsStringSync() == 'original',
        'Bloqueio simbólico deve ser preservado sem abrir o destino');
    ensure(!File(folder.path + '/nova.md').existsSync(), 'Gravação indevida');
  }));

  return passed;
}
