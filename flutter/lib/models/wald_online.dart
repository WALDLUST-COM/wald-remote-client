import 'package:flutter/foundation.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';

/// Waldlust(DSK-04): 주소록 전체 기기의 켜짐 상태.
///
/// 업스트림(`peers_view.dart`)은 목록을 처음 받았을 때만 전체를 조회하고 그 뒤로는 화면에 보이는 기기만 다시
/// 조회한다. 그래서 스크롤 밖 기기의 상태가 오래된 채 남아 켜진 수가 실제와 달랐고, 브랜드별 수는 셀 수 없었다.
/// 여기서는 주소록 탭을 보고 있는 동안 '전체' 주소록의 ID 를 한 번에 조회한다. 응답 이벤트는 업스트림과 같아서
/// 목록의 `Peer.online` 도 함께 새로워진다.
class WaldOnline extends ChangeNotifier {
  WaldOnline._() {
    platformFFI.registerEventHandler(
        'callback_query_onlines', 'wald-online', (evt) async => apply(evt));
  }

  static final instance = WaldOnline._();
  static const _interval = Duration(seconds: 30);

  final _states = <String, bool>{};
  DateTime? _lastQuery;
  int _lastCount = 0;

  /// 응답 이벤트 하나를 반영한다. 값이 바뀌었을 때만 알린다.
  @visibleForTesting
  void apply(Map<String, dynamic> evt) {
    var changed = false;
    void set(dynamic ids, bool online) {
      for (final id in '${ids ?? ''}'.split(',')) {
        if (id.isEmpty || _states[id] == online) continue;
        _states[id] = online;
        changed = true;
      }
    }

    set(evt['onlines'], true);
    set(evt['offlines'], false);
    if (changed) notifyListeners();
  }

  /// 켜진 기기 수. 아직 한 대도 조회하지 못했으면 null.
  int? count(Iterable<Peer> peers) {
    var known = false;
    var n = 0;
    for (final p in peers) {
      final state = _states[p.id];
      if (state == null) continue;
      known = true;
      if (state) n++;
    }
    return known ? n : null;
  }

  /// 주소록 탭이 보이는 동안 몇 초마다 부른다. 목록이 늘었거나 [_interval] 이 지났을 때만 조회한다.
  void poll({required bool active}) {
    final ids = {
      for (final ab in gFFI.abModel.addressbooks.values)
        for (final p in ab.peers) p.id
    };
    final grew = ids.length > _lastCount;
    _lastCount = ids.length;
    if (ids.isEmpty) return;
    final last = _lastQuery;
    final due = last == null || DateTime.now().difference(last) >= _interval;
    if (grew || (active && due)) {
      _lastQuery = DateTime.now();
      bind.queryOnlines(ids: ids.toList(growable: false));
    }
  }
}
