import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';

import '../../core/date_utils.dart';
import '../../core/icon_map.dart';
import '../../core/money.dart';
import '../../core/theme.dart';
import '../../models/models.dart';
import '../../state/app_state.dart';
import '../transactions/transaction_editor_page.dart';

/// 记账地图：展示当前账本所有带位置（纬度/经度/位置名）的账单。
class MapPage extends StatefulWidget {
  const MapPage({super.key});

  @override
  State<MapPage> createState() => _MapPageState();
}

class _MapPageState extends State<MapPage> {
  bool _hasValidLocation(TransactionRecord t) {
    final lat = t.latitude;
    final lng = t.longitude;
    if (lat == null || lng == null || t.locationName == null) return false;
    if (lat < -90 || lat > 90 || lng < -180 || lng > 180) return false;
    return true;
  }

  @override
  Widget build(BuildContext context) {
    final app = context.watch<AppState>();
    final located =
        app.data.transactions
            .where(
              (t) =>
                  t.bookId == app.currentBookId &&
                  t.deletedAt == null &&
                  _hasValidLocation(t),
            )
            .toList()
          ..sort((a, b) => b.dateMs.compareTo(a.dateMs));

    if (located.isEmpty) {
      return Scaffold(
        appBar: AppBar(title: const Text('记账地图')),
        body: Center(
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(
                  Icons.location_off_outlined,
                  size: 56,
                  color: Colors.grey.shade400,
                ),
                const SizedBox(height: 12),
                const Text('还没有带位置的账单'),
                const SizedBox(height: 6),
                Text(
                  '在记账时添加位置标记后，这里会在地图上展示这条账单。',
                  textAlign: TextAlign.center,
                  style: TextStyle(color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
        ),
      );
    }

    var latSum = 0.0;
    var lngSum = 0.0;
    for (final t in located) {
      latSum += t.latitude!;
      lngSum += t.longitude!;
    }
    final center = LatLng(latSum / located.length, lngSum / located.length);

    final markers = <Marker>[];
    for (final tx in located) {
      final cat = app.categoryById(tx.categoryId);
      final color = cat != null ? Color(cat.color) : const Color(0xFF607D8B);
      final iconName =
          cat?.icon ?? (tx.isTransfer ? 'currency_exchange' : 'category');
      markers.add(
        Marker(
          point: LatLng(tx.latitude!, tx.longitude!),
          width: 42,
          height: 42,
          child: GestureDetector(
            onTap: () => _showTransactionSheet(context, tx),
            child: Container(
              decoration: BoxDecoration(
                color: color,
                shape: BoxShape.circle,
                border: Border.all(color: Colors.white, width: 2),
                boxShadow: const [
                  BoxShadow(
                    color: Colors.black26,
                    blurRadius: 4,
                    offset: Offset(0, 2),
                  ),
                ],
              ),
              child: Icon(iconFor(iconName), color: Colors.white, size: 20),
            ),
          ),
        ),
      );
    }

    return Scaffold(
      appBar: AppBar(title: const Text('记账地图')),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
            child: Row(
              children: [
                const Icon(Icons.location_on_outlined, size: 18),
                const SizedBox(width: 6),
                Text(
                  '共 ${located.length} 条位置账单',
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
                const Spacer(),
                Text(
                  app.currentBook.name,
                  style: TextStyle(fontSize: 12, color: Colors.grey.shade600),
                ),
              ],
            ),
          ),
          Expanded(
            child: FlutterMap(
              key: ValueKey('map-${app.currentBookId}-${located.length}'),
              options: MapOptions(
                initialCenter: center,
                initialZoom: located.length == 1 ? 15 : 12,
              ),
              children: [
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  userAgentPackageName: 'com.gostraight.icost_clone',
                  errorTileCallback: (tile, error, stackTrace) {},
                ),
                MarkerLayer(markers: markers),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Color _amountColor(TransactionRecord tx) => switch (tx.type) {
    TxType.expense => kExpenseColor,
    TxType.income => kIncomeColor,
    TxType.transfer => kTransferColor,
  };

  Widget _infoRow(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 4),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        SizedBox(
          width: 48,
          child: Text(
            label,
            style: TextStyle(fontSize: 13, color: Colors.grey.shade600),
          ),
        ),
        Expanded(child: Text(value, style: const TextStyle(fontSize: 13))),
      ],
    ),
  );

  Future<void> _showTransactionSheet(
    BuildContext context,
    TransactionRecord tx,
  ) async {
    final app = context.read<AppState>();
    final goEdit = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (ctx) {
        final categoryName = app.categoryDisplayName(tx);
        final date = formatDateTime(
          DateTime.fromMillisecondsSinceEpoch(tx.dateMs),
        );
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        formatMoney(tx.amountCents, currency: tx.currency),
                        style: TextStyle(
                          fontSize: 26,
                          fontWeight: FontWeight.w700,
                          color: _amountColor(tx),
                        ),
                      ),
                    ),
                    Text(
                      tx.type.label,
                      style: TextStyle(
                        fontSize: 13,
                        color: Colors.grey.shade600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                _infoRow('分类', categoryName),
                _infoRow('备注', tx.note.isEmpty ? '—' : tx.note),
                _infoRow('时间', date),
                _infoRow('位置', tx.locationName ?? '—'),
                const SizedBox(height: 12),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => Navigator.of(ctx).pop(true),
                    icon: const Icon(Icons.edit_outlined),
                    label: const Text('查看 / 编辑账单'),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
    if (goEdit == true && context.mounted) {
      await Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => TransactionEditorPage(initial: tx)),
      );
    }
  }
}
