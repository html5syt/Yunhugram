import 'package:flutter/widgets.dart';

import '../../app/controller.dart';
import '../../core/client.dart';
import '../../l10n/strings.dart';
import '../../ui/controls/detail_row.dart';
import '../../ui/load_state.dart';
import '../../ui/controls/section_row.dart';
import '../../ui/theme/theme.dart';
import 'subpage.dart';

enum ProfileActivity {
  membership('getMembership'),
  coinStore('getCoinStore'),
  taskCenter('getCoinTasks');

  const ProfileActivity(this.command);
  final String command;
}

/// 会员和金币页面共用资料子页与加载状态，交易留在云湖官方客户端。
class ProfileActivityPage extends StatefulWidget {
  const ProfileActivityPage({
    required this.app,
    required this.strings,
    required this.activity,
    this.embedded = false,
    super.key,
  });

  final AppController app;
  final Strings strings;
  final ProfileActivity activity;
  final bool embedded;

  @override
  State<ProfileActivityPage> createState() => _ProfileActivityPageState();
}

class _ProfileActivityPageState extends State<ProfileActivityPage> {
  late Future<Map<String, dynamic>> _data = _load();
  Strings get s => widget.strings;

  Future<Map<String, dynamic>> _load() =>
      widget.app.client!.request(widget.activity.command);

  Iterable<Map<String, dynamic>> _items(
    Map<String, dynamic> data,
    String key,
  ) => (data[key] as List? ?? const []).whereType<Map<String, dynamic>>();

  String _price(Object? value, {String prefix = ''}) =>
      value is num ? '$prefix$value' : '';

  List<Widget> _rows(Map<String, dynamic> data) => switch (widget.activity) {
    ProfileActivity.membership => [
      if (_items(data, 'plans').isNotEmpty) ...[
        TgSectionRow(title: s('membershipPlans')),
        for (final plan in _items(data, 'plans'))
          TgDetailRow(
            title: '${plan['name']}',
            subtitle: [
              plan['description'],
              _price(plan['price'], prefix: '¥'),
            ].where((part) => part != null && part != '').join('  '),
            divider: true,
          ),
      ],
      if (_items(data, 'benefits').isNotEmpty) ...[
        TgSectionRow(title: s('membershipBenefits')),
        for (final benefit in _items(data, 'benefits'))
          TgDetailRow(
            title: '${benefit['name']}',
            subtitle: switch (benefit['description']) {
              final String value => value,
              _ => null,
            },
            onTap: _details(benefit),
            divider: true,
          ),
      ],
    ],
    ProfileActivity.coinStore => [
      for (final product in _items(data, 'products'))
        TgDetailRow(
          title: '${product['name']}',
          subtitle: [
            if (product['price'] case final num price) '$price ${s('coins')}',
            if (product['priceVip'] case final num price when price > 0)
              '${s('coinMemberPrice')} $price',
            if (product['stock'] case final num stock)
              '${s('coinStock')} $stock',
          ].join('  '),
          onTap: _details(product),
          divider: true,
        ),
    ],
    ProfileActivity.taskCenter => [
      for (final (key, title, status) in const [
        ('avatarEditNumber', 'taskPhoto', true),
        ('nicknameEditNumber', 'taskName', true),
        ('adsWatchNumber', 'taskAds', false),
        ('raffleTimes', 'taskDraws', false),
      ])
        if (data[key] case final int value)
          TgDetailRow(
            title: s(title),
            subtitle: status
                ? s(value > 0 ? 'taskDone' : 'taskPending')
                : '$value',
            divider: true,
          ),
    ],
  };

  VoidCallback? _details(Map<String, dynamic> item) {
    final description = item['description'];
    if (description is! String || description.trim().isEmpty) return null;
    return () => openProfilePage<void>(
      context,
      widget.app,
      (context) => ProfileSubpage(
        title: '${item['name']}',
        strings: s,
        body: ListView(
          padding: const EdgeInsets.all(23),
          children: [
            Text(
              description,
              style: Tg.text(16, color: TgTheme.of(context).primaryText),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final palette = TgTheme.of(context);
    final body = FutureBuilder(
        future: _data,
        builder: (context, snapshot) {
          final rows = _rows(snapshot.data ?? const {});
          final error = snapshot.error;
          return LoadState(
            strings: s,
            loading: snapshot.connectionState != ConnectionState.done,
            error: error is ClientError
                ? error.message
                : (error == null ? null : s('failed')),
            emptyLabel: 'noActivity',
            isEmpty: rows.isEmpty,
            onRetry: () => setState(() {
              _data = _load();
            }),
            palette: palette,
            child: ListView.builder(
              itemCount:
                  rows.length +
                  (widget.activity == ProfileActivity.taskCenter ? 0 : 1),
              itemBuilder: (context, i) => i < rows.length
                  ? rows[i]
                  : Padding(
                      padding: const EdgeInsets.all(23),
                      child: Text(
                        s('yunhuPurchases'),
                        style: Tg.text(14, color: palette.secondaryText),
                      ),
                    ),
            ),
          );
        },
      );
    if (widget.embedded) return body;
    return ProfileSubpage(
      title: s(widget.activity.name),
      strings: s,
      body: body,
    );
  }
}
