import 'dart:math';

import 'package:material_ui/material_ui.dart';

const taskDueChoices = {
  'today': 'Сегодня',
  'tomorrow': 'Завтра',
  'calendar': 'Выбрать дату',
  'none': 'Снять срок',
};

/// Use the local year/month/day as a calendar tuple. Do not convert an
/// instant or add 24 hours across a clock change.
String taskDay(DateTime local, {int offset = 0}) => DateTime.utc(
  local.year,
  local.month,
  local.day + offset,
).toIso8601String().substring(0, 10);

/// Null cancels the command. An empty string explicitly clears the deadline.
Future<String?> pickTaskDue(
  BuildContext context,
  String command,
  String current,
  DateTime local,
) async {
  switch (command) {
    case 'none':
      return '';
    case 'today':
      return taskDay(local);
    case 'tomorrow':
      return taskDay(local, offset: 1);
    case 'calendar':
      final parsed = current.length == 10 ? DateTime.tryParse(current) : null;
      final old = parsed != null && taskDay(parsed) == current ? parsed : local;
      final date = await showDatePicker(
        context: context,
        initialDate: old,
        firstDate: DateTime(min(old.year, 1900)),
        lastDate: DateTime(max(old.year, 2200), 12, 31),
        helpText: 'Срок задачи',
        cancelText: 'Отмена',
        confirmText: 'Выбрать',
      );
      return date == null ? null : taskDay(date);
    default:
      return null;
  }
}
