
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'services/security_inspection.dart';
import 'services/addon_behavior_analyzer.dart';
import 'services/addon_repair_service.dart';

const purple = Color(0xFF9461FF);
const background = Color(0xFF09090D);
const surface = Color(0xFF17171F);
const muted = Color(0xFF9999A8);

void main() {
  runApp(const MachineGuardianApp());
}

class MachineGuardianApp extends StatelessWidget {
  const MachineGuardianApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Machine Guardian',
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: background,
        colorScheme: const ColorScheme.dark(
          primary: purple,
          surface: surface,
        ),
        useMaterial3: true,
      ),
      home: const GuardianHome(),
    );
  }
}

class GuardianHome extends StatefulWidget {
  const GuardianHome({super.key});

  @override
  State<GuardianHome> createState() => _GuardianHomeState();
}

class _GuardianHomeState extends State<GuardianHome> {
  int selectedPage = 0;
  bool scanning = false;

  String scanStep = '';
  double scanProgress = 0;

  String? resultTitle;
  String? resultDetails;

  List<Map<String, dynamic>> history = [];
  double textScale = 1.0;
  bool compactUi = false;
  Uint8List? selectedAddonBytes;
  String? selectedAddonName;
  bool repairingAddon = false;

  @override
  void initState() {
    super.initState();
    _loadHistory();
    _loadPreferences();
  }

  Future<void> _loadPreferences() async {
    final prefs = await SharedPreferences.getInstance();
    if (!mounted) return;
    setState(() {
      textScale = prefs.getDouble('guardian_text_scale') ?? 1.0;
      compactUi = prefs.getBool('guardian_compact_ui') ?? false;
    });
  }

  Future<void> _savePreferences() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setDouble('guardian_text_scale', textScale);
    await prefs.setBool('guardian_compact_ui', compactUi);
  }

  Future<void> _loadHistory() async {
    final prefs = await SharedPreferences.getInstance();
    final saved = prefs.getString('guardian_history');
    if (saved == null || !mounted) return;
    try {
      final decoded = jsonDecode(saved) as List<dynamic>;
      setState(() => history = decoded
          .whereType<Map>()
          .map((item) => Map<String, dynamic>.from(item))
          .toList());
    } catch (_) {
      await prefs.remove('guardian_history');
    }
  }

  Future<void> _saveHistory() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('guardian_history', jsonEncode(history));
  }

  Future<void> _openHistoryItem(Map<String, dynamic> item) async {
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        backgroundColor: surface,
        title: Text(item['name']?.toString() ?? 'Análise'),
        content: SingleChildScrollView(
          child: SelectableText(item['details']?.toString() ?? 'Relatório indisponível.'),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext),
            child: const Text('Fechar'),
          ),
          FilledButton.icon(
            onPressed: () async {
              Navigator.pop(dialogContext);
              await _exportText(
                'MachineGuardian-relatorio.txt',
                item['details']?.toString() ?? '',
              );
            },
            icon: const Icon(Icons.download_outlined),
            label: const Text('Exportar'),
          ),
        ],
      ),
    );
  }

  Future<void> _exportText(String fileName, String content) async {
    try {
      final saved = await FilePicker.saveFile(
        fileName: fileName,
        bytes: Uint8List.fromList(utf8.encode(content)),
        mimeType: 'text/plain',
        dialogTitle: 'Salvar relatório do Machine Guardian',
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(saved == null ? 'Exportação cancelada.' : 'Relatório exportado.')),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível exportar: $e')),
      );
    }
  }

  Future<void> updateProgress(String step, double value) async {
    if (!mounted) return;

    setState(() {
      scanStep = step;
      scanProgress = value;
    });

    await Future<void>.delayed(
      const Duration(milliseconds: 35),
    );
  }

  Future<void> checkFileIntegrity() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['mcaddon', 'mcpack', 'mcworld', 'zip'],
    );
    if (file == null || !mounted) return;
    try {
      final bytes = await file.readAsBytes();
      final digest = sha256.convert(bytes).toString();
      final archive = ZipDecoder().decodeBytes(bytes, verify: true, throwOnError: true);
      final reports = <SecurityReport>[
        SecurityInspection.inspect(archive, digest),
      ];
      for (final nested in archive.files.where((entry) =>
          entry.isFile && entry.name.toLowerCase().endsWith('.mcpack'))) {
        try {
          final inner = ZipDecoder().decodeBytes(
            nested.readBytes()!, verify: true, throwOnError: true,
          );
          reports.add(SecurityInspection.inspect(inner, digest));
        } catch (_) {
          reports.add(SecurityReport(
            [const SecurityCheck(
              'Pacote interno',
              CheckStatus.warning,
              'O MCpack interno não pôde ser aberto para inspeção.',
            )],
            digest,
          ));
        }
      }
      final totalWarnings = reports.fold<int>(0, (sum, r) => sum + r.warnings);
      final details = reports.asMap().entries.map((entry) {
        final prefix = entry.key == 0 ? 'PACOTE PRINCIPAL' : 'PACOTE INTERNO ${entry.key}';
        return prefix + '\n' + entry.value.text;
      }).join('\n\n');
      final title = totalWarnings == 0
          ? 'Inspeção concluída: sem indicadores conhecidos'
          : '${totalWarnings} indicador(es) para revisar';
      final item = {
        'name': file.name,
        'title': title,
        'details': details,
        'date': DateTime.now().toIso8601String(),
        'sha256': digest,
      };
      if (!mounted) return;
      setState(() {
        resultTitle = title;
        resultDetails = details;
        history.insert(0, item);
        if (history.length > 50) history = history.take(50).toList();
        selectedPage = 0;
      });
      await _saveHistory();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível inspecionar o arquivo: $e')),
      );
    }
  }

  Future<void> openFileManager() async {
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty || !mounted) return;

    final lines = <String>[];
    for (final file in files) {
      final bytes = await file.readAsBytes();
      lines.add('Arquivo: ${file.name}');
      lines.add('Tamanho: ${bytes.length} bytes');
      lines.add('Formato: ${file.extension?.toUpperCase() ?? 'desconhecido'}');
      lines.add('SHA-256: ${sha256.convert(bytes)}');
      lines.add('');
    }

    final details = 'MACHINE GUARDIAN — GERENCIADOR DE ARQUIVOS\\n'
        'Itens selecionados: ${files.length}\\n\\n'
        '${lines.join('\\n')}'
        'Os arquivos originais não foram alterados.';
    if (!mounted) return;
    setState(() {
      resultTitle = '${files.length} arquivo(s) inspecionado(s)';
      resultDetails = details;
      history.insert(0, {
        'name': 'Seleção de arquivos',
        'title': resultTitle,
        'details': details,
        'date': DateTime.now().toIso8601String(),
      });
      if (history.length > 50) history = history.take(50).toList();
      selectedPage = 0;
    });
    await _saveHistory();
  }

  Future<void> analyzeAddonBehavior() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['mcaddon', 'mcpack', 'mcworld', 'zip'],
    );
    if (file == null || !mounted) return;
    try {
      final bytes = await file.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes, verify: true, throwOnError: true);
      final reports = <String>[AddonBehaviorAnalyzer.analyze(archive)];
      for (final nested in archive.files.where((e) =>
          e.isFile && e.name.toLowerCase().endsWith('.mcpack'))) {
        try {
          final inner = ZipDecoder().decodeBytes(
            nested.readBytes()!, verify: true, throwOnError: true,
          );
          reports.add('PACOTE INTERNO: ' + nested.name + '\\n' +
              AddonBehaviorAnalyzer.analyze(inner));
        } catch (_) {
          reports.add('PACOTE INTERNO: ' + nested.name + ' — não foi possível abrir.');
        }
      }
      final details = reports.join('\\n\\n');
      final item = {
        'name': file.name,
        'title': 'Análise de comportamento concluída',
        'details': details,
        'date': DateTime.now().toIso8601String(),
        'sha256': sha256.convert(bytes).toString(),
      };
      if (!mounted) return;
      setState(() {
        resultTitle = 'Análise de comportamento concluída';
        resultDetails = details;
        history.insert(0, item);
        if (history.length > 50) history = history.take(50).toList();
        selectedPage = 0;
      });
      await _saveHistory();
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Não foi possível analisar o comportamento: ' + e.toString())),
      );
    }
  }

  Future<void> compareAddons() async {
    final files = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['mcaddon', 'mcpack', 'mcworld'],
    );
    if (files.length < 2 || !mounted) {
      if (mounted && files.length == 1) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Selecione pelo menos dois pacotes para comparar.')),
        );
      }
      return;
    }
    final uuidOwners = <String, String>{};
    final collisions = <String>[];
    final notes = <String>[];
    for (final file in files) {
      try {
        final bytes = await file.readAsBytes();
        final archive = ZipDecoder().decodeBytes(bytes);
        var found = 0;
        for (final entry in archive.files.where((e) =>
            e.isFile && e.name.toLowerCase().endsWith('manifest.json'))) {
          try {
            final decoded = jsonDecode(utf8.decode(List<int>.from(entry.content)));
            if (decoded is! Map) continue;
            final header = decoded['header'];
            if (header is Map && header['uuid'] != null) {
              final uuid = header['uuid'].toString().toLowerCase();
              found++;
              if (uuidOwners.containsKey(uuid)) {
                collisions.add('UUID de cabeçalho $uuid aparece em '
                    '${uuidOwners[uuid]} e ${file.name}.');
              } else {
                uuidOwners[uuid] = file.name;
              }
            }
            final modules = decoded['modules'];
            if (modules is List) {
              for (final module in modules.whereType<Map>()) {
                final uuid = module['uuid']?.toString().toLowerCase();
                if (uuid == null || uuid.isEmpty) continue;
                found++;
                if (uuidOwners.containsKey(uuid)) {
                  collisions.add('UUID de módulo $uuid aparece em '
                      '${uuidOwners[uuid]} e ${file.name}.');
                } else {
                  uuidOwners[uuid] = file.name;
                }
              }
            }
          } catch (_) {
            notes.add('${file.name}: manifesto ilegível em ${entry.name}.');
          }
        }
        notes.add('${file.name}: $found identificador(es) encontrado(s).');
      } catch (_) {
        notes.add('${file.name}: não foi possível abrir como pacote ZIP.');
      }
    }
    final details = StringBuffer()
      ..writeln('MACHINE GUARDIAN - COMPARAÇÃO')
      ..writeln('Pacotes selecionados: ${files.length}')
      ..writeln('UUIDs únicos: ${uuidOwners.length}')
      ..writeln()
      ..writeln('=== RESULTADO ===');
    if (collisions.isEmpty) {
      details.writeln('Nenhuma colisão de UUID foi identificada.');
    } else {
      for (final collision in collisions) {
        details.writeln('CONFLITO: $collision');
      }
    }
    details.writeln();
    details.writeln('=== PACOTES ===');
    for (final note in notes) {
      details.writeln(note);
    }
    details.writeln();
    details.writeln('Esta comparação verifica UUIDs declarados nos manifests. '
        'Não executa os addons nem garante compatibilidade completa no jogo.');
    final report = details.toString();
    final item = {
      'name': '${files.length} pacotes comparados',
      'title': collisions.isEmpty ? 'Nenhuma colisão identificada' : '${collisions.length} colisão(ões) de UUID',
      'details': report,
      'date': DateTime.now().toIso8601String(),
    };
    if (!mounted) return;
    setState(() {
      resultTitle = item['title'] as String;
      resultDetails = report;
      history.insert(0, item);
      if (history.length > 50) history = history.take(50).toList();
      selectedPage = 0;
    });
    await _saveHistory();
  }

  Future<void> repairSelectedAddon() async {
    if (repairingAddon || selectedAddonBytes == null || selectedAddonName == null) return;
    final originalName = selectedAddonName!;
    final lower = originalName.toLowerCase();
    if (!lower.endsWith('.mcaddon') && !lower.endsWith('.mcpack')) return;
    setState(() => repairingAddon = true);
    try {
      final original = Uint8List.fromList(selectedAddonBytes!);
      final result = AddonRepairService.repair(original, originalName);
      final extension = lower.endsWith('.mcaddon') ? '.mcaddon' : '.mcpack';
      final base = originalName.substring(0, originalName.length - extension.length);
      final outputName = base + '_corrigido' + extension;
      final saved = await FilePicker.saveFile(
        fileName: outputName,
        bytes: result.bytes,
        mimeType: 'application/zip',
        dialogTitle: 'Salvar cópia corrigida do addon',
      );
      if (!mounted) return;
      if (saved == null) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Salvamento cancelado. O original foi preservado.')),
        );
        return;
      }
      final details = result.report +
          '\nOriginal: ' + originalName +
          '\nGerado: ' + outputName +
          '\nSHA-256 original: ' + sha256.convert(original).toString() +
          '\nSHA-256 gerado: ' + sha256.convert(result.bytes).toString() +
          '\nO original não foi sobrescrito.';
      final title = result.changes.isEmpty
          ? 'Pacote reempacotado; sem correção segura aplicada'
          : result.changes.length.toString() + ' correção(ões) aplicada(s)';
      final item = {
        'name': outputName,
        'title': title,
        'details': details,
        'date': DateTime.now().toIso8601String(),
        'sha256': sha256.convert(result.bytes).toString(),
      };
      setState(() {
        resultTitle = title;
        resultDetails = details;
        history.insert(0, item);
        if (history.length > 50) history = history.take(50).toList();
        selectedPage = 0;
      });
      await _saveHistory();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Novo pacote salvo: ' + outputName)),
      );
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Falha no reparo: $e')),
      );
    } finally {
      if (mounted) setState(() => repairingAddon = false);
    }
  }

  Future<void> scanFile() async {
    if (scanning) return;

    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['mcaddon', 'mcpack', 'mcworld'],
    );

    if (file == null || !mounted) return;

    setState(() {
      scanning = true;
      resultTitle = null;
      resultDetails = null;
      scanProgress = 0;
      scanStep = 'Preparando análise...';
    });

    try {
      final length = file.lengthSync() ?? await file.length();

      if (length == null || length == 0) {
        throw Exception('Arquivo vazio ou inacessível.');
      }

      if (length > 100 * 1024 * 1024) {
        throw Exception('O limite de análise é de 100 MB.');
      }

      await updateProgress('Lendo arquivo selecionado...', 0.05);

      final bytes = await file.readAsBytes();
      if (file.name.toLowerCase().endsWith('.mcaddon') ||
          file.name.toLowerCase().endsWith('.mcpack')) {
        selectedAddonBytes = Uint8List.fromList(bytes);
        selectedAddonName = file.name;
      } else {
        selectedAddonBytes = null;
        selectedAddonName = null;
      }

      await updateProgress('Abrindo pacote principal...', 0.12);

      final root = ZipDecoder().decodeBytes(bytes);

      if (root.files.isEmpty) {
        throw Exception('O arquivo compactado está vazio.');
      }

      if (root.files.length > 5000) {
        throw Exception('O pacote possui arquivos demais para esta análise.');
      }

      final warnings = <String>[];
      final errors = <String>[];
      final reports = <String>[];
      final tree = <String>[];

      final headerUuids = <String, String>{};
      final moduleUuids = <String, String>{};
      final allUuids = <String, String>{};
      final dependencies = <Map<String, String>>[];

      int totalFiles = 0;
      int manifestCount = 0;
      int packageCount = 0;
      int readmeCount = 0;

      Future<void> analyzePackage(
        Archive archive,
        String packageFile,
      ) async {
        packageCount++;

        final entries = archive.files.where((e) => e.isFile).toList();

        totalFiles += entries.length;

        final lowerNames = entries
            .map((e) => e.name.toLowerCase())
            .toSet();

        final packageManifests = entries.where((e) {
          final name = e.name.toLowerCase();
          return name == 'manifest.json' ||
              name.endsWith('/manifest.json');
        }).toList();

        final readmes = entries.where((e) {
          final name = e.name.toLowerCase();
          return name == 'readme' ||
              name.endsWith('/readme') ||
              name.endsWith('readme.md') ||
              name.endsWith('readme.txt');
        });

        readmeCount += readmes.length;

        final folders = <String>{};

        for (final entry in entries) {
          final parts = entry.name.split('/');
          if (parts.length > 1) {
            folders.add(parts.first);
          }

          if (tree.length < 100) {
            tree.add('${packageFile} / ${entry.name}');
          }
        }

        reports.add(
          'PACOTE: $packageFile\n'
          'Arquivos: ${entries.length}\n'
          'Pastas principais: '
          '${folders.isEmpty ? "Nenhuma" : folders.join(", ")}\n'
          'README encontrados: ${readmes.length}',
        );

        if (packageManifests.isEmpty) {
          warnings.add(
            '$packageFile: manifest.json não encontrado.',
          );
          return;
        }

        for (final manifest in packageManifests) {
          await updateProgress(
            'Lendo ${manifest.name} em $packageFile...',
            0.30,
          );

          try {
            if (manifest.size > 1024 * 1024) {
              warnings.add(
                '$packageFile: manifest ultrapassou 1 MB.',
              );
              continue;
            }

            final text = utf8.decode(
              List<int>.from(manifest.content),
            );

            final decoded = jsonDecode(text);

            if (decoded is! Map<String, dynamic>) {
              errors.add(
                '$packageFile: manifest não possui um objeto JSON válido.',
              );
              continue;
            }

            manifestCount++;

            final header = decoded['header'];
            final modules = decoded['modules'];

            if (header is! Map) {
              errors.add(
                '$packageFile: cabeçalho do manifest inválido.',
              );
              continue;
            }

            final packName =
                header['name']?.toString() ?? packageFile;

            final packUuid =
                header['uuid']?.toString().toLowerCase() ?? '';

            final version = header['version'];

            reports.add(
              '\nIDENTIFICAÇÃO\n'
              'Nome: $packName\n'
              'UUID: ${packUuid.isEmpty ? "Ausente" : packUuid}\n'
              'Versão: ${version ?? "Não informada"}\n'
              'Versão mínima do Minecraft: '
              '${header['min_engine_version'] ?? "Não informada"}',
            );

            if (packUuid.isEmpty) {
              errors.add('$packName: UUID do cabeçalho ausente.');
            } else if (!RegExp(
              r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$',
            ).hasMatch(packUuid)) {
              errors.add('$packName: formato de UUID inválido.');
            } else if (allUuids.containsKey(packUuid)) {
              errors.add('$packName: UUID duplicado com ${allUuids[packUuid]}.');
            } else {
              headerUuids[packUuid] = packName;
              allUuids[packUuid] = packName;
            }

            if (version is! List || version.length != 3) {
              warnings.add(
                '$packName: versão do cabeçalho fora do formato esperado.',
              );
            }

            if (modules is! List || modules.isEmpty) {
              errors.add('$packName: nenhum módulo declarado.');
            } else {
              for (final module in modules) {
                if (module is! Map) {
                  warnings.add('$packName: módulo com estrutura inválida.');
                  continue;
                }

                final type = module['type']?.toString() ?? '';
                final moduleUuid =
                    module['uuid']?.toString().toLowerCase() ?? '';

                reports.add('Módulo identificado: $type');

                if (type == 'resources') {
                  reports.add('Categoria: Resource Pack');
                } else if (type == 'data' || type == 'script') {
                  reports.add('Categoria: Behavior Pack');
                }

                if (moduleUuid.isEmpty) {
                  errors.add('$packName: módulo sem UUID.');
                } else if (allUuids.containsKey(moduleUuid)) {
                  errors.add('$packName: UUID de módulo duplicado com ${allUuids[moduleUuid]}.');
                } else {
                  moduleUuids[moduleUuid] = packName;
                  allUuids[moduleUuid] = packName;
                }

                final entryPath = module['entry']?.toString();

                if (entryPath != null &&
                    !lowerNames.contains(entryPath.toLowerCase())) {
                  errors.add(
                    '$packName: arquivo de entrada ausente: $entryPath',
                  );
                }
              }
            }

            final deps = decoded['dependencies'];

            if (deps is List) {
              for (final dependency in deps) {
                if (dependency is! Map) continue;

                final uuid =
                    dependency['uuid']?.toString().toLowerCase();

                if (uuid == null || uuid.isEmpty) continue;

                dependencies.add({
                  'uuid': uuid,
                  'owner': packName,
                });

                reports.add(
                  'Dependência declarada: $uuid',
                );
              }
            }
          } on FormatException {
            errors.add(
              '$packageFile: JSON inválido em ${manifest.name}.',
            );
          } catch (e) {
            warnings.add(
              '$packageFile: erro ao ler ${manifest.name}: $e',
            );
          }
        }
      }

      await updateProgress('Identificando pacotes internos...', 0.20);

      final nestedPackages = root.files.where((entry) {
        final name = entry.name.toLowerCase();

        return entry.isFile &&
            (name.endsWith('.mcpack') || name.endsWith('.zip'));
      }).toList();

      final rootManifests = root.files.where((entry) {
        final name = entry.name.toLowerCase();

        return entry.isFile &&
            (name == 'manifest.json' ||
                name.endsWith('/manifest.json'));
      }).toList();

      if (rootManifests.isNotEmpty) {
        await analyzePackage(root, file.name);
      }

      for (int i = 0; i < nestedPackages.length; i++) {
        final entry = nestedPackages[i];

        final progress = nestedPackages.isEmpty
            ? 0.50
            : 0.25 + (0.35 * (i + 1) / nestedPackages.length);

        await updateProgress(
          'Abrindo pacote ${i + 1}/${nestedPackages.length}: '
          '${entry.name}...',
          progress,
        );

        try {
          final innerBytes = List<int>.from(entry.content);

          if (innerBytes.length > 100 * 1024 * 1024) {
            warnings.add('${entry.name}: pacote interno muito grande.');
            continue;
          }

          final inner = ZipDecoder().decodeBytes(innerBytes);

          if (inner.files.length > 5000) {
            warnings.add('${entry.name}: arquivos demais.');
            continue;
          }

          await analyzePackage(inner, entry.name);
        } catch (_) {
          errors.add('${entry.name}: pacote interno inválido.');
        }
      }

      if (nestedPackages.isEmpty && rootManifests.isEmpty) {
        warnings.add(
          'Nenhum manifest foi encontrado na raiz ou em pacotes internos.',
        );
      }

      await updateProgress('Conferindo dependências...', 0.78);

      for (final dependency in dependencies) {
        final uuid = dependency['uuid']!;
        final owner = dependency['owner']!;

        if (!headerUuids.containsKey(uuid)) {
          warnings.add(
            '$owner: dependência $uuid não encontrada nos pacotes '
            'selecionados. Ela pode ser externa.',
          );
        }
      }

      await updateProgress('Montando relatório...', 0.92);

      final report = StringBuffer();

      report.writeln('MACHINE GUARDIAN - RELATÓRIO');
      report.writeln('Arquivo: ${file.name}');
      report.writeln('Tamanho: ${(length / 1024).toStringAsFixed(1)} KB');
      report.writeln('Pacotes analisados: $packageCount');
      report.writeln('Arquivos lidos: $totalFiles');
      report.writeln('SHA-256 do arquivo: ${sha256.convert(bytes)}');
      report.writeln('Manifests válidos: $manifestCount');
      report.writeln('READMEs encontrados: $readmeCount');
      report.writeln();

      report.writeln('=== PACOTES E IDENTIFICAÇÕES ===');

      for (final item in reports) {
        report.writeln(item);
        report.writeln();
      }

      report.writeln('=== ERROS ===');

      if (errors.isEmpty) {
        report.writeln('Nenhum erro estrutural conhecido encontrado.');
      } else {
        for (final error in errors) {
          report.writeln('ERRO: $error');
        }
      }

      report.writeln();
      report.writeln('=== AVISOS ===');

      if (warnings.isEmpty) {
        report.writeln('Nenhum aviso.');
      } else {
        for (final warning in warnings) {
          report.writeln('AVISO: $warning');
        }
      }

      report.writeln();
      report.writeln('=== ÁRVORE DE ARQUIVOS ===');

      for (final item in tree) {
        report.writeln(item);
      }

      if (totalFiles > tree.length) {
        report.writeln(
          '... e mais ${totalFiles - tree.length} arquivos.',
        );
      }

      report.writeln();
      report.writeln('=== ORIENTAÇÕES ===');

      if (errors.isEmpty && warnings.isEmpty) {
        report.writeln(
          'Não foram encontrados problemas estruturais conhecidos. '
          'Isso não garante compatibilidade completa com o Minecraft.',
        );
      } else {
        report.writeln(
          'Revise os erros e avisos acima. '
          'O Guardian ainda não altera o arquivo original.',
        );
      }

      await updateProgress('Análise concluída!', 1);

      if (!mounted) return;

      setState(() {
        resultTitle = errors.isNotEmpty
            ? '${errors.length} erro(s) encontrado(s)'
            : warnings.isNotEmpty
                ? '${warnings.length} aviso(s) para verificar'
                : 'Análise concluída sem alertas conhecidos';

        resultDetails = report.toString();
        history.insert(0, {
          'name': file.name,
          'title': resultTitle,
          'details': report.toString(),
          'date': DateTime.now().toIso8601String(),
          'sha256': sha256.convert(bytes).toString(),
        });
        if (history.length > 50) history = history.take(50).toList();
        _saveHistory();
      });
    } catch (e) {
      if (!mounted) return;

      setState(() {
        resultTitle = 'Não foi possível analisar';
        resultDetails = e.toString().replaceFirst('Exception: ', '');
      });
    } finally {
      if (mounted) {
        setState(() => scanning = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final pages = [
      homePage(),
      toolsPage(),
      historyPage(),
      settingsPage(),
    ];

    return Scaffold(
      body: MediaQuery(
        data: MediaQuery.of(context).copyWith(
          textScaler: TextScaler.linear(textScale),
        ),
        child: SafeArea(child: pages[selectedPage]),
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: surface,
        indicatorColor: purple.withValues(alpha: 0.18),
        selectedIndex: selectedPage,
        onDestinationSelected: (index) {
          setState(() => selectedPage = index);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Início',
          ),
          NavigationDestination(
            icon: Icon(Icons.grid_view_outlined),
            selectedIcon: Icon(Icons.grid_view),
            label: 'Ferramentas',
          ),
          NavigationDestination(
            icon: Icon(Icons.history),
            label: 'Histórico',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            label: 'Configurações',
          ),
        ],
      ),
    );
  }

  Widget homePage() {
    return ListView(
      padding: EdgeInsets.all(compactUi ? 14 : 22),
      children: [
        const SizedBox(height: 12),
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: purple.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(15),
              ),
              child: const Icon(
                Icons.shield_outlined,
                color: purple,
                size: 29,
              ),
            ),
            const SizedBox(width: 12),
            const Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'MACHINE GUARDIAN',
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.bold,
                    letterSpacing: 1,
                  ),
                ),
                Text(
                  'Uma tecnologia da Machine Studio',
                  style: TextStyle(color: muted, fontSize: 11),
                ),
              ],
            ),
          ],
        ),
        const SizedBox(height: 38),
        const Text(
          'Gerencie seus addons',
          style: TextStyle(fontSize: 29, fontWeight: FontWeight.w300),
        ),
        const Text(
          'com mais clareza.',
          style: TextStyle(
            fontSize: 29,
            fontWeight: FontWeight.bold,
            color: purple,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Diagnóstico de pacotes Bedrock, comparação de dependências e inspeção local de segurança.',
          style: TextStyle(color: muted, height: 1.5),
        ),
        const SizedBox(height: 28),
        Container(
          padding: const EdgeInsets.all(21),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              colors: [purple.withValues(alpha: 0.25), surface],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(22),
            border: Border.all(
              color: purple.withValues(alpha: 0.35),
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(
                Icons.document_scanner_outlined,
                color: purple,
                size: 30,
              ),
              const SizedBox(height: 17),
              const Text(
                'Addon Scanner',
                style: TextStyle(
                  fontSize: 20,
                  fontWeight: FontWeight.bold,
                ),
              ),
              const SizedBox(height: 7),
              const Text(
                'Analise BP, RP, manifests, módulos, UUIDs e dependências.',
                style: TextStyle(color: muted, height: 1.5),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: scanning ? null : scanFile,
                  icon: scanning
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                          ),
                        )
                      : const Icon(Icons.search),
                  label: Text(
                    scanning ? 'Analisando...' : 'Selecionar addon',
                  ),
                  style: FilledButton.styleFrom(
                    backgroundColor: purple,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                  ),
                ),
              ),
            ],
          ),
        ),
        if (scanning) ...[
          const SizedBox(height: 18),
          Container(
            padding: const EdgeInsets.all(17),
            decoration: BoxDecoration(
              color: surface,
              borderRadius: BorderRadius.circular(16),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Análise em andamento',
                  style: TextStyle(fontWeight: FontWeight.bold),
                ),
                const SizedBox(height: 12),
                LinearProgressIndicator(
                  value: scanProgress,
                  color: purple,
                  backgroundColor: Colors.white12,
                ),
                const SizedBox(height: 10),
                Text(
                  scanStep,
                  style: const TextStyle(color: muted, fontSize: 12),
                ),
                const SizedBox(height: 5),
                Text(
                  '${(scanProgress * 100).round()}%',
                  style: const TextStyle(color: purple, fontSize: 12),
                ),
              ],
            ),
          ),
        ],
        if (resultTitle != null) ...[
          const SizedBox(height: 22),
          resultCard(),
        ],
        const SizedBox(height: 16),
        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: Colors.white10),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('O que vale conferir antes de importar',
                  style: TextStyle(fontWeight: FontWeight.w600)),
              SizedBox(height: 8),
              Text(
                '• O header UUID identifica o pacote; o UUID do módulo identifica cada módulo.\n'
                '• A dependência de um Resource Pack precisa apontar para o UUID correto do Behavior Pack ou vice-versa, conforme a estrutura do addon.\n'
                '• Uma versão mínima do Minecraft incompatível pode impedir o carregamento mesmo com manifest válido.\n'
                '• Scripts podem depender de APIs experimentais ou de uma versão específica do jogo.',
                style: TextStyle(color: muted, height: 1.5, fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(height: 28),
        const Text(
          'Acesso rápido',
          style: TextStyle(fontSize: 18, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 14),
        quickTile(
          Icons.grid_view_outlined,
          'Todas as ferramentas',
          'Explore os recursos do Guardian',
          () => setState(() => selectedPage = 1),
        ),
        quickTile(
          Icons.history,
          'Histórico de análises',
          'Consulte os arquivos desta sessão',
          () => setState(() => selectedPage = 2),
        ),
      ],
    );
  }

  Widget resultCard() {
    final hasError = resultTitle!.contains('erro');
    final hasWarning = resultTitle!.contains('aviso');

    final color = hasError
        ? Colors.redAccent
        : hasWarning
            ? Colors.orangeAccent
            : Colors.greenAccent;

    return Container(
      padding: EdgeInsets.all(compactUi ? 13 : 17),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(Icons.analytics_outlined, color: color),
              const SizedBox(width: 9),
              Expanded(
                child: Text(
                  resultTitle!,
                  style: const TextStyle(
                    fontWeight: FontWeight.bold,
                    fontSize: 15,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),
          SelectableText(
            resultDetails ?? '',
            style: const TextStyle(
              color: Colors.white70,
              height: 1.6,
              fontSize: 13,
            ),
          ),
          if (selectedAddonBytes != null && selectedAddonName != null) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: repairingAddon ? null : repairSelectedAddon,
                icon: repairingAddon
                    ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.build_circle_outlined),
                label: Text(repairingAddon ? 'Reparando...' : 'Tentar corrigir e gerar novo addon'),
                style: FilledButton.styleFrom(backgroundColor: purple, foregroundColor: Colors.white),
              ),
            ),
          ],
          const SizedBox(height: 12),
          Align(
            alignment: Alignment.centerRight,
            child: OutlinedButton.icon(
              onPressed: resultDetails == null ? null : () => _exportText(
                'MachineGuardian-relatorio.txt', resultDetails!),
              icon: const Icon(Icons.download_outlined),
              label: const Text('Exportar relatório'),
            ),
          ),
        ],
      ),
    );
  }

  Widget toolsPage() {
    return ListView(
      padding: const EdgeInsets.all(22),
      children: [
        const SizedBox(height: 15),
        const Text(
          'Ferramentas',
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        const Text(
          'Recursos do Machine Guardian.',
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 25),
        quickTile(
          Icons.document_scanner_outlined,
          'Addon Scanner',
          'Abrir a análise principal de addons',
          () => setState(() => selectedPage = 0),
        ),
        quickTile(
          Icons.manage_search_outlined,
          'Analisador de comportamento',
          'Descubra comandos, eventos, APIs e requisitos dos addons',
          analyzeAddonBehavior,
        ),
        quickTile(
          Icons.compare_arrows,
          'Compatibilidade',
          'Compare UUIDs e identifique colisões entre pacotes',
          compareAddons,
        ),
        quickTile(
          Icons.verified_outlined,
          'Integridade de arquivos',
          '30 verificações locais de integridade e indicadores suspeitos',
          checkFileIntegrity,
        ),
        quickTile(
          Icons.folder_copy_outlined,
          'Gerenciador de arquivos',
          'Inspecione arquivos e pacotes selecionados',
          openFileManager,
        ),
      ],
    );
  }

  Widget historyPage() {
    return ListView(
      padding: const EdgeInsets.all(22),
      children: [
        const SizedBox(height: 15),
        const Text(
          'Histórico',
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        const Text(
          'Análises salvas neste dispositivo.',
          style: TextStyle(color: muted),
        ),
        const SizedBox(height: 22),
        if (history.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 65),
            child: Column(
              children: [
                Icon(Icons.history, size: 48, color: Colors.white24),
                SizedBox(height: 15),
                Text(
                  'Nenhuma análise realizada ainda.',
                  style: TextStyle(color: muted),
                ),
              ],
            ),
          )
        else
          ...history.map(
            (item) => quickTile(
              Icons.insert_drive_file_outlined,
              item['name']?.toString() ?? 'Arquivo',
              '${item['title'] ?? 'Análise concluída'} • ${item['date'] ?? ''}',
              () => _openHistoryItem(item),
            ),
          ),
      ],
    );
  }

  Widget settingsPage() {
    return ListView(
      padding: const EdgeInsets.all(22),
      children: [
        const SizedBox(height: 15),
        const Text(
          'Configurações',
          style: TextStyle(fontSize: 28, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 25),
        quickTile(
          Icons.info_outline,
          'Sobre o Machine Guardian',
          'Uma tecnologia da Machine Studio',
          () => showAboutDialog(
            context: context,
            applicationName: 'Machine Guardian',
            applicationVersion: '0.3.0',
            children: const [
              Text('Desenvolvido pela Machine Studio.'),
            ],
          ),
        ),
        Container(
          padding: const EdgeInsets.all(16),
          margin: const EdgeInsets.only(bottom: 12),
          decoration: BoxDecoration(color: surface, borderRadius: BorderRadius.circular(16)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('Aparência', style: TextStyle(fontWeight: FontWeight.w600)),
              const SizedBox(height: 8),
              Text('Escala do texto: ${(textScale * 100).round()}%', style: const TextStyle(color: muted)),
              Slider(
                value: textScale,
                min: 0.85,
                max: 1.25,
                divisions: 8,
                activeColor: purple,
                onChanged: (v) => setState(() => textScale = v),
                onChangeEnd: (_) => _savePreferences(),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('Interface compacta'),
                subtitle: const Text('Reduz espaços entre os elementos'),
                value: compactUi,
                onChanged: (v) async {
                  setState(() => compactUi = v);
                  await _savePreferences();
                },
              ),
            ],
          ),
        ),
        quickTile(
          Icons.delete_outline,
          'Limpar histórico',
          'Apagar as análises salvas neste dispositivo',
          () {
            setState(() => history.clear());
            _saveHistory();
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(
                content: Text('Histórico limpo.'),
              ),
            );
          },
        ),
      ],
    );
  }

  Widget quickTile(
    IconData icon,
    String title,
    String subtitle,
    VoidCallback onTap,
  ) {
    return Container(
      margin: EdgeInsets.only(bottom: compactUi ? 7 : 11),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(16),
      ),
      child: ListTile(
        onTap: onTap,
        contentPadding: const EdgeInsets.symmetric(
          horizontal: 16,
          vertical: 7,
        ),
        leading: Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: purple.withValues(alpha: 0.13),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, color: purple),
        ),
        title: Text(
          title,
          style: const TextStyle(
            fontWeight: FontWeight.w600,
            fontSize: 14,
          ),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(
            color: muted,
            fontSize: 12,
          ),
        ),
        trailing: const Icon(
          Icons.chevron_right,
          color: Colors.white38,
        ),
      ),
    );
  }

  void showComingSoon(String feature) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text('$feature: em desenvolvimento.'),
      ),
    );
  }
}
 
