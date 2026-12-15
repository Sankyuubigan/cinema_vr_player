import 'dart:async';

import 'package:flutter/material.dart';

import '../../../core/utils/logger.dart';

/// In-app "Logs" tab (global_ai_docs §2.5). Shows the session log history and
/// live stream so warnings/errors are never hidden.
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
  late final List<LogEntry> _entries;
  StreamSubscription<LogEntry>? _sub;

  @override
  void initState() {
    super.initState();
    _entries = List.of(LogService.history);
    _sub = LogService.stream.listen((e) {
      if (mounted) setState(() => _entries.add(e));
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (_entries.isEmpty) {
      return const Center(
        child: Text('Логов пока нет', style: TextStyle(color: Colors.white54)),
      );
    }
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