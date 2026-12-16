import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:icost_clone/core/icon_map.dart';
import 'package:icost_clone/core/seed_data.dart';

void main() {
  test('图标选择器覆盖 kIconMap 的全部图标', () {
    expect(kSelectableIcons.toSet(), kIconMap.keys.toSet());
    expect(kSelectableIcons.length, kIconMap.length);
    expect(kSelectableIcons.toSet().length, kSelectableIcons.length);
  });

  test('默认分类与账户的图标都能在图标表中找到', () {
    for (final c in buildDefaultCategories('book-1')) {
      expect(
        kIconMap.containsKey(c.icon),
        isTrue,
        reason: 'category: ${c.name} (${c.icon})',
      );
    }
    for (final a in buildDefaultAccounts('book-1', 'CNY')) {
      expect(
        kIconMap.containsKey(a.icon),
        isTrue,
        reason: 'account: ${a.name} (${a.icon})',
      );
    }
    expect(kIconMap.containsKey('book'), isTrue);
    expect(kIconMap.containsKey('category'), isTrue);
    expect(kIconMap.containsKey('account_balance_wallet'), isTrue);
  });

  test('iconFor 支持别名、未知值回退与指定 fallback', () {
    expect(iconFor('food'), Icons.restaurant);
    expect(iconFor('cash'), Icons.payments);
    expect(iconFor('no_such_icon'), Icons.category);
    expect(iconFor(null), Icons.category);
    expect(iconFor('no_such_icon', fallback: 'book'), Icons.book);
  });

  test('Android/iOS 启动图标资源齐全', () {
    const androidRes = 'android/app/src/main/res';
    for (final density in ['mdpi', 'hdpi', 'xhdpi', 'xxhdpi', 'xxxhdpi']) {
      expect(
        File('$androidRes/mipmap-$density/ic_launcher.png').existsSync(),
        isTrue,
      );
      expect(
        File('$androidRes/mipmap-$density/ic_launcher_round.png').existsSync(),
        isTrue,
      );
      expect(
        File('$androidRes/mipmap-$density/ic_launcher_foreground.png')
            .existsSync(),
        isTrue,
      );
    }
    expect(
      File('$androidRes/mipmap-anydpi-v26/ic_launcher.xml').existsSync(),
      isTrue,
    );
    expect(
      File('$androidRes/mipmap-anydpi-v26/ic_launcher_round.xml').existsSync(),
      isTrue,
    );
    expect(
      File('$androidRes/drawable/ic_launcher_background.xml').existsSync(),
      isTrue,
    );
    expect(
      File(
        'ios/Runner/Assets.xcassets/AppIcon.appiconset/Icon-App-1024x1024@1x.png',
      ).existsSync(),
      isTrue,
    );
  });
}
