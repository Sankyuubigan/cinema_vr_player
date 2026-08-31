import 'package:flutter/material.dart';

import '../../../core/utils/logger.dart';

/// In-app "Logs" tab (global_ai_docs §2.5). Shows the live log stream and
/// surfaces every warning/error to the user instead of swallowing it.
class LogsScreen extends StatelessWidget {
  const LogsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Логи')),
      body: _LogList(),
    );
  }
}

class _LogList extends StatefulWidget {
  @override
  State<_LogList> createState() => _LogListState();
}

class _LogListState extends State<_LogList> {
  final List<LogEntry> _entries = [];

  @override
  void initState() {
    super.initState();
    LogService.stream.listen((e) {
      if (mounted) setState(() => _entries.add(e));
    });
  }

  @override
  Widget build(BuildContext context) {
    return ListView.builder(
      itemCount: _entries.length,
      itemBuilder: (context, index) {
        final e = _entries[index];
        final color = e.level == 'ERROR'
            ? Colors.redAccent
            : e.level == 'WARN'
                ? Colors.amber
                : Colors.white70;
        return Padding(
          padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
          child: Text(
            e.line,
            style: TextStyle(color: color, fontSize: 12),
          ),
        );
      },
    );
  }
}
