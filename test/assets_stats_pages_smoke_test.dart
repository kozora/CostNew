import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:icost_clone/features/assets/assets_page.dart';
import 'package:icost_clone/features/budgets/budgets_page.dart';
import 'package:icost_clone/features/currencies/currencies_page.dart';
import 'package:icost_clone/features/map/map_page.dart';
import 'package:icost_clone/features/stats/stats_page.dart';
import 'package:icost_clone/models/models.dart';
import 'package:icost_clone/state/app_state.dart';

AppState _emptyState() {
  final app = AppState();
  app.data = AppData.empty();
  app.currentBookId = '';
  return app;
}

Widget _wrap(AppState app, Widget child) =>
    ChangeNotifierProvider<AppState>.value(
      value: app,
      child: MaterialApp(home: child),
    );

void main() {
  testWidgets('AssetsPage 空账本可渲染', (tester) async {
    await tester.pumpWidget(_wrap(_emptyState(), const AssetsPage()));
    await tester.pumpAndSettle();
    expect(find.text('净资产'), findsOneWidget);
    expect(find.text('总资产'), findsOneWidget);
    expect(find.text('总负债'), findsOneWidget);
    expect(find.text('显示隐藏账户'), findsOneWidget);
  });

  testWidgets('StatsPage 空账本可渲染', (tester) async {
    await tester.pumpWidget(_wrap(_emptyState(), const StatsPage()));
    await tester.pumpAndSettle();
    expect(find.text('统计'), findsOneWidget);
    expect(find.text('收入'), findsWidgets);
    expect(find.text('支出'), findsWidgets);
    expect(find.text('结余'), findsOneWidget);
  });

  testWidgets('BudgetsPage 空账本可渲染', (tester) async {
    await tester.pumpWidget(_wrap(_emptyState(), const BudgetsPage()));
    await tester.pumpAndSettle();
    expect(find.text('预算'), findsWidgets);
    expect(find.text('还没有预算'), findsOneWidget);
  });

  testWidgets('CurrenciesPage 可渲染', (tester) async {
    await tester.pumpWidget(_wrap(_emptyState(), const CurrenciesPage()));
    await tester.pumpAndSettle();
    expect(find.text('多币种与汇率'), findsOneWidget);
    expect(find.text('账本本位币'), findsOneWidget);
  });

  testWidgets('MapPage 空态可渲染', (tester) async {
    await tester.pumpWidget(_wrap(_emptyState(), const MapPage()));
    await tester.pumpAndSettle();
    expect(find.text('记账地图'), findsOneWidget);
    expect(find.text('还没有带位置的账单'), findsOneWidget);
  });

  test('模型引用可用', () {
    expect(AccountType.cash.label, '现金');
    expect(TxType.expense.label, '支出');
  });
}
