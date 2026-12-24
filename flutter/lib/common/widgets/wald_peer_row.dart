import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/common/widgets/wald_ab.dart';
import 'package:flutter_hbb/common/widgets/wald_peer_search.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:get/get.dart';

const kWaldPeerRowHeight = 50.0;
const _kAvatar = 34.0;
const _kLine = Color(0xFFEDEDED);

/// Waldlust(DSK-04): 목록형 기기 한 줄 — 모든 탭이 같이 쓴다.
///
/// - 상태 점은 OS 아이콘 오른쪽 아래에 붙인다. 이름 앞에 두면 이름과 부제의 시작 위치가 어긋났다.
/// - 켜진 기기는 이름을 굵게, 꺼진 기기는 이름과 아이콘을 흐리게 한다.
/// - 검색 중에는 이름과 부제에서 검색어와 같은 글자에 바탕색을 깐다.
class WaldPeerRow extends StatelessWidget {
  final Peer peer;
  final String subtitle;
  final String note;
  final bool passwordIcon;
  final RxBool hover;
  final String query;
  final Widget trailing;

  const WaldPeerRow(
      {Key? key,
      required this.peer,
      required this.subtitle,
      required this.hover,
      required this.trailing,
      this.note = '',
      this.query = '',
      this.passwordIcon = false})
      : super(key: key);

  @override
  Widget build(BuildContext context) {
    final online = peer.online;
    const grey = TextStyle(fontSize: 12, color: WaldPalette.neutral500);
    final title = peer.alias.isEmpty ? formatID(peer.id) : peer.alias;
    return Obx(() => Container(
          decoration: BoxDecoration(
            color: hover.value ? WaldPalette.neutral50 : null,
            border: const Border(bottom: BorderSide(color: _kLine)),
          ),
          padding: const EdgeInsets.only(left: 6, right: 2),
          child: Row(children: [
            _avatar(online),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  waldMarkedText(title, query,
                      style: TextStyle(
                          fontSize: 14,
                          height: 1.3,
                          fontWeight:
                              online ? FontWeight.w600 : FontWeight.normal,
                          color: online ? null : WaldPalette.neutral500)),
                  if (subtitle.isNotEmpty || note.isNotEmpty)
                    Row(children: [
                      Flexible(
                          child: Tooltip(
                              message: subtitle,
                              waitDuration: const Duration(seconds: 1),
                              child: waldMarkedText(subtitle, query,
                                  style: grey))),
                      if (note.isNotEmpty)
                        Expanded(
                            child: Tooltip(
                                message: note,
                                waitDuration: const Duration(seconds: 1),
                                child: Text(note,
                                        style: grey,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis)
                                    .marginOnly(left: 32))),
                    ]),
                ],
              ),
            ),
            trailing,
          ]),
        ));
  }

  Widget _avatar(bool online) {
    return Tooltip(
      message: translate(online ? 'Active' : 'Inactive'),
      waitDuration: const Duration(seconds: 1),
      child: SizedBox(
        width: _kAvatar,
        height: _kAvatar,
        child: Stack(clipBehavior: Clip.none, children: [
          Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: online
                  ? waldPlatformAvatarBg(peer.platform)
                  : WaldPalette.neutral100,
              borderRadius: BorderRadius.circular(WaldSize.radius),
            ),
            child: waldPlatformIcon(peer.platform,
                size: 22, color: online ? null : WaldPalette.neutral400),
          ),
          if (passwordIcon)
            const Positioned(
                top: 1,
                left: 1,
                child: Icon(Icons.key, size: 8, color: waldPeerAvatarFg)),
          Positioned(
            right: -3,
            bottom: -3,
            child: Container(
              width: 11,
              height: 11,
              alignment: Alignment.center,
              decoration: const BoxDecoration(
                  color: WaldPalette.white, shape: BoxShape.circle),
              child: waldOnlineDot(online),
            ),
          ),
        ]),
      ),
    );
  }
}
