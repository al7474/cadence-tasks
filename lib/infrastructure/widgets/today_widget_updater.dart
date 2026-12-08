import 'dart:convert';

import 'package:cadence_tasks/core/domain/failure.dart';
import 'package:cadence_tasks/core/domain/local_date.dart';
import 'package:cadence_tasks/core/domain/result.dart';
import 'package:cadence_tasks/core/domain/task_status.dart';
import 'package:cadence_tasks/features/agenda/domain/agenda_item.dart';
import 'package:cadence_tasks/features/agenda/domain/daily_agenda.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:home_widget/home_widget.dart';
import 'package:intl/intl.dart';

const todayWidgetSnapshotKey = 'today_tasks_snapshot';
const todayWidgetUserIdKey = 'today_tasks_user_id';
const todayWidgetThemeModeKey = 'today_tasks_theme_mode';

abstract interface class TodayWidgetUpdater {
  Future<Result<Unit>> update(
    LocalDate date,
    DailyAgenda agenda, {
    required String userId,
    String? themeMode,
  });

  Future<Result<Unit>> requestPin();
}

final class HomeWidgetTodayTaskUpdater implements TodayWidgetUpdater {
  static const _providerName = 'TodayTasksWidgetProvider';
  static const _providerClass =
      'com.al7474.cadence_tasks.TodayTasksWidgetProvider';

  @override
  Future<Result<Unit>> requestPin() async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const FailureResult<Unit>(
        UnavailableFailure('The home-screen widget is available on Android.'),
      );
    }

    try {
      final supported = await HomeWidget.isRequestPinWidgetSupported();
      if (supported != true) {
        return const FailureResult<Unit>(
          UnavailableFailure(
            'This Android launcher does not support adding widgets from apps.',
          ),
        );
      }

      await HomeWidget.requestPinWidget(qualifiedAndroidName: _providerClass);
      return const Success<Unit>(Unit.value);
    } on PlatformException catch (error) {
      return FailureResult<Unit>(
        UnavailableFailure(
          error.message ?? 'The home-screen widget could not be added.',
        ),
      );
    } on MissingPluginException catch (error) {
      return FailureResult<Unit>(
        UnavailableFailure(
          'The home-screen widget is unavailable: ${error.message}.',
        ),
      );
    }
  }

  @override
  Future<Result<Unit>> update(
    LocalDate date,
    DailyAgenda agenda, {
    required String userId,
    String? themeMode,
  }) async {
    if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) {
      return const Success<Unit>(Unit.value);
    }

    try {
      final savedUserId = await HomeWidget.saveWidgetData<String>(
        todayWidgetUserIdKey,
        userId,
      );
      if (savedUserId != true) {
        return const FailureResult<Unit>(
          UnavailableFailure('The widget account could not be saved.'),
        );
      }

      if (themeMode != null) {
        final savedThemeMode = await HomeWidget.saveWidgetData<String>(
          todayWidgetThemeModeKey,
          themeMode,
        );
        if (savedThemeMode != true) {
          return const FailureResult<Unit>(
            UnavailableFailure('The widget appearance could not be saved.'),
          );
        }
      }

      final saved = await HomeWidget.saveWidgetData<String>(
        todayWidgetSnapshotKey,
        jsonEncode(buildTodayWidgetSnapshot(date, agenda)),
      );
      if (saved != true) {
        return const FailureResult<Unit>(
          UnavailableFailure('Today tasks could not be saved to the widget.'),
        );
      }

      final updated = await HomeWidget.updateWidget(name: _providerName);
      if (updated != true) {
        return const FailureResult<Unit>(
          UnavailableFailure('The Today tasks widget could not be refreshed.'),
        );
      }

      return const Success<Unit>(Unit.value);
    } on PlatformException catch (error) {
      return FailureResult<Unit>(
        UnavailableFailure(
          error.message ?? 'The Today tasks widget is unavailable.',
        ),
      );
    } on MissingPluginException catch (error) {
      return FailureResult<Unit>(
        UnavailableFailure(
          'The Today tasks widget is unavailable: ${error.message}.',
        ),
      );
    }
  }
}

Map<String, Object?> buildTodayWidgetSnapshot(
  LocalDate date,
  DailyAgenda agenda,
) {
  final pendingItems =
      [
          ...agenda.overdue,
          ...agenda.upcoming,
        ].where((item) => item.status == TaskStatus.pending).toList()
        ..sort(_compareBySchedule);
  final items = [...agenda.carriedOver, ...pendingItems];
  final dateTime = DateTime(date.year, date.month, date.day);

  return {
    'date': date.iso8601,
    'dateLabel': DateFormat('EEE, MMM d', 'en_US').format(dateTime),
    'pendingCount': items.length,
    'tasks': [
      for (final item in items)
        {
          'id': item.id,
          'title': item.title,
          'timeLabel': item.scheduledDate.isBefore(date)
              ? _dateLabel(item.scheduledDate)
              : _timeLabel(item),
        },
    ],
  };
}

String _dateLabel(LocalDate date) {
  return DateFormat(
    'MMM d',
    'en_US',
  ).format(DateTime(date.year, date.month, date.day));
}

int _compareBySchedule(AgendaItem first, AgendaItem second) {
  final firstTime = first.scheduledTime;
  final secondTime = second.scheduledTime;
  if (firstTime == null && secondTime != null) {
    return 1;
  }
  if (firstTime != null && secondTime == null) {
    return -1;
  }
  if (firstTime != null && secondTime != null) {
    final timeComparison = firstTime.compareTo(secondTime);
    if (timeComparison != 0) {
      return timeComparison;
    }
  }
  return first.title.compareTo(second.title);
}

String _timeLabel(AgendaItem item) {
  final time = item.scheduledTime;
  if (time == null) {
    return 'Any time';
  }
  return DateFormat('h:mm a', 'en_US').format(
    DateTime(
      item.scheduledDate.year,
      item.scheduledDate.month,
      item.scheduledDate.day,
      time.hour,
      time.minute,
    ),
  );
}
