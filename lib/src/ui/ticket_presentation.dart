// lsicompapp imports material.dart in all of its pages; staying consistent.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../models/enums.dart';

const double ticketingWideBreakpoint = 900;

Color ticketPriorityColor(JobPriority priority) => switch (priority) {
      JobPriority.high => Colors.redAccent,
      JobPriority.medium => Colors.orangeAccent,
      JobPriority.low => Colors.green,
    };

// due dates are calendar days stored as UTC midnight
DateFormat ticketDayFormat() => DateFormat('MMM d, y');

String formatTicketTime(DateTime? time, {bool omitCurrentYear = false}) {
  if (time == null) return '—';
  final local = time.toLocal();
  final pattern = omitCurrentYear && local.year == DateTime.now().year ? 'MMM d, h:mm a' : 'MMM d, y, h:mm a';
  return DateFormat(pattern).format(local);
}
