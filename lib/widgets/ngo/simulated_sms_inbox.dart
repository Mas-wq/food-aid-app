import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../../config/theme/app_spacing.dart';
import '../../services/api_service.dart';
import '../common/app_card.dart';

class SimulatedSmsInbox extends StatefulWidget {
  const SimulatedSmsInbox({super.key});

  @override
  State<SimulatedSmsInbox> createState() => _SimulatedSmsInboxState();
}

class _SimulatedSmsInboxState extends State<SimulatedSmsInbox> {
  late final Stream<List<Map<String, dynamic>>> _messages;

  @override
  void initState() {
    super.initState();
    _messages = context.read<ApiService>().getSimulatedSmsInbox();
  }

  @override
  Widget build(BuildContext context) {
    return StreamBuilder<List<Map<String, dynamic>>>(
      stream: _messages,
      initialData: const [],
      builder: (context, snapshot) {
        final messages = snapshot.data ?? const [];
        if (messages.isEmpty) return const SizedBox.shrink();

        return AppCard(
          margin: const EdgeInsets.fromLTRB(
            AppSpacing.md,
            AppSpacing.md,
            AppSpacing.md,
            0,
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(Icons.sms_outlined, color: Colors.teal),
                  const SizedBox(width: AppSpacing.sm),
                  Expanded(
                    child: Text(
                      'Virtual SMS inbox · local demo',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: AppSpacing.sm),
              for (final message in messages)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.lock_clock_outlined),
                  title: Text(message['body']?.toString() ?? 'Delivery code'),
                  subtitle: Text(
                    'For donation ${message['donationId'] ?? ''} · expires in 5 minutes',
                  ),
                  trailing: IconButton(
                    tooltip: 'Mark as read',
                    icon: const Icon(Icons.done_rounded),
                    onPressed: () => context
                        .read<ApiService>()
                        .markSimulatedSmsRead(message['id'].toString()),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}
