import 'dart:convert';
import 'dart:io';
import 'notebook.dart';
import 'notebook_test.dart';
List<Map<String,String>> searchNotes(Directory folder,String query) {
 if(!folder.existsSync() || query.trim().isEmpty) throw FormatException('Pasta e termo de busca são obrigatórios');
 final term = foldSearchText(query);
 final results=<Map<String,String>>[];
 for(final entry in folder.listSync(followLinks:false)) {
  if(entry is! File || !entry.path.toLowerCase().endsWith('.md')) continue;
  if(entry.lengthSync()>1000000) throw FormatException('Nota maior que 1 MB');
  final text=entry.readAsStringSync();
  if(foldSearchText(text).contains(term)) results.add({'arquivo':entry.uri.pathSegments.last,'titulo':text.split('\n').first.replaceFirst(RegExp(r'^#+\s*'),'').trim()});
 }
 results.sort((a,b)=>a['arquivo']!.compareTo(b['arquivo']!)); return results;
}
(int, int) parseSearchPage(List<String> options) {
 final seen=<String>{};
 var offset=0;
 var limit=100;
 for(var i=0; i<options.length; i+=2) {
  final flag=options[i];
  if((flag!='--offset' && flag!='--limit') || !seen.add(flag) ||
      i+1>=options.length || !RegExp(r'^[0-9]+$').hasMatch(options[i+1])) {
   throw const FormatException('Use --offset N e/ou --limit N sem repetir opções');
  }
  final value=int.tryParse(options[i+1]);
  if(value==null) throw const FormatException('Paginação inválida');
  if(flag=='--offset') offset=value;
  if(flag=='--limit') limit=value;
 }
 return (offset, limit);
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
 return checks;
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

void main(List<String> args) {
 try {
  if(args.length==1 && args[0]=='--self-test') {
   final temp=Directory.systemTemp.createTempSync('caderno-');
   var cliChecks=0;
   try {
    File('${temp.path}/a.md').writeAsStringSync('# Aula\nEstudo de Rust');
    File('${temp.path}/b.txt').writeAsStringSync('Rust');
    if(searchNotes(temp,'rust').length!=1 || searchNotes(temp,'ausente').isNotEmpty) throw StateError('Teste falhou');
    cliChecks=testSearchCli(temp)+testImportResumeCli(temp);
   } finally {temp.deleteSync(recursive:true);}
   print('2 cenários originais + ' + runNotebookTests().toString() + ' cenários de notebook + $cliChecks de CLI OK'); return;
  }
  if(args.isNotEmpty && args[0].startsWith('--notes-')) {
   if(args.length<2) throw FormatException('Informe a pasta do caderno');
   final book=Notebook(Directory(args[1]));
   final json=const JsonEncoder.withIndent('  ');
   switch(args[0]) {
    case '--notes-list':
     print(json.convert(book.list().map((n)=>n.toJson()).toList()));
     return;
    case '--notes-stats':
     print(json.convert(book.stats()));
     return;
    case '--notes-export':
     print(book.exportJson());
     return;
    case '--notes-search':
    case '--notes-tag':
     if(args.length<3) throw FormatException('Informe o termo de busca ou a tag');
     final (offset, limit)=parseSearchPage(args.sublist(3));
     final notes=args[0]=='--notes-search'
       ? book.search(args[2],offset:offset,limit:limit)
       : book.search('',tag:args[2],offset:offset,limit:limit);
     print(json.convert(notes.map((n)=>n.toJson()).toList()));
     return;
    case '--notes-backlinks':
     if(args.length!=3) throw FormatException('Informe o ID da nota alvo');
     print(json.convert(book.backlinks(args[2]).map((n)=>n.toJson()).toList()));
     return;
    case '--notes-read':
     if(args.length!=3) throw FormatException('Informe o ID da nota');
     print(json.convert(book.read(args[2]).toJson()));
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
     final source=File(args[2]).readAsStringSync();
     if(args[0]=='--notes-import-preview') {
      print(json.convert(book.previewImportJson(source,skipIdentical:skipIdentical)));
     } else {
      print('Notas importadas: ' + book.importJson(source,skipIdentical:skipIdentical).toString());
     }
     return;
    case '--notes-create':
    case '--notes-update':
     if(args.length!=4) throw FormatException('Informe ID e arquivo Markdown');
     final text=File(args[3]).readAsStringSync();
     final note=args[0]=='--notes-create'
       ? book.create(args[2],text) : book.update(args[2],text);
     print(json.convert(note.toJson()));
     return;
    default:
     throw FormatException('Comando de caderno desconhecido');
   }
  }
  if(args.length!=2) throw FormatException('Uso: dart run bin/main.dart PASTA TERMO');
  print(const JsonEncoder.withIndent('  ').convert(searchNotes(Directory(args[0]),args[1])));
 } catch(e) {stderr.writeln('Erro: $e'); exitCode=2;}
}
