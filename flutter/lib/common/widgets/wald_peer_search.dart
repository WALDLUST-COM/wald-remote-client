import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/peers_view.dart';
import 'package:flutter_hbb/common/widgets/wald_ab.dart';
import 'package:flutter_hbb/common/widgets/wald_menu.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/models/peer_tab_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:get/get.dart';

/// Waldlust(DSK-04): 데스크탑 메인 화면의 기기 검색 — 늘 보이는 검색 칸, 일치 글자 표시, 결과 없음 안내, 정렬 버튼.
/// 찾는 값은 이름·ID·브랜드·디바이스다(common.dart `waldMatchPeer`).

/// 검색어와 같은 글자 뒤에 까는 색.
const waldSearchMark = Color(0xFFFFE8A3);

/// 주소록 목록을 켜짐·꺼짐으로 거르는 값(주소록 탭에만 적용한다).
const kWaldFilterAll = 'all';
const kWaldFilterOn = 'on';
const kWaldFilterOff = 'off';
final waldOnlineFilter = kWaldFilterAll.obs;

/// [text] 안에서 [query] 와 같은 부분. ID 는 '1 003 096 058'처럼 띄어 보이므로 공백을 무시하고도 찾는다.
TextRange? waldMatchRange(String text, String query) {
  final q = query.trim().toLowerCase();
  if (q.isEmpty) return null;
  final t = text.toLowerCase();
  if (t.length != text.length) return null;
  final start = t.indexOf(q);
  if (start >= 0) return TextRange(start: start, end: start + q.length);

  final compactQuery = q.replaceAll(RegExp(r'\s+'), '');
  // 이름의 띄어쓰기까지 무시하면 검색 결과와 표시가 어긋난다 — 숫자(ID)만.
  if (!RegExp(r'^\d+$').hasMatch(compactQuery)) return null;
  final positions = <int>[];
  final compact = StringBuffer();
  for (var i = 0; i < t.length; i++) {
    if (t[i].trim().isEmpty) continue;
    positions.add(i);
    compact.write(t[i]);
  }
  final i = compact.toString().indexOf(compactQuery);
  if (i < 0) return null;
  return TextRange(
      start: positions[i], end: positions[i + compactQuery.length - 1] + 1);
}

/// [query] 와 같은 부분에 바탕색을 깐 한 줄 글자.
Widget waldMarkedText(String text, String query, {TextStyle? style}) {
  final range = waldMatchRange(text, query);
  if (range == null) {
    return Text(text,
        style: style, maxLines: 1, overflow: TextOverflow.ellipsis);
  }
  return Text.rich(
    TextSpan(children: [
      TextSpan(text: range.textBefore(text)),
      TextSpan(
          text: range.textInside(text),
          style: const TextStyle(backgroundColor: waldSearchMark)),
      TextSpan(text: range.textAfter(text)),
    ]),
    style: style,
    maxLines: 1,
    overflow: TextOverflow.ellipsis,
  );
}

/// 탭 줄 오른쪽에 늘 보이는 검색 칸. Ctrl+F(macOS 는 ⌘F)로 들어가고 Esc 로 지운다.
class WaldPeerSearchField extends StatefulWidget {
  final double width;
  const WaldPeerSearchField({Key? key, required this.width}) : super(key: key);

  @override
  State<WaldPeerSearchField> createState() => _WaldPeerSearchFieldState();
}

class _WaldPeerSearchFieldState extends State<WaldPeerSearchField> {
  final _focusNode = FocusNode();

  @override
  void initState() {
    super.initState();
    HardwareKeyboard.instance.addHandler(_onKey);
  }

  @override
  void dispose() {
    HardwareKeyboard.instance.removeHandler(_onKey);
    _focusNode.dispose();
    super.dispose();
  }

  bool _onKey(KeyEvent event) {
    if (event is! KeyDownEvent || !mounted) return false;
    if (event.logicalKey == LogicalKeyboardKey.escape && _focusNode.hasFocus) {
      _clear();
      _focusNode.unfocus();
      return true;
    }
    final keyboard = HardwareKeyboard.instance;
    final command =
        isMacOS ? keyboard.isMetaPressed : keyboard.isControlPressed;
    if (event.logicalKey != LogicalKeyboardKey.keyF ||
        !command ||
        keyboard.isAltPressed ||
        keyboard.isShiftPressed) {
      return false;
    }
    // 설정 탭을 보고 있거나 대화상자가 떠 있으면 두지 않는다.
    if (!isInHomePage() || ModalRoute.of(context)?.isCurrent == false) {
      return false;
    }
    _focusNode.requestFocus();
    peerSearchTextController.selection = TextSelection(
        baseOffset: 0, extentOffset: peerSearchTextController.text.length);
    return true;
  }

  void _clear() {
    peerSearchTextController.clear();
    peerSearchText.value = '';
  }

  @override
  Widget build(BuildContext context) {
    const border = OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(WaldSize.radius)),
        borderSide: BorderSide(color: WaldPalette.neutral300));
    return SizedBox(
      width: widget.width,
      height: 30,
      child: Obx(() => TextField(
            controller: peerSearchTextController,
            focusNode: _focusNode,
            onChanged: (v) => peerSearchText.value = v,
            maxLines: 1,
            textAlignVertical: TextAlignVertical.center,
            style: const TextStyle(fontSize: 13),
            decoration: InputDecoration(
              filled: false,
              isDense: true,
              contentPadding: const EdgeInsets.symmetric(vertical: 6),
              hintText: translate('wald-search-peers'),
              hintStyle:
                  const TextStyle(fontSize: 13, color: WaldPalette.neutral400),
              prefixIcon: Icon(waldIcon(Icons.search_rounded),
                  size: WaldSize.iconSm, color: WaldPalette.neutral500),
              prefixIconConstraints:
                  const BoxConstraints(minWidth: 32, minHeight: 28),
              suffixIcon: peerSearchText.value.isEmpty
                  ? null
                  : Tooltip(
                      message: translate('wald-search-clear'),
                      child: InkWell(
                        borderRadius: BorderRadius.circular(WaldSize.radius),
                        onTap: _clear,
                        child: Icon(waldIcon(Icons.close),
                            size: WaldSize.iconSm,
                            color: WaldPalette.neutral500),
                      ),
                    ),
              suffixIconConstraints:
                  const BoxConstraints(minWidth: 28, minHeight: 28),
              enabledBorder: border,
              focusedBorder: border.copyWith(
                  borderSide: const BorderSide(color: WaldPalette.neutral900)),
            ),
          ).workaroundFreezeLinuxMint()),
    );
  }
}

/// 검색·거르기 결과가 한 대도 없을 때(기존에는 빈 화면이었다). 거르지 않았는데 비었으면 아무것도 그리지 않는다.
class WaldNoPeerResult extends StatelessWidget {
  final PeerTabIndex tab;
  const WaldNoPeerResult({Key? key, required this.tab}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final searching = peerSearchText.value.trim().isNotEmpty;
    final filter =
        tab == PeerTabIndex.ab ? waldOnlineFilter.value : kWaldFilterAll;
    if (!searching && filter == kWaldFilterAll) return const SizedBox.shrink();

    final allBrands =
        searching && tab == PeerTabIndex.ab ? waldOtherAllBrandName() : null;
    final String title;
    if (filter != kWaldFilterAll) {
      title = filter == kWaldFilterOn
          ? 'wald-filter-on-empty'
          : 'wald-filter-off-empty';
    } else {
      title = 'wald-search-empty';
    }
    return Center(
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Icon(waldIcon(Icons.sentiment_very_dissatisfied_rounded),
            size: 32, color: WaldPalette.neutral400),
        const SizedBox(height: 10),
        Text(translate(title),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
        if (allBrands != null)
          Text(translate('wald-search-empty-brand-tip'),
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                      fontSize: 12, color: WaldPalette.neutral500))
              .marginOnly(top: 4),
        const SizedBox(height: 12),
        if (filter != kWaldFilterAll)
          _button('wald-filter-show-all',
              () => waldOnlineFilter.value = kWaldFilterAll)
        else if (allBrands != null)
          _button('wald-search-all-brands',
              () => gFFI.abModel.setCurrentName(allBrands))
        else
          _button('wald-search-clear', () {
            peerSearchTextController.clear();
            peerSearchText.value = '';
          }),
      ]),
    );
  }

  Widget _button(String label, VoidCallback onPressed) => SizedBox(
        height: WaldSize.buttonHeight,
        child: OutlinedButton(
            onPressed: onPressed,
            child: Text(translate(label), strutStyle: waldButtonStrut())),
      );
}

String _sortLabel(String type) => translate({
      PeerSortType.name: 'wald-sort-name',
      PeerSortType.brand: 'wald-sort-brand',
      PeerSortType.id: 'wald-sort-id',
      PeerSortType.status: 'wald-sort-status',
    }[type]!);

/// 정렬 메뉴를 [button] 아래에 연다.
Future<void> waldShowSortMenu(BuildContext button) async {
  final current = PeerSortType.of(peerSort.value);
  final v = await showMenu<String>(
    context: button,
    position: waldMenuPosition(button),
    items: PeerSortType.values
        .map((e) => waldCheckMenuItem(
            value: e, text: _sortLabel(e), checked: e == current))
        .toList(),
  );
  if (v == null) return;
  peerSort.value = v;
  await bind.setLocalFlutterOption(k: kOptionPeerSorting, v: v);
}

/// 개수 줄 오른쪽 '이름순 ⌄'.
class WaldPeerSortButton extends StatelessWidget {
  const WaldPeerSortButton({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: translate('Sort by'),
      child: InkWell(
        borderRadius: BorderRadius.circular(WaldSize.radius),
        onTap: () => waldShowSortMenu(context),
        child: Container(
          height: 28,
          padding: const EdgeInsets.symmetric(horizontal: 8),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            Obx(() => Text(_sortLabel(PeerSortType.of(peerSort.value)),
                style: const TextStyle(fontSize: 12.5))),
            const SizedBox(width: 4),
            Icon(waldIcon(Icons.expand_more),
                size: 14, color: WaldPalette.neutral500),
          ]),
        ),
      ),
    );
  }
}
