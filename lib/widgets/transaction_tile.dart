import 'package:flutter/material.dart';
import 'package:provider/provider.dart';

import '../core/date_utils.dart';
import '../core/icon_map.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../models/models.dart';
import '../state/app_state.dart';

/// 账单金额前缀：支出 -、收入 +、转账无前缀。
String transactionAmountPrefix(TxType type) => switch (type) {
  TxType.expense => '-',
  TxType.income => '+',
  TxType.transfer => '',
};

/// 账单金额颜色：支出红、收入绿、转账蓝。
Color transactionAmountColor(TxType type) => switch (type) {
  TxType.expense => kExpenseColor,
  TxType.income => kIncomeColor,
  TxType.transfer => kTransferColor,
};

/// 账单列表项。
class TransactionTile extends StatelessWidget {
  final TransactionRecord tx;
  final VoidCallback? onTap;
  final bool showBook;

  const TransactionTile({
    super.key,
    required this.tx,
    this.onTap,
    this.showBook = false,
  });

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final isTransfer = tx.type == TxType.transfer;
    final cat = app.categoryById(tx.categoryId);
    final sub = app.categoryById(tx.subCategoryId);
    final baseColor = isTransfer
        ? kTransferColor
        : Color((sub ?? cat)?.color ?? 0xFF607D8B);
    final icon = isTransfer ? Icons.swap_horiz : iconFor((sub ?? cat)?.icon);
    final title = isTransfer ? '转账' : app.categoryDisplayName(tx);
    final amountColor = transactionAmountColor(tx.type);

    final note = tx.note.trim();
    final merchant = (tx.merchant ?? '').trim();
    final descParts = <String>[];
    if (note.isNotEmpty) descParts.add(note);
    if (merchant.isNotEmpty && merchant != note) descParts.add(merchant);

    final accountText = isTransfer
        ? '${app.accountDisplayName(tx.fromAccountId)} → ${app.accountDisplayName(tx.toAccountId)}'
        : (tx.accountId == null ? '' : app.accountDisplayName(tx.accountId));
    final timeText = formatDateTime(
      DateTime.fromMillisecondsSinceEpoch(tx.dateMs),
    );
    final metaParts = <String>[
      if (accountText.isNotEmpty) accountText,
      timeText,
      if (showBook) (app.bookById(tx.bookId)?.name ?? '未知账本'),
    ];

    final badges = <Widget>[];
    if (tx.source == 'refund') {
      badges.add(_badge('退款', Colors.orange));
    }
    if (app.refundsFor(tx.id).isNotEmpty) {
      badges.add(_badge('已退款', Colors.orange));
    }
    if (tx.claimStatus == ClaimStatus.pending) {
      badges.add(_badge('待报销', Colors.blue));
    }
    if (tx.claimStatus == ClaimStatus.done) {
      badges.add(_badge('已报销', Colors.teal));
    }
    if (tx.installmentPlanId != null) {
      badges.add(_badge('分期', Colors.purple));
    }
    if (tx.recurringPlanId != null) {
      badges.add(_badge('周期', Colors.indigo));
    }
    if (tx.imagePaths.isNotEmpty) {
      badges.add(_badge('图 ${tx.imagePaths.length}', Colors.blueGrey));
    }
    if (tx.hasLocation) {
      badges.add(_badge('位置', Colors.green));
    }
    if (tx.isCombined) {
      badges.add(_badge('组合支付', Colors.deepOrange));
    }

    return Material(
      color: Colors.transparent,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 21,
                backgroundColor: baseColor.withValues(alpha: 0.14),
                child: Icon(icon, color: baseColor, size: 21),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                    if (descParts.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 2),
                        child: Text(
                          descParts.join(' · '),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: Theme.of(context).textTheme.bodyMedium,
                        ),
                      ),
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(
                        metaParts.join(' · '),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                    if (badges.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: badges,
                        ),
                      ),
                    if (tx.tags.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Wrap(
                          spacing: 4,
                          runSpacing: 4,
                          children: [
                            for (final tag in tx.tags)
                              Container(
                                padding: const EdgeInsets.symmetric(
                                  horizontal: 6,
                                  vertical: 2,
                                ),
                                decoration: BoxDecoration(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest,
                                  borderRadius: BorderRadius.circular(10),
                                ),
                                child: Text(
                                  '#$tag',
                                  style: Theme.of(context).textTheme.labelSmall,
                                ),
                              ),
                          ],
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Column(
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(
                    '${transactionAmountPrefix(tx.type)}${formatMoney(tx.amountCents, currency: tx.currency)}',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      color: amountColor,
                      fontWeight: FontWeight.w700,
                      letterSpacing: -0.2,
                    ),
                  ),
                  if (tx.discountCents > 0)
                    Text(
                      '优惠 -${formatMoney(tx.discountCents, currency: tx.currency)}',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                  if (tx.feeCents > 0)
                    Text(
                      '手续费 ${formatMoney(tx.feeCents, currency: tx.currency)}',
                      style: Theme.of(context).textTheme.labelSmall,
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _badge(String text, Color color) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 5, vertical: 1),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(text, style: TextStyle(fontSize: 10, color: color)),
    );
  }
}
