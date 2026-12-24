import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/peers_view.dart';
import 'package:flutter_hbb/common/widgets/wald_ab.dart';
import 'package:flutter_hbb/common/widgets/wald_peer_search.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/state_model.dart';
import 'package:flutter_hbb/models/wald_online.dart';
import 'package:get/get.dart';

const _kRowHeight = 32.0;

/// Waldlust(DSK-04): 주소록 탭 왼쪽 브랜드 패널(가로 화면).
///
/// - 맨 위에 브랜드 찾기 칸. '전체'·'미지정'은 목록과 함께 밀려 올라가지 않게 위에 고정한다.
/// - 줄마다 켜진 수 / 전체 수(models/wald_online.dart). 아직 조회하지 못했으면 전체 수만.
/// - 기기가 없는 브랜드는 맨 아래 한 줄로 접는다(지금 고른 브랜드가 그 안에 있으면 펼친다).
class WaldAbBrandPanel extends StatefulWidget {
  const WaldAbBrandPanel({Key? key}) : super(key: key);

  @override
  State<WaldAbBrandPanel> createState() => _WaldAbBrandPanelState();
}

class _Brand {
  final String name;
  final String? guid;
  final List<Peer>? peers; // null = 아직 받지 않음
  _Brand(this.name, this.guid, this.peers);

  bool get pinned => guid == kWaldAllAbGuid || guid == kWaldUnassignedAbGuid;
  bool get empty => peers?.isEmpty == true;
}

class _WaldAbBrandPanelState extends State<WaldAbBrandPanel> {
  final _controller = TextEditingController();
  bool _showEmpty = false;
  Timer? _timer;

  @override
  void initState() {
    super.initState();
    void poll() =>
        WaldOnline.instance.poll(active: stateGlobal.isFocused.value);
    WidgetsBinding.instance.addPostFrameCallback((_) => poll());
    _timer = Timer.periodic(const Duration(seconds: 2), (_) => poll());
  }

  @override
  void dispose() {
    _timer?.cancel();
    _controller.dispose();
    super.dispose();
  }

  /// Obx 가 따라가도록 필요한 값을 build 안에서 모두 읽는다(지연 생성되는 목록은 추적하지 못한다).
  List<_Brand> _brands() {
    final names = gFFI.abModel.addressBookNames()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return names
        .map((e) => _Brand(
            e,
            waldAbGuid(e),
            waldAbPeerCount(e) == null
                ? null
                : gFFI.abModel.addressbooks[e]!.peers.toList()))
        .toList();
  }

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final brands = _brands();
      final current = gFFI.abModel.currentName.value;
      return ListenableBuilder(
        listenable: WaldOnline.instance,
        builder: (context, _) => _buildPanel(brands, current),
      );
    });
  }

  Widget _buildPanel(List<_Brand> brands, String current) {
    final query = _controller.text.trim().toLowerCase();
    Widget row(_Brand b) => _BrandRow(brand: b, selected: b.name == current);

    if (query.isNotEmpty) {
      final found = brands
          .where((b) =>
              gFFI.abModel.translatedName(b.name).toLowerCase().contains(query))
          .toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _buildFind(onSubmitted: () {
            if (found.isNotEmpty) waldSelectBrand(found.first.name);
          }),
          Expanded(
            child: found.isEmpty
                ? Align(
                    alignment: Alignment.topCenter,
                    child: Text(translate('wald-find-brand-empty'),
                            style: const TextStyle(
                                fontSize: 12, color: WaldPalette.neutral500))
                        .marginOnly(top: 12))
                : ListView(children: found.map(row).toList()),
          ),
        ],
      );
    }

    final all = brands.where((b) => b.guid == kWaldAllAbGuid);
    final unassigned = brands.where((b) => b.guid == kWaldUnassignedAbGuid);
    final rest = brands.where((b) => !b.pinned && !b.empty);
    final empty = brands.where((b) => !b.pinned && b.empty).toList();
    final showEmpty = _showEmpty || empty.any((b) => b.name == current);
    final pinned = [...all, ...unassigned];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _buildFind(),
        ...pinned.map(row),
        if (pinned.isNotEmpty)
          const Divider(height: 1, color: WaldPalette.neutral200)
              .marginSymmetric(horizontal: 12, vertical: 5),
        Expanded(
          child: ListView(children: [
            ...rest.map(row),
            if (empty.isNotEmpty) _buildEmptyToggle(empty.length, showEmpty),
            if (showEmpty) ...empty.map(row),
            const SizedBox(height: 6),
          ]),
        ),
      ],
    );
  }

  Widget _buildFind({VoidCallback? onSubmitted}) {
    const border = OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(WaldSize.radius)),
        borderSide: BorderSide(color: WaldPalette.neutral300));
    return SizedBox(
      height: 30,
      child: TextField(
        controller: _controller,
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => onSubmitted?.call(),
        maxLines: 1,
        textAlignVertical: TextAlignVertical.center,
        style: const TextStyle(fontSize: 12.5),
        decoration: InputDecoration(
          filled: false,
          isDense: true,
          contentPadding: const EdgeInsets.symmetric(vertical: 6),
          hintText: translate('wald-find-brand'),
          hintStyle:
              const TextStyle(fontSize: 12.5, color: WaldPalette.neutral400),
          prefixIcon: Icon(waldIcon(Icons.search_rounded),
              size: 14, color: WaldPalette.neutral500),
          prefixIconConstraints:
              const BoxConstraints(minWidth: 30, minHeight: 28),
          suffixIcon: _controller.text.isEmpty
              ? null
              : Tooltip(
                  message: translate('wald-search-clear'),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(WaldSize.radius),
                    onTap: () => setState(() => _controller.clear()),
                    child: Icon(waldIcon(Icons.close),
                        size: 14, color: WaldPalette.neutral500),
                  ),
                ),
          suffixIconConstraints:
              const BoxConstraints(minWidth: 26, minHeight: 28),
          enabledBorder: border,
          focusedBorder: border.copyWith(
              borderSide: const BorderSide(color: WaldPalette.neutral900)),
        ),
      ).workaroundFreezeLinuxMint(),
    ).marginOnly(left: 8, right: 8, top: 8, bottom: 6);
  }

  Widget _buildEmptyToggle(int count, bool open) {
    const color = WaldPalette.neutral400;
    return InkWell(
      borderRadius: BorderRadius.circular(WaldSize.radius),
      onTap: () => setState(() => _showEmpty = !open),
      child: SizedBox(
        height: _kRowHeight,
        child: Row(children: [
          Expanded(
              child: waldEllipsisText(translate('wald-empty-brands-{$count}'),
                  const TextStyle(fontSize: 13, color: color))),
          Icon(waldIcon(open ? Icons.expand_less : Icons.expand_more),
              size: 14, color: color),
        ]).marginSymmetric(horizontal: 10),
      ),
    ).marginSymmetric(horizontal: 8);
  }
}

class _BrandRow extends StatelessWidget {
  final _Brand brand;
  final bool selected;
  const _BrandRow({required this.brand, required this.selected});

  @override
  Widget build(BuildContext context) {
    final wald = WaldColors.of(context);
    final fg = selected ? wald.primaryFg : null;
    final radius = BorderRadius.circular(WaldSize.radius);
    final peers = brand.peers;
    final online = peers == null ? null : WaldOnline.instance.count(peers);
    return InkWell(
      borderRadius: radius,
      onTap: () => waldSelectBrand(brand.name),
      child: Container(
        height: _kRowHeight,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        decoration: BoxDecoration(
            color: selected ? wald.primaryBg : null, borderRadius: radius),
        child: Row(children: [
          if (brand.guid == kWaldAllAbGuid)
            Icon(waldIcon(Icons.apps_rounded),
                    color: fg ?? MyTheme.accent, size: WaldSize.iconSm)
                .marginOnly(right: 7),
          Expanded(
              child: waldEllipsisText(gFFI.abModel.translatedName(brand.name),
                  TextStyle(fontSize: 14, color: fg))),
          if (peers != null)
            Text(
              online == null || peers.isEmpty
                  ? '${peers.length}'
                  : '$online / ${peers.length}',
              style: TextStyle(
                  fontSize: 12,
                  color: selected
                      ? WaldPalette.neutral300
                      : WaldPalette.neutral500),
            ).marginOnly(left: 6),
        ]),
      ),
    ).marginOnly(left: 8, right: 8, bottom: 1);
  }
}

/// 주소록 목록 위 한 줄 — 전체(검색 중에는 결과)·켜짐·꺼짐 칩을 누르면 목록이 걸러지고, 오른쪽은 정렬.
class WaldAbFilterBar extends StatelessWidget {
  const WaldAbFilterBar({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final searching = peerSearchText.value.trim().isNotEmpty;
      final filter = waldOnlineFilter.value;
      return ListenableBuilder(
        listenable: gFFI.abModel.peersModel,
        builder: (context, _) {
          final (total, online) = waldAbSearchCounts();
          return Row(children: [
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: Row(children: [
                  _chip(
                      context,
                      kWaldFilterAll,
                      filter,
                      searching
                          ? translate('wald-results-{$total}')
                          : '${translate('Total')} $total'),
                  _chip(context, kWaldFilterOn, filter,
                      '${translate('Active')} $online',
                      dot: true),
                  _chip(context, kWaldFilterOff, filter,
                      '${translate('Inactive')} ${total - online}',
                      dot: false),
                ]),
              ),
            ),
            const WaldPeerSortButton(),
          ]);
        },
      );
    }).marginOnly(right: 12, bottom: 6);
  }

  Widget _chip(BuildContext context, String value, String current, String label,
      {bool? dot}) {
    final wald = WaldColors.of(context);
    final on = value == current;
    const radius = BorderRadius.all(Radius.circular(14));
    return InkWell(
      borderRadius: radius,
      onTap: () => waldOnlineFilter.value = value,
      child: Container(
        height: 28,
        padding: const EdgeInsets.symmetric(horizontal: 11),
        decoration: BoxDecoration(
          color: on ? wald.primaryBg : null,
          borderRadius: radius,
          border:
              Border.all(color: on ? wald.primaryBg : WaldPalette.neutral200),
        ),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (dot != null) waldOnlineDot(dot).marginOnly(right: 6),
          Text(label,
              style:
                  TextStyle(fontSize: 12.5, color: on ? wald.primaryFg : null)),
        ]),
      ),
    ).marginOnly(right: 6);
  }
}
