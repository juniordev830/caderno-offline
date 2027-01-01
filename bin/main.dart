import 'dart:convert';
import 'dart:io';
import 'notebook.dart';
import 'notebook_test.dart';
List<Map<String,String>> searchNotes(Directory folder,String query) {
 if(!folder.existsSync() || query.trim().isEmpty) throw FormatException('Pasta e termo de busca são obrigatórios');
 Notebook.checkFolder(folder);
 final term = foldSearchText(query.trim());
 final results=<Map<String,String>>[];
 for(final entry in folder.listSync(followLinks:false)) {
  if(entry is! File || !entry.path.toLowerCase().endsWith('.md')) continue;
  // Use the bounded reader even if the file grows while being read.
  var text=Notebook.readMarkdownSource(entry);
  if(text.startsWith('\uFEFF')) text=text.substring(1);
  if(text.contains('\u0000')) throw const FormatException('Conteúdo contém byte NUL');
  if(foldSearchText(text).contains(term)) results.add({'arquivo':entry.uri.pathSegments.last,'titulo':text.split('\n').first.replaceFirst(RegExp(r'^#+\s*'),'').trim()});
 }
 results.sort((a,b)=>a['arquivo']!.compareTo(b['arquivo']!)); return results;
}
(int, int, String?) parseSearchPage(List<String> options, {bool allowTag=false}) {
 final seen=<String>{};
 var offset=0;
 var limit=100;
 String? tag;
 for(var i=0; i<options.length; i+=2) {
  final flag=options[i];
  if(flag=='--tag' && allowTag) {
   if(!seen.add(flag) || i+1>=options.length ||
       options[i+1].trim().isEmpty || options[i+1].startsWith('--')) {
    throw const FormatException('Informe uma tag não vazia sem repetir --tag');
   }
   tag=options[i+1];
   continue;
  }
  if((flag!='--offset' && flag!='--limit') || !seen.add(flag) ||
      i+1>=options.length || !RegExp(r'^[0-9]+$').hasMatch(options[i+1])) {
   throw const FormatException('Use --offset N e/ou --limit N sem repetir opções');
  }
  final value=int.tryParse(options[i+1]);
  if(value==null) throw const FormatException('Paginação inválida');
  if(flag=='--offset') offset=value;
  if(flag=='--limit') limit=value;
 }
 return (offset, limit, tag);
}

int testSearchCli(Directory temp) {
 File('${temp.path}/a.md').writeAsStringSync('# Aula\nProgramação #estudo');
 File('${temp.path}/b.md').writeAsStringSync('# Segunda nota\nProgramação #estudo');
 var checks=0;
 for(final command in ['--notes-search', '--notes-tag']) {
  final term=command=='--notes-search' ? 'programacao' : 'estudo';
  ProcessResult execute(List<String> options) => Process.runSync(
   Platform.resolvedExecutable,
   [Platform.script.toFilePath(), command, temp.path, term, ...options],
  );
  final original=execute([]);
  final page=execute(['--offset','1','--limit','1']);
  if(original.exitCode!=0 || page.exitCode!=0 ||
      (jsonDecode(original.stdout as String) as List).length!=2 ||
      (jsonDecode(page.stdout as String) as List).single['id']!='b') {
   throw StateError('Paginação pela CLI falhou');
  }
  checks+=2;
  for(final invalid in [
   ['--limit','0'], ['--offset','-1'], ['--limit','1','--limit','2'],
   ['--offset'], ['--unknown','1'], ['--limit','1001'],
  ]) {
   final result=execute(invalid);
   if(result.exitCode!=2 || (result.stdout as String).isNotEmpty) {
    throw StateError('Paginação inválida deveria falhar sem saída');
   }
   checks++;
  }
 }
 File('${temp.path}/a.md').writeAsStringSync('# Aula\nProgramação #outro');
 File('${temp.path}/c.md').writeAsStringSync('# Terceira\nHistória #estudo');
 ProcessResult combined(List<String> options) => Process.runSync(
   Platform.resolvedExecutable,
   [Platform.script.toFilePath(), '--notes-search', temp.path, 'programacao', ...options],
 );
 final filtered=combined(['--tag','ESTUDO','--limit','1']);
 if(filtered.exitCode!=0 || (jsonDecode(filtered.stdout as String) as List).single['id']!='b') {
  throw StateError('Combinar termo com tag antes da paginação falhou');
 }
 checks++;
 for(final invalid in [['--tag',''],['--tag'],['--tag','estudo','--tag','outro']]) {
  final result=combined(invalid);
  if(result.exitCode!=2 || (result.stdout as String).isNotEmpty) {
   throw StateError('Tag inválida deveria falhar sem saída');
  }
  checks++;
 }
 File('${temp.path}/c.md').deleteSync();
 return checks;
}

int testSearchCountCli(Directory temp) {
 final notes=Directory('${temp.path}/contagem')..createSync();
 for(var i=0;i<103;i++) {
  File('${notes.path}/nota-$i.md').writeAsStringSync('# Título confidencial\nProgramação ${i<102 ? '#estudo' : '#outro'}');
 }
 ProcessResult execute(String command,String term,List<String> flags) => Process.runSync(
  Platform.resolvedExecutable,
  [Platform.script.toFilePath(),command,notes.path,term,...flags],
 );
 void count(String command,String term,List<String> flags,int expected) {
  final result=execute(command,term,flags);
  if(result.exitCode!=0 || jsonEncode(jsonDecode(result.stdout as String))!=jsonEncode({'matches':expected})) {
   throw StateError('Contagem deve retornar somente o total, sem paginação ou dados de notas');
  }
 }
 count('--notes-search','programacao',['--count-only'],103);
 count('--notes-search','programacao',['--tag','ESTUDO','--count-only'],102);
 count('--notes-tag','estudo',['--count-only'],102);
 count('--notes-search','ausente',['--count-only'],0);
 for(final flags in [['--limit','1','--count-only'],['--offset','0','--count-only'],
     ['--metadata-only','--count-only'],['--count-only','--count-only']]) {
  final result=execute('--notes-search','programacao',flags);
  if(result.exitCode!=2 || result.stdout!='') throw StateError('Contagem incompatível deve falhar');
 }
 File('${notes.path}/z.md').writeAsBytesSync([0xC3,0x28]);
 final invalid=execute('--notes-search','programacao',['--count-only']);
 if(invalid.exitCode!=2 || invalid.stdout!='') throw StateError('Contagem deve rejeitar nota ilegível');
 return 9;
}

int testListCli(Directory temp) {
 final notes=Directory('${temp.path}/lista')..createSync();
 for(final id in ['c', 'a', 'b']) {
  File('${notes.path}/$id.md').writeAsStringSync('# Nota fictícia $id');
 }
 ProcessResult execute(List<String> options) => Process.runSync(
  Platform.resolvedExecutable,
  [Platform.script.toFilePath(), '--notes-list', notes.path, ...options],
 );
 List<dynamic> read(List<String> options) {
  final result=execute(options);
  if(result.exitCode!=0) throw StateError('Listagem pela CLI falhou com $options: ${result.stderr}');
  return jsonDecode(result.stdout as String) as List<dynamic>;
 }

 final all=read([]);
 final page=read(['--offset','1','--limit','1']);
 if(all.map((note)=>note['id']).join(',')!='a,b,c' ||
     jsonEncode(page.single)!=jsonEncode(all[1]) ||
     read(['--offset','3']).isNotEmpty ||
     read(['--offset','9223372036854775807','--limit','1000']).isNotEmpty ||
     read(['--limit','1']).single['id']!='a') {
  throw StateError('Listagem deve preservar ordem, formato e limites');
 }
 final invalidOptions=[
  ['--limit','0'], ['--offset','-1'], ['--limit','1','--limit','2'],
  ['--offset'], ['--unknown','1'], ['--limit','1001'],
 ];
 for(final invalid in invalidOptions) {
  final result=execute(invalid);
  if(result.exitCode!=2 || (result.stdout as String).isNotEmpty) {
   throw StateError('Listagem deve rejeitar opções ou limites inválidos');
  }
 }
 return 5 + invalidOptions.length;
}

int testBacklinksCli(Directory temp) {
 final notes=Directory('${temp.path}/links')..createSync();
 for(final entry in {
  'd':'# Quarta nota sintética [[destino]]',
  'b':'# Sem ligação [[outra]]',
  'a':'# Primeira nota sintética [[destino]] [[destino]]',
  'c':'# Terceira nota sintética [[destino]]',
  'destino':'# Destino [[destino]]',
 }.entries) {
  File('${notes.path}/${entry.key}.md').writeAsStringSync(entry.value);
 }
 ProcessResult execute(List<String> options) => Process.runSync(
  Platform.resolvedExecutable,
  [Platform.script.toFilePath(),'--notes-backlinks',notes.path,'destino',...options],
 );
 List<dynamic> read(List<String> options) {
  final result=execute(options);
  if(result.exitCode!=0) throw StateError('Backlinks pela CLI falhou: ${result.stderr}');
  return jsonDecode(result.stdout as String) as List<dynamic>;
 }
 final all=read([]);
 if(all.map((note)=>note['id']).join(',')!='a,c,d' ||
     jsonEncode(read(['--offset','1','--limit','1']).single)!=jsonEncode(all[1]) ||
     read(['--limit','1']).single['id']!='a' ||
     read(['--offset','9223372036854775807']).isNotEmpty) {
  throw StateError('A página deve contar apenas notas que contêm backlinks, sem duplicar');
 }
 final metadata=all.map((note)=>Map<String,dynamic>.from(note)..remove('content')).toList();
 if(jsonEncode(read(['--metadata-only']))!=jsonEncode(metadata) ||
     jsonEncode(read(['--offset','1','--limit','1','--metadata-only']).single)!=jsonEncode(metadata[1]) ||
     read(['--offset','9223372036854775807','--metadata-only']).isNotEmpty) {
  throw StateError('Backlinks metadata-only deve omitir o corpo e preservar a página');
 }
 for(final invalid in [['--limit','0'],['--offset','-1'],['--limit','1','--limit','2'],
   ['--metadata-only','--metadata-only'], ['--metadata-only','--limit','1']]) {
  final result=execute(invalid);
  if(result.exitCode!=2 || result.stdout!='') {
   throw StateError('Backlinks deve rejeitar páginas inválidas');
  }
 }
 final privateCount=execute(['--count-only']);
 if(privateCount.exitCode!=0 ||
     jsonEncode(jsonDecode(privateCount.stdout as String))!=jsonEncode({'matches':3})) {
  throw StateError('Backlinks count-only deve contar fontes únicas, sem conteúdo');
 }
 for(final flags in [['--limit','1','--count-only'], ['--offset','0','--count-only'],
   ['--metadata-only','--count-only'], ['--count-only','--count-only']]) {
  final invalid=execute(flags);
  if(invalid.exitCode!=2 || invalid.stdout!='') {
   throw StateError('Backlinks count-only deve rejeitar opções incompatíveis');
  }
 }
 File('${notes.path}/sem-links.md').writeAsStringSync('# Sem referências');
 final zero=Process.runSync(Platform.resolvedExecutable,
  [Platform.script.toFilePath(),'--notes-backlinks',notes.path,'sem-links','--count-only']);
 if(zero.exitCode!=0 || jsonEncode(jsonDecode(zero.stdout as String))!=jsonEncode({'matches':0})) {
  throw StateError('Backlinks count-only deve retornar zero para alvo sem referências');
 }
 final absent=Process.runSync(Platform.resolvedExecutable,
  [Platform.script.toFilePath(),'--notes-backlinks',notes.path,'ausente','--count-only']);
 if(absent.exitCode!=2 || absent.stdout!='') throw StateError('Alvo ausente deve falhar');
 File('${notes.path}/z.md').writeAsBytesSync([0xC3,0x28]);
 for(final flags in [['--limit','1'],['--limit','1','--metadata-only'],['--count-only']]) {
  final invalidMarkdown=execute(flags);
  if(invalidMarkdown.exitCode!=2 || invalidMarkdown.stdout!='') {
   throw StateError('Uma página ainda deve sinalizar notas ilegíveis');
  }
 }
 return 22;
}

int testLinkOverviewCli(Directory temp) {
 final folder=Directory('${temp.path}/overview')..createSync();
 ProcessResult run(List<String> flags)=>Process.runSync(Platform.resolvedExecutable,
    [Platform.script.toFilePath(),'--notes-link-overview',folder.path,...flags]);
 void expect(Map<String,int> expected) {
   final result=run([]);
   if(result.exitCode!=0 || jsonEncode(jsonDecode(result.stdout as String))!=jsonEncode(expected)) {
     throw StateError('Resumo de links incorreto: ${result.stderr}');
   }
 }
 expect({'notes':0,'linkedNotes':0,'isolatedNotes':0,'existingLinks':0,'selfLinks':0,'missingLinks':0});
 final fixtures={'a':'[[b]] [[b]] [[a]] [[missing]]','b':'[[a]]','c':'[[c]] [[missing]]','d':'sem referências','e':'[[missing]]'};
 for(final item in fixtures.entries) {
   File('${folder.path}/${item.key}.md').writeAsStringSync(item.value);
 }
 expect({'notes':5,'linkedNotes':2,'isolatedNotes':3,'existingLinks':2,'selfLinks':2,'missingLinks':3});
 for(final item in fixtures.entries) {
   if(File('${folder.path}/${item.key}.md').readAsStringSync()!=item.value) throw StateError('Consulta alterou nota');
 }
 final invalid=run(['--extra']);
 if(invalid.exitCode!=2 || invalid.stdout!='') throw StateError('Argumentos extras não permitidos');
 File('${folder.path}/z.md').writeAsBytesSync([0xc3,0x28]);
 final malformed=run([]);
 if(malformed.exitCode!=2 || malformed.stdout!='') throw StateError('Nota inválida deve impedir resumo parcial');
 return 5;
}

int testOutgoingLinksCli(Directory temp) {
 final notes=Directory('${temp.path}/outgoing')..createSync();
 File('${notes.path}/source.md').writeAsStringSync('[[z]] [[missing]] [[z]] [[a]]');
 File('${notes.path}/z.md').writeAsBytesSync([0xC3,0x28]);
 File('${notes.path}/a.md').writeAsStringSync('# alvo');
 ProcessResult execute(String id,List<String> extra) => Process.runSync(
  Platform.resolvedExecutable,
  [Platform.script.toFilePath(),'--notes-links',notes.path,id,...extra],
 );
 final result=execute('source',[]);
 final expected=[
  {'id':'z','exists':true},
  {'id':'missing','exists':false},
  {'id':'a','exists':true},
 ];
 if(result.exitCode!=0 ||
     jsonEncode(jsonDecode(result.stdout as String))!=jsonEncode(expected)) {
  throw StateError('Links da nota devem mostrar destinos únicos sem ler o conteúdo: ${result.stderr}');
 }
 final missing=execute('source',['--missing-only']);
 if(missing.exitCode!=0 ||
     jsonEncode(jsonDecode(missing.stdout as String))!=jsonEncode([{'id':'missing','exists':false}])) {
  throw StateError('Filtro deve mostrar somente links sem destino: ${missing.stderr}');
 }
 File('${notes.path}/empty.md').writeAsStringSync('Sem links válidos: [[a#seção]]');
 final empty=execute('empty',[]);
 if(empty.exitCode!=0 || empty.stdout.toString().trim()!='[]') {
  throw StateError('Fonte sem links simples deve produzir []');
 }
 for(final invalid in [execute('missing',[]),execute('source',['extra']),execute('source',['--missing-only','--missing-only'])]) {
  if(invalid.exitCode!=2 || invalid.stdout!='') {
   throw StateError('Links deve rejeitar fonte ausente ou argumentos extras');
  }
 }
 final audit=Directory('${temp.path}/audit')..createSync();
 File('${audit.path}/a.md').writeAsStringSync('[[missing]] [[missing]] [[b]]');
 File('${audit.path}/b.md').writeAsStringSync('[[missing]] [[b]]');
 File('${audit.path}/c.md').writeAsStringSync('sem links');
 final resultAudit=Process.runSync(Platform.resolvedExecutable,
     [Platform.script.toFilePath(),'--notes-link-audit',audit.path]);
 if(resultAudit.exitCode!=0 ||
     jsonEncode(jsonDecode(resultAudit.stdout as String))!=jsonEncode(
         {'notesScanned':3,'notesWithMissingLinks':2,'missingReferences':2})) {
  throw StateError('Auditoria deve retornar apenas contagens: ${resultAudit.stderr}');
 }
 final invalidAudit=Process.runSync(Platform.resolvedExecutable,
     [Platform.script.toFilePath(),'--notes-link-audit',audit.path,'extra']);
 if(invalidAudit.exitCode!=2 || invalidAudit.stdout!='') {
  throw StateError('Auditoria não aceita argumentos extras');
 }
 return 8;
}

int testImportResumeCli(Directory temp) {
 final notes=Directory('${temp.path}/retomada')..createSync();
 final existing=File('${notes.path}/igual.md')..writeAsStringSync('# Nota fictícia');
 existing.setLastModifiedSync(DateTime.utc(2001,1,2));
 final originalStamp=existing.lastModifiedSync();
 final backup=File('${temp.path}/backup.json')..writeAsStringSync(jsonEncode({
  'version':1,
  'notes':[
   {'id':'igual','content':'# Nota fictícia'},
   {'id':'nova','content':'# Outra nota fictícia'},
  ],
 }));
 ProcessResult execute(String command,List<String> options) => Process.runSync(
  Platform.resolvedExecutable,
  [Platform.script.toFilePath(),command,notes.path,backup.path,...options],
 );
 final preview=execute('--notes-import-preview',['--skip-identical']);
 final data=preview.exitCode==0 ? jsonDecode(preview.stdout as String) as Map : {};
 if(data['identical_skipped']!=1 || data['new_notes']!=1 || data['can_import']!=true ||
     (preview.stdout as String).contains('Nota fictícia') ||
     File('${notes.path}/nova.md').existsSync()) {
  throw StateError('Prévia de retomada pela CLI falhou');
 }
 final strict=execute('--notes-import',[]);
 if(strict.exitCode!=2 || File('${notes.path}/nova.md').existsSync()) {
  throw StateError('Importação sem opção precisa continuar estrita');
 }
 final imported=execute('--notes-import',['--skip-identical']);
 if(imported.exitCode!=0 || (imported.stdout as String).trim()!='Notas importadas: 1' ||
     existing.lastModifiedSync()!=originalStamp) {
  throw StateError('Retomada não preservou a nota existente');
 }
 final repeated=execute('--notes-import',['--skip-identical']);
 if(repeated.exitCode!=0 || (repeated.stdout as String).trim()!='Notas importadas: 0') {
  throw StateError('Repetir a retomada não deve gravar notas');
 }
 return 4;
}

int testExportRoundTripCli(Directory temp) {
 final notes=Directory(temp.path + '/origem-bom')..createSync();
 final restored=Directory(temp.path + '/restaurado-bom')..createSync();
 final backup=File(temp.path + '/exportado-bom.json');
 final originals={
  'com-bom':utf8.encode('\uFEFF# Nota fictícia\r\nLinha dois\r\n'),
  'sem-bom':utf8.encode('# Outra nota fictícia\n'),
 };
 File file(Directory folder,String id) => File(folder.path + '/' + id + '.md');
 final stamps=<String,DateTime>{};
 for(final entry in originals.entries) {
  final note=file(notes,entry.key)..writeAsBytesSync(entry.value);
  note.setLastModifiedSync(DateTime.utc(2002,3,4));
  stamps[entry.key]=note.lastModifiedSync();
 }
 ProcessResult execute(String command,Directory folder,List<String> options) => Process.runSync(
  Platform.resolvedExecutable,[Platform.script.toFilePath(),command,folder.path,...options],
 );
 bool sameBytes(File note,List<int> content) =>
     base64Encode(note.readAsBytesSync())==base64Encode(content);
 final exported=execute('--notes-export',notes,[]);
 if(exported.exitCode!=0) throw StateError('Exportação do caderno fictício falhou');
 backup.writeAsStringSync(exported.stdout as String);
 final options=[backup.path,'--skip-identical'];
 final preview=execute('--notes-import-preview',notes,options);
 final data=preview.exitCode==0 ? jsonDecode(preview.stdout as String) as Map : {};
 if(data['identical_skipped']!=2 || data['conflicts']!=0 || data['can_import']!=true) {
  throw StateError('O backup da própria pasta não reconheceu ambas as notas idênticas');
 }
 final repeated=execute('--notes-import',notes,options);
 if(repeated.exitCode!=0 || (repeated.stdout as String).trim()!='Notas importadas: 0' ||
     originals.entries.any((entry) => !sameBytes(file(notes,entry.key),entry.value) ||
       file(notes,entry.key).lastModifiedSync()!=stamps[entry.key])) {
  throw StateError('A importação da própria cópia mudou a nota ou sua data');
 }
 final recovery=execute('--notes-import',restored,[backup.path]);
 if(recovery.exitCode!=0 ||
     originals.entries.any((entry) => !sameBytes(file(restored,entry.key),entry.value))) {
  throw StateError('A restauração não preservou os bytes das notas');
 }
 final changed=file(notes,'com-bom')..writeAsStringSync('# Alteração fictícia');
 final changedBytes=changed.readAsBytesSync();
 final conflict=execute('--notes-import-preview',notes,options);
 final conflictData=conflict.exitCode==0 ? jsonDecode(conflict.stdout as String) as Map : {};
 final refused=execute('--notes-import',notes,options);
 if(conflictData['conflicts']!=1 || conflictData['identical_skipped']!=1 ||
     conflictData['can_import']!=false || refused.exitCode!=2 || !sameBytes(changed,changedBytes)) {
  throw StateError('Uma diferença de conteúdo deixou de ser tratada como conflito');
 }
 return 5;
}

int testMarkdownSourceCli(Directory temp) {
 final notes=Directory('${temp.path}/markdown-local')..createSync();
 final source=File('${temp.path}/arquivo-ficticio.md');
 final target=File('${notes.path}/exemplo.md');
 ProcessResult execute(String command,String id) => Process.runSync(
  Platform.resolvedExecutable,
  [Platform.script.toFilePath(),command,notes.path,id,source.path],
 );
 void verifySaved(String command,String markdown) {
  final raw=utf8.encode(markdown);
  source.writeAsBytesSync(raw);
  final result=execute(command,'exemplo');
  if(result.exitCode!=0 ||
      base64Encode(target.readAsBytesSync())!=base64Encode(raw)) {
   throw StateError('A CLI não preservou os bytes do Markdown em $command');
  }
  final shown=jsonDecode(result.stdout as String) as Map;
  if(shown['content']!=markdown.substring(1)) {
   throw StateError('O BOM não deve aparecer no conteúdo exibido pela CLI');
  }
 }

 verifySaved('--notes-create','\uFEFF# Nota fictícia\r\nPrimeira versão\r\n');
 verifySaved('--notes-update','\uFEFF# Nota fictícia\r\nSegunda versão\r\n');
 final saved=base64Encode(target.readAsBytesSync());
 final oversized=[0xEF,0xBB,0xBF,...List<int>.filled(Notebook.maxNoteBytes-2,0x61)];
 for(final invalid in [oversized,[0xC3,0x28]]) {
  source.writeAsBytesSync(invalid);
  final update=execute('--notes-update','exemplo');
  final create=execute('--notes-create','nova');
  if(update.exitCode!=2 || create.exitCode!=2 ||
      base64Encode(target.readAsBytesSync())!=saved ||
      File('${notes.path}/nova.md').existsSync()) {
   throw StateError('Markdown inadequado foi aceito ou alterou as notas');
  }
 }
 return 4;
}

int testBackupUnicodeCli(Directory temp) {
 final target=Directory('${temp.path}/import-unicode')..createSync();
 final existing=File('${target.path}/anterior.md')..writeAsStringSync('Nota fictícia anterior');
 final backup=File('${temp.path}/unicode.json');
 ProcessResult execute(String command) => Process.runSync(
  Platform.resolvedExecutable,
  [Platform.script.toFilePath(),command,target.path,backup.path],
 );
 var checks=0;
 for(final invalid in [r'\uD800',r'\uDFFF']) {
  backup.writeAsStringSync(
   '{"version":1,"notes":[{"id":"boa","content":"Nota inventada"},'
   '{"id":"ruim","content":"Trecho fictício $invalid"}]}',
  );
  for(final command in ['--notes-import-preview','--notes-import']) {
   final result=execute(command);
   if(result.exitCode!=2 || result.stdout!='' ||
       !(result.stderr as String).contains('Unicode inválido') ||
       (result.stderr as String).contains('Trecho fictício') ||
       target.listSync().length!=1 || existing.readAsStringSync()!='Nota fictícia anterior') {
    throw StateError('Backup com Unicode inválido aceito ou alterou notas');
   }
   checks++;
  }
 }
 backup.writeAsStringSync(
  r'{"version":1,"notes":[{"id":"boa","content":"\uFEFF\uD83D\uDE03\r\n\uFFFD"}]}',
 );
 final preview=execute('--notes-import-preview');
 final imported=execute('--notes-import');
 final expected=[0xEF,0xBB,0xBF,0xF0,0x9F,0x98,0x83,0x0D,0x0A,0xEF,0xBF,0xBD];
 if(preview.exitCode!=0 || jsonDecode(preview.stdout as String)['can_import']!=true ||
     imported.exitCode!=0 ||
     base64Encode(File('${target.path}/boa.md').readAsBytesSync())!=base64Encode(expected)) {
  throw StateError('Unicode válido não restaurou os bytes esperados');
 }
 return checks+1;
}

int testMalformedBackupCli(Directory temp) {
 final target=Directory('${temp.path}/backup-malformado')..createSync();
 final note=File('${target.path}/anterior.md')..writeAsStringSync('# Nota original');
 final backup=File('${temp.path}/malformado.json');
 final original=base64Encode(note.readAsBytesSync());
 var checks=0;
 for(final malformed in [
  '{"version":1,"notes":[{"id":"nova","content":"TEXTO_PRIVADO_FICTICIO"} INVALIDO]}',
  '{"version":1,"notes":[{"id":"nova","content":"TEXTO_PRIVADO_FICTICIO"',
 ]) {
  backup.writeAsStringSync(malformed);
  final backupBytes=base64Encode(backup.readAsBytesSync());
  for(final command in ['--notes-import-preview','--notes-import']) {
   final result=Process.runSync(Platform.resolvedExecutable,
    [Platform.script.toFilePath(),command,target.path,backup.path]);
   if(result.exitCode!=2 || result.stdout!='' ||
       !(result.stderr as String).contains('Backup JSON inválido') ||
       (result.stderr as String).contains('TEXTO_PRIVADO_FICTICIO') ||
       target.listSync().length!=1 || base64Encode(note.readAsBytesSync())!=original ||
       base64Encode(backup.readAsBytesSync())!=backupBytes) {
    throw StateError('Diagnóstico indevido ou arquivos alterados ao rejeitar backup malformado');
   }
   checks++;
  }
 }
 return checks;
}

int testAmbiguousBackupCli(Directory temp) {
 final target=Directory('${temp.path}/backup-ambiguo')..createSync();
 final note=File('${target.path}/anterior.md')..writeAsStringSync('# Nota original');
 final backup=File('${temp.path}/ambiguo.json');
 final original=base64Encode(note.readAsBytesSync());
 var checks=0;
 for(final malformed in [
  r'{"version":2,"version":1,"notes":[{"id":"nova","content":"FICTICIO"}]}',
  r'{"version":1,"notes":[],"notes":[{"id":"nova","content":"FICTICIO"}]}',
  r'{"version":1,"notes":[{"id":"anterior","\u0069d":"nova","content":"FICTICIO"}]}',
  r'{"version":1,"notes":[{"id":"nova","content":"FICTICIO","content":"Outro"}]}',
 ]) {
  backup.writeAsStringSync(malformed);
  for(final command in ['--notes-import-preview','--notes-import']) {
   final result=Process.runSync(Platform.resolvedExecutable,
    [Platform.script.toFilePath(),command,target.path,backup.path]);
   if(result.exitCode!=2 || result.stdout!='' ||
       (result.stderr as String).contains('FICTICIO') ||
       target.listSync().length!=1 || base64Encode(note.readAsBytesSync())!=original ||
       backup.readAsStringSync()!=malformed) {
    throw StateError('Backup ambíguo aceito, divulgado ou alterado');
   }
   checks++;
  }
 }
 // Repeated field names in separate objects, escaped characters in string
 // values and an escaped but unique field name must still work.
 backup.writeAsStringSync(
  r'{"version":1,"notes":[{"\u0069d":"nova","content":"{\"id\":\"x\":[]}"}'
  r',{"id":"outra","content":"Nota fictícia"}]}');
 final result=Process.runSync(Platform.resolvedExecutable,
  [Platform.script.toFilePath(),'--notes-import',target.path,backup.path]);
 if(result.exitCode!=0 ||
    File('${target.path}/nova.md').readAsStringSync()!='{"id":"x":[]}' ||
    File('${target.path}/outra.md').readAsStringSync()!='Nota fictícia') {
  throw StateError('Backup não ambíguo deve continuar válido');
 }
 return checks+1;
}

int testWholeNotebookCommandsCli(Directory temp) {
 final target=Directory('${temp.path}/relatorios')..createSync();
 final source=File('${target.path}/nota.md')..writeAsStringSync('# Nota fictícia');
 final original=source.readAsBytesSync();
 var checks=0;
 for(final command in ['--notes-stats','--notes-export']) {
  ProcessResult execute(List<String> options) => Process.runSync(
   Platform.resolvedExecutable,
   [Platform.script.toFilePath(), command, target.path, ...options],
  );
  final accepted=execute([]);
  final rejected=execute(['--limit','1']);
  if(accepted.exitCode!=0 || jsonDecode(accepted.stdout as String) is! Map ||
      rejected.exitCode!=2 || rejected.stdout!='' ||
      !(rejected.stderr as String).contains('apenas a pasta') ||
      base64Encode(source.readAsBytesSync())!=base64Encode(original)) {
   throw StateError('Relatório integral aceitou opção não suportada ou alterou o caderno');
  }
  checks+=2;
 }
 return checks;
}

int testStatsSummaryCli(Directory temp) {
 final target=Directory('${temp.path}/stats-summary')..createSync();
 final files=[
  File('${target.path}/a.md')..writeAsStringSync('\uFEFF# Nota fictícia\n#tag_privada #tag_privada'),
  File('${target.path}/b.md')..writeAsStringSync('#tag_privada #outra'),
  File('${target.path}/c.md')..writeAsStringSync('Sem tags'),
 ];
 final originals=files.map((f)=>base64Encode(f.readAsBytesSync())).toList();
 ProcessResult execute(List<String> options) => Process.runSync(
  Platform.resolvedExecutable,
  [Platform.script.toFilePath(),'--notes-stats',target.path,...options],
 );
 final summary=execute(['--summary-only']);
 if(summary.exitCode!=0 || jsonEncode(jsonDecode(summary.stdout as String))!=
     jsonEncode({'notes':3,'bytes':files.fold<int>(0,(n,f)=>n+f.lengthSync()),
                 'distinctTags':2,'notesWithTags':2}) ||
     summary.stdout.toString().contains('tag_privada')) {
  throw StateError('Resumo deve retornar somente contagens: ${summary.stderr}');
 }
 for(final invalid in [['--summary-only','--summary-only'],['--summary-only','--limit','1']]) {
  final result=execute(invalid);
  if(result.exitCode!=2 || result.stdout!='') throw StateError('Resumo aceitou opção inválida');
 }
 if(jsonEncode(files.map((f)=>base64Encode(f.readAsBytesSync())).toList())!=jsonEncode(originals)) {
  throw StateError('Resumo modificou a origem');
 }
 return 4;
}

int testRawReadCli(Directory temp) {
 final notes=Directory('${temp.path}/leitura-bruta')..createSync();
 final valid=File('${notes.path}/nota.md');
 final content=utf8.encode('\uFEFF# Coração 😃\r\nSem quebra final');
 valid.writeAsBytesSync(content);
 File('${notes.path}/ilegivel.md').writeAsBytesSync([0xC3, 0x28]);
 ProcessResult execute(List<String> options) => Process.runSync(
  Platform.resolvedExecutable,
  [Platform.script.toFilePath(),'--notes-read',notes.path,...options],
  stdoutEncoding:null,
 );
 final raw=execute(['nota','--markdown']);
 if(raw.exitCode!=0 || base64Encode(raw.stdout as List<int>)!=base64Encode(content)) {
  throw StateError('Leitura Markdown não preservou os bytes exatos');
 }
 final structured=execute(['nota']);
 if(structured.exitCode!=0 ||
     jsonDecode(utf8.decode(structured.stdout as List<int>))['id']!='nota') {
  throw StateError('A saída padrão de leitura precisa continuar JSON');
 }
 final metadata=execute(['nota','--metadata-only']);
 if(metadata.exitCode!=0) throw StateError('Leitura de metadados falhou');
 final record=jsonDecode(utf8.decode(metadata.stdout as List<int>)) as Map;
 if(record['id']!='nota' || record['title']!='Coração 😃' ||
     record['tags'] is! List || record['modified_at'] is! String ||
     record.containsKey('content')) {
  throw StateError('Metadados individuais incompletos ou conteúdo divulgado');
 }
 for(final rejected in [
   ['nota','--metadata-only','--markdown'], ['ilegivel','--metadata-only'],
   ['ilegivel','--markdown'], ['ausente','--markdown'], ['nota','--outra']
 ]) {
  final result=execute(rejected);
  if(result.exitCode!=2 || (result.stdout as List<int>).isNotEmpty) {
   throw StateError('Leitura inválida não pode produzir saída');
  }
 }
 return 8;
}

int testMetadataOnlyCli(Directory temp) {
 final notes=Directory('${temp.path}/metadados')..createSync();
 final source=File('${notes.path}/a.md');
 final original=utf8.encode('\uFEFF# Título fictício\r\nNão compartilhar #estudo');
 source.writeAsBytesSync(original);
 File('${notes.path}/b.md').writeAsStringSync('# Segunda');
 ProcessResult execute(List<String> flags) => Process.runSync(
  Platform.resolvedExecutable,
  [Platform.script.toFilePath(),'--notes-list',notes.path,...flags],
 );
 final result=execute(['--limit','1','--metadata-only']);
 if(result.exitCode!=0) throw StateError('Listagem de metadados falhou');
 final item=(jsonDecode(result.stdout as String) as List).single as Map;
 if(item['id']!='a' || item['title']!='Título fictício' ||
     item['tags'].single!='estudo' || !item.containsKey('modified_at') ||
     item.containsKey('content') || (result.stdout as String).contains('Não compartilhar')) {
  throw StateError('Metadados incompletos ou conteúdo divulgado');
 }
 final all=execute(['--metadata-only']);
 final standard=execute([]);
 final duplicate=execute(['--metadata-only','--metadata-only']);
 if(all.exitCode!=0 || (jsonDecode(all.stdout as String) as List).length!=2 ||
     standard.exitCode!=0 || !(jsonDecode(standard.stdout as String) as List).first.containsKey('content') ||
     duplicate.exitCode!=2 || (duplicate.stdout as String).isNotEmpty ||
     base64Encode(source.readAsBytesSync())!=base64Encode(original)) {
  throw StateError('Listagem alterou o padrão, aceitou duplicata ou mudou a nota');
 }
 for(final flags in [
   ['--notes-search','compartilhar','--tag','estudo','--limit','1'],
   ['--notes-tag','estudo','--limit','1']
 ]) {
  final result=Process.runSync(Platform.resolvedExecutable,
   [Platform.script.toFilePath(),flags.first,notes.path,...flags.skip(1),'--metadata-only']);
  if(result.exitCode!=0 || (result.stdout as String).contains('Não compartilhar') ||
      (jsonDecode(result.stdout as String) as List).single.containsKey('content')) {
   throw StateError('Busca ou filtro de etiqueta divulgou o corpo da nota');
  }
 }
 return 6;
}

int testNotebookPathCli(Directory temp) {
 final parent=Directory('${temp.path}/pasta-real')..createSync();
 final notes=Directory('${parent.path}/notas')..createSync();
 final note=File('${notes.path}/ficticia.md')..writeAsStringSync('# Nota fictícia\ntexto de teste');
 final original=base64Encode(note.readAsBytesSync());
 final alias=Link('${temp.path}/atalho')..createSync(parent.path);
 final selected='${alias.path}/notas';
 final source=File('${temp.path}/conteudo-teste.md')..writeAsStringSync('# Nova nota');
 final backup=File('${temp.path}/backup-teste.json')..writeAsStringSync(
  jsonEncode({'version':1,'notes':[{'id':'nova','content':'# Nova nota'}]}));
 ProcessResult run(List<String> args) => Process.runSync(
  Platform.resolvedExecutable,[Platform.script.toFilePath(),...args]);
 final rejected=[
  [selected,'texto de teste'],
  ['--notes-list',selected],
  ['--notes-export',selected],
  ['--notes-read',selected,'ficticia','--markdown'],
  ['--notes-create',selected,'nova',source.path],
  ['--notes-update',selected,'ficticia',source.path],
  ['--notes-delete',selected,'ficticia'],
  ['--notes-import-preview',selected,backup.path],
  ['--notes-import',selected,backup.path],
 ];
 for(final args in rejected) {
  final result=run(args);
  if(result.exitCode!=2 || result.stdout!='' ||
      !(result.stderr as String).contains('simbólico') ||
      !note.existsSync() || base64Encode(note.readAsBytesSync())!=original ||
      File('${notes.path}/nova.md').existsSync()) {
   throw StateError('Caminho ancestral simbólico aceito ou nota alterada: ${args.first}');
  }
 }
 final allowed=run([notes.path,'texto de teste']);
 if(allowed.exitCode!=0 ||
     (jsonDecode(allowed.stdout as String) as List).single['arquivo']!='ficticia.md') {
  throw StateError('Busca legada na pasta real deve continuar funcionando');
 }
 return rejected.length+1;
}

int testLegacyReadCli(Directory temp) {
 final folder=Directory('${temp.path}/legacy-read')..createSync();
 final note=File('${folder.path}/ficticia.MD');
 ProcessResult search() => Process.runSync(Platform.resolvedExecutable,
  [Platform.script.toFilePath(),folder.path,'engenharia']);
 final valid=[0xef,0xbb,0xbf,...utf8.encode('# Engenharia ☕\r\nTexto')];
 note.writeAsBytesSync(valid);
 final ok=search();
 if(ok.exitCode!=0 || (jsonDecode(ok.stdout as String) as List).single['titulo']!='Engenharia ☕' ||
    base64Encode(note.readAsBytesSync())!=base64Encode(valid)) {
  throw StateError('Busca legada deve preservar Unicode e aceitar extensão MD');
 }
 for(final invalid in [
  utf8.encode('# Engenharia\nTexto\u0000inválido'),
  [0xff, ...utf8.encode('engenharia')],
  List<int>.filled(1000001, 65)
 ]) {
  note.writeAsBytesSync(invalid);
  final bad=search();
  if(bad.exitCode!=2 || bad.stdout!='' ||
     base64Encode(note.readAsBytesSync())!=base64Encode(invalid)) {
   throw StateError('Busca legada aceitou nota inválida ou alterou seus bytes');
  }
 }
 return 4;
}

int testExplicitSourceFilesCli(Directory temp) {
 final notebook=Directory('${temp.path}/fontes-explicitas')..createSync();
 final original=File('${temp.path}/fonte-privada-ficticia.md')..writeAsStringSync('# Exemplo');
 final backup=File('${temp.path}/backup-privado-ficticio.json')..writeAsStringSync(
   jsonEncode({'version':1,'notes':[{'id':'nova','content':'Nota fictícia'}]}));
 final markdownLink=Link('${temp.path}/link-md')..createSync(original.path);
 final backupLink=Link('${temp.path}/link-json')..createSync(backup.path);
 final missing='${temp.path}/MARCADOR_PRIVADO_FICTICIO';
 var checks=0;
 for(final args in [
   ['--notes-create',notebook.path,'nova',markdownLink.path],
   ['--notes-import-preview',notebook.path,backupLink.path],
   ['--notes-import',notebook.path,backupLink.path],
   ['--notes-create',notebook.path,'nova',missing],
   ['--notes-import-preview',notebook.path,missing],
 ]) {
   final result=Process.runSync(Platform.resolvedExecutable,
     [Platform.script.toFilePath(),...args]);
   if(result.exitCode!=2 || result.stdout!='' ||
       (result.stderr as String).contains(temp.path) ||
       notebook.listSync().isNotEmpty) {
     throw StateError('Fonte não regular aceita, diagnóstico privado ou mutação: ${args.first}');
   }
   checks++;
 }
 if (original.readAsStringSync()!='# Exemplo' ||
     jsonDecode(backup.readAsStringSync())['notes'][0]['content']!='Nota fictícia') {
   throw StateError('Fonte original modificada');
 }
 return checks;
}

/// Unix permission errors used to include the full private note/folder path.
int testFilesystemDiagnosticsCli(Directory temp) {
 if (!Platform.isLinux || Process.runSync('id',['-u']).stdout.toString().trim()=='0') {
  // UID 0 can read mode-000 fixtures and cannot reproduce this denial.
  return 0;
 }
 final notes=Directory('${temp.path}/PASTA_PRIVADA_FICTICIA')..createSync();
 final original=utf8.encode('# Nota sintética\ncorpo fictício');
 final source=File('${notes.path}/NOTA_PRIVADA_FICTICIA.md')..writeAsBytesSync(original);
 void mode(String value, String path) {
  if(Process.runSync('chmod',[value,path]).exitCode!=0) {
   throw StateError('Não foi possível configurar fixture de permissões');
  }
 }
 ProcessResult run(List<String> args) => Process.runSync(
  Platform.resolvedExecutable,[Platform.script.toFilePath(),...args]);
 void denied(List<String> args) {
  final result=run(args);
  if(result.exitCode!=2 || result.stdout!='' ||
      !result.stderr.toString().contains('Falha de acesso ao sistema de arquivos') ||
      result.stderr.toString().contains('PRIVADA_FICTICIA') ||
      result.stderr.toString().contains(temp.path)) {
   throw StateError('Falha de filesystem deve omitir caminhos privados: ${args.first}');
  }
 }
 mode('000',source.path);
 try {
  for(final args in [
   ['--notes-read',notes.path,'NOTA_PRIVADA_FICTICIA'],
   ['--notes-read',notes.path,'NOTA_PRIVADA_FICTICIA','--markdown'],
   ['--notes-list',notes.path],
   ['--notes-search',notes.path,'nota'],
   ['--notes-stats',notes.path],
   ['--notes-export',notes.path],
   ['--notes-export-selected',notes.path,'NOTA_PRIVADA_FICTICIA'],
   ['--notes-link-audit',notes.path],
  ]) {
   denied(args);
  }
 } finally {
  mode('600',source.path);
 }
 mode('000',notes.path);
 try {
  denied(['--notes-list',notes.path]);
  denied([notes.path,'nota']);
 } finally {
  mode('700',notes.path);
 }
 final absent=run(['--notes-read',notes.path,'ausente']);
 if(absent.exitCode!=2 || absent.stdout!='' ||
     !absent.stderr.toString().contains('Nota não encontrada') ||
     base64Encode(source.readAsBytesSync())!=base64Encode(original) ||
     notes.listSync().length!=1) {
  throw StateError('Diagnóstico de ausência ou preservação da origem falhou');
 }
 return 11;
}

void main(List<String> args) {
 try {
  if(args.length==1 && args[0]=='--self-test') {
   final temp=Directory.systemTemp.createTempSync('caderno-');
   var cliChecks=0;
   try {
    File('${temp.path}/a.md').writeAsStringSync('# Aula\nEstudo de Rust');
    File('${temp.path}/b.txt').writeAsStringSync('Rust');
    final legacy=Process.runSync(
     Platform.resolvedExecutable,
     [Platform.script.toFilePath(),temp.path,'  rUsT  '],
    );
    if(legacy.exitCode!=0 ||
        (jsonDecode(legacy.stdout as String) as List).singleOrNull?['arquivo']!='a.md') {
     throw StateError('Busca legada deve aceitar espaços nas pontas do termo');
    }
    cliChecks++;
    if(searchNotes(temp,'rust').length!=1 || searchNotes(temp,'ausente').isNotEmpty) throw StateError('Teste falhou');
    cliChecks+=testSearchCli(temp)+testSearchCountCli(temp)+testListCli(temp)+testBacklinksCli(temp)+testLinkOverviewCli(temp)+testOutgoingLinksCli(temp)+testImportResumeCli(temp)+testExportRoundTripCli(temp)+testMarkdownSourceCli(temp)+testBackupUnicodeCli(temp)+testMalformedBackupCli(temp)+testAmbiguousBackupCli(temp)+testWholeNotebookCommandsCli(temp)+testStatsSummaryCli(temp)+testRawReadCli(temp)+testMetadataOnlyCli(temp)+testNotebookPathCli(temp)+testLegacyReadCli(temp)+testExplicitSourceFilesCli(temp)+testFilesystemDiagnosticsCli(temp);
   } finally {temp.deleteSync(recursive:true);}
   print('2 cenários originais + ' + runNotebookTests().toString() + ' cenários de notebook + $cliChecks de CLI OK'); return;
  }
  if(args.isNotEmpty && args[0].startsWith('--notes-')) {
   if(args.length<2) throw FormatException('Informe a pasta do caderno');
   final book=Notebook(Directory(args[1]));
   final json=const JsonEncoder.withIndent('  ');
   switch(args[0]) {
    case '--notes-list':
     final metadataOnly=args.length>2 && args.last=='--metadata-only';
     final pageArgs=args.sublist(2, args.length-(metadataOnly ? 1 : 0));
     final List<NoteRecord> listed;
     if(pageArgs.isEmpty) {
      listed=book.list();
     } else {
      final (offset, limit, _)=parseSearchPage(pageArgs);
      listed=book.listPage(offset:offset,limit:limit);
     }
     print(json.convert(listed.map((n) {
      final record=n.toJson();
      if(metadataOnly) record.remove('content');
      return record;
     }).toList()));
     return;
    case '--notes-stats':
     final summaryOnly=args.length==3 && args[2]=='--summary-only';
     if(args.length!=2 && !summaryOnly) throw const FormatException('Informe apenas a pasta e, opcionalmente, --summary-only; este comando abrange o caderno inteiro');
     print(json.convert(book.stats(summaryOnly:summaryOnly)));
     return;
    case '--notes-export':
     if(args.length!=2) throw const FormatException('Informe apenas a pasta; este comando abrange o caderno inteiro');
     print(book.exportJson());
     return;
    case '--notes-export-selected':
     if(args.length<3) throw const FormatException('Informe os IDs das notas selecionadas');
     print(book.exportJson(selectedIds:args.sublist(2)));
     return;
    case '--notes-search':
    case '--notes-tag':
     if(args.length<3) throw FormatException('Informe o termo de busca ou a tag');
     final metadataOnly=args.length>3 && args.last=='--metadata-only';
     final countOnly=args.length>3 && args.last=='--count-only';
     final flags=args.sublist(3,args.length-((metadataOnly || countOnly) ? 1 : 0));
     if(countOnly && flags.isNotEmpty &&
         !(args[0]=='--notes-search' && flags.length==2 && flags[0]=='--tag')) {
      throw const FormatException('Contagem não aceita paginação nem outros formatos de saída');
     }
     final (offset, limit, tag)=parseSearchPage(flags,allowTag:args[0]=='--notes-search');
     if(args[0]=='--notes-search' && args[2].trim().isEmpty) throw const FormatException('Informe o termo de busca');
     if(countOnly) {
      final matches=args[0]=='--notes-search'
        ? book.countMatches(args[2],tag:tag)
        : book.countMatches('',tag:args[2]);
      print(json.convert({'matches':matches}));
      return;
     }
     final notes=args[0]=='--notes-search'
       ? book.search(args[2],tag:tag,offset:offset,limit:limit)
       : book.search('',tag:args[2],offset:offset,limit:limit);
     print(json.convert(notes.map((n) {
      final record=n.toJson();
      if(metadataOnly) record.remove('content');
      return record;
     }).toList()));
     return;
    case '--notes-link-overview':
     if(args.length!=2) throw const FormatException('Informe apenas a pasta do caderno');
     print(json.convert(book.linkOverview()));
     return;
    case '--notes-link-audit':
     if(args.length!=2) throw const FormatException('Informe apenas a pasta do caderno');
     print(json.convert(book.missingLinkSummary()));
     return;
    case '--notes-links':
     final missingOnly=args.length==4 && args[3]=='--missing-only';
     if(args.length!=3 && !missingOnly) throw FormatException('Informe o ID da nota de origem e, se desejar, --missing-only');
     final links=book.outgoingLinks(args[2]).where((link)=>!missingOnly || !link.exists);
     print(json.convert(links.map((link)=>{'id':link.id,'exists':link.exists}).toList()));
     return;
    case '--notes-backlinks':
     if(args.length<3) throw FormatException('Informe o ID da nota alvo');
     if(args.length==4 && args[3]=='--count-only') {
      print(json.convert({'matches':book.countBacklinks(args[2])}));
      return;
     }
     final metadataOnly=args.length>3 && args.last=='--metadata-only';
     final flags=args.sublist(3,args.length-(metadataOnly ? 1 : 0));
     final List<NoteRecord> sources;
     if(flags.isEmpty) {
      sources=book.backlinks(args[2]);
     } else {
      final (offset, limit, _)=parseSearchPage(flags);
      sources=book.backlinks(args[2],offset:offset,limit:limit);
     }
     print(json.convert(sources.map((n) {
      final record=n.toJson();
      if(metadataOnly) record.remove('content');
      return record;
     }).toList()));
     return;
    case '--notes-read':
     final markdown=args.length==4 && args[3]=='--markdown';
     final metadataOnly=args.length==4 && args[3]=='--metadata-only';
     if(args.length!=3 && !markdown && !metadataOnly) {
      throw const FormatException('Informe o ID da nota e, se desejar, --markdown ou --metadata-only');
     }
     if(markdown) {
      stdout.add(utf8.encode(book.readMarkdown(args[2])));
     } else {
      final record=book.read(args[2]).toJson();
      if(metadataOnly) record.remove('content');
      print(json.convert(record));
     }
     return;
    case '--notes-delete':
     if(args.length!=3) throw FormatException('Informe o ID da nota');
     book.delete(args[2]);
     print('Nota excluída');
     return;
    case '--notes-import-preview':
    case '--notes-import':
     final skipIdentical=args.length==4 && args[3]=='--skip-identical';
     if(args.length!=3 && !skipIdentical) {
      throw const FormatException('Informe o backup JSON e, se desejar, --skip-identical');
     }
     final source=Notebook.readBackupSource(File(args[2]));
     if(args[0]=='--notes-import-preview') {
      print(json.convert(book.previewImportJson(source,skipIdentical:skipIdentical)));
     } else {
      print('Notas importadas: ' + book.importJson(source,skipIdentical:skipIdentical).toString());
     }
     return;
    case '--notes-create':
    case '--notes-update':
     final metadataOnly=args.length==5 && args[4]=='--metadata-only';
     if(args.length!=4 && !metadataOnly) {
      throw const FormatException('Informe ID e arquivo Markdown e, se desejar, --metadata-only');
     }
     final text=Notebook.readMarkdownSource(File(args[3]));
     final note=args[0]=='--notes-create'
       ? book.create(args[2],text) : book.update(args[2],text);
     final response=note.toJson();
     if(metadataOnly) response.remove('content');
     print(json.convert(response));
     return;
    default:
     throw FormatException('Comando de caderno desconhecido');
   }
  }
  if(args.length!=2) throw FormatException('Uso: dart run bin/main.dart PASTA TERMO');
  print(const JsonEncoder.withIndent('  ').convert(searchNotes(Directory(args[0]),args[1])));
 } on FileSystemException catch(error) {
  // OS diagnostics include private paths and occasionally control characters.
  // Keep the application's own pathless diagnostics, but not OS details.
  final message=(error.path==null || error.path!.isEmpty) && error.osError==null
      ? error.message : 'Falha de acesso ao sistema de arquivos';
  stderr.writeln('Erro: $message');
  exitCode=2;
 } catch(e) {stderr.writeln('Erro: $e'); exitCode=2;}
}
