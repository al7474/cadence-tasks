import 'package:cadence_tasks/features/agenda/domain/agenda_item.dart';

final class DailyAgenda {
  DailyAgenda({
    required List<AgendaItem> overdue,
    required List<AgendaItem> upcoming,
    required List<AgendaItem> completed,
    List<AgendaItem> missed = const [],
  }) : overdue = List<AgendaItem>.unmodifiable(overdue),
       upcoming = List<AgendaItem>.unmodifiable(upcoming),
       completed = List<AgendaItem>.unmodifiable(completed),
       missed = List<AgendaItem>.unmodifiable(missed);

  final List<AgendaItem> overdue;
  final List<AgendaItem> upcoming;
  final List<AgendaItem> completed;
  final List<AgendaItem> missed;

  bool get isEmpty =>
      overdue.isEmpty &&
      upcoming.isEmpty &&
      completed.isEmpty &&
      missed.isEmpty;
}
