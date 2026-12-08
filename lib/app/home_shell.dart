import 'dart:async';

import 'package:cadence_tasks/app/app_coordinator.dart';
import 'package:cadence_tasks/core/domain/local_date.dart';
import 'package:cadence_tasks/features/agenda/presentation/screens/today_screen.dart';
import 'package:cadence_tasks/features/calendar/presentation/screens/calendar_screen.dart';
import 'package:cadence_tasks/features/settings/presentation/screens/settings_screen.dart';
import 'package:cadence_tasks/features/tasks/presentation/screens/tasks_screen.dart';
import 'package:cadence_tasks/features/tasks/presentation/widgets/task_editor_sheet.dart';
import 'package:flutter/foundation.dart' show defaultTargetPlatform, kIsWeb;
// Keep compatibility with the declared Flutter 3.38.1 minimum.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:home_widget/home_widget.dart';

class HomeShell extends ConsumerStatefulWidget {
  const HomeShell({super.key});

  @override
  ConsumerState<HomeShell> createState() => _HomeShellState();
}

class _HomeShellState extends ConsumerState<HomeShell>
    with WidgetsBindingObserver {
  int _selectedIndex = 0;
  String? _lastQuickAddRequest;
  StreamSubscription<Uri?>? _widgetLaunchSubscription;

  static const _pages = [
    TodayScreen(),
    TasksScreen(),
    CalendarScreen(),
    SettingsScreen(),
  ];

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
      _widgetLaunchSubscription = HomeWidget.widgetClicked.listen(
        _handleWidgetLaunch,
      );
      unawaited(_openTodayForInitialWidgetLaunch());
    }
    WidgetsBinding.instance.addPostFrameCallback((_) {
      ref.read(appCoordinatorProvider).onAppStarted();
    });
  }

  @override
  void dispose() {
    unawaited(_widgetLaunchSubscription?.cancel());
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) {
      ref.read(appCoordinatorProvider).onAppResumed();
    }
  }

  @override
  Widget build(BuildContext context) {
    // Keeps the coordinator alive for the whole app session.
    ref.watch(appCoordinatorProvider);

    return Scaffold(
      body: IndexedStack(index: _selectedIndex, children: _pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: _selectedIndex,
        onDestinationSelected: (index) {
          setState(() {
            _selectedIndex = index;
          });
        },
        destinations: const [
          NavigationDestination(
            icon: Icon(Icons.today_outlined),
            selectedIcon: Icon(Icons.today),
            label: 'Today',
          ),
          NavigationDestination(
            icon: Icon(Icons.task_outlined),
            selectedIcon: Icon(Icons.task),
            label: 'Tasks',
          ),
          NavigationDestination(
            icon: Icon(Icons.calendar_view_week_outlined),
            selectedIcon: Icon(Icons.calendar_view_week),
            label: 'Calendar',
          ),
          NavigationDestination(
            icon: Icon(Icons.settings_outlined),
            selectedIcon: Icon(Icons.settings),
            label: 'Settings',
          ),
        ],
      ),
    );
  }

  Future<void> _openTodayForInitialWidgetLaunch() async {
    final launchUri = await HomeWidget.initiallyLaunchedFromHomeWidget();
    _handleWidgetLaunch(launchUri);
  }

  void _handleWidgetLaunch(Uri? launchUri) {
    if (launchUri == null || !mounted) {
      return;
    }

    if (launchUri.host == 'quick-add') {
      final requestId =
          launchUri.queryParameters['request'] ?? launchUri.toString();
      if (_lastQuickAddRequest == requestId) {
        return;
      }
      _lastQuickAddRequest = requestId;
      if (_selectedIndex != 0) {
        setState(() {
          _selectedIndex = 0;
        });
      }
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) {
          unawaited(_openQuickAddFromWidget());
        }
      });
      return;
    }

    if (_selectedIndex != 0) {
      setState(() {
        _selectedIndex = 0;
      });
    }
  }

  Future<void> _openQuickAddFromWidget() async {
    final today = LocalDate.fromDateTime(DateTime.now());
    final saved = await showModalBottomSheet<bool>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (context) => TaskEditorSheet(initialDate: today),
    );
    if (!mounted || saved != true) {
      return;
    }
  }
}
