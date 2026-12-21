import 'dart:async';

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../channel/api.g.dart';
import 'apis.dart';

/// The one subscription to `TrawlEvents.events()`, shared by everything below.
class EventBus {
  EventBus(Stream<TrawlEvent> source) {
    _sub = source.listen((e) {
      // Only state-like events are kept for late listeners.
      if (e is SystemEvent || e is PageEvent) _last[e.runtimeType] = e;
      _controller.add(e);
    }, onError: _controller.addError);
  }

  late final StreamSubscription<TrawlEvent> _sub;
  final _controller = StreamController<TrawlEvent>.broadcast(sync: true);
  final _last = <Type, TrawlEvent>{};

  /// Events of one kind. With [replay] a late listener first gets the latest one, which
  /// suits state events (system, page) that Kotlin sends once on subscribe.
  Stream<T> of<T extends TrawlEvent>({bool replay = false}) => Stream<T>.multi((c) {
    if (replay && _last[T] != null) c.add(_last[T]! as T);
    final s = _controller.stream.where((e) => e is T).cast<T>().listen(c.add, onError: c.addError);
    c.onCancel = s.cancel;
  }, isBroadcast: true);

  Future<void> close() async {
    await _sub.cancel();
    await _controller.close();
  }
}

final eventBusProvider = Provider<EventBus>((ref) {
  final bus = EventBus(ref.watch(eventsApiProvider).events());
  ref.onDispose(bus.close);
  return bus;
});

StreamProvider<T> _eventProvider<T extends TrawlEvent>({bool replay = false}) =>
    StreamProvider<T>((ref) => ref.watch(eventBusProvider).of<T>(replay: replay));

/// Network, permissions, folder and space. Kotlin sends it on subscribe and on resume.
final systemStateProvider = StreamProvider<SystemState>(
  (ref) => ref.watch(eventBusProvider).of<SystemEvent>(replay: true).map((e) => e.state),
);

/// The browser page. Starts with `BrowserApi.state()`, then follows `PageEvent`.
final pageStateProvider = StreamProvider<PageState>((ref) async* {
  final bus = ref.watch(eventBusProvider);
  final events = bus.of<PageEvent>(replay: true);
  yield await ref.read(browserApiProvider).state();
  // ponytail: an event between state() and listen() is lost; the next one corrects it.
  yield* events.map((e) => e.state);
});

/// Permission, pop-up, other-app and download asks from the page. Listen with `ref.listen`.
final browserPromptProvider = _eventProvider<BrowserPromptEvent>();
final grabProvider = _eventProvider<GrabEvent>();
final speedTestProvider = _eventProvider<SpeedEvent>();

/// Short messages for a snack bar: an error id with its values.
final messageProvider = _eventProvider<MessageEvent>();

/// A link or shortcut that arrived while the app was open.
final launchEventProvider = _eventProvider<LaunchEvent>();

/// The action that started the app, read once at start.
final initialLaunchProvider = FutureProvider<LaunchAction?>((ref) => ref.read(systemApiProvider).takeLaunchAction());
