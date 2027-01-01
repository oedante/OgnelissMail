// Области нажатия на экране — в точках экрана, после уменьшения всего
// интерфейса (UiZoom): то, что достаётся пальцу, а не размер виджета.
import 'package:flutter/semantics.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Кнопки меньше [min] точек экрана по ширине или высоте: «название 41x48».
/// Обрезанные краем прокрутки не считаются — до них долистывают.
List<String> smallTapTargets(WidgetTester t, {double min = 48}) {
  final dpr = t.view.devicePixelRatio;
  final out = <String>[];
  void visit(SemanticsNode n, Matrix4 parent, Rect? viewport) {
    final m = n.transform == null ? parent : parent.multiplied(n.transform!);
    final d = n.getSemanticsData();
    final px = MatrixUtils.transformRect(m, n.rect);
    final r = Rect.fromLTRB(px.left / dpr, px.top / dpr, px.right / dpr, px.bottom / dpr);
    if (!n.isMergedIntoParent &&
        !d.flagsCollection.isHidden &&
        (d.hasAction(SemanticsAction.tap) || d.hasAction(SemanticsAction.longPress))) {
      final cut = viewport != null &&
          (r.width < 4 || // край горизонтальной ленты
              r.top <= viewport.top + 0.5 ||
              r.bottom >= viewport.bottom - 0.5 ||
              r.left <= viewport.left - 0.5 ||
              r.right >= viewport.right + 0.5);
      // Часть переключателя (SegmentedButton): рисунок 40, нажимается и поле над и
      // под ним — диктору оно не сообщается.
      final low = d.flagsCollection.isInMutuallyExclusiveGroup ? 40.0 : min;
      if (!cut && (r.width < min - 0.1 || r.height < low - 0.1)) {
        final name = (d.label.isEmpty ? d.tooltip : d.label).split('\n').first;
        out.add('${d.flagsCollection.isTextField ? '[поле] ' : ''}$name ${r.width.toStringAsFixed(1)}x${r.height.toStringAsFixed(1)}');
      }
    }
    final scrolls = d.hasAction(SemanticsAction.scrollUp) ||
        d.hasAction(SemanticsAction.scrollDown) ||
        d.flagsCollection.hasImplicitScrolling;
    n.visitChildren((c) {
      visit(c, m, scrolls ? r : viewport);
      return true;
    });
  }

  visit(t.binding.renderViews.first.owner!.semanticsOwner!.rootSemanticsNode!, Matrix4.identity(), null);
  return out;
}
