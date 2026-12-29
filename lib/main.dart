
import 'dart:convert';
import 'dart:typed_data';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:archive/archive.dart';
import 'package:crypto/crypto.dart';
import 'package:shared_preferences/shared_preferences.dart';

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
  Uint8List? scannedBytes;
  String? scannedFileName;
  bool repairing = false;

  @override
  void initState() {
    super.initState();
    _loadHistory();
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
    final file = await FilePicker.pickFile(type: FileType.any);
    if (file == null || !mounted) return;
    try {
      final bytes = await file.readAsBytes();
      final digest = sha256.convert(bytes).toString();
      final details = 'MACHINE GUARDIAN - INTEGRIDADE\\n'
          'Arquivo: ${file.name}\\n'
          'Tamanho: ${bytes.length} bytes\\n'
          'Algoritmo: SHA-256\\n'
          'Hash: $digest\\n\\n'
          'O hash identifica o conteúdo atual do arquivo. '
          'Sem um hash confiável de referência, isso não determina '
          'se o arquivo é seguro ou se foi alterado por terceiros.';
      final item = {
        'name': file.name,
        'title': 'Verificação de integridade concluída',
        'details': details,
        'date': DateTime.now().toIso8601String(),
        'sha256': digest,
      };
      setState(() {
        resultTitle = 'Hash SHA-256 calculado';
        resultDetails = details;
        history.insert(0, item);
        if (history.length > 50) history = history.take(50).toList();
      });
      await _saveHistory();
      if (mounted) setState(() => selectedPage = 0);
    } catch (e) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Falha ao calcular hash: $e')),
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


  String _createUuid() {
    final random = math.Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '\${hex.substring(0, 8)}-\${hex.substring(8, 12)}-'
        '\${hex.substring(12, 16)}-\${hex.substring(16, 20)}-'
        '\${hex.substring(20)}';
  }

  final RegExp _uuidPattern = RegExp(
    r'^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}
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
      scannedBytes = Uint8List.fromList(bytes);
      scannedFileName = file.name;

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
      body: SafeArea(child: pages[selectedPage]),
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
      padding: const EdgeInsets.all(22),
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
          'Seu Minecraft,',
          style: TextStyle(fontSize: 29, fontWeight: FontWeight.w300),
        ),
        const Text(
          'sob controle.',
          style: TextStyle(
            fontSize: 29,
            fontWeight: FontWeight.bold,
            color: purple,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Analise seus pacotes, identifique possíveis problemas '
          'e entenda melhor seus arquivos.',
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
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(17),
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
                    fontSize: 16,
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
              fontSize: 12,
            ),
          ),
          if (scannedBytes != null &&
              scannedFileName != null &&
              (scannedFileName!.toLowerCase().endsWith('.mcaddon') ||
               scannedFileName!.toLowerCase().endsWith('.mcpack'))) ...[
            const SizedBox(height: 10),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: repairing ? null : repairAddon,
                icon: repairing
                    ? const SizedBox(width: 17, height: 17, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.build_circle_outlined),
                label: Text(repairing ? 'Tentando corrigir...' : 'Tentar corrigir e gerar novo addon'),
                style: FilledButton.styleFrom(backgroundColor: purple),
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
          'Análise estrutural de pacotes Minecraft',
          scanFile,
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
          'Calcule e exporte o hash SHA-256 de um arquivo',
          checkFileIntegrity,
        ),
        quickTile(
          Icons.folder_copy_outlined,
          'Gerenciador de arquivos',
          'Inspecione arquivos e pacotes selecionados',
          () => showComingSoon('Gerenciador de arquivos'),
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
        quickTile(
          Icons.palette_outlined,
          'Aparência',
          'Tema escuro com detalhes roxos',
          () {},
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
      margin: const EdgeInsets.only(bottom: 11),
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
 
,
    caseSensitive: false,
  );

  void _repairManifests(
    Archive archive,
    String packageName,
    Set<String> usedUuids,
    List<String> changes,
    List<String> manual,
  ) {
    final indexes = <int>[];
    for (var i = 0; i < archive.files.length; i++) {
      final name = archive.files[i].name.toLowerCase();
      if (archive.files[i].isFile &&
          (name == 'manifest.json' || name.endsWith('/manifest.json'))) {
        indexes.add(i);
      }
    }
    for (final index in indexes) {
      final entry = archive.files[index];
      Map<String, dynamic> manifest;
      try {
        final decoded = jsonDecode(utf8.decode(entry.readBytes()!));
        if (decoded is! Map) {
          manual.add('$packageName / \${entry.name}: JSON não é um objeto de manifesto.');
          continue;
        }
        manifest = Map<String, dynamic>.from(decoded);
      } catch (_) {
        manual.add('$packageName / \${entry.name}: JSON inválido; não é seguro reconstruí-lo automaticamente.');
        continue;
      }

      final header = manifest['header'];
      final modules = manifest['modules'];
      if (header is! Map || modules is! List || modules.isEmpty) {
        manual.add('$packageName / \${entry.name}: cabeçalho ou lista de módulos ausente/inválida.');
        continue;
      }

      var changed = false;
      final headerMap = Map<String, dynamic>.from(header);
      final headerUuid = headerMap['uuid']?.toString().trim() ?? '';
      if (headerUuid.isEmpty) {
        final uuid = _createUuid();
        headerMap['uuid'] = uuid;
        usedUuids.add(uuid);
        changes.add('$packageName: UUID ausente do cabeçalho criado ($uuid).');
        changed = true;
      } else if (!_uuidPattern.hasMatch(headerUuid)) {
        manual.add('$packageName: UUID do cabeçalho tem formato inválido; requer revisão manual.');
      } else if (!usedUuids.add(headerUuid.toLowerCase())) {
        manual.add('$packageName: UUID do cabeçalho duplicado; não alterado para preservar referências.');
      }

      final fixedModules = <dynamic>[];
      for (var i = 0; i < modules.length; i++) {
        final module = modules[i];
        if (module is! Map) {
          fixedModules.add(module);
          manual.add('$packageName: módulo \${i + 1} tem estrutura inválida.');
          continue;
        }
        final moduleMap = Map<String, dynamic>.from(module);
        final moduleUuid = moduleMap['uuid']?.toString().trim() ?? '';
        if (moduleUuid.isEmpty) {
          final uuid = _createUuid();
          moduleMap['uuid'] = uuid;
          usedUuids.add(uuid);
          changes.add('$packageName: UUID ausente do módulo \${i + 1} criado ($uuid).');
          changed = true;
        } else if (!_uuidPattern.hasMatch(moduleUuid)) {
          manual.add('$packageName: UUID do módulo \${i + 1} tem formato inválido; requer revisão manual.');
        } else if (!usedUuids.add(moduleUuid.toLowerCase())) {
          manual.add('$packageName: UUID duplicado no módulo \${i + 1}; não alterado para preservar referências.');
        }
        fixedModules.add(moduleMap);
      }

      if (changed) {
        manifest['header'] = headerMap;
        manifest['modules'] = fixedModules;
        final bytes = utf8.encode(const JsonEncoder.withIndent('  ').convert(manifest));
        archive.modifyAtIndex(index, ArchiveFile.bytes(entry.name, bytes));
      }
    }
  }

  Future<void> repairAddon() async {
    if (repairing || scannedBytes == null || scannedFileName == null) return;
    final lower = scannedFileName!.toLowerCase();
    if (!lower.endsWith('.mcaddon') && !lower.endsWith('.mcpack')) return;

    setState(() => repairing = true);
    final changes = <String>[];
    final manual = <String>[];
    try {
      final original = Uint8List.fromList(scannedBytes!);
      final root = ZipDecoder().decodeBytes(original, verify: true, throwOnError: true);
      final usedUuids = <String>{};
      final nestedIndexes = <int>[];
      for (var i = 0; i < root.files.length; i++) {
        final entry = root.files[i];
        if (entry.isFile && entry.name.toLowerCase().endsWith('.mcpack')) {
          nestedIndexes.add(i);
        }
      }

      if (nestedIndexes.isNotEmpty) {
        _repairManifests(root, scannedFileName!, usedUuids, changes, manual);
        for (final index in nestedIndexes) {
          final entry = root.files[index];
          try {
            final inner = ZipDecoder().decodeBytes(
              entry.readBytes()!, verify: true, throwOnError: true,
            );
            _repairManifests(inner, entry.name, usedUuids, changes, manual);
            root.modifyAtIndex(
              index, ArchiveFile.bytes(entry.name, ZipEncoder().encodeBytes(inner)),
            );
          } catch (_) {
            manual.add('\${entry.name}: pacote interno danificado ou não reconhecido; não foi modificado.');
          }
        }
      } else {
        _repairManifests(root, scannedFileName!, usedUuids, changes, manual);
      }

      final outputBytes = ZipEncoder().encodeBytes(root);
      ZipDecoder().decodeBytes(outputBytes, verify: true, throwOnError: true);

      final base = scannedFileName!.replaceAll(
        RegExp(r'\.(mcaddon|mcpack)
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
      body: SafeArea(child: pages[selectedPage]),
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
      padding: const EdgeInsets.all(22),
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
          'Seu Minecraft,',
          style: TextStyle(fontSize: 29, fontWeight: FontWeight.w300),
        ),
        const Text(
          'sob controle.',
          style: TextStyle(
            fontSize: 29,
            fontWeight: FontWeight.bold,
            color: purple,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Analise seus pacotes, identifique possíveis problemas '
          'e entenda melhor seus arquivos.',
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
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(17),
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
                    fontSize: 16,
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
              fontSize: 12,
            ),
          ),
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
          'Análise estrutural de pacotes Minecraft',
          scanFile,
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
          'Calcule e exporte o hash SHA-256 de um arquivo',
          checkFileIntegrity,
        ),
        quickTile(
          Icons.folder_copy_outlined,
          'Gerenciador de arquivos',
          'Inspecione arquivos e pacotes selecionados',
          () => showComingSoon('Gerenciador de arquivos'),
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
        quickTile(
          Icons.palette_outlined,
          'Aparência',
          'Tema escuro com detalhes roxos',
          () {},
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
      margin: const EdgeInsets.only(bottom: 11),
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
 
, caseSensitive: false), '',
      );
      final extension = lower.endsWith('.mcaddon') ? '.mcaddon' : '.mcpack';
      final outputName = '\${base}_corrigido$extension';
      final saved = await FilePicker.saveFile(
        fileName: outputName,
        bytes: Uint8List.fromList(outputBytes),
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

      final report = StringBuffer()
        ..writeln('MACHINE GUARDIAN - RELATÓRIO DE REPARO')
        ..writeln('Original: $scannedFileName')
        ..writeln('Novo arquivo: $outputName')
        ..writeln('SHA-256 do original: \${sha256.convert(original)}')
        ..writeln('SHA-256 da cópia: \${sha256.convert(outputBytes)}')
        ..writeln()
        ..writeln('=== ALTERAÇÕES APLICADAS ===');
      if (changes.isEmpty) {
        report.writeln('Nenhuma correção automática segura foi necessária ou possível.');
      } else {
        for (final change in changes) {
          report.writeln('CORRIGIDO: $change');
        }
      }
      report.writeln();
      report.writeln('=== PENDÊNCIAS / REVISÃO MANUAL ===');
      if (manual.isEmpty) {
        report.writeln('Nenhum problema adicional que exigisse revisão manual foi detectado nesta etapa.');
      } else {
        for (final issue in manual) {
          report.writeln('REVISAR: $issue');
        }
      }
      report.writeln();
      report.writeln('O ZIP final foi reaberto para verificar sua legibilidade. '
          'Isso não equivale a testar o addon dentro do Minecraft. O original não foi alterado.');

      final details = report.toString();
      final item = {
        'name': outputName,
        'title': changes.isEmpty ? 'Cópia gerada sem correções automáticas' : '\${changes.length} correção(ões) aplicada(s)',
        'details': details,
        'date': DateTime.now().toIso8601String(),
        'sha256': sha256.convert(outputBytes).toString(),
      };
      setState(() {
        resultTitle = item['title'] as String;
        resultDetails = details;
        history.insert(0, item);
        if (history.length > 50) history = history.take(50).toList();
      });
      await _saveHistory();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Cópia criada: $outputName')),
      );
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text('Não foi possível gerar a cópia: $e')),
        );
      }
    } finally {
      if (mounted) setState(() => repairing = false);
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
      body: SafeArea(child: pages[selectedPage]),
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
      padding: const EdgeInsets.all(22),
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
          'Seu Minecraft,',
          style: TextStyle(fontSize: 29, fontWeight: FontWeight.w300),
        ),
        const Text(
          'sob controle.',
          style: TextStyle(
            fontSize: 29,
            fontWeight: FontWeight.bold,
            color: purple,
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'Analise seus pacotes, identifique possíveis problemas '
          'e entenda melhor seus arquivos.',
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
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(17),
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
                    fontSize: 16,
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
              fontSize: 12,
            ),
          ),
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
          'Análise estrutural de pacotes Minecraft',
          scanFile,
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
          'Calcule e exporte o hash SHA-256 de um arquivo',
          checkFileIntegrity,
        ),
        quickTile(
          Icons.folder_copy_outlined,
          'Gerenciador de arquivos',
          'Inspecione arquivos e pacotes selecionados',
          () => showComingSoon('Gerenciador de arquivos'),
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
        quickTile(
          Icons.palette_outlined,
          'Aparência',
          'Tema escuro com detalhes roxos',
          () {},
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
      margin: const EdgeInsets.only(bottom: 11),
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
 
