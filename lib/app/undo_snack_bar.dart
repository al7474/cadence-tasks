// Keep compatibility with the declared Flutter 3.38.1 minimum.
// ignore: deprecated_member_use
import 'package:flutter/material.dart';

/// Shows [message] with an Undo action that runs [onUndo].
void showUndoSnackBar(
  BuildContext context, {
  required String message,
  required VoidCallback onUndo,
}) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(
      SnackBar(
        content: Text(message),
        action: SnackBarAction(label: 'Undo', onPressed: onUndo),
        // SnackBars with an action persist by default in Flutter; turn that off
        // so the undo option disappears after [duration].
        persist: false,
        duration: const Duration(seconds: 4),
      ),
    );
}
