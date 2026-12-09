// support_screen.dart
// Help & support: contact options (chat, email, call) and an FAQ
// accordion. Real support tickets are stored in Phase 8's
// support_tickets system; this phase is the UI only.
import 'package:material_ui/material_ui.dart';

import '../data/mock_data.dart';
import '../widgets/app_dialogs.dart';

class SupportScreen extends StatelessWidget {
  const SupportScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Support')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          const Text(
            'How can we help?',
            style: TextStyle(fontSize: 20, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 4),
          const Text(
            'Reach us any time — or check the answers below first.',
            style: TextStyle(color: Colors.grey),
          ),
          const SizedBox(height: 16),
          Card(
            child: Column(
              children: [
                ListTile(
                  leading: const Icon(Icons.chat_bubble_outline_rounded),
                  title: const Text('Chat with support'),
                  subtitle: const Text('Fastest response, in-app'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showComingSoonDialog(
                    context,
                    service: 'Support chat',
                    phaseNote: 'Support tickets arrive with the admin '
                        'dashboard in Phase 8.',
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.email_outlined),
                  title: const Text('Email us'),
                  subtitle: const Text('support@zentra.example'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showComingSoonDialog(
                    context,
                    service: 'Email support',
                    phaseNote: 'The real support address will be added '
                        'when the Zentra domain is configured.',
                  ),
                ),
                const Divider(height: 1),
                ListTile(
                  leading: const Icon(Icons.call_outlined),
                  title: const Text('Call us'),
                  subtitle: const Text('Mon–Sat, 8am–8pm'),
                  trailing: const Icon(Icons.chevron_right),
                  onTap: () => showComingSoonDialog(
                    context,
                    service: 'Phone support',
                    phaseNote: 'The support phone line will be published '
                        'at launch.',
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 24),
          const Text(
            'Frequently asked questions',
            style: TextStyle(fontSize: 16, fontWeight: FontWeight.w800),
          ),
          const SizedBox(height: 8),
          // FAQ accordion from mock_data.dart.
          for (final faq in MockData.faqs)
            Card(
              child: ExpansionTile(
                title: Text(
                  faq['q']!,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                    child: Text(faq['a']!),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}
