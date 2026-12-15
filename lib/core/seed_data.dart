import '../models/models.dart';

import 'package:uuid/uuid.dart';

const _uuid = Uuid();

List<Category> buildDefaultCategories(String bookId, {DateTime? now}) {
  final ts = (now ?? DateTime.now()).millisecondsSinceEpoch;
  int order = 0;
  Category c(
    String name,
    TxType type,
    String icon,
    int color, {
    String? parentId,
    List<Category>? out,
  }) {
    final cat = Category(
      id: _uuid.v4(),
      bookId: bookId,
      parentId: parentId,
      name: name,
      type: type,
      icon: icon,
      color: color,
      sortOrder: order++,
      createdAt: ts,
      updatedAt: ts,
    );
    out?.add(cat);
    return cat;
  }

  final list = <Category>[];
  // 支出
  final food = c('餐饮', TxType.expense, 'restaurant', 0xFFFF7043, out: list);
  for (final n in ['早餐', '午餐', '晚餐', '外卖', '零食饮料']) {
    c(n, TxType.expense, 'fastfood', 0xFFFF7043, parentId: food.id, out: list);
  }
  final traffic = c(
    '交通',
    TxType.expense,
    'directions_bus',
    0xFF42A5F5,
    out: list,
  );
  for (final n in ['公交地铁', '打车', '加油', '停车']) {
    c(
      n,
      TxType.expense,
      'directions_bus',
      0xFF42A5F5,
      parentId: traffic.id,
      out: list,
    );
  }
  final shop = c('购物', TxType.expense, 'shopping_bag', 0xFFAB47BC, out: list);
  for (final n in ['日用品', '服饰', '数码', '美妆']) {
    c(
      n,
      TxType.expense,
      'shopping_bag',
      0xFFAB47BC,
      parentId: shop.id,
      out: list,
    );
  }
  final home = c('居家', TxType.expense, 'home', 0xFF26A69A, out: list);
  for (final n in ['房租', '水电', '物业', '家具']) {
    c(n, TxType.expense, 'home', 0xFF26A69A, parentId: home.id, out: list);
  }
  final fun = c('娱乐', TxType.expense, 'movie', 0xFF7E57C2, out: list);
  for (final n in ['电影', '游戏', '旅行', '运动']) {
    c(n, TxType.expense, 'movie', 0xFF7E57C2, parentId: fun.id, out: list);
  }
  final med = c(
    '医疗',
    TxType.expense,
    'medical_services',
    0xFFEF5350,
    out: list,
  );
  for (final n in ['药品', '门诊', '体检']) {
    c(n, TxType.expense, 'medication', 0xFFEF5350, parentId: med.id, out: list);
  }
  final edu = c('教育', TxType.expense, 'school', 0xFF5C6BC0, out: list);
  for (final n in ['书籍', '课程']) {
    c(n, TxType.expense, 'menu_book', 0xFF5C6BC0, parentId: edu.id, out: list);
  }
  final tel = c('通讯', TxType.expense, 'phone_android', 0xFF29B6F6, out: list);
  for (final n in ['话费', '宽带']) {
    c(n, TxType.expense, 'wifi', 0xFF29B6F6, parentId: tel.id, out: list);
  }
  final gift = c('人情', TxType.expense, 'card_giftcard', 0xFFEC407A, out: list);
  for (final n in ['礼物', '红包']) {
    c(n, TxType.expense, 'redeem', 0xFFEC407A, parentId: gift.id, out: list);
  }
  c('其他', TxType.expense, 'more_horiz', 0xFF78909C, out: list);

  // 收入
  c('工资', TxType.income, 'work', 0xFF43A047, out: list);
  c('奖金', TxType.income, 'celebration', 0xFFFB8C00, out: list);
  c('兼职', TxType.income, 'work', 0xFF00897B, out: list);
  c('理财', TxType.income, 'trending_up', 0xFF1E88E5, out: list);
  c('红包', TxType.income, 'redeem', 0xFFE53935, out: list);
  c('退款', TxType.income, 'receipt_long', 0xFF8E24AA, out: list);
  c('报销', TxType.income, 'receipt_long', 0xFF3949AB, out: list);
  c('其他', TxType.income, 'more_horiz', 0xFF78909C, out: list);
  return list;
}

List<Account> buildDefaultAccounts(
  String bookId,
  String currency, {
  DateTime? now,
}) {
  final ts = (now ?? DateTime.now()).millisecondsSinceEpoch;
  return [
    Account(
      id: _uuid.v4(),
      bookId: bookId,
      name: '现金',
      type: AccountType.cash,
      currency: currency,
      icon: 'payments',
      color: 0xFF43A047,
      sortOrder: 0,
      createdAt: ts,
      updatedAt: ts,
    ),
    Account(
      id: _uuid.v4(),
      bookId: bookId,
      name: '支付宝',
      type: AccountType.debit,
      currency: currency,
      icon: 'account_balance_wallet',
      color: 0xFF1677FF,
      sortOrder: 1,
      createdAt: ts,
      updatedAt: ts,
    ),
    Account(
      id: _uuid.v4(),
      bookId: bookId,
      name: '微信钱包',
      type: AccountType.debit,
      currency: currency,
      icon: 'account_balance_wallet',
      color: 0xFF07C160,
      sortOrder: 2,
      createdAt: ts,
      updatedAt: ts,
    ),
    Account(
      id: _uuid.v4(),
      bookId: bookId,
      name: '银行卡',
      type: AccountType.debit,
      currency: currency,
      icon: 'credit_card',
      color: 0xFF5C6BC0,
      sortOrder: 3,
      createdAt: ts,
      updatedAt: ts,
    ),
  ];
}

/// 关键词 -> 一级分类名（用于智能识别）
const Map<String, List<String>> kCategoryKeywords = {
  '餐饮': [
    '餐',
    '饭',
    '早餐',
    '午餐',
    '晚餐',
    '夜宵',
    '外卖',
    '美团',
    '饿了么',
    '麦当劳',
    '肯德基',
    'KFC',
    '星巴克',
    '瑞幸',
    '奶茶',
    '咖啡',
    '烧烤',
    '火锅',
    '麻辣烫',
    '面馆',
    '食',
    '零食',
    '水果',
    '超市',
    '菜市场',
    '盒马',
    '叮咚',
    '美团买菜',
  ],
  '交通': [
    '滴滴',
    '出租',
    '打车',
    '地铁',
    '公交',
    '高铁',
    '火车',
    '机票',
    '航空',
    '加油',
    '停车',
    'ETC',
    '共享单车',
    '哈啰',
  ],
  '购物': [
    '淘宝',
    '天猫',
    '京东',
    '拼多多',
    '唯品会',
    '购物',
    '商城',
    '衣服',
    '鞋',
    '数码',
    '手机',
    '电脑',
    '美妆',
    '超市',
  ],
  '居家': ['房租', '物业', '水费', '电费', '燃气', '煤气', '宽带', '家具', '宜家', '日用'],
  '娱乐': [
    '电影',
    '影院',
    '游戏',
    'Steam',
    '视频',
    '会员',
    'KTV',
    '旅游',
    '酒店',
    '运动',
    '健身',
    '演出',
    '门票',
  ],
  '医疗': ['医院', '药', '门诊', '挂号', '体检', '医疗', '诊所', '牙科'],
  '教育': ['书', '课程', '学费', '培训', '教育', '考试', '报名'],
  '通讯': ['话费', '流量', '移动', '联通', '电信', '宽带', '充值'],
  '人情': ['礼物', '红包', '礼金', '鲜花', '请客', '份子'],
};

const Map<String, List<String>> kIncomeCategoryKeywords = {
  '工资': ['工资', '薪资', '薪水', '发薪'],
  '奖金': ['奖金', '年终奖', '绩效'],
  '兼职': ['兼职', '稿费', '外快'],
  '理财': ['利息', '收益', '理财', '分红', '基金', '股票'],
  '红包': ['红包', '礼金'],
  '退款': ['退款', '退回', '返现'],
  '报销': ['报销'],
};
