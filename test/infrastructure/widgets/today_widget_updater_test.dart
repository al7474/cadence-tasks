import 'package:cadence_tasks/core/domain/local_date.dart';
import 'package:cadence_tasks/core/domain/task_status.dart';
import 'package:cadence_tasks/features/agenda/domain/agenda_item.dart';
import 'package:cadence_tasks/features/agenda/domain/daily_agenda.dart';
import 'package:cadence_tasks/infrastructure/widgets/today_widget_updater.dart';
import 'package:flutter_test/flutter_test.dart';

import '../../support/domain_test_factories.dart';

void main() {
  test('snapshot includes every pending item in schedule order', () {
    final today = date(2026, 11, 28);
    final agenda = DailyAgenda(
      overdue: [
        _item(id: 'morning', title: 'Morning routine', date: today, hour: 8),
      ],
      upcoming: [
        _item(id: 'late', title: 'Evening walk', date: today, hour: 18),
        _item(id: 'no-time', title: 'Any time task', date: today),
        _item(id: 'midday', title: 'Lunch', date: today, hour: 12),
        _item(id: 'afternoon', title: 'Call', date: today, hour: 15),
        _item(id: 'late-2', title: 'Review notes', date: today, hour: 20),
        _item(id: 'late-3', title: 'Prepare bag', date: today, hour: 21),
      ],
      completed: [
        _item(
          id: 'completed',
          title: 'Finished task',
          date: today,
          hour: 7,
          status: TaskStatus.completed,
        ),
      ],
      missed: [
        _item(
          id: 'missed',
          title: 'Missed task',
          date: today,
          hour: 7,
          status: TaskStatus.missed,
        ),
      ],
    );

    final snapshot = buildTodayWidgetSnapshot(today, agenda);
    final tasks = snapshot['tasks']! as List<Map<String, String>>;

    expect(snapshot['date'], '2026-11-28');
    expect(snapshot['pendingCount'], 7);
    expect(tasks.map((task) => task['title']), [
      'Morning routine',
      'Lunch',
      'Call',
      'Evening walk',
      'Review notes',
      'Prepare bag',
      'Any time task',
    ]);
    expect(tasks.first['id'], 'morning');
    expect(tasks.first['timeLabel'], '8:00 AM');
    expect(tasks.any((task) => task['title'] == 'Finished task'), isFalse);
    expect(tasks.any((task) => task['title'] == 'Missed task'), isFalse);
  });

  test('snapshot includes all-day tasks after timed tasks', () {
    final today = date(2026, 11, 28);
    final snapshot = buildTodayWidgetSnapshot(
      today,
      DailyAgenda(
        overdue: [
          _item(id: 'anytime', title: 'Any time task', date: today),
          _item(id: 'timed', title: 'Timed task', date: today, hour: 9),
        ],
        upcoming: const [],
        completed: const [],
      ),
    );

    final tasks = snapshot['tasks']! as List<Map<String, String>>;
    expect(tasks.first['title'], 'Timed task');
    expect(tasks.last['timeLabel'], 'Any time');
  });
  test('snapshot lists earlier pending items first with their date', () {
    final today = date(2026, 11, 28);
    final snapshot = buildTodayWidgetSnapshot(
      today,
      DailyAgenda(
        overdue: const [],
        upcoming: [_item(id: 'today', title: 'Today', date: today, hour: 9)],
        completed: const [],
        carriedOver: [
          _item(id: 'earlier', title: 'Earlier', date: date(2026, 11, 25)),
        ],
      ),
    );

    final tasks = snapshot['tasks']! as List<Map<String, String>>;
    expect(snapshot['pendingCount'], 2);
    expect(tasks.map((task) => task['title']), ['Earlier', 'Today']);
    expect(tasks.first['timeLabel'], 'Nov 25');
  });
}

AgendaItem _item({
  required String id,
  required String title,
  required LocalDate date,
  int? hour,
  TaskStatus status = TaskStatus.pending,
}) {
  return AgendaItem(
    id: id,
    sourceId: id,
    sourceDate: date,
    title: title,
    kind: AgendaItemKind.oneOff,
    scheduledDate: date,
    scheduledTime: hour == null ? null : time(hour, 0),
    status: status,
    reminderEnabled: false,
  );
}
