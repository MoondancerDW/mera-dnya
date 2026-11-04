import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import 'data/local_store.dart';
import 'presentation/plan.dart';
import 'presentation/profile.dart';
import 'presentation/progress.dart';
import 'presentation/recipes.dart';
import 'presentation/today.dart';
import 'presentation/ui.dart';
import 'state.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const _Bootstrap());
}

class _Bootstrap extends StatefulWidget {
  const _Bootstrap();
  @override
  State<_Bootstrap> createState() => _BootstrapState();
}

class _BootstrapState extends State<_Bootstrap> {
  late Future<LocalStore> _store = LocalStore.open();

  @override
  Widget build(BuildContext context) => FutureBuilder<LocalStore>(
    future: _store,
    builder: (context, snapshot) {
      final store = snapshot.data;
      if (store != null) {
        return ProviderScope(
          overrides: [storeProvider.overrideWithValue(store)],
          child: const MeraApp(),
        );
      }
      return MaterialApp(
        debugShowCheckedModeBanner: false,
        theme: meraTheme(Brightness.light),
        home: Scaffold(
          body: Center(
            child: snapshot.hasError
                ? Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        const Text('Не удалось открыть локальную базу.'),
                        const SizedBox(height: 12),
                        FilledButton(
                          onPressed: () =>
                              setState(() => _store = LocalStore.open()),
                          child: const Text('Повторить'),
                        ),
                      ],
                    ),
                  )
                : const CircularProgressIndicator(),
          ),
        ),
      );
    },
  );
}

class MeraApp extends ConsumerStatefulWidget {
  const MeraApp({super.key});
  @override
  ConsumerState<MeraApp> createState() => _MeraAppState();
}

class _MeraAppState extends ConsumerState<MeraApp> {
  late final _router = GoRouter(
    initialLocation: '/',
    routes: [
      StatefulShellRoute.indexedStack(
        builder: (context, state, shell) => _Shell(shell),
        branches: [
          _branch('/', const TodayPage()),
          _branch('/recipes', const RecipesPage()),
          _branch('/plan', const PlanPage()),
          _branch('/progress', const ProgressPage()),
          _branch('/profile', const ProfilePage()),
        ],
      ),
    ],
  );

  StatefulShellBranch _branch(String path, Widget screen) =>
      StatefulShellBranch(
        routes: [GoRoute(path: path, builder: (context, state) => screen)],
      );

  @override
  void dispose() {
    _router.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final dark = ref.watch(themeProvider).value ?? false;
    return MaterialApp.router(
      title: 'Мера дня',
      debugShowCheckedModeBanner: false,
      routerConfig: _router,
      locale: const Locale('ru'),
      supportedLocales: const [Locale('ru'), Locale('en')],
      localizationsDelegates: GlobalMaterialLocalizations.delegates,
      theme: meraTheme(Brightness.light),
      darkTheme: meraTheme(Brightness.dark),
      themeMode: dark ? ThemeMode.dark : ThemeMode.light,
    );
  }
}

class _Shell extends StatelessWidget {
  const _Shell(this.shell);
  final StatefulNavigationShell shell;

  @override
  Widget build(BuildContext context) => Scaffold(
    body: shell,
    bottomNavigationBar: NavigationBar(
      height: 74,
      selectedIndex: shell.currentIndex,
      onDestinationSelected: (index) =>
          shell.goBranch(index, initialLocation: index == shell.currentIndex),
      destinations: const [
        NavigationDestination(
          icon: Icon(Icons.today_outlined),
          selectedIcon: Icon(Icons.today),
          label: 'Сегодня',
        ),
        NavigationDestination(
          icon: Icon(Icons.restaurant_menu_outlined),
          label: 'Рецепты',
        ),
        NavigationDestination(
          icon: Icon(Icons.calendar_month_outlined),
          label: 'План',
        ),
        NavigationDestination(icon: Icon(Icons.show_chart), label: 'Прогресс'),
        NavigationDestination(
          icon: Icon(Icons.person_outline),
          selectedIcon: Icon(Icons.person),
          label: 'Профиль',
        ),
      ],
    ),
  );
}
