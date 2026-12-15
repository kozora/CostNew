import 'package:intl/intl.dart';

const Map<String, String> kCurrencySymbols = {
  'CNY': '¥',
  'USD': '\$',
  'EUR': '€',
  'JPY': '¥',
  'HKD': 'HK\$',
  'TWD': 'NT\$',
  'KRW': '₩',
  'GBP': '£',
  'MOP': 'MOP\$',
  'AUD': 'A\$',
  'THB': '฿',
  'CAD': 'C\$',
  'NZD': 'NZ\$',
  'SGD': 'S\$',
  'AED': 'د.إ',
  'MYR': 'RM',
  'INR': '₹',
  'IDR': 'Rp',
  'RUB': '₽',
  'PHP': '₱',
  'VND': '₫',
  'CHF': 'CHF',
  'TRY': '₺',
};

List<String> get kSupportedCurrencies => [
  'CNY',
  'USD',
  'EUR',
  'JPY',
  'TWD',
  'HKD',
  'KRW',
  'GBP',
  'MOP',
  'AUD',
  'THB',
  'CAD',
  'NZD',
  'SGD',
  'AED',
  'MYR',
  'INR',
  'IDR',
  'RUB',
  'BYN',
  'MMK',
  'PHP',
  'VND',
  'ARS',
  'PKR',
  'TRY',
  'CHF',
  'BDT',
  'RON',
  'SEK',
  'PLN',
  'UAH',
  'LAK',
  'NPR',
  'DKK',
  'NOK',
  'QAR',
  'EGP',
  'RSD',
  'MXN',
  'XAF',
  'HUF',
  'KES',
  'RWF',
  'NGN',
];

String currencySymbol(String currency) =>
    kCurrencySymbols[currency.toUpperCase()] ?? '$currency ';

final NumberFormat _moneyFormat = NumberFormat('#,##0.00', 'en_US');

/// 将分格式化为带符号金额，如 ¥1,234.56
String formatMoney(int cents, {String currency = 'CNY', bool symbol = true}) {
  final negative = cents < 0;
  final abs = cents.abs();
  final value = abs / 100.0;
  final s = _moneyFormat.format(value);
  final body = symbol ? '${currencySymbol(currency)}$s' : s;
  return negative ? '-$body' : body;
}

/// 不带符号的金额数字，如 1234.56
String formatAmountOnly(int cents, {bool trimZeros = false}) {
  final s = _moneyFormat.format(cents.abs() / 100.0);
  if (!trimZeros) return s;
  return s.contains('.') ? s.replaceFirst(RegExp(r'\.?0+$'), '') : s;
}

/// 解析金额字符串为分。失败返回 null。
/// 支持：1,234.56 / ¥1,234.56 / 1234.5元 / -12.3 / （12.3）/ 1,234
int? parseMoneyToCents(String? input, {bool allowNegative = false}) {
  if (input == null) return null;
  var s = input.trim();
  if (s.isEmpty) return null;
  var negative = false;
  if (s.startsWith('-') || s.startsWith('−')) {
    negative = true;
    s = s.substring(1).trim();
  } else if ((s.startsWith('(') && s.endsWith(')')) ||
      (s.startsWith('（') && s.endsWith('）'))) {
    negative = true;
    s = s.substring(1, s.length - 1).trim();
  }
  s = s.replaceAll(RegExp(r'[,\s，]'), '');
  s = s.replaceAll(RegExp(r'[¥￥$€£₩₽₱₫฿]'), '');
  s = s.replaceAll('元', '').replaceAll('人民币', '');
  if (s.endsWith('.')) s = s.substring(0, s.length - 1);
  if (!RegExp(r'^\d+(?:\.\d+)?$').hasMatch(s)) return null;
  final parts = s.split('.');
  final intPart = int.tryParse(parts[0]);
  if (intPart == null) return null;
  var frac = '00';
  if (parts.length > 1) {
    frac = parts[1];
    if (frac.length == 1) {
      frac = '${frac}0';
    } else if (frac.length == 2) {
      // ok
    } else {
      // 超过 2 位时四舍五入
      final d = double.tryParse('${parts[0]}.${frac}');
      if (d == null) return null;
      final cents = (d * 100).round();
      return negative && !allowNegative ? null : (negative ? -cents : cents);
    }
  }
  final cents = intPart * 100 + int.parse(frac);
  if (negative && !allowNegative) return null;
  return negative ? -cents : cents;
}

/// 解析可带正负号的金额，返回带符号的分
int? parseSignedMoneyToCents(String? input) {
  if (input == null) return null;
  final s = input.trim();
  if (s.isEmpty) return null;
  final neg = s.startsWith('-') || s.startsWith('−');
  final pos = s.startsWith('+');
  final core = (neg || pos) ? s.substring(1).trim() : s;
  final v = parseMoneyToCents(core);
  if (v == null) return null;
  return neg ? -v : v;
}

/// 浮点金额转换为分
int toCents(num yuan) => (yuan * 100).round();

double centsToYuan(int cents) => cents / 100.0;

/// 保留两位小数的字符串（用于编辑框）
String centsToEditable(int cents) {
  final negative = cents < 0;
  final abs = cents.abs();
  final s = '${abs ~/ 100}.${(abs % 100).toString().padLeft(2, '0')}';
  return negative ? '-$s' : s;
}
