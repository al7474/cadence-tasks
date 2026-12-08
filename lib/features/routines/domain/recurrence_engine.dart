import 'package:cadence_tasks/core/domain/local_date.dart';
import 'package:cadence_tasks/features/routines/domain/recurrence_rule.dart';
import 'package:cadence_tasks/features/routines/domain/routine_template.dart';

abstract final class RecurrenceEngine {
  static bool occursOn(RoutineTemplate routine, LocalDate date) {
    if (!routine.isEnabled ||
        date.isBefore(routine.startDate) ||
        (routine.endDate != null && date.isAfter(routine.endDate!))) {
      return false;
    }

    return switch (routine.recurrence) {
      DailyRecurrence() => true,
      WeekdayRecurrence(:final weekdaysIso) => weekdaysIso.contains(
        date.weekday,
      ),
      IntervalRecurrence(:final intervalDays) =>
        date.daysSince(routine.startDate) % intervalDays == 0,
      MonthlyRecurrence() =>
        date.day ==
            _daysInMonth(date.year, date.month).clamp(1, routine.startDate.day),
    };
  }

  static Iterable<LocalDate> datesBetween(
    RoutineTemplate routine, {
    required LocalDate start,
    required LocalDate end,
  }) sync* {
    if (end.isBefore(start)) {
      return;
    }

    var date = start;
    while (!date.isAfter(end)) {
      if (occursOn(routine, date)) {
        yield date;
      }
      date = date.addDays(1);
    }
  }

  /// Returns the most recent occurrence strictly before [date], or null when
  /// the routine never occurred earlier.
  static LocalDate? latestOccurrenceBefore(
    RoutineTemplate routine,
    LocalDate date,
  ) {
    var candidate = date.addDays(-1);
    final endDate = routine.endDate;
    if (endDate != null && endDate.isBefore(candidate)) {
      candidate = endDate;
    }

    // Every supported recurrence repeats within this window: weekly, monthly,
    // or every `intervalDays`.
    final searchDays = switch (routine.recurrence) {
      IntervalRecurrence(:final intervalDays) => intervalDays,
      _ => 31,
    };
    for (var offset = 0; offset < searchDays; offset++) {
      if (candidate.isBefore(routine.startDate)) {
        return null;
      }
      if (occursOn(routine, candidate)) {
        return candidate;
      }
      candidate = candidate.addDays(-1);
    }
    return null;
  }

  static int _daysInMonth(int year, int month) {
    return DateTime.utc(year, month + 1, 0).day;
  }
}
