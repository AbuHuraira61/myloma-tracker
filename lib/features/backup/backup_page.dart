import 'dart:io';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import '../../data/store.dart';
import '../../data/backup.dart';

class BackupPage extends StatefulWidget {
  final Store store;
  const BackupPage({super.key, required this.store});
  @override
  State<BackupPage> createState() => _BackupPageState();
}

class _BackupPageState extends State<BackupPage> {
  final password = TextEditingController(), confirm = TextEditingController();
  bool busy = false;
  String? message;
  @override
  void dispose() {
    password.dispose();
    confirm.dispose();
    super.dispose();
  }

  Future<void> run(bool restore) async {
    if (busy) return;
    if (password.text.runes.length < 12 ||
        password.text.runes.length > 256 ||
        (!restore && password.text != confirm.text)) {
      setState(
        () =>
            message =
                'Use a password of 12–256 characters and confirm it for export.',
      );
      return;
    }
    setState(() {
      busy = true;
      message = null;
    });
    try {
      final service = BackupService(widget.store);
      if (restore) {
        if ((await widget.store.businesses()).isNotEmpty)
          throw StateError(
            'Restore requires an empty installation. Existing records will not be overwritten.',
          );
        final pick = await FilePicker.platform.pickFiles(
          type: FileType.custom,
          allowedExtensions: ['bizbackup'],
          withData: false,
        );
        if (pick == null) return;
        final file = pick.files.single;
        if (file.size > BackupCodec.maxBytes || file.path == null)
          throw StateError('Unsupported backup file.');
        final local = File(file.path!);
        if (await local.length() > BackupCodec.maxBytes)
          throw StateError('Backup file is too large.');
        final data = await BackupCodec.open(
          await local.readAsBytes(),
          password.text,
        );
        await service.restore(data);
        if (mounted) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(const SnackBar(content: Text('Backup restored.')));
          Navigator.pop(context, true);
        }
      } else {
        final bytes = await BackupCodec.seal(
          await service.snapshot(),
          password.text,
        );
        final result = await FilePicker.platform.saveFile(
          fileName:
              'bizentra-${DateTime.now().toIso8601String().split('T').first}.bizbackup',
          type: FileType.custom,
          allowedExtensions: ['bizbackup'],
          bytes: bytes,
        );
        if (result != null && mounted)
          setState(
            () =>
                message =
                    'Encrypted backup exported. Keep the file and password in separate safe places.',
          );
      }
    } catch (e) {
      if (mounted)
        setState(
          () =>
              message =
                  e is StateError
                      ? e.message.toString()
                      : e is FormatException
                      ? e.message
                      : 'Backup operation failed. Check the file, password and available storage.',
        );
    } finally {
      if (mounted) setState(() => busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Backup and restore')),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        const Text(
          'Encrypted local backup',
          style: TextStyle(fontWeight: FontWeight.bold, fontSize: 18),
        ),
        const SizedBox(height: 8),
        const Text(
          'Export all local businesses and records. Restore only to an empty installation. The backup password cannot be recovered. The live database is separately encrypted with your local database password.',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: password,
          enabled: !busy,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: const InputDecoration(labelText: 'Backup password'),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: confirm,
          enabled: !busy,
          obscureText: true,
          enableSuggestions: false,
          autocorrect: false,
          decoration: const InputDecoration(
            labelText: 'Confirm password (export only)',
          ),
        ),
        const SizedBox(height: 16),
        FilledButton.icon(
          onPressed: busy ? null : () => run(false),
          icon: const Icon(Icons.save_alt),
          label: const Text('Export encrypted backup'),
        ),
        OutlinedButton.icon(
          onPressed: busy ? null : () => run(true),
          icon: const Icon(Icons.restore),
          label: const Text('Restore backup'),
        ),
        if (busy) const LinearProgressIndicator(),
        if (message != null)
          Padding(
            padding: const EdgeInsets.only(top: 12),
            child: Text(message!),
          ),
      ],
    ),
  );
}
