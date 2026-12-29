import 'dart:convert';
import 'package:archive/archive.dart';

class AddonBehaviorAnalyzer {
  static String analyze(Archive archive) {
    final out = StringBuffer();
    final files = archive.files.where((f) => f.isFile).toList();
    final manifests = files.where((f) {
      final n = f.name.toLowerCase();
      return n == 'manifest.json' || n.endsWith('/manifest.json');
    }).toList();
    final scripts = files.where((f) => f.name.toLowerCase().endsWith('.js')).toList();
    final dependencies = <String>{};
    final modules = <String>[];
    final entries = <String>[];
    for (final file in manifests) {
      try {
        final data = jsonDecode(utf8.decode(file.readBytes()!));
        if (data is! Map) continue;
        final list = data['modules'];
        if (list is List) {
          for (final module in list.whereType<Map>()) {
            modules.add(module['type']?.toString() ?? 'tipo não informado');
            final entry = module['entry']?.toString();
            if (entry != null && entry.isNotEmpty) entries.add(entry);
          }
        }
        final deps = data['dependencies'];
        if (deps is List) {
          for (final dep in deps.whereType<Map>()) {
            if (dep['module_name'] != null) dependencies.add(dep['module_name'].toString() + ' ' + (dep['version']?.toString() ?? ''));
          }
        }
      } catch (_) { out.writeln('Manifest ilegível: ' + file.name); }
    }
    final commands = <String>{};
    final dynamicCommands = <String>{};
    final events = <String>{};
    final apis = <String>{};
    final commandPattern = RegExp(r'''\.(runCommandAsync|runCommand)\s*\(\s*(['"])(.*?)\2''', dotAll: true);
    final dynamicPattern = RegExp(r'\.(runCommandAsync|runCommand)\s*\(\s*\x60([^\x60]*\$\{[^\x60]*)\x60', dotAll: true);
    final eventPattern = RegExp(r'\b(world|system)\.(beforeEvents|afterEvents)\.([A-Za-z0-9_]+)');
    final apiPattern = RegExp(r'\b(world|system|Entity|Player|Block|ItemStack|Dimension|Container)\b');
    final scriptNotes = <String>[];
    for (final script in scripts) {
      if (script.size > 3 * 1024 * 1024) { scriptNotes.add(script.name + ': acima de 3 MB; não analisado.'); continue; }
      final source = utf8.decode(script.readBytes()!, allowMalformed: true);
      var count = 0;
      for (final match in commandPattern.allMatches(source)) {
        final command = (match.group(3) ?? '').trim();
        if (command.isNotEmpty) { commands.add(command); count++; }
      }
      for (final match in dynamicPattern.allMatches(source)) { dynamicCommands.add(script.name + ': comando construído com template/variáveis.'); }
      for (final match in eventPattern.allMatches(source)) { events.add(match.group(1)! + '.' + match.group(2)! + '.' + match.group(3)!); }
      for (final match in apiPattern.allMatches(source)) { apis.add(match.group(0)!); }
      scriptNotes.add(script.name + ': ' + count.toString() + ' chamada(s) literal(is) de comando.');
    }
    out.writeln('MACHINE GUARDIAN — ANALISADOR DE COMPORTAMENTO');
    out.writeln('Leitura estática: o addon não é executado.');
    out.writeln();
    out.writeln('=== RESUMO DO PACOTE ===');
    out.writeln('Manifests: ' + manifests.length.toString());
    out.writeln('Scripts JavaScript: ' + scripts.length.toString());
    out.writeln('Módulos: ' + (modules.isEmpty ? 'não identificados' : modules.join(', ')));
    out.writeln('Entradas de script: ' + (entries.isEmpty ? 'nenhuma declarada' : entries.join(', ')));
    out.writeln('Dependências: ' + (dependencies.isEmpty ? 'nenhuma declarada' : dependencies.join(', ')));
    out.writeln();
    out.writeln('=== COMANDOS DETECTADOS ===');
    if (commands.isEmpty) out.writeln('Nenhuma chamada literal runCommand/runCommandAsync identificada.');
    for (final command in commands.toList()..sort()) out.writeln('• ' + command);
    if (dynamicCommands.isNotEmpty) { out.writeln('Comandos dinâmicos:'); for (final item in dynamicCommands) out.writeln('• ' + item); }
    out.writeln();
    out.writeln('=== EVENTOS DETECTADOS ===');
    if (events.isEmpty) out.writeln('Nenhum padrão direto de evento world/system encontrado.');
    for (final event in events.toList()..sort()) out.writeln('• ' + event);
    out.writeln();
    out.writeln('=== APIs / OBJETOS REFERENCIADOS ===');
    if (apis.isEmpty) out.writeln('Nenhum identificador comum encontrado.');
    for (final api in apis.toList()..sort()) out.writeln('• ' + api);
    out.writeln();
    out.writeln('=== ARQUIVOS DE SCRIPT ===');
    for (final note in scriptNotes) out.writeln('• ' + note);
    out.writeln();
    out.writeln('=== REQUISITOS E OBSERVAÇÕES ===');
    if (modules.contains('script')) {
      out.writeln('• Confira se os caminhos entry existem e se @minecraft/server está declarado quando o código o importa.');
      out.writeln('• A versão do Minecraft e da Script API precisa ser compatível; algumas APIs podem depender de recursos experimentais.');
    }
    if (commands.isNotEmpty || dynamicCommands.isNotEmpty) {
      out.writeln('• runCommand/runCommandAsync executam comandos do Minecraft. O comando precisa existir na versão do jogo e ser permitido no contexto de execução.');
      out.writeln('• Alguns comandos exigem cheats, permissões de operador, alvo válido, dimensão ou condições específicas.');
    }
    if (events.any((e) => e.contains('beforeEvents'))) out.writeln('• beforeEvents pode impor restrições às operações permitidas durante o evento.');
    out.writeln();
    out.writeln('LIMITAÇÕES: análise estática, sem executar o addon. Comandos construídos por concatenação, variáveis ou funções podem não ser recuperados por completo. APIs detectadas não provam compatibilidade com a versão instalada.');
    return out.toString();
  }
}