import 'package:flutter/material.dart';
import '../../data/store.dart';
import '../../data/local_database.dart';

class UnlockPage extends StatefulWidget {
  final ValueChanged<Store> onUnlocked;
  const UnlockPage({super.key, required this.onUnlocked});
  @override
  State<UnlockPage> createState() => _UnlockPageState();
}

class _UnlockPageState extends State<UnlockPage> {
  final password = TextEditingController(), confirm = TextEditingController();
  bool loading = true, setup = false, legacy = false, busy = false;
  String? error;
  @override
  void initState() {
    super.initState();
    inspect();
  }

  @override
  void dispose() {
    password.dispose();
    confirm.dispose();
    super.dispose();
  }

  Future<void> inspect() async {
    try {
      final exists = await LocalDatabase.hasSecure(),
          old = await LocalDatabase.hasLegacy();
      if (mounted)
        setState(() {
          setup = !exists;
          legacy = old;
          loading = false;
          error = null;
        });
    } catch (_) {
      if (mounted)
        setState(() => error = 'Local database status could not be checked.');
    }
  }

  Future<void> submit() async {
    if (busy || loading) return;
    if (password.text.runes.length < 12 ||
        password.text.runes.length > 128 ||
        (setup && password.text != confirm.text)) {
      setState(
        () =>
            error =
                'Enter a 12–128 character password and confirm it when creating a database.',
      );
      return;
    }
    setState(() {
      busy = true;
      error = null;
    });
    try {
      final store = await LocalDatabase.unlock(password.text, setup: setup);
      password.clear();
      confirm.clear();
      if (mounted)
        widget.onUnlocked(store);
      else
        await store.db.close();
    } catch (e) {
      if (!mounted) return;
      setState(() {
        busy = false;
        error =
            setup
                ? 'Could not create or migrate the encrypted database. Existing records have not been deleted.'
                : 'Could not unlock the database. Check your password. If correct, the database may require recovery.';
      });
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Bizentra')),
    body: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.all(24),
          children: [
            Icon(
              setup ? Icons.enhanced_encryption_outlined : Icons.lock_outline,
              size: 48,
              color: Theme.of(context).colorScheme.primary,
            ),
            const SizedBox(height: 12),
            Text(
              setup
                  ? 'Protect your local business data'
                  : 'Unlock your business data',
              style: Theme.of(context).textTheme.titleLarge,
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 8),
            Text(
              setup
                  ? 'Create a password for the encrypted database. No online account is required.'
                  : 'Enter the password for this device. Your data stays local.',
              textAlign: TextAlign.center,
            ),
            if (legacy)
              const Padding(
                padding: EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  'An old plaintext database exists. On setup it will be copied into the encrypted database. Verify your records and export a backup, then remove the old copy from the app menu.',
                ),
              ),
            const SizedBox(height: 16),
            if (loading) const LinearProgressIndicator(),
            if (!loading) ...[
              TextField(
                controller: password,
                obscureText: true,
                enabled: !busy,
                enableSuggestions: false,
                autocorrect: false,
                decoration: const InputDecoration(labelText: 'Local password'),
                onSubmitted: (_) {
                  if (!setup) submit();
                },
              ),
              if (setup) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: confirm,
                  obscureText: true,
                  enabled: !busy,
                  enableSuggestions: false,
                  autocorrect: false,
                  decoration: const InputDecoration(
                    labelText: 'Confirm password',
                  ),
                ),
                const SizedBox(height: 8),
                const Text(
                  'Save your password somewhere safe. There is no online password recovery.',
                ),
              ],
              const SizedBox(height: 16),
              FilledButton(
                onPressed: busy ? null : submit,
                child: Text(
                  busy
                      ? 'Opening…'
                      : setup
                      ? 'Create encrypted database'
                      : 'Unlock',
                ),
              ),
            ],
            if (error != null)
              Padding(
                padding: const EdgeInsets.only(top: 12),
                child: Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ),
            if (loading && error != null)
              TextButton(onPressed: inspect, child: const Text('Retry')),
          ],
        ),
      ),
    ),
  );
}
