import 'dart:async';

import 'package:material_ui/material_ui.dart';

/// A route owns its cover until its overlay entries have actually gone away.
/// Nested opaque pages occupy only the body after their transition settles.
class BannerGuard extends ValueNotifier<bool> {
  BannerGuard() : super(false);
  final _covers = <Object>{};
  final _closing = <Future<dynamic>>{};
  bool attached = false;
  bool keyboard = false;

  void _cover(Object owner, bool hide) {
    if (hide) {
      _covers.add(owner);
    } else {
      _covers.remove(owner);
    }
    value = _covers.isNotEmpty;
  }

  Future<bool> readyForAd() async {
    if (!attached) return true;
    if (_closing.isNotEmpty) {
      await Future.wait(_closing.toList());
    }
    // Even a warm native ad must wait for the platform view to detach.
    await WidgetsBinding.instance.endOfFrame;
    return attached && !value && !keyboard;
  }

  Future<T> system<T>(Future<T> Function() action) async {
    final token = Object();
    _cover(token, true);
    try {
      await WidgetsBinding.instance.endOfFrame;
      return await action();
    } finally {
      _cover(token, false);
    }
  }
}

class BannerScope extends InheritedWidget {
  const BannerScope({super.key, required this.guard, required super.child});
  final BannerGuard? guard;
  static Future<T> system<T>(
    BuildContext context,
    Future<T> Function() action,
  ) {
    final guard = context.getInheritedWidgetOfExactType<BannerScope>()?.guard;
    return guard == null ? action() : guard.system(action);
  }

  @override
  bool updateShouldNotify(BannerScope oldWidget) => guard != oldWidget.guard;
}

class BannerObserver extends NavigatorObserver {
  BannerObserver(this.guard, {this.nested = false});
  final BannerGuard guard;
  final bool nested;
  final _routes = <Route<dynamic>>{};

  void _enter(Route<dynamic> route) {
    if (!_routes.add(route)) return;
    guard._cover(route, true);
    if (route is TransitionRoute<dynamic>) {
      if (nested && route.opaque) {
        void changed(AnimationStatus status) {
          if (_routes.contains(route)) {
            guard._cover(route, status != AnimationStatus.completed);
          }
        }

        route.animation?.addStatusListener(changed);
        if (route.animation?.isCompleted == true) guard._cover(route, false);
      }
      route.completed.whenComplete(() {
        guard._closing.remove(route.completed);
        _routes.remove(route);
        guard._cover(route, false);
      });
    }
  }

  void _exit(Route<dynamic> route) {
    if (!_routes.contains(route)) return;
    if (route is TransitionRoute<dynamic>) {
      guard._closing.add(route.completed);
      guard._cover(route, true);
    } else {
      _routes.remove(route);
      guard._cover(route, false);
    }
  }

  @override
  void didPush(Route<dynamic> route, Route<dynamic>? previousRoute) {
    if (previousRoute != null) _enter(route);
  }

  @override
  void didPop(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _exit(route);
  @override
  void didRemove(Route<dynamic> route, Route<dynamic>? previousRoute) =>
      _exit(route);
  @override
  void didReplace({Route<dynamic>? newRoute, Route<dynamic>? oldRoute}) {
    if (oldRoute != null && _routes.contains(oldRoute)) {
      _exit(oldRoute);
      if (newRoute != null) _enter(newRoute);
    }
  }
}
