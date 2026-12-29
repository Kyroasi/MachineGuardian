import 'package:archive/archive.dart';

class SecurityInspection {
  static const _scriptExtensions = {
    '.js', '.mjs', '.json', '.html', '.htm', '.xml', '.mcfunction', '.txt',
  };

  static const _executableExtensions = {
    '.exe', '.dll', '.apk', '.jar', '.bat', '.cmd', '.ps1', '.sh', '.so', '.dex',
  };

  static final _patterns = <RegExp, String>{
    RegExp(r'\beval\s*\(', caseSensitive: false):
        'uso de eval(), que executa texto como código',
    RegExp(r'\bnew\s+Function\s*\(', caseSensitive: false):
        'criação dinâmica de funções a partir de texto',
    RegExp(r'\b(atob|Buffer\.from)\s*\(', caseSensitive: false):
        'possível decodificação de conteúdo embutido',
    RegExp(r'\b(fetch|XMLHttpRequest|WebSocket)\b', caseSensitive: false):
        'referência a comunicação de rede',
    RegExp(r'\b(child_process|powershell|cmd\.exe|process\.start)\b', caseSensitive: false):
        'referência a comando ou processo externo',
  };

  static List<String> inspect(Archive archive, String packageName) {
    final findings = <String>[];
    for (final entry in archive.files.where((item) => item.isFile)) {
      final path = entry.name.replaceAll('\\', '/');
      final lower = path.toLowerCase();
      if (path.startsWith('/') || path.split('/').any((part) => part == '..')) {
        findings.add(packageName + ' / ' + path +
            ': caminho incomum que pode tentar sair da pasta do pacote.');
      }

      final dot = lower.lastIndexOf('.');
      final extension = dot < 0 ? '' : lower.substring(dot);
      if (_executableExtensions.contains(extension)) {
        findings.add(packageName + ' / ' + path +
            ': arquivo executável ou binário incomum em um addon.');
      }

      if (!_scriptExtensions.contains(extension) || entry.size > 512 * 1024) {
        continue;
      }

      final bytes = entry.readBytes();
      if (bytes == null || bytes.isEmpty) continue;
      final source = String.fromCharCodes(bytes);
      for (final item in _patterns.entries) {
        if (item.key.hasMatch(source)) {
          findings.add(packageName + ' / ' + path + ': ' + item.value + '.');
        }
      }
    }
    return findings.toSet().toList();
  }
}
