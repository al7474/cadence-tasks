import 'package:cadence_tasks/app/providers.dart';
import 'package:cadence_tasks/core/domain/result.dart';
import 'package:cadence_tasks/features/routines/domain/recurrence_rule.dart';
import 'package:cadence_tasks/features/routines/domain/routine_template.dart';
import 'package:cadence_tasks/features/tasks/presentation/widgets/task_editor_sheet.dart';
// Keep compatibility with the declared Flutter 3.38.1 minimum.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

Future<void> openRoutineEditor(
  BuildContext context, {
  RoutineTemplate? routine,
}) async {
  await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    builder: (context) =>
        TaskEditorSheet(routine: routine, startAsRoutine: routine == null),
  );
}

Future<void> setRoutineEnabled(
  BuildContext context,
  WidgetRef ref,
  RoutineTemplate routine,
  bool enabled,
) async {
  final updated = RoutineTemplate.create(
    id: routine.id,
    title: routine.title,
    notes: routine.notes,
    startDate: routine.startDate,
    endDate: routine.endDate,
    targetTime: routine.targetTime,
    recurrence: routine.recurrence,
    reminderEnabled: routine.reminderEnabled,
    isEnabled: enabled,
    durationMinutes: routine.durationMinutes,
  );
  switch (updated) {
    case FailureResult<RoutineTemplate>(:final failure):
      _showMessage(context, failure.message);
    case Success<RoutineTemplate>(:final value):
      final result = await ref.read(routineRepositoryProvider).save(value);
      if (!context.mounted) {
        return;
      }
      switch (result) {
        case Success<Unit>():
          final notificationResult = await ref
              .read(reminderReconcilerProvider)
              .reconcile();
          if (!context.mounted) {
            return;
          }
          if (notificationResult case FailureResult<Unit>(:final failure)) {
            _showMessage(
              context,
              'Routine updated, but reminders could not be changed: '
              '${failure.message}',
            );
          }
        case FailureResult<Unit>(:final failure):
          _showMessage(context, failure.message);
      }
  }
}

Future<void> deleteRoutine(
  BuildContext context,
  WidgetRef ref,
  RoutineTemplate routine,
) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('Delete routine?'),
      content: Text(
        'Delete "${routine.title}"? Existing completion history will remain.',
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(false),
          child: const Text('Cancel'),
        ),
        FilledButton(
          onPressed: () => Navigator.of(context).pop(true),
          child: const Text('Delete'),
        ),
      ],
    ),
  );
  if (confirmed != true || !context.mounted) {
    return;
  }

  final result = await ref.read(routineRepositoryProvider).delete(routine.id);
  if (!context.mounted) {
    return;
  }
  switch (result) {
    case Success<Unit>():
      final notificationResult = await ref
          .read(notificationSchedulerProvider)
          .cancelRoutineReminders(routine.id);
      if (!context.mounted) {
        return;
      }
      if (notificationResult case FailureResult<Unit>(:final failure)) {
        _showMessage(
          context,
          'Routine deleted, but reminders could not be cancelled: '
          '${failure.message}',
        );
      }
    case FailureResult<Unit>(:final failure):
      _showMessage(context, failure.message);
  }
}

void _showMessage(BuildContext context, String message) {
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}

class RoutineCard extends StatelessWidget {
  const RoutineCard({
    super.key,
    required this.routine,
    required this.onTap,
    required this.onToggle,
    required this.onDelete,
  });

  final RoutineTemplate routine;
  final VoidCallback onTap;
  final ValueChanged<bool> onToggle;
  final VoidCallback onDelete;

  @override
  Widget build(BuildContext context) {
    final time = TimeOfDay(
      hour: routine.targetTime.hour,
      minute: routine.targetTime.minute,
    ).format(context);

    return Card(
      margin: const EdgeInsets.only(bottom: 10),
      child: ListTile(
        onTap: onTap,
        leading: CircleAvatar(
          child: Icon(routine.isEnabled ? Icons.repeat : Icons.pause),
        ),
        title: Text(routine.title),
        subtitle: Text(
          '$time · ${_recurrenceDescription(routine.recurrence, routine.startDate.day)}',
        ),
        trailing: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Switch(value: routine.isEnabled, onChanged: onToggle),
            PopupMenuButton<String>(
              tooltip: 'Routine actions',
              onSelected: (value) {
                if (value == 'delete') {
                  onDelete();
                } else if (value == 'edit') {
                  onTap();
                }
              },
              itemBuilder: (context) => const [
                PopupMenuItem(value: 'edit', child: Text('Edit')),
                PopupMenuItem(value: 'delete', child: Text('Delete')),
              ],
            ),
          ],
        ),
      ),
    );
  }

  static String _recurrenceDescription(
    RecurrenceRule recurrence,
    int startDay,
  ) {
    return switch (recurrence) {
      DailyRecurrence() => 'Every day',
      WeekdayRecurrence(:final weekdaysIso) => _weekdayDescription(weekdaysIso),
      IntervalRecurrence(:final intervalDays) =>
        'Every $intervalDays ${intervalDays == 1 ? 'day' : 'days'}',
      MonthlyRecurrence() => 'Monthly on day $startDay',
    };
  }

  static String _weekdayDescription(Set<int> weekdays) {
    const names = ['Mon', 'Tue', 'Wed', 'Thu', 'Fri', 'Sat', 'Sun'];
    final selected = [
      for (var index = 0; index < names.length; index++)
        if (weekdays.contains(index + 1)) names[index],
    ];
    return selected.join(', ');
  }
}
