import 'package:flutter/material.dart';
import 'package:flutter_hbb/common/widgets/peers_view.dart';
import 'package:flutter_hbb/common/widgets/wald_menu.dart';
import 'package:flutter_hbb/common/widgets/wald_peer_search.dart';
import 'package:flutter_hbb/desktop/widgets/wald_file_transfer.dart';
import 'package:flutter_hbb/models/file_model.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/wald_online.dart';
import 'package:flutter_test/flutter_test.dart';

// 데스크탑 화면 정리(DSK-07): 검색 글자 표시, 메뉴 위치, 켜진 수, 정렬 값, 전송 줄의 작업 고르기, 짧은 수정일.

String? _marked(String text, String query) =>
    waldMatchRange(text, query)?.textInside(text);

JobProgress _job(int id, JobState state) => JobProgress()
  ..id = id
  ..state = state;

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

  test('전송 줄은 진행 중 → 멈춤 → 실패 → 마지막 순으로 보인다', () {
    expect(waldCurrentJob([]), isNull);
    final done = _job(1, JobState.done);
    final failed = _job(2, JobState.error);
    final paused = _job(3, JobState.paused);
    final running = _job(4, JobState.inProgress);
    expect(waldCurrentJob([done, failed, paused, running])?.id, 4);
    expect(waldCurrentJob([done, failed, paused])?.id, 3);
    expect(waldCurrentJob([failed, done])?.id, 2);
    expect(waldCurrentJob([_job(5, JobState.done), done])?.id, 1);
  });

  test('전송 내역의 끝난 전송은 취소·실패까지 최근 것부터 보인다', () {
    final old = _job(1, JobState.done)..time = DateTime(2026, 12, 24, 9);
    final running = _job(2, JobState.inProgress);
    final paused = _job(3, JobState.paused);
    final failed = _job(4, JobState.error)..time = DateTime(2026, 12, 24, 11);
    final cancelled = _job(5, JobState.inProgress)
      ..err = 'cancel'
      ..state = JobState.done
      ..time = DateTime(2026, 12, 24, 10);
    expect(
        waldEndedJobs([old, running, paused, failed, cancelled])
            .map((e) => e.id),
        [4, 5, 1]);
    expect(waldJobPending(paused), isTrue);
  });

  test('끝난 시각은 상태가 바뀔 때만 새로 적는다', () {
    final past = DateTime(2026, 12, 24, 9);
    final job = _job(1, JobState.inProgress)..time = past;
    job.state = JobState.inProgress;
    expect(job.time, past);
    job.state = JobState.done;
    expect(job.time.isAfter(past), isTrue);
  });

  test('수정일은 올해면 월-일 시각, 지난해면 날짜만', () {
    final now = DateTime(2026, 12, 24, 9);
    expect(waldFileTime(DateTime(2026, 12, 23, 10, 52, 39), now: now),
        '12-23 10:52');
    expect(waldFileTime(DateTime(2022, 12, 24, 9), now: now), '2022-12-24');
  });
}
