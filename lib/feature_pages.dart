import 'dart:convert';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:file_picker/file_picker.dart';
import 'package:file_saver/file_saver.dart';
import 'package:material_ui/material_ui.dart';

import 'api_service.dart';
import 'projexia_brand.dart';
import 'projexia_date_field.dart';
import 'projexia_theme.dart';
import 'projexia_widgets.dart';

enum ProjexiaFeature {
  dashboard,
  groups,
  projects,
  tasks,
  calendar,
  files,
  discussions,
  notifications,
  reports,
  profile,
}

class FeaturePage extends StatelessWidget {
  const FeaturePage({super.key, required this.feature, required this.api});

  final ProjexiaFeature feature;
  final ApiService api;

  @override
  Widget build(BuildContext context) => switch (feature) {
    ProjexiaFeature.dashboard => DashboardPage(api: api),
    ProjexiaFeature.groups => GroupsPage(api: api),
    ProjexiaFeature.projects => ProjectsPage(api: api),
    ProjexiaFeature.tasks => TasksPage(api: api),
    ProjexiaFeature.calendar => CalendarPage(api: api),
    ProjexiaFeature.files => FilesPage(api: api),
    ProjexiaFeature.discussions => DiscussionsPage(api: api),
    ProjexiaFeature.notifications => NotificationsPage(api: api),
    ProjexiaFeature.reports => ReportsPage(api: api),
    ProjexiaFeature.profile => ProfilePage(api: api),
  };
}

class DashboardPage extends StatefulWidget {
  const DashboardPage({super.key, required this.api});
  final ApiService api;

  @override
  State<DashboardPage> createState() => _DashboardPageState();
}

class _DashboardPageState extends State<DashboardPage> {
  late Future<Map<String, dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = _loadDashboard();
  }

  Future<Map<String, dynamic>> _loadDashboard() async {
    final results = await Future.wait<dynamic>([
      widget.api.getDashboard(),
      widget.api.getProjects(),
    ]);
    return {'dashboard': results[0], 'projects': results[1]};
  }

  void _reload() {
    if (!mounted) return;
    final future = _loadDashboard();
    setState(() {
      _future = future;
    });
  }

  Future<void> _createProject() async {
    final groups = await widget.api.getGroups();
    if (!mounted) return;
    if (groups.isEmpty) {
      _showMessage(context, 'Create or join a group before adding a project.');
      return;
    }
    final values = await _projectForm(context, groups: groups);
    if (values == null || !mounted) return;
    await _run(context, () async {
      await widget.api.createProject(
        groupId: values['group_id'] as int,
        name: values['project_name'] as String,
        description: values['description'] as String?,
        startDate: values['start_date'] as String?,
        dueDate: values['due_date'] as String?,
        status: values['status'] as String,
      );
      if (mounted) _reload();
    });
  }

  Future<void> _createTask() async {
    final projects = await widget.api.getProjects();
    if (!mounted) return;
    if (projects.isEmpty) {
      _showMessage(context, 'Create a project before adding a task.');
      return;
    }
    final values = await _taskForm(context, projects: projects);
    if (values == null || !mounted) return;
    await _run(context, () async {
      await widget.api.createTask(values);
      if (mounted) _reload();
    });
  }

  @override
  Widget build(BuildContext context) => _AsyncPage<Map<String, dynamic>>(
    title: 'Dashboard',
    refreshListenable: widget.api.dataRevision,
    future: _future,
    onRefresh: () async => _reload(),
    onRetry: _reload,
    builder: (context, response) {
      final dashboard = _asMap(response['dashboard']);
      final data = _asMap(dashboard['data']);
      final summary = _asMap(data['summary']);
      final upcoming = _asList(data['upcoming']);
      final projects = _asList(response['projects']);
      final recentProjects = projects.take(3).toList();
      final totalTasks = _number(summary['tasks']);
      final completedTasks = _number(summary['completed']);
      final progress = totalTasks == 0 ? 0.0 : completedTasks / totalTasks;
      final hour = DateTime.now().hour;
      final greeting = hour < 12
          ? 'Good morning'
          : hour < 18
          ? 'Good afternoon'
          : 'Good evening';
      return Stack(
        children: [
          const Positioned.fill(child: ProjexiaAmbientBackground()),
          ListView(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 36),
            children: [
              _DashboardWelcome(greeting: greeting),
              const SizedBox(height: 14),
              Wrap(
                spacing: 10,
                runSpacing: 10,
                children: [
                  GradientButton(
                    label: 'New project',
                    icon: Icons.add_rounded,
                    onPressed: _createProject,
                  ),
                  GradientButton(
                    label: 'New task',
                    icon: Icons.task_alt_rounded,
                    secondary: true,
                    onPressed: _createTask,
                  ),
                ],
              ),
              const SizedBox(height: 26),
              _SectionHeading(
                title: 'Your workspace',
                subtitle: 'A live pulse on the work in motion.',
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns = constraints.maxWidth > 1000 ? 4 : 2;
                  final spacing = 12.0;
                  final cardWidth =
                      (constraints.maxWidth - spacing * (columns - 1)) /
                      columns;
                  return Wrap(
                    spacing: spacing,
                    runSpacing: spacing,
                    children: [
                      SizedBox(
                        width: cardWidth,
                        height: 142,
                        child: ProjexiaEntrance(
                          child: _StatCard(
                            label: 'Projects',
                            value: summary['projects'],
                            icon: Icons.folder_open_rounded,
                            accent: ProjexiaTheme.purple,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: cardWidth,
                        height: 142,
                        child: ProjexiaEntrance(
                          delay: const Duration(milliseconds: 70),
                          child: _StatCard(
                            label: 'Tasks',
                            value: summary['tasks'],
                            icon: Icons.checklist_rounded,
                            accent: ProjexiaTheme.cyan,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: cardWidth,
                        height: 142,
                        child: ProjexiaEntrance(
                          delay: const Duration(milliseconds: 140),
                          child: _StatCard(
                            label: 'Completed',
                            value: summary['completed'],
                            icon: Icons.task_alt_rounded,
                            accent: ProjexiaTheme.success,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: cardWidth,
                        height: 142,
                        child: ProjexiaEntrance(
                          delay: const Duration(milliseconds: 210),
                          child: _StatCard(
                            label: 'Pending',
                            value: summary['pending'],
                            icon: Icons.hourglass_bottom_rounded,
                            accent: ProjexiaTheme.warning,
                          ),
                        ),
                      ),
                    ],
                  );
                },
              ),
              const SizedBox(height: 22),
              ProjexiaEntrance(
                child: _ProgressPanel(
                  completed: completedTasks,
                  total: totalTasks,
                  progress: progress,
                ),
              ),
              const SizedBox(height: 26),
              _SectionHeading(
                title: 'Recent projects',
                subtitle: 'Jump back into your active work.',
              ),
              const SizedBox(height: 12),
              if (recentProjects.isEmpty)
                const _EmptyState(
                  'No projects to show yet',
                  icon: Icons.folder_open_outlined,
                  scrollable: false,
                )
              else
                for (final raw in recentProjects)
                  Builder(
                    builder: (context) {
                      final project = _asMap(raw);
                      return _EntityTile(
                        icon: Icons.folder_copy_outlined,
                        leadingColor: ProjexiaTheme.purple,
                        title: _text(
                          project['project_name'],
                          fallback: 'Project',
                        ),
                        subtitle:
                            '${_text(project['status'], fallback: 'pending')} • Due ${_text(project['due_date'], fallback: 'not set')}',
                      );
                    },
                  ),
              const SizedBox(height: 12),
              _SectionHeading(
                title: 'Coming up',
                subtitle: 'The next deadlines on your team’s calendar.',
              ),
              const SizedBox(height: 12),
              if (upcoming.isEmpty)
                const _EmptyState(
                  'No upcoming deadlines',
                  icon: Icons.event_available_outlined,
                  scrollable: false,
                )
              else
                for (var i = 0; i < upcoming.length; i++)
                  ProjexiaEntrance(
                    delay: Duration(milliseconds: math.min(i * 45, 220)),
                    child: Builder(
                      builder: (context) {
                        final item = _asMap(upcoming[i]);
                        return _EntityTile(
                          icon: _text(item['item_type']) == 'task'
                              ? Icons.task_alt_rounded
                              : Icons.folder_open_rounded,
                          title: _text(item['title'], fallback: 'Deadline'),
                          subtitle:
                              '${_text(item['project_name'])} • ${_text(item['due_date'])}',
                          leadingColor: ProjexiaTheme.cyan,
                        );
                      },
                    ),
                  ),
            ],
          ),
        ],
      );
    },
  );
}

class _DashboardWelcome extends StatelessWidget {
  const _DashboardWelcome({required this.greeting});

  final String greeting;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 520;
      final brand = const ProjexiaLogo(size: 62, animated: true);
      return Container(
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
          gradient: const LinearGradient(
            begin: Alignment.topLeft,
            end: Alignment.bottomRight,
            colors: [Color(0xFF211A45), Color(0xFF32245F), Color(0xFF174454)],
          ),
          borderRadius: BorderRadius.circular(28),
          border: Border.all(color: Colors.white.withValues(alpha: .12)),
          boxShadow: [
            BoxShadow(
              color: ProjexiaTheme.purple.withValues(alpha: .14),
              blurRadius: 36,
              offset: const Offset(0, 18),
            ),
          ],
        ),
        child: Stack(
          children: [
            const Positioned(
              right: -52,
              top: -98,
              child: _DashboardGlow(color: ProjexiaTheme.cyan),
            ),
            const Positioned(
              left: -74,
              bottom: -132,
              child: _DashboardGlow(color: ProjexiaTheme.purple),
            ),
            Padding(
              padding: EdgeInsets.all(compact ? 21 : 28),
              child: compact
                  ? Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Row(
                          children: [
                            Expanded(
                              child: _WelcomeOverline(greeting: greeting),
                            ),
                            brand,
                          ],
                        ),
                        const SizedBox(height: 8),
                        _welcomeText(context),
                      ],
                    )
                  : Row(
                      children: [
                        Expanded(child: _welcomeText(context)),
                        const SizedBox(width: 18),
                        brand,
                      ],
                    ),
            ),
          ],
        ),
      );
    },
  );

  Widget _welcomeText(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      if (MediaQuery.sizeOf(context).width >= 520)
        _WelcomeOverline(greeting: greeting),
      const SizedBox(height: 8),
      Text(
        'Make today count.',
        style: Theme.of(context).textTheme.headlineMedium?.copyWith(
          color: Colors.white,
          fontWeight: FontWeight.w800,
          letterSpacing: -.8,
        ),
      ),
      const SizedBox(height: 8),
      Text(
        'A clear view of your projects, tasks, and what is coming up.',
        style: Theme.of(context).textTheme.bodyMedium
            ?.copyWith(color: Colors.white.withValues(alpha: .78), height: 1.5),
      ),
    ],
  );
}

class _WelcomeOverline extends StatelessWidget {
  const _WelcomeOverline({required this.greeting});

  final String greeting;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Container(
        width: 8,
        height: 8,
        decoration: const BoxDecoration(
          color: ProjexiaTheme.cyan,
          shape: BoxShape.circle,
        ),
      ),
      const SizedBox(width: 8),
      Flexible(
        child: Text(
          '$greeting  ·  YOUR WORKSPACE',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: const TextStyle(
            color: Color(0xFFC9CBF2),
            fontSize: 11,
            fontWeight: FontWeight.w800,
            letterSpacing: 1.1,
          ),
        ),
      ),
    ],
  );
}

class _DashboardGlow extends StatelessWidget {
  const _DashboardGlow({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    width: 250,
    height: 250,
    decoration: BoxDecoration(
      shape: BoxShape.circle,
      gradient: RadialGradient(
        colors: [color.withValues(alpha: .19), color.withValues(alpha: 0)],
      ),
    ),
  );
}

class _StatCard extends StatelessWidget {
  const _StatCard({
    required this.label,
    required this.value,
    required this.icon,
    required this.accent,
  });

  final String label;
  final dynamic value;
  final IconData icon;
  final Color accent;

  @override
  Widget build(BuildContext context) => AnimatedStatCard(
    label: label,
    value: _number(value),
    icon: icon,
    accent: accent,
  );
}

class _ProgressPanel extends StatelessWidget {
  const _ProgressPanel({
    required this.completed,
    required this.total,
    required this.progress,
  });

  final int completed;
  final int total;
  final double progress;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      final compact = constraints.maxWidth < 400;
      final theme = Theme.of(context);
      final title = Text(
        'Task completion',
        style: theme.textTheme.titleMedium?.copyWith(
          fontWeight: FontWeight.w700,
        ),
      );
      final count = Text(
        '$completed of $total completed',
        textAlign: compact ? TextAlign.start : TextAlign.end,
        softWrap: true,
        style: theme.textTheme.bodySmall?.copyWith(
          color: theme.colorScheme.onSurfaceVariant,
          fontWeight: FontWeight.w600,
        ),
      );
      return GlassCard(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (compact) ...[
              title,
              const SizedBox(height: 4),
              count,
            ] else
              Row(
                children: [
                  Expanded(child: title),
                  const SizedBox(width: 12),
                  Flexible(child: count),
                ],
              ),
            const SizedBox(height: 14),
            ClipRRect(
              borderRadius: BorderRadius.circular(99),
              child: TweenAnimationBuilder<double>(
                tween: Tween<double>(begin: 0, end: progress),
                duration: MediaQuery.disableAnimationsOf(context)
                    ? Duration.zero
                    : const Duration(milliseconds: 900),
                curve: Curves.easeOutCubic,
                builder: (context, value, _) => SizedBox(
                  height: 10,
                  child: Stack(
                    children: [
                      Positioned.fill(
                        child: ColoredBox(
                          color: theme.colorScheme.primary.withValues(
                            alpha: .12,
                          ),
                        ),
                      ),
                      FractionallySizedBox(
                        widthFactor: value.clamp(0, 1),
                        child: DecoratedBox(
                          decoration: const BoxDecoration(
                            gradient: LinearGradient(
                              colors: [
                                ProjexiaTheme.purple,
                                ProjexiaTheme.cyan,
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      );
    },
  );
}

class GroupsPage extends StatefulWidget {
  const GroupsPage({super.key, required this.api});
  final ApiService api;

  @override
  State<GroupsPage> createState() => _GroupsPageState();
}

class _GroupsPageState extends State<GroupsPage> {
  late Future<List<dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.api.getGroups();
  }

  void _reload() {
    if (!mounted) return;
    final future = widget.api.getGroups();
    setState(() {
      _future = future;
    });
  }

  Future<void> _create() async {
    final values = await _editFields(
      context,
      title: 'Create group',
      fields: {
        'group_name': ('Group name', ''),
        'description': ('Description', ''),
      },
    );
    if (values == null || !mounted) return;
    await _run(context, () async {
      await widget.api.createGroup(
        name: values['group_name']!,
        description: values['description'],
      );
      if (mounted) _reload();
    });
  }

  @override
  Widget build(BuildContext context) => _AsyncPage<List<dynamic>>(
    title: 'Groups',
    refreshListenable: widget.api.dataRevision,
    future: _future,
    onRefresh: () async => _reload(),
    onRetry: _reload,
    actions: [
      IconButton(
        onPressed: _create,
        icon: const Icon(Icons.add),
        tooltip: 'Create group',
      ),
    ],
    builder: (context, groups) => groups.isEmpty
        ? const _EmptyState('No groups yet')
        : ListView(
            padding: const EdgeInsets.all(12),
            children: [
              for (final group in groups)
                _EntityTile(
                  icon: Icons.groups,
                  title: _text(_asMap(group)['group_name'], fallback: 'Group'),
                  subtitle:
                      '${_text(_asMap(group)['member_count'], fallback: '0')} members • ${_text(_asMap(group)['project_count'], fallback: '0')} projects',
                  onTap: () async {
                    final id = _id(_asMap(group)['id']);
                    if (id == null) return;
                    await showDialog<void>(
                      context: context,
                      builder: (_) => _GroupDialog(
                        api: widget.api,
                        groupId: id,
                        onChanged: () {
                          if (mounted) _reload();
                        },
                      ),
                    );
                  },
                ),
            ],
          ),
  );
}

class _GroupDialog extends StatefulWidget {
  const _GroupDialog({
    required this.api,
    required this.groupId,
    required this.onChanged,
  });
  final ApiService api;
  final int groupId;
  final VoidCallback onChanged;

  @override
  State<_GroupDialog> createState() => _GroupDialogState();
}

class _GroupDialogState extends State<_GroupDialog> {
  late Future<Map<String, dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.api.getGroup(widget.groupId);
  }

  void _reload() {
    if (!mounted) return;
    final future = widget.api.getGroup(widget.groupId);
    setState(() {
      _future = future;
    });
  }

  Future<void> _update(Map<String, dynamic> group) async {
    final values = await _editFields(
      context,
      title: 'Edit group',
      fields: {
        'group_name': ('Group name', _text(group['group_name'])),
        'description': ('Description', _text(group['description'])),
      },
    );
    if (values == null || !mounted) return;
    await _run(context, () async {
      await widget.api.updateGroup(
        widget.groupId,
        name: values['group_name']!,
        description: values['description'],
      );
      if (mounted) {
        _reload();
        widget.onChanged();
      }
    });
  }

  Future<void> _addMember() async {
    final values = await _editFields(
      context,
      title: 'Add group member',
      fields: {'identifier': ('Username or email', '')},
    );
    if (values == null || !mounted) return;
    await _run(context, () async {
      await widget.api.addGroupMember(widget.groupId, values['identifier']!);
      if (mounted) {
        _reload();
        widget.onChanged();
      }
    });
  }

  @override
  Widget build(BuildContext context) => Dialog(
    child: SizedBox(
      width: 520,
      child: FutureBuilder<Map<String, dynamic>>(
        future: _future,
        builder: (context, snapshot) {
          if (snapshot.connectionState == ConnectionState.waiting) {
            return const Padding(
              padding: EdgeInsets.all(32),
              child: Center(child: CircularProgressIndicator()),
            );
          }
          if (snapshot.hasError) {
            return Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(snapshot.error.toString()),
                  TextButton(onPressed: _reload, child: const Text('Retry')),
                ],
              ),
            );
          }
          final data = snapshot.data ?? {};
          final group = _asMap(data['group']);
          final members = _asList(data['members']);
          final isLeader = _text(group['member_role']) == 'leader';
          return Padding(
            padding: const EdgeInsets.all(20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        _text(group['group_name']),
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                    ),
                    if (isLeader)
                      IconButton(
                        onPressed: () => _update(group),
                        icon: const Icon(Icons.edit),
                        tooltip: 'Edit group',
                      ),
                    IconButton(
                      onPressed: _addMember,
                      icon: const Icon(Icons.person_add),
                      tooltip: 'Add member',
                    ),
                  ],
                ),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(_text(group['description'])),
                ),
                const Align(
                  alignment: Alignment.centerLeft,
                  child: Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Group deletion is not available in the REST API because it would cascade to projects.',
                    ),
                  ),
                ),
                const Divider(),
                Flexible(
                  child: ListView(
                    shrinkWrap: true,
                    children: [
                      for (final raw in members)
                        Builder(
                          builder: (context) {
                            final member = _asMap(raw);
                            final memberId = _id(member['id']);
                            final name = _text(
                              member['fullname'],
                              fallback: _text(member['username']),
                            );
                            return ListTile(
                              leading: CircleAvatar(
                                backgroundColor: Theme.of(context)
                                    .colorScheme
                                    .primary
                                    .withValues(alpha: .12),
                                foregroundColor: Theme.of(context)
                                    .colorScheme
                                    .primary,
                                child: Text(_memberInitials(name)),
                              ),
                              title: Text(name),
                              subtitle: Text(
                                '${_text(member['email'])} • ${_text(member['role'])}',
                              ),
                              trailing:
                                  isLeader && _text(member['role']) != 'leader'
                                  ? IconButton(
                                      icon: const Icon(
                                        Icons.person_remove_outlined,
                                      ),
                                      tooltip: 'Remove member',
                                      onPressed: memberId == null
                                          ? null
                                          : () => _removeMember(memberId),
                                    )
                                  : null,
                            );
                          },
                        ),
                    ],
                  ),
                ),
                Align(
                  alignment: Alignment.centerRight,
                  child: TextButton(
                    onPressed: () => Navigator.pop(context),
                    child: const Text('Close'),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    ),
  );

  Future<void> _removeMember(int memberId) async {
    final confirmed = await _confirm(context, 'Remove this group member?');
    if (!mounted || confirmed != true) return;
    await _run(context, () async {
      await widget.api.removeGroupMember(widget.groupId, memberId);
      if (mounted) {
        _reload();
        widget.onChanged();
      }
    });
  }
}

class ProjectsPage extends StatefulWidget {
  const ProjectsPage({super.key, required this.api});
  final ApiService api;

  @override
  State<ProjectsPage> createState() => _ProjectsPageState();
}

class _ProjectsPageState extends State<ProjectsPage> {
  late Future<List<dynamic>> _future;
  final _searchController = TextEditingController();
  String _statusFilter = 'All';

  @override
  void initState() {
    super.initState();
    _future = widget.api.getProjects();
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  void _reload() {
    if (!mounted) return;
    final future = widget.api.getProjects();
    setState(() {
      _future = future;
    });
  }

  Future<void> _create() async {
    final groups = await widget.api.getGroups();
    if (!mounted) return;
    if (groups.isEmpty) {
      _showMessage(context, 'Create or join a group before adding a project.');
      return;
    }
    final values = await _projectForm(context, groups: groups);
    if (values == null || !mounted) return;
    await _run(context, () async {
      await widget.api.createProject(
        groupId: values['group_id'] as int,
        name: values['project_name'] as String,
        description: values['description'] as String?,
        startDate: values['start_date'] as String?,
        dueDate: values['due_date'] as String?,
        status: values['status'] as String,
      );
      if (mounted) {
        _reload();
        _showMessage(context, 'Project created');
      }
    });
  }

  Future<void> _edit(Map<String, dynamic> project) async {
    final id = _id(project['id']);
    if (id == null) return;
    final values = await _projectForm(context, project: project);
    if (values == null || !mounted) return;
    await _run(context, () async {
      await widget.api.updateProject(id, values);
      if (mounted) {
        _reload();
        _showMessage(context, 'Project updated');
      }
    });
  }

  Future<void> _delete(Map<String, dynamic> project) async {
    final id = _id(project['id']);
    if (id == null) return;
    final confirmed = await _confirm(
      context,
      'Delete this project and its related records?',
    );
    if (!mounted || confirmed != true) {
      return;
    }
    await _run(context, () async {
      await widget.api.deleteProject(id);
      if (mounted) {
        _reload();
        _showMessage(context, 'Project deleted');
      }
    });
  }

  Future<void> _view(Map<String, dynamic> item) async {
    final id = _id(item['id']);
    if (id == null) return;
    await showDialog<void>(
      context: context,
      builder: (context) => FutureBuilder<Map<String, dynamic>>(
        future: widget.api.getProject(id),
        builder: (context, snapshot) => AlertDialog(
          title: Text(_text(item['project_name'], fallback: 'Project')),
          content: snapshot.connectionState == ConnectionState.waiting
              ? const SizedBox(
                  height: 80,
                  child: Center(child: CircularProgressIndicator()),
                )
              : snapshot.hasError
              ? Text(snapshot.error.toString())
              : _ProjectDetails(data: snapshot.data?['data']),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
            IconButton(
              onPressed: () => _edit(item),
              icon: const Icon(Icons.edit),
              tooltip: 'Edit project',
            ),
            IconButton(
              onPressed: () => _delete(item),
              icon: const Icon(Icons.delete_outline),
              tooltip: 'Delete project',
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => _AsyncPage<List<dynamic>>(
    title: 'Projects',
    refreshListenable: widget.api.dataRevision,
    future: _future,
    onRefresh: () async => _reload(),
    onRetry: _reload,
    actions: [
      IconButton(
        onPressed: _create,
        icon: const Icon(Icons.add),
        tooltip: 'Create project',
      ),
    ],
    builder: (context, projects) {
      final query = _searchController.text.trim().toLowerCase();
      final filteredProjects = projects.where((raw) {
        final project = _asMap(raw);
        final matchesQuery =
            query.isEmpty ||
            _text(project['project_name']).toLowerCase().contains(query) ||
            _text(project['description']).toLowerCase().contains(query);
        final status = _text(project['status']).toLowerCase();
        final matchesStatus = switch (_statusFilter) {
          'Active' => status == 'ongoing',
          'Planned' => status == 'pending',
          'Completed' => status == 'completed',
          _ => true,
        };
        return matchesQuery && matchesStatus;
      }).toList();
      return ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextField(
              controller: _searchController,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                hintText: 'Search projects',
                prefixIcon: Icon(Icons.search_rounded),
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                for (final status in const [
                  'All',
                  'Active',
                  'Planned',
                  'Completed',
                ])
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: ChoiceChip(
                      label: Text(status),
                      selected: _statusFilter == status,
                      onSelected: (_) => setState(() => _statusFilter = status),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          if (filteredProjects.isEmpty)
            _EmptyState(
              projects.isEmpty
                  ? 'No projects yet'
                  : 'No projects match these filters',
              icon: Icons.folder_open_outlined,
              scrollable: false,
            )
          else
            for (var i = 0; i < filteredProjects.length; i++)
              ProjexiaEntrance(
                delay: Duration(milliseconds: math.min(i * 35, 210)),
                child: Builder(
                  builder: (context) {
                    final project = _asMap(filteredProjects[i]);
                    return _EntityTile(
                      icon: Icons.folder_open_rounded,
                      leadingColor: const Color(0xFF6559D9),
                      title: _text(
                        project['project_name'],
                        fallback: 'Project',
                      ),
                      subtitle:
                          '${_text(project['status'])} • Due ${_text(project['due_date'], fallback: 'not set')}',
                      onTap: () => _view(project),
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) =>
                            value == 'edit' ? _edit(project) : _delete(project),
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'edit', child: Text('Edit')),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                    );
                  },
                ),
              ),
        ],
      );
    },
  );
}

class _ProjectDetails extends StatelessWidget {
  const _ProjectDetails({required this.data});
  final dynamic data;

  @override
  Widget build(BuildContext context) {
    final details = _asMap(data);
    final project = _asMap(details['project']);
    return SizedBox(
      width: 500,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_text(project['description'], fallback: 'No description')),
            Text('Status: ${_text(project['status'])}'),
            Text('Start: ${_text(project['start_date'], fallback: 'Not set')}'),
            Text('Due: ${_text(project['due_date'], fallback: 'Not set')}'),
            const Divider(),
            Text('Members: ${_asList(details['members']).length}'),
            Text('Tasks: ${_asList(details['tasks']).length}'),
            Text('Files: ${_asList(details['files']).length}'),
          ],
        ),
      ),
    );
  }
}

class TasksPage extends StatefulWidget {
  const TasksPage({super.key, required this.api});
  final ApiService api;

  @override
  State<TasksPage> createState() => _TasksPageState();
}

class _TasksPageState extends State<TasksPage> {
  late Future<List<dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.api.getTasks();
  }

  void _reload() {
    if (!mounted) return;
    final future = widget.api.getTasks();
    setState(() {
      _future = future;
    });
  }

  Future<void> _create() async {
    final projects = await widget.api.getProjects();
    if (!mounted) return;
    if (projects.isEmpty) {
      _showMessage(context, 'Create a project before adding a task.');
      return;
    }
    final values = await _taskForm(context, projects: projects);
    if (values == null || !mounted) return;
    await _run(context, () async {
      await widget.api.createTask(values);
      if (mounted) _reload();
    });
  }

  Future<void> _edit(Map<String, dynamic> task) async {
    final id = _id(task['id']);
    if (id == null) return;
    final values = await _taskForm(context, task: task);
    if (values == null || !mounted) return;
    await _run(context, () async {
      await widget.api.updateTask(id, values);
      if (mounted) _reload();
    });
  }

  Future<void> _delete(Map<String, dynamic> task) async {
    final id = _id(task['id']);
    if (id == null) return;
    final confirmed = await _confirm(context, 'Delete this task?');
    if (!mounted || confirmed != true) {
      return;
    }
    await _run(context, () async {
      await widget.api.deleteTask(id);
      if (mounted) _reload();
    });
  }

  Future<void> _complete(Map<String, dynamic> task) async {
    final id = _id(task['id']);
    if (id == null) return;
    await _run(context, () async {
      await widget.api.updateTask(id, {'status': 'completed'});
      if (mounted) _reload();
    });
  }

  @override
  Widget build(BuildContext context) => _AsyncPage<List<dynamic>>(
    title: 'Tasks',
    refreshListenable: widget.api.dataRevision,
    future: _future,
    onRefresh: () async => _reload(),
    onRetry: _reload,
    actions: [
      IconButton(
        onPressed: _create,
        icon: const Icon(Icons.add),
        tooltip: 'Create task',
      ),
    ],
    builder: (context, tasks) => tasks.isEmpty
        ? const _EmptyState('No tasks')
        : ListView(
            padding: const EdgeInsets.all(12),
            children: [
              for (final raw in tasks)
                Builder(
                  builder: (context) {
                    final task = _asMap(raw);
                    final completed = _text(task['status']) == 'completed';
                    return _EntityTile(
                      icon: completed ? Icons.check_circle : Icons.task_alt,
                      title: _text(task['task_title'], fallback: 'Task'),
                      subtitle:
                          '${_text(task['status'])} • ${_text(task['priority'])} • Due ${_text(task['due_date'], fallback: 'not set')}',
                      trailing: Column(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          _StatusPill(
                            label: _text(task['status'], fallback: 'todo'),
                            color: _statusColor(
                              _text(task['status'], fallback: 'todo'),
                            ),
                          ),
                          const SizedBox(height: 4),
                          _StatusPill(
                            label: _text(task['priority'], fallback: 'medium'),
                            color: _priorityColor(
                              _text(task['priority'], fallback: 'medium'),
                            ),
                          ),
                          PopupMenuButton<String>(
                            tooltip: 'Task actions',
                            onSelected: (value) {
                              if (value == 'edit') _edit(task);
                              if (value == 'delete') _delete(task);
                              if (value == 'complete') _complete(task);
                            },
                            itemBuilder: (_) => [
                              const PopupMenuItem(
                                value: 'edit',
                                child: Text('Edit'),
                              ),
                              if (!completed)
                                const PopupMenuItem(
                                  value: 'complete',
                                  child: Text('Mark completed'),
                                ),
                              const PopupMenuItem(
                                value: 'delete',
                                child: Text('Delete'),
                              ),
                            ],
                          ),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
  );
}

class CalendarPage extends StatefulWidget {
  const CalendarPage({super.key, required this.api});
  final ApiService api;

  @override
  State<CalendarPage> createState() => _CalendarPageState();
}

class _CalendarPageState extends State<CalendarPage> {
  late Future<List<dynamic>> _future;
  DateTime? _selectedDate;

  @override
  void initState() {
    super.initState();
    _future = widget.api.getCalendar();
  }

  void _reload() {
    if (!mounted) return;
    final future = widget.api.getCalendar();
    setState(() {
      _future = future;
    });
  }

  @override
  Widget build(BuildContext context) => _AsyncPage<List<dynamic>>(
    title: 'Calendar & deadlines',
    refreshListenable: widget.api.dataRevision,
    future: _future,
    onRefresh: () async => _reload(),
    onRetry: _reload,
    builder: (context, events) {
      final selectedDate = _selectedDate == null
          ? null
          : DateUtils.dateOnly(_selectedDate!);
      final filteredEvents = selectedDate == null
          ? events
          : events.where((raw) {
              final date = DateTime.tryParse(_text(_asMap(raw)['event_date']));
              return date != null && DateUtils.isSameDay(date, selectedDate);
            }).toList();
      return ListView(
        padding: const EdgeInsets.all(12),
        children: [
          Card(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 12, 12, 8),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: _SectionHeading(
                          title: 'Calendar',
                          subtitle: 'Choose a date to focus the timeline.',
                        ),
                      ),
                      if (_selectedDate != null)
                        TextButton(
                          onPressed: () => setState(() => _selectedDate = null),
                          child: const Text('Show all'),
                        ),
                    ],
                  ),
                  CalendarDatePicker(
                    initialDate:
                        selectedDate ?? DateUtils.dateOnly(DateTime.now()),
                    firstDate: DateTime(2000),
                    lastDate: DateTime(2100, 12, 31),
                    currentDate: DateUtils.dateOnly(DateTime.now()),
                    onDateChanged: (value) => setState(
                      () => _selectedDate = DateUtils.dateOnly(value),
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 16),
          AnimatedSwitcher(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 220),
            transitionBuilder: (child, animation) => FadeTransition(
              opacity: animation,
              child: SlideTransition(
                position: Tween<Offset>(
                  begin: const Offset(0, .04),
                  end: Offset.zero,
                ).animate(animation),
                child: child,
              ),
            ),
            child: _SectionHeading(
              key: ValueKey(selectedDate?.toIso8601String() ?? 'all-dates'),
              title: selectedDate == null
                  ? 'All upcoming dates'
                  : 'Deadlines on ${ProjexiaDateField.formatDate(selectedDate)}',
              subtitle: selectedDate == null
                  ? 'Dates across your projects and tasks.'
                  : 'Events scheduled for this day.',
            ),
          ),
          const SizedBox(height: 10),
          AnimatedSize(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : const Duration(milliseconds: 240),
            curve: Curves.easeOutCubic,
            child: AnimatedSwitcher(
              duration: MediaQuery.disableAnimationsOf(context)
                  ? Duration.zero
                  : const Duration(milliseconds: 220),
              transitionBuilder: (child, animation) => FadeTransition(
                opacity: animation,
                child: SlideTransition(
                  position: Tween<Offset>(
                    begin: const Offset(0, .025),
                    end: Offset.zero,
                  ).animate(animation),
                  child: child,
                ),
              ),
              child: KeyedSubtree(
                key: ValueKey(selectedDate?.toIso8601String() ?? 'all-events'),
                child: filteredEvents.isEmpty
                    ? _EmptyState(
                        selectedDate == null
                            ? 'No calendar events'
                            : 'No deadlines on this date',
                        icon: Icons.event_available_outlined,
                        scrollable: false,
                      )
                    : Column(
                        children: [
                          for (final raw in filteredEvents)
                            _EntityTile(
                              icon: Icons.event_outlined,
                              leadingColor: ProjexiaTheme.cyan,
                              title: _text(
                                _asMap(raw)['title'],
                                fallback: 'Event',
                              ),
                              subtitle:
                                  '${_text(_asMap(raw)['event_type'])} • ${_text(_asMap(raw)['event_date'])}',
                            ),
                        ],
                      ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class FilesPage extends StatefulWidget {
  const FilesPage({super.key, required this.api});
  final ApiService api;

  @override
  State<FilesPage> createState() => _FilesPageState();
}

class _FilesPageState extends State<FilesPage> {
  late Future<List<dynamic>> _future;
  bool _uploading = false;
  @override
  void initState() {
    super.initState();
    _future = widget.api.getFiles();
  }

  void _reload() {
    if (!mounted) return;
    final future = widget.api.getFiles();
    setState(() {
      _future = future;
    });
  }

  Future<void> _upload() async {
    final projects = await widget.api.getProjects();
    if (!mounted) return;
    if (projects.isEmpty) {
      _showMessage(context, 'Create a project before uploading files.');
      return;
    }
    final projectId = await _chooseProject(
      context,
      projects,
      title: 'Upload to project',
    );
    if (projectId == null || !mounted) return;
    final result = await FilePicker.platform.pickFiles(withData: true);
    if (!mounted || result == null || result.files.isEmpty) return;
    final file = result.files.single;
    if (file.bytes == null) {
      _showMessage(
        context,
        'The selected file could not be read by the browser.',
      );
      return;
    }
    setState(() => _uploading = true);
    try {
      await _run(context, () async {
        await widget.api.uploadFile(
          projectId: projectId,
          fileName: file.name,
          bytes: file.bytes!,
        );
        if (mounted) {
          _reload();
          _showMessage(context, 'File uploaded');
        }
      });
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  Future<void> _download(Map<String, dynamic> file) async {
    final id = _id(file['id']);
    if (id == null) return;
    await _run(context, () async {
      final bytes = await widget.api.downloadFile(id);
      await _saveFile(file, bytes);
    });
  }

  Future<void> _viewFile(Map<String, dynamic> file) async {
    final id = _id(file['id']);
    if (id == null) return;
    await _run(context, () async {
      final bytes = await widget.api.downloadFile(id);
      if (!mounted) return;
      final fileName = _text(file['file_name'], fallback: 'File');
      final extension = fileName.contains('.')
          ? fileName.split('.').last.toLowerCase()
          : '';
      Widget preview = const Text(
        'Preview is not available for this format. You can download the file.',
      );
      if (const {'png', 'jpg', 'jpeg', 'webp'}.contains(extension)) {
        preview = InteractiveViewer(child: Image.memory(bytes));
      } else if (const {'txt', 'csv'}.contains(extension)) {
        preview = SingleChildScrollView(
          child: SelectableText(utf8.decode(bytes, allowMalformed: true)),
        );
      }
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(fileName),
          content: SizedBox(
            width: 640,
            height: 420,
            child: Center(child: preview),
          ),
          actions: [
            TextButton(
              onPressed: () async {
                await _saveFile(file, bytes);
              },
              child: const Text('Download'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
    });
  }

  Future<void> _saveFile(Map<String, dynamic> file, List<int> bytes) async {
    final fileName = _text(file['file_name'], fallback: 'projexia-file');
    final dot = fileName.lastIndexOf('.');
    final extension = dot > 0 ? fileName.substring(dot + 1) : '';
    final name = dot > 0 ? fileName.substring(0, dot) : fileName;
    await FileSaver.instance.saveFile(
      name: name,
      bytes: Uint8List.fromList(bytes),
      fileExtension: extension,
      mimeType: MimeType.other,
    );
  }

  Future<void> _delete(Map<String, dynamic> file) async {
    final id = _id(file['id']);
    if (id == null) return;
    final confirmed = await _confirm(context, 'Delete this uploaded file?');
    if (!mounted || confirmed != true) {
      return;
    }
    await _run(context, () async {
      await widget.api.deleteFile(id);
      if (mounted) _reload();
    });
  }

  @override
  Widget build(BuildContext context) => _AsyncPage<List<dynamic>>(
    title: 'Project files',
    refreshListenable: widget.api.dataRevision,
    future: _future,
    onRefresh: () async => _reload(),
    onRetry: _reload,
    actions: [
      if (_uploading)
        FilledButton.tonalIcon(
          onPressed: null,
          icon: SizedBox(
            height: 16,
            width: 16,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          label: Text('Uploading'),
        )
      else
        FilledButton.tonalIcon(
          onPressed: _upload,
          icon: const Icon(Icons.upload_file),
          label: const Text('Upload file'),
        ),
    ],
    builder: (context, files) => files.isEmpty
        ? const _EmptyState('No files uploaded')
        : ListView(
            padding: const EdgeInsets.all(12),
            children: [
              for (final raw in files)
                Builder(
                  builder: (context) {
                    final file = _asMap(raw);
                    final fileName = _text(file['file_name'], fallback: 'File');
                    return _EntityTile(
                      icon: _fileIcon(fileName),
                      leadingColor: const Color(0xFF3188C8),
                      title: fileName,
                      subtitle:
                          '${_text(file['project_name'])} • ${_text(file['uploaded_at'])}\n'
                          '${file['offline_available'] == true ? 'Saved on this device' : 'Online only — not downloaded'}',
                      onTap: () => _viewFile(file),
                      trailing: PopupMenuButton<String>(
                        onSelected: (value) {
                          if (value == 'view') _viewFile(file);
                          if (value == 'download') _download(file);
                          if (value == 'delete') _delete(file);
                        },
                        itemBuilder: (_) => const [
                          PopupMenuItem(value: 'view', child: Text('View')),
                          PopupMenuItem(
                            value: 'download',
                            child: Text('Download'),
                          ),
                          PopupMenuItem(value: 'delete', child: Text('Delete')),
                        ],
                      ),
                    );
                  },
                ),
            ],
          ),
  );
}

class DiscussionsPage extends StatefulWidget {
  const DiscussionsPage({super.key, required this.api});
  final ApiService api;

  @override
  State<DiscussionsPage> createState() => _DiscussionsPageState();
}

class _DiscussionsPageState extends State<DiscussionsPage> {
  late Future<List<dynamic>> _future;
  @override
  void initState() {
    super.initState();
    _future = widget.api.getDiscussions();
  }

  void _reload() {
    if (!mounted) return;
    final future = widget.api.getDiscussions();
    setState(() {
      _future = future;
    });
  }

  Future<void> _create() async {
    final projects = await widget.api.getProjects();
    if (!mounted) return;
    if (projects.isEmpty) {
      _showMessage(context, 'Create a project before starting a discussion.');
      return;
    }
    final projectId = await _chooseProject(
      context,
      projects,
      title: 'Choose a project',
    );
    if (projectId == null || !mounted) return;
    final values = await _editFields(
      context,
      title: 'Post a message',
      fields: {'message': ('Message', '')},
    );
    if (values == null || !mounted) return;
    await _run(context, () async {
      await widget.api.postDiscussion(
        projectId: projectId,
        message: values['message']!,
      );
      if (mounted) _reload();
    });
  }

  @override
  Widget build(BuildContext context) => _AsyncPage<List<dynamic>>(
    title: 'Discussions',
    refreshListenable: widget.api.dataRevision,
    future: _future,
    onRefresh: () async => _reload(),
    onRetry: _reload,
    actions: [
      IconButton(
        onPressed: _create,
        icon: const Icon(Icons.add_comment_outlined),
        tooltip: 'Post message',
      ),
    ],
    builder: (context, messages) => messages.isEmpty
        ? const _EmptyState('No discussion messages')
        : ListView(
            padding: const EdgeInsets.all(12),
            children: [
              for (final raw in messages)
                _EntityTile(
                  icon: Icons.forum_outlined,
                  title: _text(
                    _asMap(raw)['fullname'],
                    fallback: 'Project member',
                  ),
                  subtitle:
                      '${_text(_asMap(raw)['message'])}\n${_text(_asMap(raw)['project_name'])} • ${_text(_asMap(raw)['created_at'])}',
                ),
              const Padding(
                padding: EdgeInsets.all(12),
                child: Text(
                  'The REST API supports posting and viewing messages; editing and deleting are not exposed.',
                ),
              ),
            ],
          ),
  );
}

class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key, required this.api});
  final ApiService api;

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  late Future<List<dynamic>> _future;
  @override
  void initState() {
    super.initState();
    _future = widget.api.getNotifications();
  }

  void _reload() {
    if (!mounted) return;
    final future = widget.api.getNotifications();
    setState(() {
      _future = future;
    });
  }

  Future<void> _markRead(Map<String, dynamic> notification) async {
    final id = _id(notification['id']);
    if (id == null || _isRead(notification['is_read'])) return;
    await _run(context, () async {
      await widget.api.markNotificationRead(id);
      if (mounted) _reload();
    });
  }

  Future<void> _markAll() async {
    await _run(context, () async {
      await widget.api.markAllNotificationsRead();
      if (mounted) _reload();
    });
  }

  @override
  Widget build(BuildContext context) => _AsyncPage<List<dynamic>>(
    title: 'Notifications',
    refreshListenable: widget.api.dataRevision,
    future: _future,
    onRefresh: () async => _reload(),
    onRetry: _reload,
    actions: [
      TextButton(onPressed: _markAll, child: const Text('Mark all read')),
    ],
    builder: (context, notifications) {
      final unread = notifications
          .where((item) => !_isRead(_asMap(item)['is_read']))
          .length;
      return notifications.isEmpty
          ? const _EmptyState('No notifications')
          : ListView(
              padding: const EdgeInsets.all(12),
              children: [
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: GlassCard(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 16,
                      vertical: 15,
                    ),
                    borderRadius: 19,
                    child: Row(
                      children: [
                        Icon(
                          unread == 0
                              ? Icons.notifications_none_rounded
                              : Icons.notifications_active_rounded,
                          color: Theme.of(context).colorScheme.primary,
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            unread == 0
                                ? 'You’re all caught up'
                                : 'Unread updates',
                            style: Theme.of(context).textTheme.titleSmall
                                ?.copyWith(fontWeight: FontWeight.w700),
                          ),
                        ),
                        AnimatedSwitcher(
                          duration: const Duration(milliseconds: 220),
                          transitionBuilder: (child, animation) =>
                              ScaleTransition(scale: animation, child: child),
                          child: _StatusPill(
                            key: ValueKey(unread),
                            label: '$unread unread',
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                for (final raw in notifications)
                  Builder(
                    builder: (context) {
                      final item = _asMap(raw);
                      return _EntityTile(
                        icon: _isRead(item['is_read'])
                            ? Icons.notifications_none
                            : Icons.notifications_active,
                        title: _text(item['title'], fallback: 'Notification'),
                        subtitle:
                            '${_text(item['message'])}\n${_text(item['created_at'])}',
                        onTap: () => _markRead(item),
                      );
                    },
                  ),
              ],
            );
    },
  );
}

class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key, required this.api});
  final ApiService api;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  late Future<Map<String, dynamic>> _future;
  @override
  void initState() {
    super.initState();
    _future = widget.api.getReports();
  }

  void _reload() {
    if (!mounted) return;
    final future = widget.api.getReports();
    setState(() {
      _future = future;
    });
  }

  @override
  Widget build(BuildContext context) => _AsyncPage<Map<String, dynamic>>(
    title: 'Reports',
    refreshListenable: widget.api.dataRevision,
    future: _future,
    onRefresh: () async => _reload(),
    onRetry: _reload,
    builder: (context, response) {
      final data = _asMap(response['data']);
      final summary = _asMap(data['summary']);
      final projects = _asList(data['projects']);
      final totalTasks = _number(summary['tasks']);
      final completedTasks = _number(summary['completed_tasks']);
      final progress = totalTasks == 0
          ? 0.0
          : (completedTasks / totalTasks).clamp(0.0, 1.0);
      return ListView(
        padding: const EdgeInsets.all(12),
        children: [
          const _SectionHeading(
            title: 'Workspace report',
            subtitle: 'A snapshot of delivery and project health.',
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _ReportChip('Projects', summary['projects']),
              _ReportChip('Completed projects', summary['completed_projects']),
              _ReportChip('Tasks', summary['tasks']),
              _ReportChip('Completed tasks', summary['completed_tasks']),
              _ReportChip(
                'Completion',
                '${summary['completion_percent'] ?? 0}%',
              ),
            ],
          ),
          const SizedBox(height: 14),
          _ProgressPanel(
            completed: completedTasks,
            total: totalTasks,
            progress: progress,
          ),
          const SizedBox(height: 16),
          for (final raw in projects)
            Builder(
              builder: (context) {
                final item = _asMap(raw);
                return _EntityTile(
                  icon: Icons.assessment_outlined,
                  leadingColor: const Color(0xFF2C9B78),
                  title: _text(item['project_name'], fallback: 'Project'),
                  subtitle:
                      '${_text(item['status'])} • ${_text(item['completed_count'], fallback: '0')}/${_text(item['task_count'], fallback: '0')} tasks completed',
                  trailing: _StatusPill(
                    label: _text(item['status'], fallback: 'unknown'),
                    color: _statusColor(_text(item['status'])),
                  ),
                );
              },
            ),
          if (projects.isEmpty)
            const _EmptyState('No report data', scrollable: false),
        ],
      );
    },
  );
}

class ProfilePage extends StatefulWidget {
  const ProfilePage({super.key, required this.api});

  final ApiService api;

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  late Future<Map<String, dynamic>> _future;

  @override
  void initState() {
    super.initState();
    _future = widget.api.getCurrentProfile();
  }

  void _reload() {
    if (!mounted) return;
    setState(() => _future = widget.api.getCurrentProfile());
  }

  @override
  Widget build(BuildContext context) => _AsyncPage<Map<String, dynamic>>(
    title: 'Profile',
    refreshListenable: widget.api.dataRevision,
    future: _future,
    onRefresh: () async => _reload(),
    onRetry: _reload,
    builder: (context, profile) {
      if (profile.isEmpty) {
        return const _EmptyState(
          'Profile details are not available for this account',
          icon: Icons.account_circle_outlined,
          scrollable: false,
        );
      }
      final name = _text(
        profile['fullname'] ?? profile['full_name'],
        fallback: _text(profile['username'], fallback: 'Projexia member'),
      );
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          GlassCard(
            padding: const EdgeInsets.all(24),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      width: 68,
                      height: 68,
                      decoration: BoxDecoration(
                        gradient: const LinearGradient(
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                          colors: [ProjexiaTheme.purple, ProjexiaTheme.cyan],
                        ),
                        borderRadius: BorderRadius.circular(22),
                      ),
                      child: Center(
                        child: Text(
                          _memberInitials(name),
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(fontWeight: FontWeight.w800),
                          ),
                          const SizedBox(height: 4),
                          Text(
                            'Projexia account',
                            style: Theme.of(context).textTheme.bodyMedium
                                ?.copyWith(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 22),
                _profileDetail(
                  context,
                  icon: Icons.alternate_email_rounded,
                  label: 'Username',
                  value: _text(profile['username'], fallback: 'Not provided'),
                ),
                const SizedBox(height: 16),
                _profileDetail(
                  context,
                  icon: Icons.mail_outline_rounded,
                  label: 'Email',
                  value: _text(profile['email'], fallback: 'Not provided'),
                ),
                if (profile['id'] != null) ...[
                  const SizedBox(height: 16),
                  _profileDetail(
                    context,
                    icon: Icons.badge_outlined,
                    label: 'Account ID',
                    value: '${profile['id']}',
                  ),
                ],
                const SizedBox(height: 20),
                Text(
                  'Profile details are provided by your Projexia account. '
                  'Editing profile information is not available in the current API.',
                  style: Theme.of(context).textTheme.bodySmall?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                    height: 1.5,
                  ),
                ),
              ],
            ),
          ),
        ],
      );
    },
  );
}

Widget _profileDetail(
  BuildContext context, {
  required IconData icon,
  required String label,
  required String value,
}) => Row(
  children: [
    Container(
      width: 38,
      height: 38,
      decoration: BoxDecoration(
        color: Theme.of(context).colorScheme.primary.withValues(alpha: .12),
        borderRadius: BorderRadius.circular(13),
      ),
      child: Icon(icon, size: 19, color: Theme.of(context).colorScheme.primary),
    ),
    const SizedBox(width: 12),
    Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 3),
          Text(
            value,
            maxLines: 2,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.bodyMedium
                ?.copyWith(fontWeight: FontWeight.w600),
          ),
        ],
      ),
    ),
  ],
);

class _ReportChip extends StatelessWidget {
  const _ReportChip(this.label, this.value);
  final String label;
  final dynamic value;

  @override
  Widget build(BuildContext context) =>
      Chip(label: Text('$label: ${value ?? 0}'));
}

class _StatusPill extends StatelessWidget {
  const _StatusPill({super.key, required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
    decoration: BoxDecoration(
      color: color.withValues(alpha: .1),
      borderRadius: BorderRadius.circular(99),
      border: Border.all(color: color.withValues(alpha: .22)),
    ),
    child: Text(
      label,
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(color: color, fontSize: 10, fontWeight: FontWeight.w800),
    ),
  );
}

class _AsyncPage<T> extends StatefulWidget {
  const _AsyncPage({
    required this.title,
    required this.refreshListenable,
    required this.future,
    required this.onRefresh,
    required this.onRetry,
    required this.builder,
    this.actions = const [],
  });

  final String title;
  final Listenable refreshListenable;
  final Future<T> future;
  final Future<void> Function() onRefresh;
  final VoidCallback onRetry;
  final Widget Function(BuildContext, T) builder;
  final List<Widget> actions;

  @override
  State<_AsyncPage<T>> createState() => _AsyncPageState<T>();
}

class _AsyncPageState<T> extends State<_AsyncPage<T>> {
  @override
  void initState() {
    super.initState();
    widget.refreshListenable.addListener(_refresh);
  }

  @override
  void didUpdateWidget(covariant _AsyncPage<T> oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshListenable != widget.refreshListenable) {
      oldWidget.refreshListenable.removeListener(_refresh);
      widget.refreshListenable.addListener(_refresh);
    }
  }

  void _refresh() {
    if (mounted) widget.onRetry();
  }

  @override
  void dispose() {
    widget.refreshListenable.removeListener(_refresh);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      if (widget.actions.isNotEmpty)
        Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 1120),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
              child: Align(
                alignment: AlignmentDirectional.centerEnd,
                child: Wrap(
                  spacing: 10,
                  runSpacing: 8,
                  alignment: WrapAlignment.end,
                  children: widget.actions,
                ),
              ),
            ),
          ),
        ),
      Expanded(
        child: Center(
          child: LayoutBuilder(
            builder: (context, constraints) => SizedBox(
              width: constraints.maxWidth > 1120 ? 1120 : constraints.maxWidth,
              height: constraints.maxHeight,
              child: RefreshIndicator(
                onRefresh: widget.onRefresh,
                child: FutureBuilder<T>(
                  future: widget.future,
                  builder: (context, snapshot) {
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return _LoadingState(title: widget.title);
                    }
                    if (snapshot.hasError) {
                      return _ErrorState(
                        title: widget.title,
                        message: snapshot.error.toString(),
                        onRetry: widget.onRetry,
                      );
                    }
                    return AnimatedSwitcher(
                      duration: MediaQuery.disableAnimationsOf(context)
                          ? Duration.zero
                          : const Duration(milliseconds: 220),
                      child: KeyedSubtree(
                        key: ObjectKey(snapshot.data),
                        child: widget.builder(context, snapshot.data as T),
                      ),
                    );
                  },
                ),
              ),
            ),
          ),
        ),
      ),
    ],
  );
}

class _EntityTile extends StatelessWidget {
  const _EntityTile({
    required this.icon,
    required this.title,
    required this.subtitle,
    this.onTap,
    this.trailing,
    this.leadingColor,
  });
  final IconData icon;
  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final Widget? trailing;
  final Color? leadingColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final accent = leadingColor ?? theme.colorScheme.primary;
    return ProjexiaHoverCard(
      onTap: onTap,
      padding: const EdgeInsets.symmetric(horizontal: 15, vertical: 13),
      child: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  accent.withValues(alpha: .2),
                  accent.withValues(alpha: .07),
                ],
              ),
              borderRadius: BorderRadius.circular(14),
              border: Border.all(color: accent.withValues(alpha: .16)),
            ),
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 180),
              child: Icon(
                icon,
                key: ValueKey(icon.codePoint),
                size: 21,
                color: accent,
              ),
            ),
          ),
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (subtitle.isNotEmpty) ...[
                  const SizedBox(height: 4),
                  Text(
                    subtitle,
                    maxLines: subtitle.contains('\n') ? 3 : 2,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                      height: 1.4,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (trailing != null) ...[const SizedBox(width: 8), trailing!],
          if (onTap != null && trailing == null) ...[
            const SizedBox(width: 8),
            Icon(
              Icons.chevron_right_rounded,
              color: theme.colorScheme.onSurfaceVariant,
            ),
          ],
        ],
      ),
    );
  }
}

class _EmptyState extends StatelessWidget {
  const _EmptyState(
    this.message, {
    this.icon = Icons.inbox_outlined,
    this.scrollable = true,
  });
  final String message;
  final IconData icon;
  final bool scrollable;

  @override
  Widget build(BuildContext context) {
    final content = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (scrollable)
          SizedBox(height: MediaQuery.sizeOf(context).height * .12),
        Center(
          child: Container(
            width: 84,
            height: 84,
            decoration: BoxDecoration(
              gradient: LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Theme.of(context).colorScheme.primary.withValues(alpha: .2),
                  Theme.of(context).colorScheme.secondary
                      .withValues(alpha: .08),
                ],
              ),
              borderRadius: BorderRadius.circular(26),
              border: Border.all(
                color: Theme.of(context).colorScheme.primary
                    .withValues(alpha: .2),
              ),
            ),
            child: Icon(
              icon,
              size: 36,
              color: Theme.of(context).colorScheme.primary,
            ),
          ),
        ),
        const SizedBox(height: 14),
        Center(
          child: Text(
            message,
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.titleMedium
                ?.copyWith(fontWeight: FontWeight.w700),
          ),
        ),
        const SizedBox(height: 6),
        Center(
          child: Text(
            'Your workspace will show updates here as work comes in.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
      ],
    );
    if (!scrollable) {
      return GlassCard(
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 20),
          child: content,
        ),
      );
    }
    return ListView(
      physics: const AlwaysScrollableScrollPhysics(),
      children: [content],
    );
  }
}

class _LoadingState extends StatelessWidget {
  const _LoadingState({required this.title});

  final String title;

  @override
  Widget build(BuildContext context) =>
      Semantics(label: 'Loading $title', child: ProjexiaSkeletonLoader());
}

class _SectionHeading extends StatelessWidget {
  const _SectionHeading({
    super.key,
    required this.title,
    required this.subtitle,
  });

  final String title;
  final String subtitle;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        title,
        style: Theme.of(context).textTheme.titleMedium
            ?.copyWith(fontWeight: FontWeight.w800),
      ),
      const SizedBox(height: 3),
      Text(
        subtitle,
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: Theme.of(context).colorScheme.onSurfaceVariant),
      ),
    ],
  );
}

class _ErrorState extends StatelessWidget {
  const _ErrorState({
    required this.title,
    required this.message,
    required this.onRetry,
  });
  final String title;
  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => ListView(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(20, 48, 20, 30),
    children: [
      Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 480),
          child: GlassCard(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 66,
                  height: 66,
                  decoration: BoxDecoration(
                    color: Theme.of(context).colorScheme.error
                        .withValues(alpha: .12),
                    borderRadius: BorderRadius.circular(22),
                  ),
                  child: Icon(
                    Icons.cloud_off_rounded,
                    size: 30,
                    color: Theme.of(context).colorScheme.error,
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'Could not load $title',
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 8),
                Text(
                  message,
                  textAlign: TextAlign.center,
                  style: Theme.of(context).textTheme.bodyMedium?.copyWith(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 18),
                FilledButton.icon(
                  onPressed: onRetry,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Try again'),
                ),
              ],
            ),
          ),
        ),
      ),
    ],
  );
}

int _number(dynamic value) {
  if (value is int) return value;
  return num.tryParse('$value')?.round() ?? 0;
}

Color _priorityColor(String priority) => switch (priority.toLowerCase()) {
  'high' => ProjexiaTheme.error,
  'low' => ProjexiaTheme.cyan,
  _ => ProjexiaTheme.warning,
};

Color _statusColor(String status) => switch (status.toLowerCase()) {
  'completed' => ProjexiaTheme.success,
  'ongoing' || 'in_progress' => ProjexiaTheme.cyan,
  'pending' || 'todo' => ProjexiaTheme.warning,
  _ => ProjexiaTheme.secondaryText,
};

IconData _fileIcon(String filename) {
  final extension = filename.contains('.')
      ? filename.split('.').last.toLowerCase()
      : '';
  return switch (extension) {
    'png' || 'jpg' || 'jpeg' || 'webp' => Icons.image_outlined,
    'pdf' => Icons.picture_as_pdf_outlined,
    'doc' || 'docx' => Icons.description_outlined,
    'xls' || 'xlsx' || 'csv' => Icons.table_chart_outlined,
    'ppt' || 'pptx' => Icons.slideshow_outlined,
    'zip' => Icons.archive_outlined,
    _ => Icons.insert_drive_file_outlined,
  };
}

String _memberInitials(String name) {
  final parts = name
      .trim()
      .split(RegExp(r'\s+'))
      .where((part) => part.isNotEmpty);
  return parts.take(2).map((part) => part[0].toUpperCase()).join();
}

Future<Map<String, String>?> _editFields(
  BuildContext context, {
  required String title,
  required Map<String, (String, String)> fields,
}) => showDialog<Map<String, String>>(
  context: context,
  builder: (_) => _FieldsDialog(title: title, fields: fields),
);

class _FieldsDialog extends StatefulWidget {
  const _FieldsDialog({required this.title, required this.fields});

  final String title;
  final Map<String, (String, String)> fields;

  @override
  State<_FieldsDialog> createState() => _FieldsDialogState();
}

class _FieldsDialogState extends State<_FieldsDialog> {
  late final Map<String, TextEditingController> _controllers;

  @override
  void initState() {
    super.initState();
    _controllers = {
      for (final entry in widget.fields.entries)
        entry.key: TextEditingController(text: entry.value.$2),
    };
  }

  @override
  void dispose() {
    for (final controller in _controllers.values) {
      controller.dispose();
    }
    super.dispose();
  }

  void _save() {
    final values = {
      for (final entry in _controllers.entries)
        entry.key: entry.value.text.trim(),
    };
    if (values.entries.any(
      (entry) =>
          const {'group_name', 'identifier', 'message'}.contains(entry.key) &&
          entry.value.isEmpty,
    )) {
      return;
    }
    Navigator.pop(context, values);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.title),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (final entry in widget.fields.entries)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: TextField(
                controller: _controllers[entry.key],
                maxLines: entry.key == 'description' || entry.key == 'message'
                    ? 3
                    : 1,
                decoration: InputDecoration(
                  labelText: entry.value.$1,
                  border: const OutlineInputBorder(),
                ),
              ),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(onPressed: _save, child: const Text('Save')),
    ],
  );
}

Future<Map<String, dynamic>?> _projectForm(
  BuildContext context, {
  List<dynamic> groups = const [],
  Map<String, dynamic>? project,
}) => showDialog<Map<String, dynamic>>(
  context: context,
  builder: (_) => _ProjectFormDialog(groups: groups, project: project),
);

class _ProjectFormDialog extends StatefulWidget {
  const _ProjectFormDialog({required this.groups, this.project});

  final List<dynamic> groups;
  final Map<String, dynamic>? project;

  @override
  State<_ProjectFormDialog> createState() => _ProjectFormDialogState();
}

class _ProjectFormDialogState extends State<_ProjectFormDialog> {
  late final TextEditingController _name;
  late final TextEditingController _description;
  late final TextEditingController _start;
  late final TextEditingController _due;
  late String _status;
  int? _groupId;

  @override
  void initState() {
    super.initState();
    final project = widget.project;
    _name = TextEditingController(text: _text(project?['project_name']));
    _description = TextEditingController(text: _text(project?['description']));
    _start = TextEditingController(text: _text(project?['start_date']));
    _due = TextEditingController(text: _text(project?['due_date']));
    _status = _text(project?['status'], fallback: 'pending');
    _groupId =
        _id(project?['group_id']) ??
        (widget.groups.isEmpty ? null : _id(_asMap(widget.groups.first)['id']));
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _start.dispose();
    _due.dispose();
    super.dispose();
  }

  void _save() {
    if (_name.text.trim().isEmpty ||
        (widget.project == null && _groupId == null)) {
      return;
    }
    Navigator.pop(context, {
      if (widget.project == null) 'group_id': _groupId,
      'project_name': _name.text.trim(),
      'description': _description.text.trim(),
      'start_date': _start.text.trim(),
      'due_date': _due.text.trim(),
      'status': _status,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.project == null ? 'Create project' : 'Edit project'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.project == null)
            DropdownButtonFormField<int>(
              initialValue: _groupId,
              decoration: const InputDecoration(labelText: 'Group'),
              items: [
                for (final raw in widget.groups)
                  DropdownMenuItem(
                    value: _id(_asMap(raw)['id']),
                    child: Text(_text(_asMap(raw)['group_name'])),
                  ),
              ],
              onChanged: (value) => setState(() => _groupId = value),
            ),
          _formText(_name, 'Project name', onChanged: (_) => setState(() {})),
          _formText(_description, 'Description', maxLines: 3),
          ProjexiaDateField(controller: _start, label: 'Start date'),
          ProjexiaDateField(controller: _due, label: 'Due date'),
          DropdownButtonFormField<String>(
            initialValue: _status,
            decoration: const InputDecoration(labelText: 'Status'),
            items: const [
              DropdownMenuItem(value: 'pending', child: Text('Pending')),
              DropdownMenuItem(value: 'ongoing', child: Text('Ongoing')),
              DropdownMenuItem(value: 'completed', child: Text('Completed')),
            ],
            onChanged: (value) => setState(() => _status = value ?? 'pending'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed:
            _name.text.trim().isEmpty ||
                (widget.project == null && _groupId == null)
            ? null
            : _save,
        child: const Text('Save'),
      ),
    ],
  );
}

Future<Map<String, dynamic>?> _taskForm(
  BuildContext context, {
  List<dynamic> projects = const [],
  Map<String, dynamic>? task,
}) => showDialog<Map<String, dynamic>>(
  context: context,
  builder: (_) => _TaskFormDialog(projects: projects, task: task),
);

class _TaskFormDialog extends StatefulWidget {
  const _TaskFormDialog({required this.projects, this.task});

  final List<dynamic> projects;
  final Map<String, dynamic>? task;

  @override
  State<_TaskFormDialog> createState() => _TaskFormDialogState();
}

class _TaskFormDialogState extends State<_TaskFormDialog> {
  late final TextEditingController _title;
  late final TextEditingController _description;
  late final TextEditingController _due;
  late String _status;
  late String _priority;
  int? _projectId;

  @override
  void initState() {
    super.initState();
    final task = widget.task;
    _title = TextEditingController(text: _text(task?['task_title']));
    _description = TextEditingController(text: _text(task?['description']));
    _due = TextEditingController(text: _text(task?['due_date']));
    _status = _text(task?['status'], fallback: 'todo');
    _priority = _text(task?['priority'], fallback: 'medium');
    _projectId =
        _id(task?['project_id']) ??
        (widget.projects.isEmpty
            ? null
            : _id(_asMap(widget.projects.first)['id']));
  }

  @override
  void dispose() {
    _title.dispose();
    _description.dispose();
    _due.dispose();
    super.dispose();
  }

  void _save() {
    if (_title.text.trim().isEmpty ||
        (widget.task == null && _projectId == null)) {
      return;
    }
    Navigator.pop(context, {
      if (widget.task == null) 'project_id': _projectId,
      'task_title': _title.text.trim(),
      'description': _description.text.trim(),
      'due_date': _due.text.trim(),
      'priority': _priority,
      'status': _status,
    });
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.task == null ? 'Create task' : 'Edit task'),
    content: SingleChildScrollView(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.task == null)
            DropdownButtonFormField<int>(
              initialValue: _projectId,
              decoration: const InputDecoration(labelText: 'Project'),
              items: [
                for (final raw in widget.projects)
                  DropdownMenuItem(
                    value: _id(_asMap(raw)['id']),
                    child: Text(_text(_asMap(raw)['project_name'])),
                  ),
              ],
              onChanged: (value) => setState(() => _projectId = value),
            ),
          _formText(_title, 'Task title', onChanged: (_) => setState(() {})),
          _formText(_description, 'Description', maxLines: 3),
          ProjexiaDateField(controller: _due, label: 'Due date'),
          DropdownButtonFormField<String>(
            initialValue: _priority,
            decoration: const InputDecoration(labelText: 'Priority'),
            items: const [
              DropdownMenuItem(value: 'low', child: Text('Low')),
              DropdownMenuItem(value: 'medium', child: Text('Medium')),
              DropdownMenuItem(value: 'high', child: Text('High')),
            ],
            onChanged: (value) => setState(() => _priority = value ?? 'medium'),
          ),
          DropdownButtonFormField<String>(
            initialValue: _status,
            decoration: const InputDecoration(labelText: 'Status'),
            items: const [
              DropdownMenuItem(value: 'todo', child: Text('To do')),
              DropdownMenuItem(
                value: 'in_progress',
                child: Text('In progress'),
              ),
              DropdownMenuItem(value: 'completed', child: Text('Completed')),
            ],
            onChanged: (value) => setState(() => _status = value ?? 'todo'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Cancel'),
      ),
      FilledButton(
        onPressed:
            _title.text.trim().isEmpty ||
                (widget.task == null && _projectId == null)
            ? null
            : _save,
        child: const Text('Save'),
      ),
    ],
  );
}

Widget _formText(
  TextEditingController controller,
  String label, {
  int maxLines = 1,
  ValueChanged<String>? onChanged,
}) => Padding(
  padding: const EdgeInsets.only(top: 10),
  child: TextField(
    controller: controller,
    maxLines: maxLines,
    onChanged: onChanged,
    decoration: InputDecoration(
      labelText: label,
      border: const OutlineInputBorder(),
    ),
  ),
);

Future<int?> _chooseProject(
  BuildContext context,
  List<dynamic> projects, {
  required String title,
}) async {
  return showDialog<int>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: 420,
        child: ListView(
          shrinkWrap: true,
          children: [
            for (final raw in projects)
              ListTile(
                title: Text(_text(_asMap(raw)['project_name'])),
                onTap: () => Navigator.pop(context, _id(_asMap(raw)['id'])),
              ),
          ],
        ),
      ),
    ),
  );
}

Future<bool?> _confirm(BuildContext context, String message) =>
    showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Confirm'),
          ),
        ],
      ),
    );

Future<void> _run(BuildContext context, Future<void> Function() action) async {
  try {
    await action();
  } on ApiException catch (error) {
    if (context.mounted) _showMessage(context, error.message);
  } catch (error) {
    if (context.mounted) _showMessage(context, 'Action failed: $error');
  }
}

void _showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

Map<String, dynamic> _asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return const {};
}

List<dynamic> _asList(dynamic value) => value is List ? value : const [];

String _text(dynamic value, {String fallback = ''}) =>
    value == null || value.toString().isEmpty ? fallback : value.toString();

int? _id(dynamic value) =>
    value == null ? null : int.tryParse(value.toString());

bool _isRead(dynamic value) => value == true || value.toString() == '1';
