import 'package:flutter/foundation.dart'
    show debugDefaultTargetPlatformOverride;
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:http/testing.dart';
import 'package:http/http.dart' as http;

import 'package:projexia/api_service.dart';
import 'package:projexia/feature_pages.dart';
import 'package:projexia/main.dart';
import 'package:projexia/projexia_date_field.dart';
import 'package:projexia/projexia_theme.dart';

void main() {
  testWidgets('App builds', (WidgetTester tester) async {
    await tester.pumpWidget(const MyApp());
    await tester.pump();
    expect(find.byType(MaterialApp), findsOneWidget);
  });

  testWidgets('application starts with the cinematic dark palette', (
    tester,
  ) async {
    await tester.pumpWidget(const MyApp());
    final app = tester.widget<MaterialApp>(find.byType(MaterialApp));

    expect(app.themeMode, ThemeMode.dark);
    expect(app.darkTheme?.scaffoldBackgroundColor, ProjexiaTheme.background);
    expect(app.darkTheme?.colorScheme.primary, ProjexiaTheme.purple);
    expect(app.darkTheme?.colorScheme.secondary, ProjexiaTheme.cyan);
  });

  testWidgets('date picker formats Today and clears optional dates', (
    tester,
  ) async {
    final controller = TextEditingController(text: '2026-12-20');
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: Form(
            child: ProjexiaDateField(controller: controller, label: 'Due date'),
          ),
        ),
      ),
    );

    await tester.tap(find.byTooltip('Choose Due date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Today'));
    await tester.pumpAndSettle();
    expect(controller.text, ProjexiaDateField.formatDate(DateTime.now()));

    await tester.tap(find.byTooltip('Choose Due date'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Clear'));
    await tester.pumpAndSettle();
    expect(controller.text, isEmpty);

    await tester.pumpWidget(const SizedBox.shrink());
    controller.dispose();
  });

  testWidgets('empty project search renders without nested scroll errors', (
    tester,
  ) async {
    final api = _FakeApiService();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FeaturePage(feature: ProjexiaFeature.projects, api: api),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(
      find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.hintText == 'Search projects',
      ),
      'no matching project',
    );
    await tester.pumpAndSettle();
    expect(find.text('No projects match these filters'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    api.close();
  });

  testWidgets('dashboard and project report fit a narrow phone viewport', (
    tester,
  ) async {
    final api = _FakeApiService();
    tester.view.physicalSize = const Size(320, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    Widget mobilePage(ProjexiaFeature feature) => MaterialApp(
      home: MediaQuery(
        data: MediaQueryData.fromView(tester.view)
            .copyWith(disableAnimations: true),
        child: Scaffold(
          body: FeaturePage(feature: feature, api: api),
        ),
      ),
    );

    await tester.pumpWidget(mobilePage(ProjexiaFeature.dashboard));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('Task completion'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Task completion'), findsOneWidget);
    await tester.scrollUntilVisible(
      find.text('Test project'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Recent projects'), findsOneWidget);
    expect(find.text('Test project'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(mobilePage(ProjexiaFeature.reports));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(
      find.text('A long project name for narrow phone layouts'),
      240,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('Workspace report'), findsOneWidget);
    expect(
      find.text('A long project name for narrow phone layouts'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    api.close();
  });

  testWidgets('task screen reloads after remote sync data changes', (
    tester,
  ) async {
    final api = _FakeApiService();
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    api._tasks.add({
      'id': 42,
      'task_title': 'Remote task',
      'status': 'todo',
      'priority': 'medium',
    });

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData.fromView(tester.view)
              .copyWith(disableAnimations: true),
          child: Scaffold(
            body: FeaturePage(feature: ProjexiaFeature.tasks, api: api),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(api.taskRequests, 1);
    expect(find.text('todo • medium • Due not set'), findsOneWidget);

    api._tasks.first['status'] = 'completed';
    api.notifyDataChanged();
    await tester.pumpAndSettle();

    expect(api.taskRequests, 2);
    expect(find.text('completed • medium • Due not set'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    api.close();
  });

  testWidgets('profile page presents authenticated account details', (
    tester,
  ) async {
    final api = _FakeApiService();
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: FeaturePage(feature: ProjexiaFeature.profile, api: api),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Projexia Member'), findsOneWidget);
    expect(find.text('member@example.com'), findsOneWidget);
    expect(
      find.textContaining('Editing profile information is not available'),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    api.close();
  });

  testWidgets('tab switching displays only the selected page', (tester) async {
    final api = _FakeApiService();
    debugDefaultTargetPlatformOverride = TargetPlatform.linux;
    addTearDown(() => debugDefaultTargetPlatformOverride = null);
    tester.view.physicalSize = const Size(390, 844);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: MediaQuery(
          data: MediaQueryData.fromView(tester.view)
              .copyWith(disableAnimations: true),
          child: HomeShell(api: api, onSignedOut: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();

    final pageStack = find.byKey(const ValueKey('home-shell-pages'));
    void expectSelected(ProjexiaFeature feature) {
      expect(tester.widget<IndexedStack>(pageStack).index, feature.index);
    }

    Future<void> tapBottomDestination(String label) async {
      await tester.tap(
        find.descendant(
          of: find.byType(NavigationBar),
          matching: find.text(label),
        ),
      );
      await tester.pumpAndSettle();
    }

    Future<void> openDrawerFeature(String label) async {
      await tester.tap(find.byTooltip('Open navigation'));
      await tester.pumpAndSettle();
      await tester.tap(
        find.descendant(of: find.byType(Drawer), matching: find.text(label)),
      );
      await tester.pumpAndSettle();
    }

    expectSelected(ProjexiaFeature.dashboard);
    expect(find.text('Make today count.').hitTestable(), findsOneWidget);

    await openDrawerFeature('Calendar & deadlines');
    expectSelected(ProjexiaFeature.calendar);
    expect(find.text('Calendar').hitTestable(), findsOneWidget);
    expect(find.text('Make today count.').hitTestable(), findsNothing);

    await tapBottomDestination('Home');
    expectSelected(ProjexiaFeature.dashboard);
    expect(find.text('Make today count.').hitTestable(), findsOneWidget);
    expect(find.text('Calendar').hitTestable(), findsNothing);

    await tapBottomDestination('Projects');
    expectSelected(ProjexiaFeature.projects);
    expect(find.text('Test project').hitTestable(), findsOneWidget);
    await tester.tap(find.byTooltip('Create project'));
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await openDrawerFeature('Calendar & deadlines');
    expectSelected(ProjexiaFeature.calendar);
    await tapBottomDestination('Home');
    expectSelected(ProjexiaFeature.dashboard);
    await tapBottomDestination('Projects');
    expectSelected(ProjexiaFeature.projects);
    await openDrawerFeature('Calendar & deadlines');
    expectSelected(ProjexiaFeature.calendar);
    expect(find.text('Calendar').hitTestable(), findsOneWidget);
    expect(find.text('Make today count.').hitTestable(), findsNothing);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    api.close();
  });

  testWidgets('feature dialog forms dispose controllers after closing', (
    tester,
  ) async {
    final api = _FakeApiService();
    Future<void> showFeature(ProjexiaFeature feature) async {
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: FeaturePage(feature: feature, api: api),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    await showFeature(ProjexiaFeature.groups);
    await tester.tap(find.byTooltip('Create group'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await showFeature(ProjexiaFeature.projects);
    await tester.tap(find.byTooltip('Create project'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await showFeature(ProjexiaFeature.tasks);
    await tester.tap(find.byTooltip('Create task'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await showFeature(ProjexiaFeature.projects);
    await tester.tap(find.byTooltip('Create project'));
    await tester.pumpAndSettle();
    await tester.enterText(
      find
          .descendant(
            of: find.byType(AlertDialog),
            matching: find.byType(TextField),
          )
          .first,
      'Created project',
    );
    await tester.pump();
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(api.createdProjects, 1);
    expect(tester.takeException(), isNull);

    final projectRequests = api.projectRequests;
    final refresh = tester.widget<RefreshIndicator>(
      find.byType(RefreshIndicator),
    );
    await refresh.onRefresh();
    await tester.pumpAndSettle();
    expect(api.projectRequests, projectRequests + 1);
    expect(tester.takeException(), isNull);

    await tester.pumpWidget(const SizedBox.shrink());
    await tester.pumpAndSettle();
    api.close();
  });
}

class _FakeApiService extends ApiService {
  _FakeApiService()
    : super(client: MockClient((_) async => http.Response('{}', 200)));

  final _groups = <dynamic>[
    {
      'id': 1,
      'group_name': 'Test group',
      'member_count': 1,
      'project_count': 1,
    },
  ];
  final _projects = <dynamic>[
    {'id': 2, 'project_name': 'Test project', 'status': 'ongoing'},
  ];
  final _tasks = <dynamic>[];
  int projectRequests = 0;
  int taskRequests = 0;
  int createdProjects = 0;

  @override
  Future<Map<String, dynamic>> getDashboard() async => {
    'data': {
      'summary': {
        'projects': 1234,
        'tasks': 1540,
        'completed': 912,
        'pending': 628,
      },
      'upcoming': <dynamic>[],
    },
  };

  @override
  Future<Map<String, dynamic>> getCurrentProfile() async => {
    'fullname': 'Projexia Member',
    'username': 'member',
    'email': 'member@example.com',
  };

  @override
  Future<List<dynamic>> getGroups() async => _groups;

  @override
  Future<Map<String, dynamic>> getGroup(int id) async => {
    'group': {'id': id, 'group_name': 'Test group', 'member_role': 'leader'},
    'members': <dynamic>[],
  };

  @override
  Future<Map<String, dynamic>> createGroup({
    required String name,
    String? description,
  }) async => {'id': 3, 'group_name': name};

  @override
  Future<Map<String, dynamic>> updateGroup(
    int id, {
    required String name,
    String? description,
  }) async => {'id': id, 'group_name': name};

  @override
  Future<List<dynamic>> getProjects() async {
    projectRequests++;
    return _projects;
  }

  @override
  Future<Map<String, dynamic>> createProject({
    required int groupId,
    required String name,
    String? description,
    String? startDate,
    String? dueDate,
    String status = 'pending',
  }) async {
    createdProjects++;
    return {'id': 4, 'project_name': name};
  }

  @override
  Future<Map<String, dynamic>> updateProject(
    int id,
    Map<String, dynamic> fields,
  ) async => {'id': id, ...fields};

  @override
  Future<List<dynamic>> getTasks() async {
    taskRequests++;
    return _tasks;
  }

  @override
  Future<Map<String, dynamic>> createTask(Map<String, dynamic> fields) async =>
      {'id': 5, ...fields};

  @override
  Future<Map<String, dynamic>> updateTask(
    int id,
    Map<String, dynamic> fields,
  ) async => {'id': id, ...fields};

  @override
  Future<List<dynamic>> getCalendar() async => const [];

  @override
  Future<List<dynamic>> getFiles({int? projectId}) async => const [];

  @override
  Future<List<dynamic>> getDiscussions({int? projectId}) async => const [];

  @override
  Future<List<dynamic>> getNotifications() async => const [];

  @override
  Future<Map<String, dynamic>> getReports() async => {
    'data': {
      'summary': {
        'projects': 1,
        'completed_projects': 0,
        'tasks': 1540,
        'completed_tasks': 912,
        'completion_percent': 59,
      },
      'projects': [
        {
          'project_name': 'A long project name for narrow phone layouts',
          'status': 'ongoing',
          'completed_count': 912,
          'task_count': 1540,
        },
      ],
    },
  };

  void close() {}
}
