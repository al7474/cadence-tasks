import 'dart:async';

import 'package:cadence_tasks/core/application/ports/notification_scheduler.dart';
import 'package:cadence_tasks/core/domain/local_date.dart';
import 'package:cadence_tasks/core/domain/local_time.dart';
import 'package:cadence_tasks/core/domain/result.dart';
import 'package:cadence_tasks/data/local/drift/app_database.dart';
import 'package:cadence_tasks/data/local/drift/drift_calendar_display_settings_repository.dart';
import 'package:cadence_tasks/data/local/drift/drift_daily_agenda_repository.dart';
import 'package:cadence_tasks/data/local/drift/drift_one_off_task_repository.dart';
import 'package:cadence_tasks/data/local/drift/drift_routine_repository.dart';
import 'package:cadence_tasks/data/local/drift/drift_sync_repository.dart';
import 'package:cadence_tasks/data/local/drift/drift_task_type_conversion_repository.dart';
import 'package:cadence_tasks/data/remote/firebase/firebase_authentication_repository.dart';
import 'package:cadence_tasks/data/remote/firebase/firebase_sync_coordinator.dart';
import 'package:cadence_tasks/features/agenda/domain/daily_agenda.dart';
import 'package:cadence_tasks/features/agenda/domain/repositories/daily_agenda_repository.dart';
import 'package:cadence_tasks/features/agenda/domain/use_cases/get_daily_agenda.dart';
import 'package:cadence_tasks/features/agenda/presentation/controllers/agenda_actions_controller.dart';
import 'package:cadence_tasks/features/authentication/domain/auth_user.dart';
import 'package:cadence_tasks/features/authentication/domain/authentication_repository.dart';
import 'package:cadence_tasks/features/calendar/domain/calendar_display_settings.dart';
import 'package:cadence_tasks/features/calendar/domain/calendar_display_settings_repository.dart';
import 'package:cadence_tasks/features/routines/domain/repositories/routine_repository.dart';
import 'package:cadence_tasks/features/routines/domain/routine_template.dart';
import 'package:cadence_tasks/features/synchronization/domain/sync_coordinator.dart';
import 'package:cadence_tasks/features/tasks/domain/one_off_task.dart';
import 'package:cadence_tasks/features/tasks/domain/repositories/one_off_task_repository.dart';
import 'package:cadence_tasks/features/tasks/domain/task_type_conversion_repository.dart';
import 'package:cadence_tasks/infrastructure/firebase/firebase_bootstrap.dart';
import 'package:cadence_tasks/infrastructure/notifications/local_notification_scheduler.dart';
import 'package:cadence_tasks/infrastructure/notifications/reminder_reconciler.dart';
import 'package:cadence_tasks/infrastructure/widgets/today_widget_updater.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart' as firebase_auth;
// Keep compatibility with the declared Flutter 3.38.1 minimum.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

const themeModePreferenceKey = 'app_theme_mode';

final themeModeProvider = StateProvider<ThemeMode>((ref) => ThemeMode.system);

final clockProvider = Provider<DateTime Function()>((ref) => DateTime.now);

/// The current local time truncated to the minute. It advances on each minute
/// boundary so screens that depend on "now" or "today" stay current.
final currentMinuteProvider = NotifierProvider<CurrentMinuteNotifier, DateTime>(
  CurrentMinuteNotifier.new,
);

final todayProvider = Provider<LocalDate>((ref) {
  return LocalDate.fromDateTime(ref.watch(currentMinuteProvider));
});

final class CurrentMinuteNotifier extends Notifier<DateTime> {
  Timer? _timer;

  @override
  DateTime build() {
    ref.onDispose(() => _timer?.cancel());
    return _scheduleFrom(ref.watch(clockProvider)());
  }

  /// Re-reads the clock, for example after the app resumes and the timer may
  /// have been paused.
  void refresh() {
    final next = _scheduleFrom(ref.read(clockProvider)());
    if (next != state) {
      state = next;
    }
  }

  DateTime _scheduleFrom(DateTime now) {
    final minute = DateTime(now.year, now.month, now.day, now.hour, now.minute);
    _timer?.cancel();
    _timer = Timer(
      minute.add(const Duration(minutes: 1)).difference(now),
      refresh,
    );
    return minute;
  }
}

ThemeMode themeModeFromPreferences(SharedPreferences preferences) {
  final savedName = preferences.getString(themeModePreferenceKey);
  for (final mode in ThemeMode.values) {
    if (mode.name == savedName) {
      return mode;
    }
  }
  return ThemeMode.system;
}

final sharedPreferencesProvider = Provider<SharedPreferences>((ref) {
  throw StateError('Shared preferences must be provided at app startup.');
});

final firebaseBootstrapStateProvider = Provider<FirebaseBootstrapState>(
  (ref) => const FirebaseOfflineMode(),
);

final authenticationRepositoryProvider = Provider<AuthenticationRepository?>((
  ref,
) {
  final state = ref.watch(firebaseBootstrapStateProvider);
  return switch (state) {
    FirebaseReady(:final config) => FirebaseAuthenticationRepository(
      firebaseAuth: firebase_auth.FirebaseAuth.instance,
      firestore: FirebaseFirestore.instance,
      localSyncRepository: ref.watch(localSyncRepositoryProvider),
      config: config,
    ),
    FirebaseOfflineMode() || FirebaseStartupFailure() => null,
  };
});

final localSyncRepositoryProvider = Provider<DriftSyncRepository>((ref) {
  return DriftSyncRepository(ref.watch(appDatabaseProvider));
});

final authStateProvider = StreamProvider<AuthUser?>((ref) {
  final repository = ref.watch(authenticationRepositoryProvider);
  if (repository == null) {
    return Stream<AuthUser?>.value(null);
  }
  return repository.authStateChanges().asyncMap((user) async {
    if (user != null) {
      await ref.read(localSyncRepositoryProvider).claimGuestData(user.id);
    }
    return user;
  });
});

final appDatabaseProvider = Provider<AppDatabase>((ref) {
  final database = AppDatabase();
  ref.onDispose(() => unawaited(database.close()));
  return database;
});

final activeUserIdProvider = Provider<String>((ref) {
  return ref
      .watch(authStateProvider)
      .when(
        data: (user) => user?.id ?? DriftSyncRepository.guestUserId,
        loading: () => DriftSyncRepository.guestUserId,
        error: (error, stackTrace) => DriftSyncRepository.guestUserId,
      );
});

final routineRepositoryProvider = Provider<RoutineRepository>((ref) {
  return DriftRoutineRepository(
    ref.watch(appDatabaseProvider),
    userId: ref.watch(activeUserIdProvider),
  );
});

final oneOffTaskRepositoryProvider = Provider<OneOffTaskRepository>((ref) {
  return DriftOneOffTaskRepository(
    ref.watch(appDatabaseProvider),
    userId: ref.watch(activeUserIdProvider),
  );
});

final taskTypeConversionRepositoryProvider =
    Provider<TaskTypeConversionRepository>((ref) {
      return DriftTaskTypeConversionRepository(
        ref.watch(appDatabaseProvider),
        userId: ref.watch(activeUserIdProvider),
      );
    });

final notificationSchedulerProvider = Provider<NotificationScheduler>((ref) {
  return LocalNotificationScheduler();
});

final reminderReconcilerProvider = Provider<ReminderReconciler>((ref) {
  return ReminderReconciler(
    repository: ref.watch(dailyAgendaRepositoryProvider),
    scheduler: ref.watch(notificationSchedulerProvider),
    clock: ref.watch(clockProvider),
  );
});

final notificationSetupErrorProvider = StateProvider<String?>((ref) => null);

final syncStatusProvider = StateProvider<String?>((ref) => null);

final todayWidgetErrorProvider = StateProvider<String?>((ref) => null);

final todayWidgetUpdaterProvider = Provider<TodayWidgetUpdater>((ref) {
  return HomeWidgetTodayTaskUpdater();
});

final dailyAgendaRepositoryProvider = Provider<DailyAgendaRepository>((ref) {
  return DriftDailyAgendaRepository(
    routines: ref.watch(routineRepositoryProvider),
    oneOffTasks: ref.watch(oneOffTaskRepositoryProvider),
  );
});

final agendaActionsControllerProvider = Provider<AgendaActionsController>((
  ref,
) {
  return AgendaActionsController(
    routines: ref.watch(routineRepositoryProvider),
    oneOffTasks: ref.watch(oneOffTaskRepositoryProvider),
    notifications: ref.watch(notificationSchedulerProvider),
  );
});

/// Re-runs [load] now and after every committed database change, so screens
/// that watch the result stay current without manual invalidation.
Stream<T> _reloadOnDatabaseChanges<T>(
  AppDatabase database,
  Future<T> Function() load,
) async* {
  yield await load();
  await for (final _ in database.tableUpdates()) {
    yield await load();
  }
}

final dailyAgendaProvider = StreamProvider.family<DailyAgenda, LocalDate>((
  ref,
  date,
) {
  // Only today's agenda changes as the time advances; other dates only depend
  // on which day is today.
  final today = ref.watch(todayProvider);
  final now = date == today
      ? ref.watch(currentMinuteProvider)
      : ref.read(currentMinuteProvider);
  final nowTimeResult = LocalTime.fromMinutesSinceMidnight(
    now.hour * 60 + now.minute,
  );
  final nowTime = switch (nowTimeResult) {
    Success<LocalTime>(:final value) => value,
    FailureResult<LocalTime>(:final failure) => throw StateError(
      failure.message,
    ),
  };
  final repository = ref.watch(dailyAgendaRepositoryProvider);
  final database = ref.watch(appDatabaseProvider);
  return _reloadOnDatabaseChanges(
    database,
    () async => (await GetDailyAgenda(
      repository: repository,
    ).execute(date: date, nowDate: today, nowTime: nowTime)).getOrThrow(),
  );
});

final todayAgendaProvider = Provider<AsyncValue<DailyAgenda>>((ref) {
  return ref.watch(dailyAgendaProvider(ref.watch(todayProvider)));
});

final oneOffTasksProvider = StreamProvider<List<OneOffTask>>((ref) {
  final repository = ref.watch(oneOffTaskRepositoryProvider);
  final database = ref.watch(appDatabaseProvider);
  return _reloadOnDatabaseChanges(
    database,
    () async => (await repository.getAllTasks()).getOrThrow(),
  );
});

final routinesProvider = StreamProvider<List<RoutineTemplate>>((ref) {
  final repository = ref.watch(routineRepositoryProvider);
  final database = ref.watch(appDatabaseProvider);
  return _reloadOnDatabaseChanges(
    database,
    () async => (await repository.getAllRoutines()).getOrThrow(),
  );
});

final calendarDisplaySettingsRepositoryProvider =
    Provider<CalendarDisplaySettingsRepository>((ref) {
      return DriftCalendarDisplaySettingsRepository(
        ref.watch(appDatabaseProvider),
        userId: ref.watch(activeUserIdProvider),
      );
    });

final calendarDisplaySettingsProvider = StreamProvider<CalendarDisplaySettings>(
  (ref) {
    return ref.watch(calendarDisplaySettingsRepositoryProvider).watchSettings();
  },
);

final syncCoordinatorProvider = Provider<SyncCoordinator?>((ref) {
  final user = ref.watch(authStateProvider).asData?.value;
  final firebaseState = ref.watch(firebaseBootstrapStateProvider);
  if (user == null || firebaseState is! FirebaseReady) {
    return null;
  }

  return FirebaseSyncCoordinator(
    firestore: FirebaseFirestore.instance,
    database: ref.watch(appDatabaseProvider),
    userId: user.id,
  );
});

final pendingSyncOutboxProvider = StreamProvider<List<SyncOutboxEntryRow>>((
  ref,
) {
  final userId = ref.watch(activeUserIdProvider);
  final database = ref.watch(appDatabaseProvider);
  return (database.select(
    database.syncOutboxEntries,
  )..where((entry) => entry.userId.equals(userId))).watch();
});

final realtimeSyncEventsProvider = StreamProvider<Result<SyncSummary>>((ref) {
  final coordinator = ref.watch(syncCoordinatorProvider);
  return coordinator?.watchRemoteChanges() ?? const Stream.empty();
});
