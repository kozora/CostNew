import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:icost_clone/core/money.dart';
import 'package:icost_clone/data/data_store.dart';
import 'package:icost_clone/services/exchange_rate_service.dart';
import 'package:icost_clone/state/app_state.dart';

Map<String, dynamic> _openErPayload() {
  final rates = <String, num>{};
  var i = 10;
  for (final code in kSupportedCurrencies) {
    if (code == 'CNY') continue;
    rates[code] = i++;
  }
  rates['USD'] = 0.5; // 1 CNY = 0.5 USD => 1 USD = 2 CNY
  return {
    'result': 'success',
    'base_code': 'CNY',
    'time_last_update_unix': 1700000000,
    'time_last_update_utc': 'Tue, 14 Nov 2023 22:13:20 +0000',
    'rates': rates,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('parseOpenErApi 反转为 1 外币 = ? CNY 并带更新时间', () {
    final q = ExchangeRateService.parseOpenErApi(_openErPayload());
    expect(q.ratesToCny['USD'], closeTo(2.0, 1e-9));
    expect(q.ratesToCny['CNY'], 1.0);
    expect(q.ratesToCny.length, greaterThan(10));
    expect(q.source, 'open.er-api.com');
    expect(q.updatedAt.millisecondsSinceEpoch, 1700000000 * 1000);
  });

  test('parseFrankfurter 可解析备用接口', () {
    final q = ExchangeRateService.parseFrankfurter({
      'base': 'CNY',
      'date': '2026-12-15',
      'rates': {
        'USD': 0.2,
        'EUR': 0.5,
        'JPY': 20.0,
        'HKD': 1.1,
        'GBP': 0.1,
        'AUD': 0.2,
        'CAD': 0.2,
        'SGD': 0.2,
        'KRW': 200.0,
        'THB': 5.0,
        'MYR': 0.6,
      },
    });
    expect(q.source, 'frankfurter.dev');
    expect(q.ratesToCny['USD'], closeTo(5.0, 1e-9));
    expect(q.ratesToCny['CNY'], 1.0);
  });

  test('fetchLatest 走主接口', () async {
    var called = '';
    final client = MockClient((req) async {
      called = req.url.toString();
      return http.Response(jsonEncode(_openErPayload()), 200);
    });
    final q = await ExchangeRateService(client: client).fetchLatest();
    expect(called, ExchangeRateService.openErApiUrl);
    expect(q.source, 'open.er-api.com');
  });

  test('fetchLatest 主接口失败时回退 Frankfurter', () async {
    final client = MockClient((req) async {
      if (req.url.toString().contains('open.er-api.com')) {
        return http.Response('down', 503);
      }
      return http.Response(
        jsonEncode({
          'base': 'CNY',
          'date': '2026-12-15',
          'rates': {
            'USD': 0.2,
            'EUR': 0.5,
            'JPY': 20.0,
            'HKD': 1.1,
            'GBP': 0.1,
            'AUD': 0.2,
            'CAD': 0.2,
            'SGD': 0.2,
            'KRW': 200.0,
            'THB': 5.0,
            'MYR': 0.6,
          },
        }),
        200,
      );
    });
    final q = await ExchangeRateService(client: client).fetchLatest();
    expect(q.source, 'frankfurter.dev');
  });

  test('AppState.refreshCurrencyRates 写回汇率并记录更新时间', () async {
    SharedPreferences.setMockInitialValues({});
    final app = AppState();
    await app.init(store: MemoryDataStore());
    final client = MockClient(
      (req) async => http.Response(jsonEncode(_openErPayload()), 200),
    );
    final before = app.data.currencyRatesToCny['USD'];
    final q = await app.refreshCurrencyRates(
      service: ExchangeRateService(client: client),
    );
    expect(app.data.currencyRatesToCny['USD'], closeTo(2.0, 1e-9));
    expect(app.data.currencyRatesToCny['USD'], isNot(before));
    expect(
      app.settings.currencyRatesUpdatedAt,
      q.updatedAt.millisecondsSinceEpoch,
    );
    expect(app.settings.currencyRatesSource, 'open.er-api.com');
  });

  test('setCurrencyRate 拒绝 NaN / Infinity', () async {
    SharedPreferences.setMockInitialValues({});
    final app = AppState();
    await app.init(store: MemoryDataStore());
    final before = app.data.currencyRatesToCny['USD'];
    app.setCurrencyRate('USD', double.nan);
    app.setCurrencyRate('USD', double.infinity);
    expect(app.data.currencyRatesToCny['USD'], before);
    app.setCurrencyRate('USD', 7.0);
    expect(app.data.currencyRatesToCny['USD'], 7.0);
  });
}
