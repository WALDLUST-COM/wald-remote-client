import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/consts.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart';
import 'package:flutter_hbb/common/widgets/peer_card.dart';
import 'package:flutter_hbb/common/widgets/peers_view.dart';
import 'package:flutter_hbb/common/widgets/wald_ab_panel.dart';
import 'package:flutter_hbb/desktop/widgets/popup_menu.dart';
import 'package:flutter_hbb/models/ab_model.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/peer_tab_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/wald_favorites.dart';
import 'package:flutter_hbb/models/wald_peer_names.dart';
import 'package:flutter_svg/flutter_svg.dart';
import 'package:get/get.dart';

/// Waldlust(DSK-06): 주소록 기기 이름 편집.
///
/// 브랜드 주소록은 서버가 읽기 전용(rule 1)으로 줘서 업스트림이 태그·메모·삭제 같은 쓰기 메뉴를 스스로 숨긴다.
/// 이름 변경만 서버가 `AbProfile.info.wald_rename` 으로 허용한다. 이름의 정본은 어드민이다.
bool waldCanRename(BaseAb ab) {
  final info = ab.sharedProfile()?.info;
  return info is Map && info['wald_rename'] == true;
}

/// [ab] 가 없으면 현재 주소록에서, 있으면 그 주소록(최근 세션·즐겨찾기 카드의 '전체')에서 바꾼다.
void waldRenameAbPeer(Peer peer, {BaseAb? ab}) {
  final oldName = peer.alias;
  renameDialog(
      oldName: oldName,
      onSubmit: (String newName) async {
        if (newName == oldName) return;
        // 업스트림 _renameAction 과 달리 로컬 피어 파일(alias)은 쓰지 않는다 — 저장에 실패해도 로컬 값이 바뀌고,
        // 파일 수정 시각이 최근접속목록 순서를 바꾸기 때문이다. 실패하면 changeAlias 가 오류 토스트를 띄운다.
        final ok = ab == null
            ? await gFFI.abModel.changeAlias(id: peer.id, alias: newName)
            : await ab.changeAlias(id: peer.id, alias: newName);
        if (ok) {
          WaldPeerNames.instance.set(peer.id, newName);
          // 다른 주소록에서 바꿨으면 주소록 탭의 현재 목록도 새 이름을 보이게 다시 받는다.
          if (ab != null) {
            gFFI.abModel.pullAb(force: ForcePullAb.current, quiet: true);
          }
        }
      });
}

MenuEntryButton<String> waldRenameMenuEntry(Peer peer, EdgeInsets? padding,
    {BaseAb? ab}) {
  return MenuEntryButton<String>(
    childBuilder: (TextStyle? style) => Text(
      translate('Rename'),
      style: style,
    ),
    proc: () => waldRenameAbPeer(peer, ab: ab),
    padding: padding,
    dismissOnClicked: true,
  );
}

/// 주소록 카드의 수정 버튼(명세 Q-31 기본값: 버튼 + 다이얼로그).
Widget waldEditButton(Peer peer, {BaseAb? ab}) {
  return _waldCardButton(Icons.edit_outlined, translate('Rename'),
      () => waldRenameAbPeer(peer, ab: ab));
}

/// Waldlust(DSK-04): 주소록·최근 세션·즐겨찾기 카드 오른쪽 버튼 — 연결, 파일 전송, (권한이 있으면) 이름 편집,
/// 즐겨찾기 별(부록 A-53), 그다음 업스트림 더보기 메뉴. 그리드 카드는 이름과 한 줄을 나눠 쓰므로 버튼을 작게 둔다.
/// 최근 세션·즐겨찾기(부록 A-17)의 이름 편집은 어드민 기기만, '전체' 주소록의 권한으로 한다(DSK-06).
///
/// 부록 A-75: [hover] 를 주면(데스크탑) 연결·파일 전송·더보기만 늘 보이고 이름 편집·별은 마우스를 올린 줄에만
/// 보인다(즐겨찾기한 기기의 노란 별은 늘 보인다). 자리는 그대로 차지해 줄이 흔들리지 않는다. 마우스가 없는
/// 화면(Android 가로 등)은 [hover] 를 주지 않아 전부 보인다. 순서: 이름 편집, 별, 연결, 파일 전송, 더보기.
///
/// 목록형 줄([row], wald_peer_row.dart)은 켜진 기기만 연결을 검정 글자 버튼으로 보이고, 꺼진 기기는 그 자리에
/// '꺼짐'을 적는다. 꺼진 기기도 더블클릭이나 더보기 메뉴로는 접속해 볼 수 있다(상태가 늦게 바뀔 수 있어서).
Widget waldAbCardActions(
    BuildContext context, Peer peer, PeerTabIndex tab, Widget more,
    {RxBool? hover, bool row = false}) {
  Widget onHover(Widget child) => hover == null
      ? child
      : Obx(() => Visibility(
          visible: hover.value,
          // 목록형(row)은 숨은 버튼 자리를 이름과 ID 에 내준다 — 좁은 창에서 ID 가 잘렸다.
          maintainSize: !row,
          maintainAnimation: true,
          maintainState: true,
          child: child));
  Widget? edit;
  if (tab == PeerTabIndex.ab) {
    if (waldCanRename(gFFI.abModel.current)) edit = waldEditButton(peer);
  } else {
    final all = waldRenameAllAb(peer);
    if (all != null) edit = waldEditButton(peer, ab: all);
  }
  // 부록 A-75: 숨는 버튼(이름 편집·별)을 왼쪽에 둔다 — 오른쪽에 두면 숨었을 때 줄 끝에 빈 자리가 남는다.
  // 더보기(⋮)는 늘 보인다(줄 끝 — 메뉴로 가는 길이 오른쪽 클릭뿐이면 찾기 어렵다).
  return Row(mainAxisSize: MainAxisSize.min, children: [
    if (edit != null) onHover(edit),
    _waldFavButton(peer, hover: hover, keepSize: !row),
    if (row)
      _waldRowConnect(peer.online, () => connectInPeerTab(context, peer, tab))
    else
      _waldCardButton(Icons.screen_share_outlined, translate('Connect'),
          () => connectInPeerTab(context, peer, tab)),
    _waldCardButton(Icons.folder_outlined, translate('Transfer file'),
        () => connectInPeerTab(context, peer, tab, isFileTransfer: true)),
    more,
  ]);
}

Widget _waldRowConnect(bool online, VoidCallback onPressed) {
  return Container(
    constraints: const BoxConstraints(minWidth: 56),
    margin: const EdgeInsets.symmetric(horizontal: 6),
    child: online
        ? SizedBox(
            height: 28,
            child: ElevatedButton(
              style: ElevatedButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(56, 28)),
              onPressed: onPressed,
              child: Text(translate('Connect'),
                  strutStyle: waldButtonStrut(13),
                  style: const TextStyle(fontSize: 13)),
            ),
          )
        : Text(translate('Inactive'),
            textAlign: TextAlign.center,
            style:
                const TextStyle(fontSize: 12, color: WaldPalette.neutral400)),
  );
}

/// 최근 세션·즐겨찾기 카드에서 이름을 바꿀 '전체' 주소록. 어드민 기기가 아니거나 권한이 없으면 null(DSK-06).
BaseAb? waldRenameAllAb(Peer peer) {
  final all = gFFI.abModel.addressbooks.values
      .where((e) => e.sharedProfile()?.guid == kWaldAllAbGuid)
      .firstOrNull;
  if (all != null &&
      waldCanRename(all) &&
      WaldPeerNames.instance.contains(peer.id)) {
    return all;
  }
  return null;
}

/// Waldlust(DSK-04, 부록 A-53): 즐겨찾기 별 — 즐겨찾기면 노란 채운 별, 아니면 회색 외곽선 별.
/// Lucide 에는 채운 별이 없어(`Icons.star` 도 외곽선으로 바뀐다) 채운 별은 표에 없는 `Icons.star_rounded`(Material)다.
Widget _waldFavButton(Peer peer, {RxBool? hover, bool keepSize = true}) {
  WaldFavorites.ensureLoaded();
  return Obx(() {
    final fav = WaldFavorites.ids.contains(peer.id);
    final button = _waldCardButton(
        fav ? Icons.star_rounded : Icons.star_outline,
        translate(fav ? 'Remove from Favorites' : 'Add to Favorites'),
        () => WaldFavorites.toggle(peer.id),
        color: fav ? WaldPalette.amber500 : WaldPalette.neutral500);
    // 부록 A-75: 회색 외곽선 별은 마우스를 올린 줄에만.
    return hover == null
        ? button
        : Visibility(
            visible: fav || hover.value,
            maintainSize: keepSize,
            maintainAnimation: true,
            maintainState: true,
            child: button);
  });
}

Widget _waldCardButton(IconData icon, String tooltip, VoidCallback onTap,
    {Color? color}) {
  return Tooltip(
    message: tooltip,
    child: InkWell(
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.all(5),
        child: Icon(waldIcon(icon),
            size: WaldSize.iconLg, color: color), // 부록 A-17: 18 → 20
      ),
    ),
  );
}

/// Waldlust(DSK-05): 카드 부제 = ID · 디바이스. 어드민 정보가 없는 기기(로그아웃, 권한 밖 — waldBrand 가 null)는
/// null → 업스트림 부제(username@hostname). 최근접속목록·즐겨찾기는 `WaldPeerNames.apply` 가 값을 채운다.
///
/// - 이름이 없는 기기는 제목이 곧 ID 라 부제에서 ID 를 되풀이하지 않는다.
/// - 디바이스가 없으면 적지 않는다(전에는 '디바이스 미지정' — 대부분의 줄에 같은 말이 붙었다).
/// - 검색 중([withBrand])에는 브랜드를 앞에 적는다 — 브랜드 이름으로도 찾으므로 왜 나왔는지 보이게.
String? waldPeerSubtitle(Peer peer, {bool withBrand = false}) {
  if (peer.waldBrand == null) return null;
  return [
    if (withBrand) peer.waldBrand ?? '',
    if (peer.alias.isNotEmpty) formatID(peer.id),
    peer.waldDevice ?? '',
  ].where((e) => e.isNotEmpty).join(' · ');
}

/// Waldlust(DSK-04 — 부록 A-75): 기기 아바타 — 회색 바탕 + 회색 플랫폼 그림. 기존에는 ID 로 만든 임의의 색
/// (`str2color`)이라 화면에서 가장 튀는데 뜻이 없었고, 플랫폼을 모르는 기기는 그림 없이 빈 칸이었다.
const waldPeerAvatarBg = WaldPalette.neutral200;
const waldPeerAvatarFg = WaldPalette.neutral600;

/// Waldlust(DSK-04): 앱(데스크탑·폰 모두)은 기기 삭제를 하지 않는다 — 삭제·정리는 어드민에서 한다.
/// 카드 메뉴의 '삭제'와 체크 선택 모드(일괄 삭제)가 이 값을 따른다.
/// const 가 아닌 것은 `waldAbBrandPanel` 처럼 업스트림 삭제 코드가 죽은 코드로 표시되지 않게 하려는 것이다.
final waldAppPeerDelete = false;

/// Waldlust(DSK-04): OS 로고 색과 아바타 바탕 — OS 연한 바탕 + 진한 OS 색 로고.
/// 처음(f3f21d83c)엔 어드민 `admin/app/components/OsName.tsx` OS_COLOR 를 회색 바탕에 그대로 칠했는데,
/// Android 초록 #3DDC84 는 회색 #E5E5E5 와 대비가 1.4:1 이라 잘 안 보였다(그래픽 최소 3:1).
/// 그래서 색 계열은 어드민과 같게 두고 로고를 진하게, 바탕을 그 색의 연한 톤으로 바꿨다(대비 4:1 이상):
/// Windows #0067B8 / #E6F1FA = 5.1 · Android #188038 / #E4F5EB = 4.4 · macOS·Linux 는 회색 바탕 그대로(13.4·10.0).
/// (Apple 은 공식 색이 검정뿐, Linux 는 Tux 에 단색 공식 색이 없어 짙은 회색.)
class _WaldOsTone {
  final String asset;
  final Color fg;
  final Color bg;
  const _WaldOsTone(this.asset, this.fg, this.bg);
}

const _waldOsToneWindows =
    _WaldOsTone('win', Color(0xFF0067B8), Color(0xFFE6F1FA));
const _waldOsToneMac = _WaldOsTone('mac', Color(0xFF1D1D1F), waldPeerAvatarBg);
const _waldOsToneLinux =
    _WaldOsTone('linux', Color(0xFF333333), waldPeerAvatarBg);
const _waldOsToneAndroid =
    _WaldOsTone('android', Color(0xFF188038), Color(0xFFE4F5EB));

// 대응은 common.dart getPlatformImage 와 같다(모르는 값은 Windows).
_WaldOsTone? _waldOsTone(String platform) {
  if (platform.isEmpty) return null;
  if (platform == kPeerPlatformMacOS) return _waldOsToneMac;
  if (platform == kPeerPlatformLinux) return _waldOsToneLinux;
  if (platform == kPeerPlatformAndroid) return _waldOsToneAndroid;
  return _waldOsToneWindows;
}

/// 기기 아바타 바탕 — 로고(`waldPlatformIcon`)와 짝. 플랫폼을 모르면 회색.
Color waldPlatformAvatarBg(String platform) =>
    _waldOsTone(platform)?.bg ?? waldPeerAvatarBg;

/// [color] 를 주면 OS 색 대신 그 색으로 그린다(꺼진 기기).
Widget waldPlatformIcon(String platform, {required double size, Color? color}) {
  final tone = _waldOsTone(platform);
  if (tone == null) {
    // 플랫폼을 모르는 기기(한 번도 접속하지 않았거나 어드민 정보가 없음)는 모니터 그림.
    // neutral500 — 회색 바탕에서 3.8:1(neutral400 은 2.0:1 로 흐렸다).
    return SizedBox(
        width: size,
        height: size,
        child: Icon(waldIcon(Icons.computer),
            size: size * 0.8, color: color ?? WaldPalette.neutral500));
  }
  return SvgPicture.asset('assets/${tone.asset}.svg',
      height: size,
      width: size,
      colorFilter: ColorFilter.mode(color ?? tone.fg, BlendMode.srcIn));
}

/// Waldlust(DSK-04): 주소록 왼쪽 패널에 선택 드롭다운·태그 대신 브랜드 목록을 둔다(`address_book.dart`).
/// const 가 아닌 것은 업스트림 패널 코드가 죽은 코드로 표시되지 않게 하려는 것이다.
final waldAbBrandPanel = true;

const kWaldAllAbGuid = 'all'; // 서버의 '전체' 주소록(권한 범위 전체 기기)
const kWaldUnassignedAbGuid = 'unassigned'; // 서버의 '미지정'(브랜드 없는 기기)

String? waldAbGuid(String name) =>
    gFFI.abModel.addressbooks[name]?.sharedProfile()?.guid;

/// 지금 다른 브랜드를 보고 있으면 '전체' 주소록의 이름, 이미 '전체'이거나 없으면 null.
String? waldOtherAllBrandName() {
  final names = gFFI.abModel.addressBookNames();
  final all = names.firstWhereOrNull((e) => waldAbGuid(e) == kWaldAllAbGuid);
  return all == gFFI.abModel.currentName.value ? null : all;
}

/// 브랜드를 고른다. 업스트림은 이미 받은 주소록을 다시 받지 않으므로, 다른 주소록에서 바꾼 이름이 늦게 보이지
/// 않게 다시 받는다.
Future<void> waldSelectBrand(String name) async {
  final pulled = gFFI.abModel.addressbooks[name]?.initialized == true;
  await gFFI.abModel.setCurrentName(name);
  if (pulled) {
    gFFI.abModel.pullAb(force: ForcePullAb.current, quiet: true);
  }
}

/// Waldlust(DSK-04, 부록 A-53): 브랜드 목록 패널 폭 — 오른쪽 경계를 끌어 바꾸고, 놓으면 저장한다.
/// 범위는 160~400, 창이 좁으면 창 너비의 35% 까지(기기 목록이 너무 좁아지지 않게).
const _kAbPanelWidthOption = 'wald-ab-panel-width';
const _kAbPanelMinWidth = 160.0;
const _kAbPanelMaxWidth = 400.0;
final _waldAbPanelWidth =
    (double.tryParse(bind.getLocalFlutterOption(k: _kAbPanelWidthOption)) ??
            200.0)
        .clamp(_kAbPanelMinWidth, _kAbPanelMaxWidth)
        .obs;

double waldAbPanelWidth(BuildContext context) => min(_waldAbPanelWidth.value,
    max(_kAbPanelMinWidth, MediaQuery.of(context).size.width * 0.35));

/// 패널과 기기 목록 사이 12px 여백 자리의 손잡이. 마우스를 올리거나 끄는 동안 가는 세로선을 보인다.
class WaldAbPanelSplitter extends StatefulWidget {
  const WaldAbPanelSplitter({Key? key}) : super(key: key);

  @override
  State<WaldAbPanelSplitter> createState() => _WaldAbPanelSplitterState();
}

class _WaldAbPanelSplitterState extends State<WaldAbPanelSplitter> {
  bool _hover = false;
  double? _dragStart;
  double _dragDx = 0;

  @override
  Widget build(BuildContext context) {
    return MouseRegion(
      cursor: SystemMouseCursors.resizeLeftRight,
      onEnter: (_) => setState(() => _hover = true),
      onExit: (_) => setState(() => _hover = false),
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onHorizontalDragStart: (_) => setState(() {
          _dragStart = waldAbPanelWidth(context);
          _dragDx = 0;
        }),
        onHorizontalDragUpdate: (d) {
          final start = _dragStart;
          if (start == null) return;
          _dragDx += d.delta.dx;
          _waldAbPanelWidth.value =
              (start + _dragDx).clamp(_kAbPanelMinWidth, _kAbPanelMaxWidth);
        },
        onHorizontalDragEnd: (_) {
          setState(() => _dragStart = null);
          bind.setLocalFlutterOption(
              k: _kAbPanelWidthOption,
              v: _waldAbPanelWidth.value.round().toString());
        },
        child: SizedBox(
          width: 12,
          height: double.infinity,
          child: Center(
            child: Container(
                width: 1,
                color: _hover || _dragStart != null
                    ? WaldPalette.neutral300
                    : Colors.transparent),
          ),
        ),
      ),
    );
  }
}

/// Waldlust(DSK-04, 부록 A-18): 주소록 기기 목록 위에 한 줄 — 전체·켜짐·꺼짐 수. 검색 중에는 검색 결과로 센다.
/// 켜짐은 카드 점과 같은 기준(hbbs 온라인 조회 → `Peer.online`)이고, 조회 결과가 오면 목록 모델이 알린다.
/// 데스크탑은 누르면 걸러지는 칩(wald_ab_panel.dart), 폰은 글자만이다.
Widget waldAbCountBar(Widget list) {
  if (!waldAbBrandPanel) return list;
  return Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      isDesktop || isWebDesktop
          ? const WaldAbFilterBar()
          : const _WaldAbCountBar(),
      Expanded(child: list)
    ],
  );
}

/// 지금 주소록에서 검색어에 맞는 기기 수(전체·켜짐).
(int, int) waldAbSearchCounts() {
  final query = peerSearchText.value.trim().toLowerCase();
  final peers = gFFI.abModel.peersModel.peers
      .where((p) => waldMatchPeer(query, p, PeerTabIndex.ab));
  return (peers.length, peers.where((p) => p.online).length);
}

class _WaldAbCountBar extends StatelessWidget {
  const _WaldAbCountBar();

  @override
  Widget build(BuildContext context) {
    final style = TextStyle(
        fontSize: 13,
        color: Theme.of(context).textTheme.titleLarge?.color?.withOpacity(0.6));
    Widget count(bool online, int n) => Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            waldOnlineDot(online).marginOnly(right: 5),
            Text('${translate(online ? 'Active' : 'Inactive')} $n',
                style: style),
          ],
        ).marginOnly(left: 14);
    return Obx(() {
      final searching = peerSearchText.value.trim().isNotEmpty;
      return ListenableBuilder(
        listenable: gFFI.abModel.peersModel,
        builder: (context, _) {
          final (total, online) = waldAbSearchCounts();
          return Row(children: [
            Text(
                searching
                    ? translate('wald-results-{$total}')
                    : '${translate('Total')} $total',
                style: style),
            count(true, online),
            count(false, total - online),
          ]);
        },
      );
    }).marginOnly(left: 2, bottom: 8);
  }
}

/// 켜짐·꺼짐 점 — 켜짐은 초록, 꺼짐은 빈 회색 고리. 꺼짐을 빨강으로 두면(전에는 red600) 매장 영업 시간 밖이면
/// 화면이 온통 빨개 오류처럼 보였다.
Widget waldOnlineDot(bool online, {double size = 7}) => Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: online ? WaldPalette.green600 : WaldPalette.white,
        border: online
            ? null
            : Border.all(color: WaldPalette.neutral400, width: size / 5),
      ),
    );

/// 브랜드 줄의 클라이언트 수(부록 A-53). 아직 받지 않은 주소록(로그인 직후 미리 받기 전)은 null.
/// 다시 받는 동안은 initialized 가 잠시 false 라 기기가 있으면 그대로 센다.
int? waldAbPeerCount(String name) {
  final ab = gFFI.abModel.addressbooks[name];
  if (ab == null) return null;
  final n = ab.peers.length;
  return n > 0 || ab.initialized ? n : null;
}

/// Waldlust(DSK-12 — 부록 A-57): 폰 세로 화면은 브랜드 목록 대신 고른 브랜드 한 줄. 누르면 하단 시트로 전체 목록.
class WaldAbBrandSelector extends StatelessWidget {
  const WaldAbBrandSelector({Key? key}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    final radius = BorderRadius.circular(WaldSize.radius);
    final countStyle = TextStyle(
        fontSize: 13,
        color: Theme.of(context).textTheme.titleLarge?.color?.withOpacity(0.6));
    return Obx(() {
      final abModel = gFFI.abModel;
      final name = abModel.currentName.value;
      final isAll =
          abModel.addressbooks[name]?.sharedProfile()?.guid == kWaldAllAbGuid;
      final count = waldAbPeerCount(name);
      return InkWell(
        borderRadius: radius,
        onTap: () => _showWaldAbBrandSheet(context),
        child: Container(
          height: 44,
          decoration: BoxDecoration(
            borderRadius: radius,
            border: Border.all(color: MyTheme.color(context).border3!),
          ),
          child: Row(children: [
            if (isAll)
              Icon(waldIcon(Icons.apps_rounded),
                      color: MyTheme.accent, size: 19)
                  .marginOnly(right: 6),
            Expanded(
                child: Text(abModel.translatedName(name),
                    overflow: TextOverflow.ellipsis)),
            if (count != null)
              Text('$count', style: countStyle).marginOnly(left: 6),
            Icon(waldIcon(Icons.expand_more), size: WaldSize.iconLg)
                .marginOnly(left: 4),
          ]).paddingSymmetric(horizontal: 10),
        ),
      );
    });
  }
}

void _showWaldAbBrandSheet(BuildContext context) {
  showModalBottomSheet(
    context: context,
    isScrollControlled: true,
    useSafeArea: true,
    backgroundColor: Theme.of(context).scaffoldBackgroundColor,
    shape: const RoundedRectangleBorder(
        borderRadius:
            BorderRadius.vertical(top: Radius.circular(WaldSize.dialogRadius))),
    builder: (context) => ConstrainedBox(
      // 브랜드가 적으면 내용 높이, 많으면 화면 높이의 90% 까지 펴고 안에서 스크롤한다.
      constraints:
          BoxConstraints(maxHeight: MediaQuery.of(context).size.height * 0.9),
      child: Column(mainAxisSize: MainAxisSize.min, children: [
        Container(
          width: 36,
          height: 4,
          decoration: BoxDecoration(
              color: WaldPalette.neutral300,
              borderRadius: BorderRadius.circular(2)),
        ).marginOnly(top: 10, bottom: 12),
        Flexible(
            child: WaldAbBrandList(onSelected: () => Navigator.pop(context))),
        const SizedBox(height: 12),
      ]),
    ),
  );
}

/// 폰 하단 시트의 브랜드(공유 주소록) 목록(부록 A-57). 맨 위는 '전체', 나머지는 이름순. 줄을 고르면 [onSelected] 로
/// 시트를 닫는다. 가로 화면의 왼쪽 패널은 `WaldAbBrandPanel`(wald_ab_panel.dart)이다.
class WaldAbBrandList extends StatelessWidget {
  final VoidCallback? onSelected;
  const WaldAbBrandList({Key? key, this.onSelected}) : super(key: key);

  @override
  Widget build(BuildContext context) {
    return Obx(() {
      final abModel = gFFI.abModel;
      final names = abModel.addressBookNames()
        ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
      final allIndex = names.indexWhere((e) =>
          abModel.addressbooks[e]?.sharedProfile()?.guid == kWaldAllAbGuid);
      if (allIndex > 0) names.insert(0, names.removeAt(allIndex));
      final current = abModel.currentName.value;
      // 부록 A-53: 줄마다 클라이언트 수. 지연 생성되는 itemBuilder 는 Obx 가 추적하지 못해 여기서 미리 센다.
      final counts = names.map(waldAbPeerCount).toList();
      return ListView.builder(
          shrinkWrap: true,
          itemCount: names.length,
          itemBuilder: (context, index) => _buildItem(context, names[index],
              isAll: index == 0 && allIndex >= 0,
              selected: names[index] == current,
              count: counts[index]));
    });
  }

  Widget _buildItem(BuildContext context, String name,
      {required bool isAll, required bool selected, int? count}) {
    // 부록 A-18: 선택은 어드민 주소록 화면과 같게 검정 바탕·흰 글자(다크는 밝은 회색·검정 글자), 둥근 모서리, 구분선 없음.
    final wald = WaldColors.of(context);
    final radius = BorderRadius.circular(WaldSize.radius);
    final fg = selected ? wald.primaryFg : null;
    return InkWell(
      borderRadius: radius,
      onTap: () {
        onSelected?.call();
        waldSelectBrand(name);
      },
      child: Container(
        decoration: BoxDecoration(
          color: selected ? wald.primaryBg : null,
          borderRadius: radius,
        ),
        child: Row(
          children: [
            // 부록 A-27: 브랜드 줄의 가게 모양 아이콘은 뺐다('전체'의 격자 아이콘만 둔다).
            if (isAll)
              Icon(waldIcon(Icons.apps_rounded),
                      color: fg ?? MyTheme.accent, size: 19)
                  .marginOnly(right: 6),
            Expanded(
                child: waldEllipsisText(
                    gFFI.abModel.translatedName(name), TextStyle(color: fg))),
            // 부록 A-53: 클라이언트 수 — 개수 줄과 같은 크기·투명도.
            if (count != null)
              Text('$count',
                      style: TextStyle(
                          fontSize: 13,
                          color: (fg ??
                                  Theme.of(context).textTheme.titleLarge?.color)
                              ?.withOpacity(0.6)))
                  .marginOnly(left: 6),
          ],
        ).paddingSymmetric(horizontal: 10, vertical: 8),
      ),
    ).marginSymmetric(horizontal: 8).marginOnly(bottom: 2);
  }
}

/// 부록 A-53: 긴 브랜드 이름이 말줄임되면 마우스를 올렸을 때 전체 이름을 보인다.
Widget waldEllipsisText(String text, TextStyle style) {
  return LayoutBuilder(builder: (context, constraints) {
    final t = Text(text, style: style, overflow: TextOverflow.ellipsis);
    final painter = TextPainter(
      text: TextSpan(
          text: text, style: DefaultTextStyle.of(context).style.merge(style)),
      maxLines: 1,
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
    )..layout(maxWidth: constraints.maxWidth);
    final cut = painter.didExceedMaxLines;
    painter.dispose();
    return cut ? Tooltip(message: text, child: t) : t;
  });
}
