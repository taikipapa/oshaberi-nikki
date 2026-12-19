import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

// Read the lazy grid's actual item keys without changing the scroll offset.
List<String> gridOrder(WidgetTester t) {
  final finder = find.byKey(const ValueKey('character-list'));
  final delegate =
      t.widget<GridView>(finder).childrenDelegate as SliverChildBuilderDelegate;
  final context = t.element(finder);
  return List.generate(delegate.childCount!, (index) {
    final key = delegate.builder(context, index)!.key as ValueKey<String>;
    return key.value.substring('character-card-'.length);
  });
}
