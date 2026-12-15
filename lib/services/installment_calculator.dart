import 'package:uuid/uuid.dart';

import '../core/date_utils.dart';
import '../models/models.dart';

const _uuid = Uuid();

int totalInterestCents(InstallmentPlan plan) {
  if (plan.feeTotalCents > 0) return plan.feeTotalCents;
  if (plan.annualRate <= 0 || plan.principalCents <= 0) return 0;
  return (plan.principalCents * plan.annualRate * plan.totalPeriods / 12)
      .round();
}

/// 生成分期计划表；差额全部纳入尾期，保证本金与利息合计精确。
List<InstallmentPeriod> buildInstallmentPeriods(
  InstallmentPlan plan, {
  String Function()? idGenerator,
}) {
  final n = plan.totalPeriods;
  if (n <= 0 || plan.principalCents <= 0) return const [];
  final interestTotal = totalInterestCents(plan);
  final principalBase = plan.principalCents ~/ n;
  final interestBase = interestTotal ~/ n;
  final principalRem = plan.principalCents - principalBase * n;
  final interestRem = interestTotal - interestBase * n;
  final first = DateTime.fromMillisecondsSinceEpoch(plan.startDateMs);
  final gen = idGenerator ?? () => _uuid.v4();
  final result = <InstallmentPeriod>[];
  for (var i = 0; i < n; i++) {
    final principalPart = principalBase + (i == n - 1 ? principalRem : 0);
    final interestPart = interestBase + (i == n - 1 ? interestRem : 0);
    final due = i == 0 ? first : addMonthsClamped(first, i);
    result.add(
      InstallmentPeriod(
        id: gen(),
        planId: plan.id,
        periodNo: i + 1,
        amountCents: principalPart + interestPart,
        principalPartCents: principalPart,
        interestPartCents: interestPart,
        dueDateMs: due.millisecondsSinceEpoch,
      ),
    );
  }
  return result;
}
