
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:file_picker/file_picker.dart';
import 'package:archive/archive.dart';

const purple = Color(0xFF8B5CF6);
const background = Color(0xFF09090D);
const surface = Color(0xFF15151D);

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
        fontFamily: 'Roboto',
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
  String? resultTitle;
  String? resultDetails;
  List<String> history = [];

  Future<void> scanFile() async {
    final file = await FilePicker.pickFile(
      type: FileType.custom,
      allowedExtensions: ['mcaddon', 'mcpack', 'mcworld'],
    );

    if (file == null || !mounted) return;

    setState(() {
      scanning = true;
      resultTitle = null;
      resultDetails = null;
    });

    try {
      final length = file.lengthSync() ?? await file.length();

      if (length == null || length == 0) {
        throw Exception('Não foi possível ler o arquivo.');
      }

      if (length > 100 * 1024 * 1024) {
        throw Exception('Arquivo muito grande. Limite inicial: 100 MB.');
      }

      final bytes = await file.readAsBytes();
      final archive = ZipDecoder().decodeBytes(bytes);

      if (archive.isEmpty) {
        throw Exception('O arquivo não contém arquivos ZIP reconhecíveis.');
      }

      if (archive.length > 2000) {
        throw Exception('O pacote possui arquivos demais para esta análise.');
      }

      final manifests = <Map<String, dynamic>>[];
      final warnings = <String>[];
      final uuids = <String>{};
      int manifestCount = 0;

      for (final entry in archive) {
        if (!entry.isFile) continue;

        final name = entry.name.toLowerCase();

        if (name.endsWith('manifest.json')) {
          if (entry.size > 1024 * 1024) {
            warnings.add('Um manifest.json ultrapassou o limite de leitura.');
            continue;
          }

          try {
            final content = utf8.decode(
              List<int>.from(entry.content),
            );

            final data = jsonDecode(content);

            if (data is! Map<String, dynamic>) {
              warnings.add('Manifest com estrutura inesperada.');
              continue;
            }

            manifestCount++;
            manifests.add(data);

            final header = data['header'];
            final modules = data['modules'];

            if (header is! Map || header['uuid'] == null) {
              warnings.add('Manifest sem UUID de identificação no cabeçalho.');
            } else {
              final uuid = header['uuid'].toString().toLowerCase();

              if (!uuids.add(uuid)) {
                warnings.add('UUID repetido encontrado: $uuid');
              }
            }

            if (modules is! List || modules.isEmpty) {
              warnings.add('Manifest sem módulos identificados.');
            } else {
              for (final module in modules) {
                if (module is Map && module['uuid'] != null) {
                  final uuid = module['uuid'].toString().toLowerCase();

                  if (!uuids.add(uuid)) {
                    warnings.add('UUID de módulo repetido: $uuid');
                  }
                }
              }
            }
          } catch (_) {
            warnings.add('Não foi possível interpretar um manifest.json.');
          }
        }
      }

      if (manifestCount == 0) {
        warnings.add('Nenhum manifest.json foi encontrado.');
      }

      final details = StringBuffer()
        ..writeln('Arquivo: ${file.name}')
        ..writeln('Arquivos internos: ${archive.length}')
        ..writeln('Manifests encontrados: $manifestCount')
        ..writeln();

      if (manifests.isNotEmpty) {
        final header = manifests.first['header'];

        if (header is Map) {
          details.writeln('Nome: ${header['name'] ?? 'Não identificado'}');
          details.writeln('Versão: ${header['version'] ?? 'Não identificada'}');
        }
      }

      details.writeln();

      if (warnings.isEmpty) {
        details.writeln('Nenhum problema estrutural conhecido foi encontrado.');
      } else {
        details.writeln('Pontos para verificar:');

        for (final warning in warnings) {
          details.writeln('• $warning');
        }
      }

      if (!mounted) return;

      setState(() {
        resultTitle = warnings.isEmpty
            ? 'Análise concluída'
            : 'Análise concluída com alertas';

        resultDetails = details.toString();
        history.insert(0, file.name);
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
      body: SafeArea(
        child: pages[selectedPage],
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: surface,
        indicatorColor: purple.withValues(alpha: 0.2),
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
        const SizedBox(height: 14),
        Row(
          children: [
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: purple.withValues(alpha: 0.15),
                borderRadius: BorderRadius.circular(15),
              ),
              child: const Icon(Icons.shield_outlined, color: purple, size: 28),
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
                  style: TextStyle(color: Colors.white54, fontSize: 11),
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
          'Analise seus arquivos e encontre possíveis problemas nos seus pacotes.',
          style: TextStyle(color: Colors.white60, height: 1.5),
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
            border: Border.all(color: purple.withValues(alpha: 0.35)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Icon(Icons.document_scanner_outlined,
                  color: purple, size: 30),
              const SizedBox(height: 17),
              const Text(
                'Addon Scanner',
                style: TextStyle(fontSize: 20, fontWeight: FontWeight.bold),
              ),
              const SizedBox(height: 7),
              const Text(
                'Verifique a estrutura dos seus addons, manifests e identificações.',
                style: TextStyle(color: Colors.white60, height: 1.5),
              ),
              const SizedBox(height: 20),
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: scanning ? null : scanFile,
                  icon: scanning
                      ? const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.search),
                  label: Text(scanning ? 'Analisando...' : 'Selecionar arquivo'),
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
          'Consulte seus arquivos anteriores',
          () => setState(() => selectedPage = 2),
        ),
      ],
    );
  }

  Widget resultCard() {
    return Container(
      padding: const EdgeInsets.all(17),
      decoration: BoxDecoration(
        color: surface,
        borderRadius: BorderRadius.circular(17),
        border: Border.all(color: purple.withValues(alpha: 0.4)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            resultTitle!,
            style: const TextStyle(
              fontWeight: FontWeight.bold,
              fontSize: 17,
            ),
          ),
          const SizedBox(height: 12),
          SelectableText(
            resultDetails ?? '',
            style: const TextStyle(
              color: Colors.white70,
              height: 1.6,
              fontSize: 13,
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
          'Recursos disponíveis no Machine Guardian.',
          style: TextStyle(color: Colors.white54),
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
          'Verificação de conflitos entre addons',
          () => showComingSoon('Compatibilidade'),
        ),
        quickTile(
          Icons.verified_outlined,
          'Integridade de arquivos',
          'Verificações adicionais de integridade',
          () => showComingSoon('Integridade de arquivos'),
        ),
        quickTile(
          Icons.folder_copy_outlined,
          'Gerenciador de arquivos',
          'Organização e gerenciamento de pacotes',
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
          'Arquivos analisados nesta sessão.',
          style: TextStyle(color: Colors.white54),
        ),
        const SizedBox(height: 22),
        if (history.isEmpty)
          const Padding(
            padding: EdgeInsets.only(top: 65),
            child: Column(
              children: [
                Icon(Icons.history, size: 48, color: Colors.white24),
                SizedBox(height: 15),
                Text('Nenhuma análise realizada ainda.',
                    style: TextStyle(color: Colors.white54)),
              ],
            ),
          )
        else
          ...history.map(
            (name) => quickTile(
              Icons.insert_drive_file_outlined,
              name,
              'Arquivo analisado nesta sessão',
              () {},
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
            applicationVersion: '0.2.0',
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
          'Apagar o histórico desta sessão',
          () {
            setState(() => history.clear());
            ScaffoldMessenger.of(context).showSnackBar(
              const SnackBar(content: Text('Histórico limpo.')),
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
        contentPadding:
            const EdgeInsets.symmetric(horizontal: 16, vertical: 7),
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
          style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
        ),
        subtitle: Text(
          subtitle,
          style: const TextStyle(color: Colors.white54, fontSize: 12),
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
      SnackBar(content: Text('$feature: em desenvolvimento.')),
    );
  }
}
