import 'dart:async';

import 'package:material_ui/material_ui.dart';

import 'api_service.dart';
import 'auth_screen.dart';
import 'feature_pages.dart';
import 'local_database.dart';
import 'projexia_brand.dart';
import 'projexia_theme.dart';
import 'projexia_widgets.dart';

void main() {
  runApp(const MyApp());
}

class MyApp extends StatefulWidget {
  const MyApp({super.key, this.api});

  final ApiService? api;

  @override
  State<MyApp> createState() => _MyAppState();
}

class _MyAppState extends State<MyApp> {
  ThemeMode _themeMode = ThemeMode.dark;
  late final ApiService _api;

  @override
  void initState() {
    super.initState();
    _api = widget.api ?? ApiService();
  }

  void _toggleTheme() {
    setState(() {
      _themeMode = _themeMode == ThemeMode.dark
          ? ThemeMode.light
          : ThemeMode.dark;
    });
  }

  @override
  Widget build(BuildContext context) => MaterialApp(
    title: 'Projexia',
    debugShowCheckedModeBanner: false,
    theme: ProjexiaTheme.light(),
    darkTheme: ProjexiaTheme.dark(),
    themeMode: _themeMode,
    home: _AuthGate(
      api: _api,
      onToggleTheme: _toggleTheme,
      isDark: _themeMode == ThemeMode.dark,
    ),
  );
}

class _AuthGate extends StatefulWidget {
  const _AuthGate({
    required this.api,
    required this.onToggleTheme,
    required this.isDark,
  });

  final ApiService api;
  final VoidCallback onToggleTheme;
  final bool isDark;

  @override
  State<_AuthGate> createState() => _AuthGateState();
}

class _AuthGateState extends State<_AuthGate> {
  bool _checking = true;
  bool _authenticated = false;

  @override
  void initState() {
    super.initState();
    widget.api.sessionExpired.addListener(_onSessionExpired);
    _checkSession();
  }

  @override
  void dispose() {
    widget.api.sessionExpired.removeListener(_onSessionExpired);
    super.dispose();
  }

  void _onSessionExpired() {
    if (!mounted || !widget.api.sessionExpired.value) return;
    setState(() {
      _authenticated = false;
      _checking = false;
    });
  }

  Future<void> _checkSession() async {
    final token = await widget.api.getToken();
    if (!mounted) return;
    setState(() {
      _authenticated = token != null && token.isNotEmpty;
      _checking = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_checking) {
      return Scaffold(
        body: Center(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const ProjexiaLogo(size: 72),
              const SizedBox(height: 22),
              Text(
                'Getting your workspace ready',
                style: Theme.of(context).textTheme.titleMedium,
              ),
            ],
          ),
        ),
      );
    }
    if (!_authenticated) {
      return AuthScreen(
        api: widget.api,
        onAuthenticated: () => setState(() => _authenticated = true),
        onToggleTheme: widget.onToggleTheme,
        isDark: widget.isDark,
      );
    }
    return HomeShell(
      api: widget.api,
      onSignedOut: () => setState(() => _authenticated = false),
      onToggleTheme: widget.onToggleTheme,
      isDark: widget.isDark,
    );
  }
}

class HomeShell extends StatefulWidget {
  const HomeShell({
    super.key,
    required this.api,
    required this.onSignedOut,
    this.onToggleTheme,
    this.isDark = false,
  });

  final ApiService api;
  final VoidCallback onSignedOut;
  final VoidCallback? onToggleTheme;
  final bool isDark;

  @override
  State<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends State<HomeShell> {
  final _scaffoldKey = GlobalKey<ScaffoldState>();
  int _index = 0;
  static const _features = ProjexiaFeature.values;
  static const _icons = [
    Icons.dashboard_outlined,
    Icons.groups_outlined,
    Icons.folder_outlined,
    Icons.task_alt_outlined,
    Icons.calendar_month_outlined,
    Icons.insert_drive_file_outlined,
    Icons.forum_outlined,
    Icons.notifications_outlined,
    Icons.assessment_outlined,
    Icons.account_circle_outlined,
  ];
  static const _titles = [
    'Dashboard',
    'Groups',
    'Projects',
    'Tasks',
    'Calendar & deadlines',
    'Files',
    'Discussions',
    'Notifications',
    'Reports',
    'Profile',
  ];
  static const _descriptions = [
    'Your work, at a glance',
    'Teams and collaborators',
    'Keep every initiative moving',
    'Small steps, steady progress',
    'Important dates in one place',
    'Shared project documents',
    'Conversations that move work forward',
    'Updates from your workspace',
    'A clearer view of progress',
    'Your account details',
  ];

  @override
  void initState() {
    super.initState();
    unawaited(widget.api.syncService.start());
  }

  @override
  void dispose() {
    unawaited(widget.api.syncService.stop());
    super.dispose();
  }

  Future<void> _logout() async {
    await widget.api.logout();
    if (mounted) widget.onSignedOut();
  }

  Future<void> _resolveConflicts() async {
    final conflicts = await widget.api.syncService.conflicts();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('Resolve sync conflicts'),
          content: SizedBox(
            width: 520,
            height: 320,
            child: conflicts.isEmpty
                ? const Center(
                    child: Text('There are no unresolved conflicts.'),
                  )
                : ListView(
                    children: [
                      for (final conflict in conflicts)
                        Card(
                          child: Padding(
                            padding: const EdgeInsets.all(12),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  '${conflict['entity']} record ${conflict['record_id']}',
                                  style: Theme.of(context).textTheme.titleSmall,
                                ),
                                const SizedBox(height: 8),
                                Text(
                                  'Your version: ${conflict['local_data']}',
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Text(
                                  'Server version: ${conflict['remote_data']}',
                                  maxLines: 3,
                                  overflow: TextOverflow.ellipsis,
                                ),
                                Wrap(
                                  alignment: WrapAlignment.end,
                                  children: [
                                    TextButton(
                                      onPressed: () async {
                                        await widget.api.syncService
                                            .resolveConflict(
                                              conflict['entity'] as String,
                                              conflict['record_id'] as int,
                                              keepLocal: true,
                                            );
                                        setDialogState(
                                          () => conflicts.remove(conflict),
                                        );
                                      },
                                      child: const Text('Keep mine'),
                                    ),
                                    TextButton(
                                      onPressed: () async {
                                        await widget.api.syncService
                                            .resolveConflict(
                                              conflict['entity'] as String,
                                              conflict['record_id'] as int,
                                              keepLocal: false,
                                            );
                                        setDialogState(
                                          () => conflicts.remove(conflict),
                                        );
                                      },
                                      child: const Text('Use server'),
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: const Text('Close'),
            ),
          ],
        ),
      ),
    );
  }

  Widget _syncStatus() => AnimatedBuilder(
    animation: widget.api.syncService,
    builder: (context, _) {
      final sync = widget.api.syncService;
      final supported = LocalDatabase.isSupported;
      final label = !supported
          ? 'Online only'
          : sync.syncing
          ? 'Syncing'
          : sync.online
          ? 'Online'
          : 'Offline';
      final color = !supported
          ? Theme.of(context).colorScheme.onSurfaceVariant
          : sync.syncing
          ? ProjexiaTheme.cyan
          : sync.online
          ? ProjexiaTheme.success
          : ProjexiaTheme.warning;
      final lastSync = sync.lastSuccessfulSync;
      return Container(
        width: double.infinity,
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 9),
        decoration: BoxDecoration(
          color: Theme.of(context).scaffoldBackgroundColor,
          border: Border(
            bottom: BorderSide(
              color: Theme.of(context).colorScheme.outlineVariant,
            ),
          ),
        ),
        child: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 14,
          runSpacing: 4,
          children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
              decoration: BoxDecoration(
                color: color.withValues(alpha: .1),
                borderRadius: BorderRadius.circular(99),
                border: Border.all(color: color.withValues(alpha: .24)),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Icon(
                    sync.syncing
                        ? Icons.sync_rounded
                        : sync.online
                        ? Icons.cloud_done_rounded
                        : Icons.cloud_off_rounded,
                    size: 16,
                    color: color,
                  ),
                  const SizedBox(width: 6),
                  Text(
                    label,
                    style: TextStyle(
                      color: color,
                      fontSize: 12,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
            ),
            if (supported)
              _syncMeta(
                context,
                Icons.pending_actions_rounded,
                '${sync.pendingCount} pending',
              ),
            if (supported && lastSync != null)
              _syncMeta(
                context,
                Icons.history_rounded,
                'Synced ${_relativeTime(lastSync)}',
              ),
            if (supported && sync.conflictCount > 0)
              TextButton.icon(
                onPressed: _resolveConflicts,
                icon: const Icon(Icons.warning_amber_rounded, size: 17),
                label: Text('${sync.conflictCount} conflict(s) — resolve'),
              ),
            if (supported)
              TextButton.icon(
                onPressed: sync.syncing ? null : sync.retry,
                icon: const Icon(Icons.refresh, size: 17),
                label: const Text('Retry sync'),
              ),
            if (sync.lastError != null)
              SizedBox(
                width: 420,
                child: Text(
                  sync.conflictCount > 0
                      ? 'Some local edits conflict with server changes. Choose which version to keep.'
                      : 'Sync issue: ${sync.lastError}',
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                ),
              ),
          ],
        ),
      );
    },
  );

  Widget _syncMeta(BuildContext context, IconData icon, String label) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Icon(
        icon,
        size: 15,
        color: Theme.of(context).colorScheme.onSurfaceVariant,
      ),
      const SizedBox(width: 5),
      Text(
        label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ],
  );

  String _relativeTime(DateTime value) {
    final elapsed = DateTime.now().difference(value);
    if (elapsed.inSeconds < 60) return 'just now';
    if (elapsed.inMinutes < 60) return '${elapsed.inMinutes}m ago';
    if (elapsed.inHours < 24) return '${elapsed.inHours}h ago';
    return '${elapsed.inDays}d ago';
  }

  void _selectFeature(int index, {BuildContext? drawerContext}) {
    setState(() => _index = index);
    if (drawerContext != null) Navigator.pop(drawerContext);
  }

  Widget _themeButton() => IconButton(
    tooltip: widget.isDark ? 'Switch to light mode' : 'Switch to dark mode',
    onPressed: widget.onToggleTheme,
    icon: Icon(
      widget.isDark ? Icons.light_mode_outlined : Icons.dark_mode_outlined,
    ),
  );

  Widget _logoutButton() => IconButton(
    tooltip: 'Logout',
    onPressed: _logout,
    icon: const Icon(Icons.logout),
  );

  Widget _navigationItem(int index, {BuildContext? drawerContext}) {
    final selected = _index == index;
    final scheme = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
      child: AnimatedContainer(
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : const Duration(milliseconds: 200),
        decoration: BoxDecoration(
          color: selected
              ? scheme.primary.withValues(alpha: .14)
              : Colors.transparent,
          borderRadius: BorderRadius.circular(13),
          border: Border.all(
            color: selected
                ? scheme.primary.withValues(alpha: .24)
                : Colors.transparent,
          ),
        ),
        child: Material(
          color: Colors.transparent,
          child: ListTile(
            dense: true,
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(13),
            ),
            selected: selected,
            selectedColor: scheme.primary,
            iconColor: selected ? scheme.primary : scheme.onSurfaceVariant,
            leading: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 180),
              transitionBuilder: (child, animation) =>
                  ScaleTransition(scale: animation, child: child),
              child: Icon(
                _icons[index],
                key: ValueKey('${_icons[index].codePoint}-$selected'),
                size: 20,
              ),
            ),
            title: Text(
              _titles[index],
              style: TextStyle(
                color: selected ? scheme.primary : scheme.onSurfaceVariant,
                fontSize: 13,
                fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
              ),
            ),
            onTap: () => _selectFeature(index, drawerContext: drawerContext),
          ),
        ),
      ),
    );
  }

  Widget _desktopSidebar() => Container(
    width: 252,
    decoration: BoxDecoration(
      color: Theme.of(context).colorScheme.surface,
      border: Border(
        right: BorderSide(color: Theme.of(context).colorScheme.outlineVariant),
      ),
    ),
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(22, 18, 12, 26),
            child: ProjexiaBrand(logoSize: 42, showTagline: true),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _navSectionLabel('WORKSPACE'),
                for (var i = 0; i < 6; i++) _navigationItem(i),
                _navSectionLabel('MORE'),
                for (var i = 6; i < _features.length; i++) _navigationItem(i),
              ],
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: GlassCard(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
              borderRadius: 18,
              child: Row(
                children: [
                  const ProjexiaLogoIcon(size: 34),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'Your workspace',
                      style: Theme.of(context).textTheme.labelLarge,
                    ),
                  ),
                  _themeButton(),
                ],
              ),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _navSectionLabel(String label) => Padding(
    padding: const EdgeInsets.fromLTRB(22, 10, 16, 5),
    child: Text(
      label,
      style: TextStyle(
        color: Theme.of(context).colorScheme.onSurfaceVariant,
        fontSize: 10,
        fontWeight: FontWeight.w800,
        letterSpacing: 1.15,
      ),
    ),
  );

  Widget _drawer() => Drawer(
    child: SafeArea(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 12, 22),
            child: Row(
              children: [
                const Expanded(
                  child: ProjexiaBrand(logoSize: 42, showTagline: true),
                ),
                _themeButton(),
              ],
            ),
          ),
          Expanded(
            child: ListView(
              padding: EdgeInsets.zero,
              children: [
                _navSectionLabel('WORKSPACE'),
                for (var i = 0; i < 6; i++)
                  _navigationItem(i, drawerContext: context),
                _navSectionLabel('MORE'),
                for (var i = 6; i < _features.length; i++)
                  _navigationItem(i, drawerContext: context),
              ],
            ),
          ),
          const Divider(height: 1),
          ListTile(
            leading: const Icon(Icons.logout),
            title: const Text('Log out'),
            onTap: _logout,
          ),
        ],
      ),
    ),
  );

  Widget _pageStack() => AnimatedPageTransition(
    animationKey: _index,
    child: IndexedStack(
      key: const ValueKey('home-shell-pages'),
      index: _index,
      sizing: StackFit.expand,
      children: [
        for (final feature in _features)
          FeaturePage(
            key: ValueKey(feature),
            feature: feature,
            api: widget.api,
          ),
      ],
    ),
  );

  Widget _desktopContent() => Expanded(
    child: Column(
      children: [
        Container(
          height: 76,
          padding: const EdgeInsets.symmetric(horizontal: 30),
          decoration: BoxDecoration(
            color: Theme.of(context).colorScheme.surface,
            border: Border(
              bottom: BorderSide(
                color: Theme.of(context).colorScheme.outlineVariant,
              ),
            ),
          ),
          child: Row(
            children: [
              Expanded(
                child: AnimatedSwitcher(
                  duration: const Duration(milliseconds: 180),
                  child: Column(
                    key: ValueKey(_index),
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        _titles[_index],
                        style: Theme.of(context).textTheme.titleLarge
                            ?.copyWith(fontWeight: FontWeight.w800),
                      ),
                      Text(
                        _descriptions[_index],
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              _themeButton(),
              _logoutButton(),
            ],
          ),
        ),
        _syncStatus(),
        Expanded(child: _pageStack()),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final desktop = MediaQuery.sizeOf(context).width >= 1000;
    final reducedMotion = MediaQuery.disableAnimationsOf(context);
    return Scaffold(
      key: _scaffoldKey,
      appBar: desktop
          ? null
          : AppBar(
              backgroundColor: Theme.of(context).colorScheme.surface,
              leading: Builder(
                builder: (context) => IconButton(
                  tooltip: 'Open navigation',
                  onPressed: () => Scaffold.of(context).openDrawer(),
                  icon: const Icon(Icons.menu_rounded),
                ),
              ),
              title: AnimatedSwitcher(
                duration: const Duration(milliseconds: 160),
                child: Text(_titles[_index], key: ValueKey(_index)),
              ),
              actions: [_themeButton(), _logoutButton()],
            ),
      drawer: desktop ? null : _drawer(),
      body: desktop
          ? Row(children: [_desktopSidebar(), _desktopContent()])
          : Column(
              children: [
                _syncStatus(),
                Expanded(child: _pageStack()),
              ],
            ),
      bottomNavigationBar: desktop
          ? null
          : NavigationBar(
              selectedIndex: _index < 4 ? _index : 4,
              onDestinationSelected: (value) {
                if (value == 4) {
                  _scaffoldKey.currentState?.openDrawer();
                } else {
                  _selectFeature(value);
                }
              },
              animationDuration: reducedMotion
                  ? Duration.zero
                  : const Duration(milliseconds: 240),
              destinations: const [
                NavigationDestination(
                  icon: Icon(Icons.dashboard_outlined),
                  selectedIcon: Icon(Icons.dashboard),
                  label: 'Home',
                ),
                NavigationDestination(
                  icon: Icon(Icons.groups_outlined),
                  selectedIcon: Icon(Icons.groups),
                  label: 'Groups',
                ),
                NavigationDestination(
                  icon: Icon(Icons.folder_outlined),
                  selectedIcon: Icon(Icons.folder),
                  label: 'Projects',
                ),
                NavigationDestination(
                  icon: Icon(Icons.task_alt_outlined),
                  selectedIcon: Icon(Icons.task_alt),
                  label: 'Tasks',
                ),
                NavigationDestination(
                  icon: Icon(Icons.grid_view_rounded),
                  selectedIcon: Icon(Icons.grid_view_rounded),
                  label: 'More',
                ),
              ],
            ),
    );
  }
}
