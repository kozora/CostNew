import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import 'package:icost_clone/features/map/map_page.dart';
import 'package:icost_clone/models/models.dart';
import 'package:icost_clone/state/app_state.dart';

AppState _mapState() {
  final app = AppState();
  app.data = AppData.empty();
  final now = DateTime.now();
  final ts = now.millisecondsSinceEpoch;
  app.data.books.add(
    Book(
      id: 'b1',
      name: '测试账本',
      currency: 'CNY',
      isDefault: true,
      createdAt: ts,
      updatedAt: ts,
    ),
  );
  app.data.categories.add(
    Category(
      id: 'c1',
      bookId: 'b1',
      name: '餐饮',
      type: TxType.expense,
      icon: 'restaurant',
      color: 0xFFFF7043,
      createdAt: ts,
      updatedAt: ts,
    ),
  );
  app.data.accounts.add(
    Account(
      id: 'a1',
      bookId: 'b1',
      name: '现金',
      type: AccountType.cash,
      currency: 'CNY',
      createdAt: ts,
      updatedAt: ts,
    ),
  );
  app.data.transactions.add(
    TransactionRecord(
      id: 't1',
      bookId: 'b1',
      type: TxType.expense,
      amountCents: 5000,
      categoryId: 'c1',
      accountId: 'a1',
      note: '午饭',
      dateMs: ts,
      createdAt: ts,
      updatedAt: ts,
      locationName: '外滩',
      latitude: 31.2397,
      longitude: 121.4998,
    ),
  );
  app.currentBookId = 'b1';
  return app;
}

void main() {
  testWidgets('MapPage 有位置账单可渲染并可点开底部弹窗', (tester) async {
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: _mapState(),
        child: const MaterialApp(home: MapPage()),
      ),
    );
    await tester.pump(const Duration(milliseconds: 200));
    expect(find.textContaining('条位置账单'), findsOneWidget);
    expect(find.byType(FlutterMap), findsOneWidget);
    await tester.tap(find.byIcon(Icons.restaurant).first);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('查看 / 编辑账单'), findsOneWidget);
    expect(find.text('外滩'), findsWidgets);
  });
}
