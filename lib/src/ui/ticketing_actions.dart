// ignore: deprecated_member_use
import 'package:flutter/material.dart';

import '../data/ticketing_repository.dart';

/// Returns the action's error message, or null on success.
Future<String?> ticketingActionError(Future<void> Function() action) async {
  try {
    await action();
    return null;
  } on TicketingException catch (error) {
    return error.message;
  } catch (_) {
    return 'Something went wrong. Check your connection and try again.';
  }
}

Future<String?> pickTicketingScholar(
  BuildContext context, {
  required String title,
  required Iterable<String> scholars,
  required String Function(String) nameOf,
  Key Function(String)? optionKey,
}) =>
    showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: Text(title),
        children: [
          for (final uid in scholars)
            SimpleDialogOption(
              key: optionKey?.call(uid),
              onPressed: () => Navigator.pop(context, uid),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(nameOf(uid)),
              ),
            ),
        ],
      ),
    );
