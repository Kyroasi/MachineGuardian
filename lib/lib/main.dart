
import 'package:flutter/material.dart';

void main() {
  runApp(const MachineGuardianApp());
}

class MachineGuardianApp extends StatelessWidget {
  const MachineGuardianApp({super.key});

  @override
  Widget build(BuildContext context) {
    const green = Color(0xFF75E0A0);

    return MaterialApp(
      debugShowCheckedModeBanner: false,
      title: 'Machine Guardian',
      theme: ThemeData(
        useMaterial3: true,
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0B1010),
        colorScheme: ColorScheme.fromSeed(
          seedColor: green,
          brightness: Brightness.dark,
          surface: const Color(0xFF121A18),
        ),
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
  int selectedIndex = 0;

  final pages = const [
    HomePage(),
    ToolsPage(),
    AboutPage(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(child: pages[selectedIndex]),
      bottomNavigationBar: NavigationBar(
        selectedIndex: selectedIndex,
        onDestinationSelected: (index) {
          setState(() => selectedIndex = index);
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.home_outlined),
            selectedIcon: Icon(Icons.home),
            label: 'Início',
          ),
          NavigationDestination(
            icon: Icon(Icons.build_outlined),
            selectedIcon: Icon(Icons.build),
            label: 'Ferramentas',
          ),
          NavigationDestination(
            icon: Icon(Icons.info_outline),
            selectedIcon: Icon(Icons.info),
            label: 'Sobre',
          ),
        ],
      ),
    );
  }
}

class HomePage extends StatelessWidget {
  const HomePage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 12),
        Row(
          children: [
            Container(
              width: 46,
              height: 46,
              decoration: BoxDecoration(
                color: const Color(0xFF75E0A0).withOpacity(0.13),
                borderRadius: BorderRadius.circular(14),
              ),
              child: const Icon(
                Icons.shield_moon,
                color: Color(0xFF75E0A0),
              ),
            ),
            const SizedBox(width: 12),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'MACHINE STUDIO',
                    style: TextStyle(
                      color: Color(0xFF75E0A0),
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1.5,
                    ),
                  ),
                  Text(
                    'Machine Guardian',
                    style: TextStyle(
                      fontSize: 20,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(Icons.more_vert, color: Colors.white70),
          ],
        ),
        const SizedBox(height: 30),
        const Text(
          'Seu Minecraft, sob controle.',
          style: TextStyle(fontSize: 25, fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 8),
        const Text(
          'Analise arquivos, confira compatibilidade e organize seus projetos.',
          style: TextStyle(color: Colors.white70, height: 1.45),
        ),
        const SizedBox(height: 24),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF19372B), Color(0xFF14221D)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFF315B45)),
          ),
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Icon(Icons.shield_outlined, color: Color(0xFF75E0A0)),
                  SizedBox(width: 8),
                  Text(
                    'CENTRAL DE DIAGNÓSTICO',
                    style: TextStyle(
                      color: Color(0xFFB8F3CD),
                      fontSize: 11,
                      fontWeight: FontWeight.bold,
                      letterSpacing: 1,
                    ),
                  ),
                ],
              ),
              SizedBox(height: 18),
              Text(
                'Tudo pronto para começar',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
              ),
              SizedBox(height: 7),
              Text(
                'O scanner está em desenvolvimento. Em breve você poderá selecionar arquivos para análise.',
                style: TextStyle(color: Colors.white70, height: 1.4),
              ),
            ],
          ),
        ),
        const SizedBox(height: 26),
        const Text(
          'FERRAMENTAS',
          style: TextStyle(
            color: Color(0xFF75E0A0),
            fontWeight: FontWeight.bold,
            letterSpacing: 1.4,
            fontSize: 12,
          ),
        ),
        const SizedBox(height: 12),
        const ToolTile(
          icon: Icons.document_scanner_outlined,
          title: 'Addon Scanner',
          subtitle: 'Verificação de estrutura e arquivos',
        ),
        const ToolTile(
          icon: Icons.extension_outlined,
          title: 'Compatibilidade',
          subtitle: 'Análise de possíveis conflitos entre addons',
        ),
        const ToolTile(
          icon: Icons.folder_copy_outlined,
          title: 'Proteção de arquivos',
          subtitle: 'Organização e integridade dos arquivos',
        ),
        const ToolTile(
          icon: Icons.description_outlined,
          title: 'Relatórios',
          subtitle: 'Resultados claros e fáceis de entender',
        ),
        const SizedBox(height: 18),
        const Text(
          'Machine Guardian  •  Versão 0.1.0',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white38, fontSize: 12),
        ),
      ],
    );
  }
}

class ToolTile extends StatelessWidget {
  final IconData icon;
  final String title;
  final String subtitle;

  const ToolTile({
    super.key,
    required this.icon,
    required this.title,
    required this.subtitle,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: const Color(0xFF121A18),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF26332D)),
      ),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: const Color(0xFF75E0A0).withOpacity(0.12),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: const Color(0xFF75E0A0)),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 4),
                Text(
                  subtitle,
                  style: const TextStyle(
                    color: Colors.white60,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right, color: Colors.white38),
        ],
      ),
    );
  }
}

class ToolsPage extends StatelessWidget {
  const ToolsPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: const [
        SizedBox(height: 18),
        Text(
          'Ferramentas',
          style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold),
        ),
        SizedBox(height: 8),
        Text(
          'Os módulos estão sendo desenvolvidos. As funções ainda não estão disponíveis nesta versão.',
          style: TextStyle(color: Colors.white70, height: 1.4),
        ),
        SizedBox(height: 22),
        ToolTile(
          icon: Icons.document_scanner_outlined,
          title: 'Addon Scanner',
          subtitle: 'Analisar pacotes .mcaddon e .mcpack',
        ),
        ToolTile(
          icon: Icons.extension_outlined,
          title: 'Compatibilidade',
          subtitle: 'Procurar possíveis conflitos',
        ),
        ToolTile(
          icon: Icons.folder_copy_outlined,
          title: 'Proteção de arquivos',
          subtitle: 'Conferir integridade de arquivos',
        ),
        ToolTile(
          icon: Icons.description_outlined,
          title: 'Relatórios',
          subtitle: 'Consultar e compartilhar resultados',
        ),
      ],
    );
  }
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.all(24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: const [
          SizedBox(height: 22),
          Text(
            'Sobre o projeto',
            style: TextStyle(fontSize: 27, fontWeight: FontWeight.bold),
          ),
          SizedBox(height: 14),
          Text(
            'O Machine Guardian é um projeto da Machine Studio para ajudar criadores e jogadores de Minecraft Bedrock a entender melhor seus arquivos e addons.',
            style: TextStyle(color: Colors.white70, height: 1.55),
          ),
          SizedBox(height: 18),
          Text(
            'Versão 0.1.0',
            style: TextStyle(
              color: Color(0xFF75E0A0),
              fontWeight: FontWeight.bold,
            ),
          ),
          SizedBox(height: 8),
          Text(
            'Esta versão é apenas a interface inicial. As ferramentas de análise ainda serão implementadas.',
            style: TextStyle(color: Colors.white54, height: 1.5),
          ),
        ],
      ),
    );
  }
}
