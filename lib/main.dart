import 'package:flutter/material.dart';
import 'package:bizentra/data/store.dart';
import 'package:bizentra/features/access/unlock_page.dart';
import 'package:bizentra/features/workspace/workspace.dart';

export 'shared/entry_form.dart';
export 'features/trading/invoice_page.dart';
export 'features/trading/product_picker.dart';
export 'features/workspace/workspace.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const Bizentra());
}

class Bizentra extends StatefulWidget {
  const Bizentra({super.key});
  @override
  State<Bizentra> createState() => _BizentraState();
}

class _BizentraState extends State<Bizentra> with WidgetsBindingObserver {
  Store? session;
  bool dark = false, locking = false;
  int epoch = 0;
  DateTime? backgrounded;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    session?.db.close();
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.paused ||
        state == AppLifecycleState.hidden) {
      backgrounded ??= DateTime.now();
    }
    if (state == AppLifecycleState.resumed) {
      if (backgrounded != null &&
          DateTime.now().difference(backgrounded!) >=
              const Duration(minutes: 5)) {
        lock();
      }
      backgrounded = null;
    }
  }

  Future<void> lock() async {
    final active = session;
    if (active == null || locking) return;
    setState(() {
      locking = true;
      session = null;
      epoch++;
    });
    try {
      await active.db.close();
    } finally {
      if (mounted) setState(() => locking = false);
    }
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    key: ValueKey(epoch),
    title: 'Bizentra',
    debugShowCheckedModeBanner: false,
    theme: ThemeData(
      colorScheme: ColorScheme.fromSeed(seedColor: const Color(0xff12675e)),
      useMaterial3: true,
      visualDensity: VisualDensity.compact,
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
        isDense: true,
      ),
    ),
    darkTheme: ThemeData(
      colorScheme: ColorScheme.fromSeed(
        seedColor: const Color(0xff12675e),
        brightness: Brightness.dark,
      ),
      useMaterial3: true,
      visualDensity: VisualDensity.compact,
      inputDecorationTheme: const InputDecorationTheme(
        border: OutlineInputBorder(),
        isDense: true,
      ),
    ),
    themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    home:
        locking
            ? const Scaffold(body: Center(child: CircularProgressIndicator()))
            : session == null
            ? UnlockPage(
              onUnlocked: (store) {
                if (mounted)
                  setState(() => session = store);
                else
                  store.db.close();
              },
            )
            : Workspace(
              store: session!,
              toggleTheme: () => setState(() => dark = !dark),
              lock: lock,
            ),
  );
}
