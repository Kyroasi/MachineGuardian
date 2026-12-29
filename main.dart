import 'package:flutter/material.dart';

void main() {
  runApp(const MachineGuardianApp());
}

class MachineGuardianApp extends StatelessWidget {
  const MachineGuardianApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Machine Guardian',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        brightness: Brightness.dark,
        scaffoldBackgroundColor: const Color(0xFF0B0E11),
        colorScheme: ColorScheme.fromSeed(
          seedColor: const Color(0xFF55D68B),
          brightness: Brightness.dark,
          surface: const Color(0xFF151A1F),
        ),
        fontFamily: 'Roboto',
        useMaterial3: true,
      ),
      home: const HomeScreen(),
    );
  }
}

class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  int selectedIndex = 0;

  final pages = const [
    DashboardPage(),
    ToolsPage(),
    AboutPage(),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            _TopBar(
              onAboutTap: () => setState(() => selectedIndex = 2),
            ),
            Expanded(
              child: IndexedStack(
                index: selectedIndex,
                children: pages,
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: NavigationBar(
        backgroundColor: const Color(0xFF11161A),
        indicatorColor: const Color(0xFF214A35),
        selectedIndex: selectedIndex,
        onDestinationSelected: (index) =>
            setState(() => selectedIndex = index),
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.grid_view_rounded),
            label: 'Início',
          ),
          NavigationDestination(
            icon: Icon(Icons.build_rounded),
            label: 'Ferramentas',
          ),
          NavigationDestination(
            icon: Icon(Icons.info_outline_rounded),
            label: 'Sobre',
          ),
        ],
      ),
    );
  }
}

class _TopBar extends StatelessWidget {
  final VoidCallback onAboutTap;
  const _TopBar({required this.onAboutTap});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 16, 20, 12),
      child: Row(
        children: [
          Container(
            height: 42,
            width: 42,
            decoration: BoxDecoration(
              color: const Color(0xFF183426),
              borderRadius: BorderRadius.circular(13),
              border: Border.all(color: const Color(0xFF2B6848)),
            ),
            child: const Icon(
              Icons.shield_moon_rounded,
              color: Color(0xFF65E39A),
              size: 24,
            ),
          ),
          const SizedBox(width: 11),
          const Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'MACHINE GUARDIAN',
                  style: TextStyle(
                    fontSize: 14,
                    letterSpacing: 1.15,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                SizedBox(height: 2),
                Text(
                  'by Machine Studio',
                  style: TextStyle(
                    fontSize: 11,
                    color: Color(0xFF89949D),
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            onPressed: onAboutTap,
            tooltip: 'Sobre o aplicativo',
            icon: const Icon(Icons.more_horiz_rounded),
          ),
        ],
      ),
    );
  }
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 28),
      children: [
        const Text(
          'Seu Minecraft,',
          style: TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.w800,
            height: 1.1,
          ),
        ),
        const Text(
          'sob controle.',
          style: TextStyle(
            fontSize: 27,
            fontWeight: FontWeight.w800,
            color: Color(0xFF65E39A),
            height: 1.2,
          ),
        ),
        const SizedBox(height: 9),
        const Text(
          'Ferramentas para analisar e cuidar dos seus arquivos.',
          style: TextStyle(
            fontSize: 14,
            color: Color(0xFF9AA5AD),
            height: 1.45,
          ),
        ),
        const SizedBox(height: 23),
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(
            gradient: const LinearGradient(
              colors: [Color(0xFF193B2B), Color(0xFF14241D)],
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
            ),
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: const Color(0xFF2C6546)),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.shield_outlined,
                      color: Color(0xFF73E7A5), size: 21),
                  const SizedBox(width: 8),
                  const Expanded(
                    child: Text(
                      'CENTRAL DE PROTEÇÃO',
                      style: TextStyle(
                        fontSize: 11,
                        letterSpacing: 1,
                        color: Color(0xFFB9E8CC),
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Container(
                    padding:
                        const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
                    decoration: BoxDecoration(
                      color: const Color(0xFF28563D),
                      borderRadius: BorderRadius.circular(20),
                    ),
                    child: const Text(
                      'BETA',
                      style: TextStyle(
                        fontSize: 10,
                        fontWeight: FontWeight.w800,
                        color: Color(0xFFBFF5D3),
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              const Text(
                'Tudo pronto para começar?',
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 7),
              const Text(
                'Escolha uma ferramenta para conhecer os recursos do Machine Guardian.',
                style: TextStyle(
                  color: Color(0xFFC0D5C8),
                  fontSize: 13,
                  height: 1.45,
                ),
              ),
              const SizedBox(height: 17),
              const _StatusLine(
                icon: Icons.check_circle_outline,
                text: 'Aplicativo iniciado corretamente',
              ),
              const SizedBox(height: 8),
              const _StatusLine(
                icon: Icons.construction_outlined,
                text: 'Scanner em desenvolvimento',
              ),
            ],
          ),
        ),
        const SizedBox(height: 25),
        const _SectionTitle(title: 'FERRAMENTAS PRINCIPAIS'),
        const SizedBox(height: 12),
        const _FeatureCard(
          icon: Icons.document_scanner_outlined,
          title: 'Addon Scanner',
          description: 'Verificação de arquivos .mcaddon e .mcpack.',
          tag: 'EM DESENVOLVIMENTO',
        ),
        const SizedBox(height: 10),
        const _FeatureCard(
          icon: Icons.extension_outlined,
          title: 'Compatibility',
          description: 'Análise de dependências e possíveis conflitos.',
          tag: 'PLANEJADO',
        ),
        const SizedBox(height: 10),
        const _FeatureCard(
          icon: Icons.lock_outline_rounded,
          title: 'File Protection',
          description: 'Integridade e preservação dos arquivos originais.',
          tag: 'PLANEJADO',
        ),
        const SizedBox(height: 10),
        const _FeatureCard(
          icon: Icons.description_outlined,
          title: 'Reports',
          description: 'Relatórios claros sobre as verificações realizadas.',
          tag: 'PLANEJADO',
        ),
        const SizedBox(height: 22),
        const Center(
          child: Text(
            'MACHINE STUDIO  •  TRANSFORMANDO IDEIAS EM PROJETOS',
            textAlign: TextAlign.center,
            style: TextStyle(
              color: Color(0xFF65717A),
              fontSize: 9,
              letterSpacing: 0.7,
            ),
          ),
        ),
      ],
    );
  }
}

class ToolsPage extends StatelessWidget {
  const ToolsPage({super.key});

  void showInfo(BuildContext context, String title) {
    showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        backgroundColor: const Color(0xFF171D22),
        title: Text(title),
        content: const Text(
          'Esta ferramenta ainda está sendo desenvolvida. '
          'Ela será liberada quando estiver pronta para realizar verificações reais.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Entendi'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final tools = [
      ('Addon Scanner', Icons.document_scanner_outlined),
      ('Compatibility', Icons.extension_outlined),
      ('File Protection', Icons.shield_outlined),
      ('Reports', Icons.article_outlined),
    ];

    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const Text(
          'Ferramentas',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w800),
        ),
        const SizedBox(height: 7),
        const Text(
          'Os recursos do Machine Guardian em um só lugar.',
          style: TextStyle(color: Color(0xFF9AA5AD), fontSize: 14),
        ),
        const SizedBox(height: 22),
        for (final tool in tools) ...[
          Card(
            color: const Color(0xFF151A1F),
            child: ListTile(
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 16, vertical: 9),
              leading: Container(
                height: 43,
                width: 43,
                decoration: BoxDecoration(
                  color: const Color(0xFF1B3528),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(tool.$2, color: const Color(0xFF65E39A)),
              ),
              title: Text(
                tool.$1,
                style: const TextStyle(fontWeight: FontWeight.w700),
              ),
              subtitle: const Text('Em desenvolvimento'),
              trailing: const Icon(Icons.chevron_right_rounded),
              onTap: () => showInfo(context, tool.$1),
            ),
          ),
          const SizedBox(height: 9),
        ],
      ],
    );
  }
}

class AboutPage extends StatelessWidget {
  const AboutPage({super.key});

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(20),
      children: [
        const SizedBox(height: 18),
        const Center(
          child: Icon(
            Icons.shield_moon_rounded,
            size: 64,
            color: Color(0xFF65E39A),
          ),
        ),
        const SizedBox(height: 15),
        const Center(
          child: Text(
            'MACHINE GUARDIAN',
            style: TextStyle(
              fontSize: 21,
              fontWeight: FontWeight.w900,
              letterSpacing: 1.1,
            ),
          ),
        ),
        const SizedBox(height: 5),
        const Center(
          child: Text(
            'Uma tecnologia Machine Studio',
            style: TextStyle(color: Color(0xFF9AA5AD)),
          ),
        ),
        const SizedBox(height: 27),
        const _InfoTile(label: 'Versão', value: '0.1.0 — Primeira prévia'),
        const _InfoTile(label: 'Plataforma', value: 'Android'),
        const _InfoTile(label: 'Foco inicial', value: 'Minecraft Bedrock'),
        const _InfoTile(label: 'Desenvolvimento', value: 'Machine Studio'),
        const SizedBox(height: 20),
        const Text(
          'O Machine Guardian está em fase inicial de desenvolvimento. '
          'As ferramentas serão disponibilizadas gradualmente, após testes.',
          style: TextStyle(color: Color(0xFF9AA5AD), height: 1.5),
        ),
      ],
    );
  }
}

class _StatusLine extends StatelessWidget {
  final IconData icon;
  final String text;
  const _StatusLine({required this.icon, required this.text});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, size: 16, color: const Color(0xFF83E6AA)),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            text,
            style: const TextStyle(color: Color(0xFFD0E5D8), fontSize: 12),
          ),
        ),
      ],
    );
  }
}

class _SectionTitle extends StatelessWidget {
  final String title;
  const _SectionTitle({required this.title});

  @override
  Widget build(BuildContext context) {
    return Text(
      title,
      style: const TextStyle(
        color: Color(0xFF7F8B94),
        fontSize: 11,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.15,
      ),
    );
  }
}

class _FeatureCard extends StatelessWidget {
  final IconData icon;
  final String title;
  final String description;
  final String tag;

  const _FeatureCard({
    required this.icon,
    required this.title,
    required this.description,
    required this.tag,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(15),
      decoration: BoxDecoration(
        color: const Color(0xFF151A1F),
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: const Color(0xFF252D34)),
      ),
      child: Row(
        children: [
          Container(
            height: 43,
            width: 43,
            decoration: BoxDecoration(
              color: const Color(0xFF1B3528),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(icon, color: const Color(0xFF65E39A)),
          ),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title,
                    style: const TextStyle(fontWeight: FontWeight.w700)),
                const SizedBox(height: 4),
                Text(
                  description,
                  style: const TextStyle(
                    color: Color(0xFF9AA5AD),
                    fontSize: 11,
                    height: 1.35,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  tag,
                  style: const TextStyle(
                    color: Color(0xFF65C98F),
                    fontSize: 9,
                    fontWeight: FontWeight.w800,
                    letterSpacing: 0.7,
                  ),
                ),
              ],
            ),
          ),
          const Icon(Icons.chevron_right_rounded,
              color: Color(0xFF68747D)),
        ],
      ),
    );
  }
}

class _InfoTile extends StatelessWidget {
  final String label;
  final String value;
  const _InfoTile({required this.label, required this.value});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 11),
      child: Row(
        children: [
          Expanded(
            child: Text(label,
                style: const TextStyle(color: Color(0xFF9AA5AD))),
          ),
          Text(value, style: const TextStyle(fontWeight: FontWeight.w600)),
        ],
      ),
    );
  }
}
