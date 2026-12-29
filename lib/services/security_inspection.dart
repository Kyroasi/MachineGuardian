import 'dart:convert';
import 'package:archive/archive.dart';

enum CheckStatus { passed, warning, unavailable }
class SecurityCheck {
  final String name;
  final CheckStatus status;
  final String explanation;
  const SecurityCheck(this.name,this.status,this.explanation);
}
class SecurityReport {
  final List<SecurityCheck> checks;
  final String sha256;
  const SecurityReport(this.checks,this.sha256);
  int get passed=>checks.where((c)=>c.status==CheckStatus.passed).length;
  int get warnings=>checks.where((c)=>c.status==CheckStatus.warning).length;
  int get unavailable=>checks.where((c)=>c.status==CheckStatus.unavailable).length;
  String get text {
    final out=StringBuffer()
      ..writeln('MACHINE GUARDIAN — INSPEÇÃO LOCAL')
      ..writeln('Aprovadas: '+passed.toString()+'/'+checks.length.toString()+' | Alertas: '+warnings.toString()+' | N/A: '+unavailable.toString())
      ..writeln('SHA-256: '+sha256);
    for(var i=0;i<checks.length;i++){
      final c=checks[i];
      final tag=switch(c.status){CheckStatus.passed=>'OK',CheckStatus.warning=>'ATENÇÃO',CheckStatus.unavailable=>'N/A'};
      out.writeln((i+1).toString()+'. ['+tag+'] '+c.name);
      out.writeln('   '+c.explanation);
    }
    out.writeln('Limitação: triagem estática local, não antivírus completo. Padrões podem ser legítimos e ameaças desconhecidas podem passar. Resultado sem alertas não garante segurança. O conteúdo não é executado nem enviado a terceiros.');
    return out.toString();
  }
}
class SecurityInspection {
  static const _binary={'.exe','.dll','.apk','.jar','.bat','.cmd','.ps1','.sh','.so','.dex','.com','.scr','.msi'};
  static SecurityReport inspect(Archive archive,String digest){
    final checks=<SecurityCheck>[];
    void add(String n,bool ok,String yes,String no)=>checks.add(SecurityCheck(n,ok?CheckStatus.passed:CheckStatus.warning,ok?yes:no));
    final entries=archive.files.where((e)=>e.isFile).toList();
    final paths=entries.map((e)=>e.name.replaceAll('\\','/')).toList();
    final lower=paths.map((p)=>p.toLowerCase()).toList();
    final names=lower.toSet();
    final manifests=entries.where((e)=>e.name.toLowerCase()=='manifest.json'||e.name.toLowerCase().endsWith('/manifest.json')).toList();
    add('Arquivo compactado legível',entries.isNotEmpty,'Contêiner aberto e com arquivos.','Contêiner vazio ou sem arquivos.');
    add('Quantidade de arquivos',entries.length<=5000,'Quantidade dentro do limite.','Quantidade elevada de arquivos.');
    add('Tamanho individual',entries.every((e)=>e.size<=50*1024*1024),'Nenhum arquivo acima de 50 MB.','Arquivo individual acima de 50 MB.');
    add('Caminhos relativos',paths.every((p)=>!p.startsWith('/')&&!RegExp(r'^[A-Za-z]:').hasMatch(p)),'Sem caminhos absolutos.','Caminho absoluto encontrado.');
    add('Travessia de diretórios',paths.every((p)=>!p.split('/').contains('..')),'Sem segmento ../.','Segmento ../ pode escapar da pasta de extração.');
    add('Nomes duplicados',names.length==lower.length,'Sem nomes repetidos ignorando caixa.','Nomes repetidos ou colisões de caixa.');
    add('Arquivos ocultos',paths.every((p)=>!p.split('/').any((s)=>s.startsWith('.')&&s!='..')),'Sem arquivos ocultos.','Arquivo/pasta oculta merece revisão.');
    add('Extensões executáveis',paths.every((p){final d=p.lastIndexOf('.');return d<0||!_binary.contains(p.substring(d));}),'Sem extensão executável incomum.','Executável/binário incomum em addon Bedrock.');
    add('Manifest presente',manifests.isNotEmpty,manifests.length.toString()+' manifest(s) encontrado(s).','Nenhum manifest.json.');
    add('Scripts JavaScript',entries.any((e)=>e.name.toLowerCase().endsWith('.js')),'Scripts encontrados ou pacote sem scripts.','Sem JavaScript; pode ser normal.');
    final data=<Map<String,dynamic>>[];var badJson=false;
    for(final e in manifests){try{final d=jsonDecode(utf8.decode(e.readBytes()!));if(d is Map<String,dynamic>){data.add(d);}else{badJson=true;}}catch(_){badJson=true;}}
    add('JSON dos manifests',!badJson&&data.length==manifests.length,'Todos os manifests são JSON válido.','Manifest ilegível ou JSON inválido.');
    final headers=data.map((m)=>m['header']).whereType<Map>().toList();
    add('Cabeçalho do manifest',headers.length==data.length&&headers.isNotEmpty,'Todos possuem header.','Header ausente/inválido.');
    final uuidRe=RegExp(r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',caseSensitive:false);
    final uuids=headers.map((h)=>h['uuid']?.toString()??'').toList();
    add('UUID do cabeçalho',uuids.every(uuidRe.hasMatch),'UUIDs de cabeçalho válidos.','UUID ausente ou inválido.');
    add('UUIDs únicos',uuids.where((u)=>u.isNotEmpty).map((u)=>u.toLowerCase()).toSet().length==uuids.where((u)=>u.isNotEmpty).length,'UUIDs de cabeçalho sem repetição.','UUID de cabeçalho repetido.');
    final modules=data.map((m)=>m['modules']).toList();
    add('Lista de módulos',modules.every((m)=>m is List&&m.isNotEmpty),'Todos declaram módulos.','Módulos ausentes ou inválidos.');
    final moduleIds=<String>[];
    for(final list in modules.whereType<List>()){for(final m in list.whereType<Map>()){final id=m['uuid']?.toString()??'';if(id.isNotEmpty)moduleIds.add(id.toLowerCase());}}
    add('UUIDs dos módulos',moduleIds.isNotEmpty&&moduleIds.every(uuidRe.hasMatch),'UUIDs de módulos válidos.','UUID de módulo ausente/inválido.');
    final all=[...uuids.where((u)=>u.isNotEmpty).map((u)=>u.toLowerCase()),...moduleIds];
    add('Colisões de UUID',all.toSet().length==all.length,'Sem UUID duplicado entre headers/módulos.','UUID repetido entre header/módulo.');
    add('Versões dos pacotes',headers.every((h)=>h['version'] is List&&(h['version'] as List).length==3),'Versões no formato major/minor/patch.','Versão ausente ou inválida.');
    add('Versão mínima do jogo',headers.every((h)=>h['min_engine_version'] is List),'min_engine_version declarado.','Versão mínima não declarada.');
    final deps=data.map((m)=>m['dependencies']).where((d)=>d!=null).toList();
    add('Formato das dependências',deps.every((d)=>d is List),'Dependências usam lista.','Campo dependencies em formato inesperado.');
    final entryPaths=<String>[];
    for(final list in modules.whereType<List>()){for(final m in list.whereType<Map>()){final p=m['entry']?.toString();if(p!=null&&p.isNotEmpty)entryPaths.add(p.toLowerCase());}}
    add('Entradas de script',entryPaths.every(names.contains),'Todos os caminhos entry existem.','Entry aponta para arquivo ausente.');
    add('JSON adicionais',entries.where((e)=>e.name.toLowerCase().endsWith('.json')).every((e){try{jsonDecode(utf8.decode(e.readBytes()!));return true;}catch(_){return false;}}),'Todos JSON adicionais são legíveis.','JSON adicional inválido.');
    add('Nomes associados a credenciais',paths.every((p)=>!RegExp(r'(password|credential|token_dump|stealer)',caseSensitive:false).hasMatch(p)),'Nenhum nome suspeito associado a credenciais.','Nome de arquivo merece revisão manual.');
    final scripts=entries.where((e)=>e.name.toLowerCase().endsWith('.js')&&e.size<=2*1024*1024).toList();
    final source=scripts.map((e)=>utf8.decode(e.readBytes()!,allowMalformed:true)).join('\n');
    bool has(RegExp r)=>r.hasMatch(source);
    add('eval()',!has(RegExp(r'\beval\s*\(',caseSensitive:false)),'Não detectado.','eval() pode executar texto como código.');
    add('new Function()',!has(RegExp(r'\bnew\s+Function\s*\(',caseSensitive:false)),'Não detectado.','Criação dinâmica de código detectada.');
    add('Decodificação Base64',!has(RegExp(r'\b(atob|Buffer\.from)\s*\(',caseSensitive:false)),'Padrão não detectado.','Decodificação pode ser legítima ou ocultar conteúdo.');
    add('Escapes no código',!has(RegExp(r'\\x[0-9a-f]{2}|\\u[0-9a-f]{4}',caseSensitive:false)),'Padrão não detectado.','Escapes podem dificultar leitura.');
    add('APIs de rede',!has(RegExp(r'\b(fetch|XMLHttpRequest|WebSocket)\b',caseSensitive:false)),'APIs comuns não detectadas.','Referências a rede merecem conferir destino.');
    add('URLs embutidas',!has(RegExp(r'https?://[^\s]+',caseSensitive:false)),'Nenhuma URL detectada.','URL encontrada; confira o domínio.');
    add('Armazenamento web',!has(RegExp(r'\b(localStorage|sessionStorage|indexedDB)\b',caseSensitive:false)),'APIs não detectadas.','Uso de armazenamento persistente detectado.');
    add('Comandos externos',!has(RegExp(r'\b(powershell|cmd\.exe|child_process|process\.start)\b',caseSensitive:false)),'Referências não detectadas.','Referência a processo/comando externo.');
    add('Carregamento remoto',!has(RegExp(r'\b(importScripts|script\.src|dynamic import)\b',caseSensitive:false)),'Padrão não detectado.','Carregamento dinâmico/externo merece revisão.');
    add('Palavras-chave de payload',!has(RegExp(r'\b(cipher|decrypt|payload|shellcode)\b',caseSensitive:false)),'Padrão não detectado.','Palavras-chave podem indicar conteúdo codificado.');
    add('Cobertura dos scripts',scripts.length==entries.where((e)=>e.name.toLowerCase().endsWith('.js')).length,'Todos os scripts incluídos na triagem textual.','Scripts grandes não foram examinados.');
    return SecurityReport(checks,digest);
  }
}
