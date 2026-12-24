import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/widgets/peers_view.dart';
import 'package:flutter_hbb/common/widgets/wald_menu.dart';
import 'package:flutter_hbb/common/widgets/wald_peer_search.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/wald_online.dart';
import 'package:flutter_test/flutter_test.dart';

// 데스크탑 화면 정리(DSK-07): 검색 글자 표시, 메뉴 위치, 켜진 수, 정렬 값.

String? _marked(String text, String query) =>
    waldMatchRange(text, query)?.textInside(text);

Peer _peer(String id) => Peer.fromJson({'id': id});

void main() {
  group('waldMatchRange', () {
    test('대소문자를 가리지 않고 찾는다', () {
      expect(_marked('강남점 KDS', 'kds'), 'KDS');
      expect(_marked('강남점 KDS', ' 강남 '), '강남');
    });

    test('ID 는 띄어쓰기를 무시하고 찾는다', () {
      expect(_marked('1 003 096 058', '1003'), '1 003');
      expect(_marked('1 003 096 058', '3096'), '3 096');
    });

    test('이름의 띄어쓰기는 무시하지 않는다(검색 결과와 같게)', () {
      expect(_marked('강남 점', '강남점'), isNull);
    });

    test('빈 검색어와 없는 글자는 표시하지 않는다', () {
      expect(_marked('강남점', '  '), isNull);
      expect(_marked('강남점', '홍대'), isNull);
    });
  });

  group('waldMenuRect', () {
    const overlay = Size(1000, 600);

    test('왼쪽에 자리가 없는 버튼은 왼쪽을 맞춰 아래로 연다', () {
      final r = waldMenuRect(const Rect.fromLTWH(100, 50, 30, 30), overlay);
      expect(r.left, 100);
      expect(r.top, 84);
      expect(r.left > r.right, isFalse);
    });

    test('왼쪽에 메뉴가 들어가면 오른쪽을 맞춘다', () {
      for (final left in [960.0, 400.0]) {
        final r = waldMenuRect(Rect.fromLTWH(left, 50, 30, 30), overlay);
        expect(r.right, 1000 - left - 30);
        expect(r.left > r.right, isTrue);
      }
    });

    test('아래에 자리가 없으면 위로 연다', () {
      final r = waldMenuRect(const Rect.fromLTWH(960, 550, 30, 30), overlay,
          menuHeight: 200);
      expect(r.top, 550 - 4 - 200);
    });

    test('위에도 자리가 없으면 아래에 둔다', () {
      final r = waldMenuRect(const Rect.fromLTWH(960, 300, 30, 30), overlay,
          menuHeight: 400);
      expect(r.top, 334);
    });
  });

  test('켜진 수는 조회한 기기만 세고, 모르면 null', () {
    final online = WaldOnline.instance;
    final peers = [_peer('1'), _peer('2'), _peer('3')];
    expect(online.count(peers), isNull);
    online.apply({'onlines': '1,2', 'offlines': '3'});
    expect(online.count(peers), 2);
    online.apply({'onlines': '', 'offlines': '2'});
    expect(online.count(peers), 1);
    expect(online.count([_peer('9')]), isNull);
  });

  test('없어진 정렬 값으로 저장돼 있으면 이름순', () {
    expect(PeerSortType.of('Remote Host'), PeerSortType.name);
    expect(PeerSortType.of(PeerSortType.status), PeerSortType.status);
  });
}
