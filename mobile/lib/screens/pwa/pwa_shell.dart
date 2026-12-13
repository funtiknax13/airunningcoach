import 'dart:async';

import 'package:flutter/material.dart';
import 'package:provider/provider.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../state/app_settings.dart';
import '../../state/auth_state.dart';
import '../../state/coach_store.dart';
import '../../theme/app_theme.dart';
import '../../widgets/pwa_ui.dart';
import '../tools_home_screen.dart';
import 'dashboard_screen.dart';
import 'activities_screen.dart';
import 'training_screen.dart';
import 'goals_screen.dart';
import 'achievements_screen.dart';
import 'coach_screen.dart';
import 'profile_screen.dart';
import 'support_screen.dart';
import 'subscription_screen.dart';

/// Native equivalent of AppLayout.vue; order and labels come from the PWA.
const pwaDestinations = [
  ('dashboard', Icons.home_outlined),
  ('activities', Icons.directions_run),
  ('training', Icons.calendar_month_outlined),
  ('goals', Icons.track_changes),
  ('achievements', Icons.emoji_events_outlined),
  ('coach', Icons.smart_toy_outlined),
];

class PwaShell extends StatefulWidget {
  const PwaShell({super.key});
  @override
  State<PwaShell> createState() => _PwaShellState();
}

class _PwaShellState extends State<PwaShell> with WidgetsBindingObserver {
  int index = 0;
  final pages = <int, Widget>{};
  Timer? timer;
  bool polling = false;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    pages[0] = DashboardScreen(navigate: select);
    Future.microtask(() {
      if (!mounted) return;
      final store = context.read<CoachStore>();
      store.loadDashboard();
      store.loadLimits();
      store.restorePlanStatus();
      poll();
    });
    timer = Timer.periodic(const Duration(seconds: 10), (_) => poll());
  }

  Future<void> poll() async {
    if (!mounted ||
        polling ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.paused ||
        WidgetsBinding.instance.lifecycleState == AppLifecycleState.inactive) {
      return;
    }
    polling = true;
    final store = context.read<CoachStore>();
    try {
      await store.badges();
      if (index == 5 && store.unread > 0 && !store.sending) {
        await store.loadMessages();
      }
      await store.pollPlan();
    } catch (_) {
    } finally {
      polling = false;
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed && mounted) {
      poll();
      context.read<AuthState>().reload().catchError((Object _) {});
    }
  }

  @override
  void dispose() {
    timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  void select(int value) {
    if (value == index) return;
    setState(() {
      index = value;
      pages.putIfAbsent(
        value,
        () => switch (value) {
          1 => const PwaActivitiesScreen(),
          2 => const TrainingScreen(),
          3 => const GoalsScreen(),
          4 => const AchievementsScreen(embedded: true),
          5 => CoachScreen(onOpenPlan: () => select(2)),
          _ => DashboardScreen(navigate: select),
        },
      );
    });
    final store = context.read<CoachStore>();
    switch (value) {
      case 0:
        store.loadDashboard();
      case 1:
        store.loadActivities();
      case 2:
        store.loadWorkouts();
      case 3:
        store.loadGoals();
      case 5:
        store.loadMessages();
        store.loadLimits();
    }
  }

  @override
  Widget build(BuildContext context) {
    final c = colorsOf(context), store = context.watch<CoachStore>();
    final settings = context.watch<AppSettings>(),
        auth = context.watch<AuthState>();
    return PopScope(
      canPop: index == 0,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop && index != 0) select(0);
      },
      child: Scaffold(
        appBar: AppBar(
          toolbarHeight: 60,
          titleSpacing: 20,
          title: Text(
            tr(context, 'nav.${pwaDestinations[index].$1}'),
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w800),
          ),
          actions: [
            IconButton(
              onPressed: settings.toggleTheme,
              tooltip: tr(context, 'header.dark'),
              icon: Icon(
                settings.mode == ThemeMode.dark
                    ? Icons.light_mode_outlined
                    : Icons.dark_mode_outlined,
                size: 20,
              ),
            ),
            Builder(
              builder: (context) => IconButton(
                onPressed: () => Scaffold.of(context).openEndDrawer(),
                tooltip: 'Меню',
                icon: const Icon(Icons.menu),
              ),
            ),
            const SizedBox(width: 8),
          ],
        ),
        endDrawer: Drawer(
          backgroundColor: c.surface,
          child: SafeArea(
            child: ListView(
              padding: const EdgeInsets.symmetric(vertical: 20),
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 18),
                  child: Row(
                    children: [
                      Image.asset(
                        'assets/images/logo.png',
                        width: 36,
                        height: 36,
                      ),
                      const SizedBox(width: 10),
                      const Expanded(
                        child: Text(
                          'AIRunningCoach',
                          style: TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 17,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                _menu(
                  Icons.account_circle_outlined,
                  auth.user?.name ?? tr(context, 'header.profile'),
                  () => openPage(context, const ProfileScreen()),
                ),
                _menu(
                  Icons.workspace_premium_outlined,
                  auth.user?.premiumActive == true ? 'Premium' : 'Basic',
                  () => openPage(context, const SubscriptionScreen()),
                ),
                _menu(
                  Icons.brightness_6_outlined,
                  tr(
                    context,
                    settings.mode == ThemeMode.dark
                        ? 'header.light'
                        : 'header.dark',
                  ),
                  settings.toggleTheme,
                ),
                _menu(
                  Icons.language,
                  settings.language == 'ru' ? 'English' : 'Русский',
                  settings.toggleLanguage,
                ),
                const Divider(),
                _menu(
                  Icons.calculate_outlined,
                  'Инструменты',
                  () => openPage(
                    context,
                    ToolsHomeScreen(onToggleTheme: settings.toggleTheme),
                  ),
                ),
                _menu(
                  Icons.article_outlined,
                  'Блог',
                  () => launchUrl(
                    Uri.parse('https://airunningcoach.pro/blog/'),
                    mode: LaunchMode.externalApplication,
                  ),
                ),
                _menu(
                  Icons.support_agent_outlined,
                  tr(context, 'support.title') +
                      (store.supportUnread > 0
                          ? ' (${store.supportUnread})'
                          : ''),
                  () => openPage(context, const SupportScreen()),
                ),
                const Divider(),
                _menu(Icons.logout, tr(context, 'header.logout'), auth.logout),
              ],
            ),
          ),
        ),
        body: SafeArea(
          top: false,
          bottom: false,
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1050),
              child: IndexedStack(
                index: index,
                children: List.generate(
                  6,
                  (i) => pages[i] ?? const SizedBox.shrink(),
                ),
              ),
            ),
          ),
        ),
        bottomNavigationBar: DecoratedBox(
          decoration: BoxDecoration(
            color: c.surface,
            border: Border(top: BorderSide(color: c.border)),
          ),
          child: SafeArea(
            top: false,
            child: SizedBox(
              height: 62,
              child: Row(
                children: [
                  for (var i = 0; i < pwaDestinations.length; i++)
                    Expanded(
                      child: InkWell(
                        key: ValueKey('nav-${pwaDestinations[i].$1}'),
                        onTap: () => select(i),
                        child: Column(
                          children: [
                            Container(
                              height: 2,
                              width: 32,
                              color: index == i ? c.brand : Colors.transparent,
                            ),
                            const SizedBox(height: 9),
                            Badge(
                              isLabelVisible: i == 5
                                  ? store.unread > 0
                                  : i == 4 && store.unseen > 0,
                              label: Text(
                                (i == 5 ? store.unread : store.unseen)
                                    .toString(),
                              ),
                              child: Icon(
                                pwaDestinations[i].$2,
                                size: 20,
                                color: index == i ? c.brand : c.text3,
                              ),
                            ),
                            const SizedBox(height: 5),
                            Padding(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 1,
                              ),
                              child: Text(
                                tr(context, 'nav.${pwaDestinations[i].$1}'),
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(
                                  fontSize: 9,
                                  color: index == i ? c.brand : c.text3,
                                  fontWeight: index == i
                                      ? FontWeight.w800
                                      : FontWeight.w500,
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _menu(IconData icon, String title, VoidCallback action) => ListTile(
    leading: Icon(icon, size: 21, color: colorsOf(context).text2),
    title: Text(title, style: const TextStyle(fontSize: 14)),
    onTap: () {
      Navigator.pop(context);
      action();
    },
  );
}
