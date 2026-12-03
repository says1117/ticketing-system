import 'dart:async';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';

// Owns subscriptions that stay active for the lifetime of a ticketing view.
mixin LiveTicketingState<T extends StatefulWidget> on State<T> {
  final _subscriptions = <StreamSubscription<Object?>>[];

  void watchLive<V>(
    Stream<V> stream,
    void Function(V) update, {
    required VoidCallback onError,
  }) {
    _subscriptions.add(stream.listen((value) {
      if (mounted) setState(() => update(value));
    }, onError: (Object _) {
      if (mounted) setState(onError);
    }));
  }

  @override
  void dispose() {
    for (final subscription in _subscriptions) {
      unawaited(subscription.cancel());
    }
    super.dispose();
  }
}
