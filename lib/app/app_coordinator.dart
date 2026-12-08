import 'dart:async';

import 'package:cadence_tasks/app/providers.dart';
import 'package:cadence_tasks/core/domain/result.dart';
import 'package:cadence_tasks/features/agenda/domain/daily_agenda.dart';
import 'package:cadence_tasks/features/synchronization/domain/sync_coordinator.dart';
import 'package:flutter/foundation.dart'
    show TargetPlatform, defaultTargetPlatform, kIsWeb;
import 'package:flutter_riverpod/flutter_riverpod.dart';

final appCoordinatorProvider = Provider<AppCoordinator>((ref) {
  final coordinator = AppCoordinator(ref)..start();
  ref.onDispose(coordinator.dispose);
  return coordinator;
});

/// Runs the side effects that follow data changes: cloud synchronization, the
/// home-screen widget, and local reminders. Screens only change data; this
/// coordinator reacts to it.
final class AppCoordinator {
  AppCoordinator(this._ref);

  final Ref _ref;
  bool _syncInProgress = false;
  bool _syncRequested = false;
  bool _hasPendingSyncMutations = false;
  bool _sideEffectsInProgress = false;
  bool _sideEffectsRequested = false;
  bool _disposed = false;
  Timer? _syncDebounce;

  void start() {
    _ref.listen(authStateProvider, (previous, next) {
      if (next.asData?.value != null) {
        unawaited(synchronize());
      }
    });
    _ref.listen(themeModeProvider, (previous, next) {
      unawaited(runSideEffects());
    });
    _ref.listen(todayAgendaProvider, (previous, next) {
      unawaited(runSideEffects());
    });
    _ref.listen(pendingSyncOutboxProvider, (previous, next) {
      final pendingMutations = next.asData?.value;
      if (pendingMutations == null) {
        return;
      }

      _hasPendingSyncMutations = pendingMutations.isNotEmpty;
      if (_hasPendingSyncMutations) {
        scheduleSynchronization();
      }
    });
    _ref.listen(realtimeSyncEventsProvider, (previous, next) {
      next.when(
        data: (result) {
          switch (result) {
            case Success<SyncSummary>(:final value):
              if (value.downloaded > 0) {
                _ref.read(syncStatusProvider.notifier).state =
                    'Live sync: ${value.downloaded} downloaded.';
              }
              if (_hasPendingSyncMutations) {
                scheduleSynchronization();
              }
            case FailureResult<SyncSummary>(:final failure):
              _ref.read(syncStatusProvider.notifier).state = failure.message;
          }
        },
        error: (error, stackTrace) {
          _ref.read(syncStatusProvider.notifier).state =
              'Live sync failed: $error';
        },
        loading: () {},
      );
    });
  }

  /// Called when the app starts.
  void onAppStarted() {
    unawaited(synchronize());
    unawaited(runSideEffects());
  }

  /// Called when the app returns to the foreground. Timers may have been
  /// paused while it was in the background, so the clock is re-read first.
  void onAppResumed() {
    _ref.read(currentMinuteProvider.notifier).refresh();
    unawaited(synchronize());
    unawaited(runSideEffects());
  }

  /// Synchronizes with the cloud. Requests made while a run is active are
  /// coalesced into one follow-up run.
  Future<void> synchronize() async {
    if (_syncInProgress) {
      _syncRequested = true;
      return;
    }

    _syncInProgress = true;
    try {
      do {
        _syncRequested = false;
        final coordinator = _ref.read(syncCoordinatorProvider);
        if (coordinator == null) {
          return;
        }

        final result = await coordinator.synchronize();
        if (_disposed) {
          return;
        }
        switch (result) {
          case Success<SyncSummary>(:final value):
            _ref.read(syncStatusProvider.notifier).state =
                'Last sync: ${value.uploaded} uploaded, '
                '${value.downloaded} downloaded.';
          case FailureResult<SyncSummary>(:final failure):
            _ref.read(syncStatusProvider.notifier).state = failure.message;
        }
      } while (_syncRequested && !_disposed);
    } finally {
      _syncInProgress = false;
    }
  }

  void scheduleSynchronization() {
    if (_disposed) {
      return;
    }

    _syncDebounce?.cancel();
    _syncDebounce = Timer(const Duration(milliseconds: 300), () {
      _syncDebounce = null;
      unawaited(synchronize());
    });
  }

  /// Refreshes the home-screen widget and reconciles reminders with today's
  /// agenda. Requests made while a run is active are coalesced.
  Future<void> runSideEffects() async {
    if (_sideEffectsInProgress) {
      _sideEffectsRequested = true;
      return;
    }

    _sideEffectsInProgress = true;
    try {
      do {
        _sideEffectsRequested = false;
        final agenda = _ref.read(todayAgendaProvider).valueOrNull;
        if (agenda != null) {
          await _updateWidget(agenda);
        }
        await _reconcileReminders();
      } while (_sideEffectsRequested && !_disposed);
    } finally {
      _sideEffectsInProgress = false;
    }
  }

  Future<void> _updateWidget(DailyAgenda agenda) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return;
    }

    final result = await _ref
        .read(todayWidgetUpdaterProvider)
        .update(
          _ref.read(todayProvider),
          agenda,
          userId: _ref.read(activeUserIdProvider),
          themeMode: _ref.read(themeModeProvider).name,
        );
    if (_disposed) {
      return;
    }
    switch (result) {
      case Success<Unit>():
        _ref.read(todayWidgetErrorProvider.notifier).state = null;
      case FailureResult<Unit>(:final failure):
        _ref.read(todayWidgetErrorProvider.notifier).state = failure.message;
    }
  }

  Future<void> _reconcileReminders() async {
    final result = await _ref.read(reminderReconcilerProvider).reconcile();
    if (_disposed) {
      return;
    }
    switch (result) {
      case Success<Unit>():
        _ref.read(notificationSetupErrorProvider.notifier).state = null;
      case FailureResult<Unit>(:final failure):
        _ref.read(notificationSetupErrorProvider.notifier).state =
            failure.message;
    }
  }

  void dispose() {
    _disposed = true;
    _syncDebounce?.cancel();
  }
}
