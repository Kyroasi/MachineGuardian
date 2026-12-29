import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:archive/archive.dart';

class AddonRepairResult {
  final Uint8List bytes;
  final List<String> changes;
  final List<String> manualIssues;

  const AddonRepairResult({
    required this.bytes,
    required this.changes,
    required this.manualIssues,
  });

  String get report {
    final out = StringBuffer()
      ..writeln('MACHINE GUARDIAN - RELATÓRIO DE REPARO')
      ..writeln()
      ..writeln('=== CORREÇÕES APLICADAS ===');
    if (changes.isEmpty) {
      out.writeln('Nenhuma correção automática segura foi aplicada.');
    } else {
      for (final change in changes) {
        out.writeln('CORRIGIDO: $change');
      }
    }
    out.writeln();
    out.writeln('=== PENDÊNCIAS ===');
    if (manualIssues.isEmpty) {
      out.writeln('Nenhuma pendência estrutural adicional identificada nesta etapa.');
    } else {
      for (final issue in manualIssues) {
        out.writeln('REVISAR: $issue');
      }
    }
    out.writeln();
    out.writeln('O pacote foi recompactado e reaberto para verificar sua estrutura ZIP. '
        'Isso não substitui um teste dentro do Minecraft.');
    return out.toString();
  }
}

class AddonRepairService {
  static final _uuid = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
    caseSensitive: false,
  );

  static String _newUuid() {
    final random = math.Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((v) => v.toRadixString(16).padLeft(2, '0')).join();
    return '\${hex.substring(0, 8)}-\${hex.substring(8, 12)}-'
        '\${hex.substring(12, 16)}-\${hex.substring(16, 20)}-\${hex.substring(20)}';
  }

  static AddonRepairResult repair(Uint8List input, String fileName) {
    final changes = <String>[];
    final manual = <String>[];
    final usedUuids = <String>{};
    final root = ZipDecoder().decodeBytes(
      input,
      verify: true,
      throwOnError: true,
    );

    if (root.files.isEmpty) {
      throw const FormatException('O pacote ZIP está vazio.');
    }

    final nested = <int>[];
    for (var i = 0; i < root.files.length; i++) {
      final entry = root.files[i];
      if (entry.isFile && entry.name.toLowerCase().endsWith('.mcpack')) {
        nested.add(i);
      }
    }

    if (nested.isEmpty) {
      _repairManifests(root, fileName, usedUuids, changes, manual);
    } else {
      _repairManifests(root, fileName, usedUuids, changes, manual);
      for (final index in nested) {
        final entry = root.files[index];
        try {
          final inner = ZipDecoder().decodeBytes(
            entry.readBytes()!,
            verify: true,
            throwOnError: true,
          );
          _repairManifests(inner, entry.name, usedUuids, changes, manual);
          root.addFile(ArchiveFile.bytes(
            entry.name,
            ZipEncoder().encodeBytes(inner),
          ));
        } catch (e) {
          manual.add('\${entry.name}: pacote interno não pôde ser processado (\$e).');
        }
      }
    }

    final output = Uint8List.fromList(ZipEncoder().encodeBytes(root));
    ZipDecoder().decodeBytes(output, verify: true, throwOnError: true);

    return AddonRepairResult(
      bytes: output,
      changes: changes,
      manualIssues: manual,
    );
  }

  static void _repairManifests(
    Archive archive,
    String packageName,
    Set<String> usedUuids,
    List<String> changes,
    List<String> manual,
  ) {
    final manifests = archive.files
        .where((entry) {
          final name = entry.name.toLowerCase();
          return entry.isFile &&
              (name == 'manifest.json' || name.endsWith('/manifest.json'));
        })
        .toList();

    if (manifests.isEmpty) {
      manual.add('\$packageName: manifest.json não encontrado.');
      return;
    }

    for (final entry in manifests) {
      Map<String, dynamic> manifest;
      try {
        final decoded = jsonDecode(utf8.decode(entry.readBytes()!));
        if (decoded is! Map) {
          manual.add('\$packageName/\${entry.name}: manifesto não é um objeto JSON.');
          continue;
        }
        manifest = Map<String, dynamic>.from(decoded);
      } catch (_) {
        manual.add('\$packageName/\${entry.name}: JSON inválido; não foi alterado.');
        continue;
      }

      final header = manifest['header'];
      final modules = manifest['modules'];
      if (header is! Map || modules is! List || modules.isEmpty) {
        manual.add('\$packageName/\${entry.name}: header ou modules ausente/inválido.');
        continue;
      }

      var changed = false;
      final fixedHeader = Map<String, dynamic>.from(header);
      final headerUuid = fixedHeader['uuid']?.toString().trim() ?? '';
      if (headerUuid.isEmpty) {
        final replacement = _newUuid();
        fixedHeader['uuid'] = replacement;
        usedUuids.add(replacement);
        changes.add('\$packageName: criado UUID ausente do cabeçalho (\$replacement).');
        changed = true;
      } else if (!_uuid.hasMatch(headerUuid)) {
        manual.add('\$packageName: UUID do cabeçalho inválido; exige análise das referências.');
      } else if (!usedUuids.add(headerUuid.toLowerCase())) {
        manual.add('\$packageName: UUID do cabeçalho duplicado; não alterado automaticamente.');
      }

      final fixedModules = <dynamic>[];
      for (var i = 0; i < modules.length; i++) {
        final value = modules[i];
        if (value is! Map) {
          fixedModules.add(value);
          manual.add('\$packageName: módulo \${i + 1} tem formato inválido.');
          continue;
        }
        final module = Map<String, dynamic>.from(value);
        final moduleUuid = module['uuid']?.toString().trim() ?? '';
        if (moduleUuid.isEmpty) {
          final replacement = _newUuid();
          module['uuid'] = replacement;
          usedUuids.add(replacement);
          changes.add('\$packageName: criado UUID ausente do módulo \${i + 1} (\$replacement).');
          changed = true;
        } else if (!_uuid.hasMatch(moduleUuid)) {
          manual.add('\$packageName: UUID do módulo \${i + 1} inválido; exige análise das referências.');
        } else if (!usedUuids.add(moduleUuid.toLowerCase())) {
          manual.add('\$packageName: UUID duplicado no módulo \${i + 1}; não alterado automaticamente.');
        }
        fixedModules.add(module);
      }

      if (changed) {
        manifest['header'] = fixedHeader;
        manifest['modules'] = fixedModules;
        archive.addFile(ArchiveFile.string(
          entry.name,
          const JsonEncoder.withIndent('  ').convert(manifest),
        ));
      }
    }
  }
}
