import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/formatter/id_formatter.dart';
import 'package:flutter_hbb/models/file_model.dart';
import 'package:flutter_hbb/models/peer_model.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/wald_peer_names.dart';
import 'package:percent_indicator/linear_percent_indicator.dart';

/// Waldlust(DSK-07): 파일 전송 창(desktop/pages/file_manager_page.dart)의 조각 — 도구 버튼, 보내기 버튼, 아래 전송 줄.

/// 목록에 보이는 짧은 수정일. 오늘은 '오늘 09:12', 올해는 '12-23 10:52', 그 전은 '2022-12-12'.
String waldFileTime(DateTime time, {DateTime? now}) {
  final today = now ?? DateTime.now();
  String two(int n) => n.toString().padLeft(2, '0');
  final clock = '${two(time.hour)}:${two(time.minute)}';
  if (time.year != today.year) {
    return '${time.year}-${two(time.month)}-${two(time.day)}';
  }
  if (time.month == today.month && time.day == today.day) {
    return '${translate('wald-today')} $clock';
  }
  return '${two(time.month)}-${two(time.day)} $clock';
}

/// 창 제목에 쓰는 기기 이름 — 주소록(어드민) 이름, 직접 지은 이름, 없으면 ID.
String waldPeerTitle(String id) {
  final alias = bind.mainGetPeerOptionSync(id: id, key: 'alias');
  final peer =
      WaldPeerNames.instance.apply(Peer.fromJson({'id': id, 'alias': alias}));
  return peer.alias.isEmpty ? formatID(id) : peer.alias;
}

/// 전송 줄에 보일 작업 하나. 진행 중 → 멈춤 → 실패 → 마지막 순으로 고른다.
JobProgress? waldCurrentJob(List<JobProgress> jobs) {
  for (final state in [JobState.inProgress, JobState.none, JobState.paused]) {
    for (final job in jobs) {
      if (job.state == state) return job;
    }
  }
  for (final job in jobs.reversed) {
    if (job.state == JobState.error) return job;
  }
  return jobs.isEmpty ? null : jobs.last;
}

/// 아직 끝나지 않은 작업(대기·진행 중·멈춤).
bool waldJobPending(JobProgress job) =>
    job.state != JobState.done && job.state != JobState.error;

/// 끝난 작업(완료·취소·실패)을 최근에 끝난 것부터.
List<JobProgress> waldEndedJobs(List<JobProgress> jobs) =>
    jobs.where((e) => !waldJobPending(e)).toList()
      ..sort((a, b) => b.time.compareTo(a.time));

/// 28px 회색 아이콘 버튼. 누를 수 없으면 흐리게 보인다.
class WaldFileToolButton extends StatelessWidget {
  static const size = 28.0;

  final String tooltip;
  final IconData icon;
  final VoidCallback? onPressed;

  const WaldFileToolButton(
      {super.key,
      required this.tooltip,
      required this.icon,
      required this.onPressed});

  @override
  Widget build(BuildContext context) {
    return Tooltip(
      message: tooltip.isEmpty ? '' : translate(tooltip),
      waitDuration: const Duration(milliseconds: 300),
      child: Material(
        color: WaldPalette.neutral100,
        borderRadius: BorderRadius.circular(7),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onPressed,
          hoverColor: WaldPalette.neutral200,
          splashColor: Colors.transparent,
          child: waldIconBox(icon,
              box: size,
              size: WaldSize.iconSm,
              color: onPressed == null
                  ? WaldPalette.neutral300
                  : WaldPalette.neutral900),
        ),
      ),
    );
  }
}

/// 제목 줄 오른쪽의 보내기·받기 버튼. 고른 개수를 적고, 고른 것이 없으면 왜 누를 수 없는지 적는다.
class WaldSendButton extends StatelessWidget {
  final bool isLocal;
  final int count;
  final VoidCallback onPressed;

  const WaldSendButton(
      {super.key,
      required this.isLocal,
      required this.count,
      required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final label = Text(
      translate(count == 0
          ? (isLocal ? 'wald-ft-pick-send' : 'wald-ft-pick-receive')
          : (isLocal ? 'wald-ft-send-{$count}' : 'wald-ft-receive-{$count}')),
      strutStyle: waldButtonStrut(13),
    );
    final arrow = Icon(
        isLocal ? LucideIcons.arrowRight300 : LucideIcons.arrowLeft300,
        size: 15);
    return SizedBox(
      height: 28,
      child: ElevatedButton(
        style: ElevatedButton.styleFrom(
          minimumSize: const Size(0, 28),
          padding: const EdgeInsets.symmetric(horizontal: 12),
          disabledBackgroundColor: WaldPalette.neutral100,
          disabledForegroundColor: WaldPalette.neutral500,
          textStyle: TextStyle(
              fontFamily: waldFontFamily,
              fontSize: 13,
              fontWeight: FontWeight.w500),
        ),
        onPressed: count == 0 ? null : onPressed,
        // 화살표는 파일이 가는 쪽에 둔다.
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          if (!isLocal) ...[arrow, const SizedBox(width: 6)],
          label,
          if (isLocal) ...[const SizedBox(width: 6), arrow],
        ]),
      ),
    );
  }
}

/// 창 아래의 전송 줄. 지금 하는 작업 하나와 남은 개수를 보이고, 누르면 전송 내역([WaldTransferPanel])을 연다.
/// 내역을 언제든 열 수 있게 전송이 없을 때도 보인다.
class WaldTransferBar extends StatelessWidget {
  final List<JobProgress> jobs;
  final Widget Function(JobProgress) iconOf;
  final String Function(JobProgress) nameOf;
  final Color Function(JobProgress) colorOf;
  final Widget Function(JobProgress) actionsOf;
  final void Function(JobProgress) onResume;
  final void Function(JobProgress) onCancel;
  final VoidCallback onOpenHistory;

  const WaldTransferBar(
      {super.key,
      required this.jobs,
      required this.iconOf,
      required this.nameOf,
      required this.colorOf,
      required this.actionsOf,
      required this.onResume,
      required this.onCancel,
      required this.onOpenHistory});

  @override
  Widget build(BuildContext context) {
    final job = waldCurrentJob(jobs);
    final pending = jobs.where(waldJobPending).length;
    final failed = jobs.where((e) => e.state == JobState.error).length;
    final done = jobs.length - pending - failed;
    // 한 건뿐이면 그 상태를, 여러 건이 끝났으면 개수를 적는다.
    final summary = pending > 0
        ? (pending > 1 ? translate('wald-ft-left-{${pending - 1}}') : '')
        : jobs.length == 1
            ? ''
            : [
                if (done > 0) translate('wald-ft-done-{$done}'),
                if (failed > 0) translate('wald-ft-failed-{$failed}'),
              ].join(' · ');
    const grey = TextStyle(fontSize: 12, color: WaldPalette.neutral500);
    return Material(
      color: WaldPalette.white,
      shape: RoundedRectangleBorder(
          side: const BorderSide(color: WaldPalette.neutral200),
          borderRadius: BorderRadius.circular(9)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onOpenHistory,
        hoverColor: WaldPalette.neutral50,
        splashColor: Colors.transparent,
        child: Container(
          height: 40,
          padding: const EdgeInsets.only(left: 12, right: 6),
          child: LayoutBuilder(
              builder: (context, constraints) => Row(children: [
                    if (job == null)
                      Expanded(
                          child: Text(translate('No transfers in progress'),
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: grey))
                    else ...[
                      ..._current(job, constraints.maxWidth * 0.35),
                      if (summary.isNotEmpty) ...[
                        const SizedBox(width: 10),
                        Text(summary, style: grey),
                      ],
                      const SizedBox(width: 8),
                      if (jobs.length == 1) actionsOf(job),
                      if (job.state == JobState.paused)
                        _button(
                            Icons.play_arrow, 'Resume', () => onResume(job)),
                      if (waldJobPending(job))
                        _button(Icons.close, 'Cancel', () => onCancel(job)),
                    ],
                    const SizedBox(width: 6),
                    TextButton.icon(
                      onPressed: onOpenHistory,
                      style: TextButton.styleFrom(
                        foregroundColor: WaldPalette.neutral900,
                        minimumSize: const Size(0, 28),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                        textStyle: TextStyle(
                            fontFamily: waldFontFamily,
                            fontSize: 13,
                            fontWeight: FontWeight.w500),
                      ),
                      icon: const Icon(LucideIcons.history300,
                          size: WaldSize.iconSm),
                      label: Text(translate('wald-ft-history'),
                          strutStyle: waldButtonStrut(13)),
                    ),
                  ])),
        ),
      ),
    );
  }

  /// 작업 하나 — 아이콘, 이름, 진행 막대(끝났으면 결과).
  List<Widget> _current(JobProgress job, double maxNameWidth) => [
        IconTheme.merge(
            data: const IconThemeData(size: WaldSize.iconSm),
            child: iconOf(job)),
        const SizedBox(width: 8),
        // 이름은 제 너비만 쓰고 남는 자리는 진행 막대가 쓴다.
        ConstrainedBox(
          constraints: BoxConstraints(maxWidth: maxNameWidth),
          child: Tooltip(
            message: job.jobName,
            waitDuration: const Duration(milliseconds: 500),
            child: Text(nameOf(job),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style:
                    const TextStyle(fontSize: 13, fontWeight: FontWeight.w500)),
          ),
        ),
        const SizedBox(width: 12),
        if (job.type == JobType.transfer && job.state == JobState.inProgress)
          Expanded(
            child: Row(children: [
              Expanded(
                child: LinearPercentIndicator(
                  padding: EdgeInsets.zero,
                  barRadius: const Radius.circular(3),
                  lineHeight: 5,
                  percent: job.percent.clamp(0.0, 1.0),
                  progressColor: WaldPalette.neutral900,
                  backgroundColor: WaldPalette.neutral200,
                ),
              ),
              const SizedBox(width: 10),
              Text('${job.percentText} · ${readableFileSize(job.speed)}/s',
                  style: const TextStyle(
                      fontSize: 12,
                      fontFeatures: [FontFeature.tabularFigures()])),
            ]),
          )
        else
          Expanded(
            child: Text(waldJobStatus(job),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, color: colorOf(job))),
          ),
      ];

  Widget _button(IconData icon, String tooltip, VoidCallback onPressed) =>
      Tooltip(
        message: translate(tooltip),
        child: InkResponse(
          onTap: onPressed,
          radius: 16,
          child: waldIconBox(waldIcon(icon), box: 28, size: WaldSize.iconSm),
        ),
      );
}

/// 결과 글. 취소한 전송은 다 옮긴 것처럼 개수·크기가 붙지 않게 '취소'만, 실패는 이유를 적는다.
String waldJobStatus(JobProgress job) {
  if (job.state == JobState.done && job.err == 'cancel') return job.display();
  if (job.state == JobState.error && job.err.isNotEmpty) {
    return '${job.display()}: ${translate(job.err)}';
  }
  if (job.state == JobState.paused) {
    return '${translate('Paused')}, ${job.getStatus()}';
  }
  return job.getStatus();
}

/// 전송 내역 — 진행 중인 전송은 시작한 차례대로, 끝난 전송은 최근 것부터 보인다. 창을 닫을 때까지 남는다.
class WaldTransferPanel extends StatelessWidget {
  static const width = 320.0;

  final List<JobProgress> jobs;
  final Widget Function(JobProgress) itemOf;
  final VoidCallback onClear;
  final VoidCallback onClose;

  const WaldTransferPanel(
      {super.key,
      required this.jobs,
      required this.itemOf,
      required this.onClear,
      required this.onClose});

  @override
  Widget build(BuildContext context) {
    final active = jobs.where(waldJobPending).toList();
    final ended = waldEndedJobs(jobs);
    // 묶음 제목(문자열)과 작업을 한 목록으로 늘어놓는다.
    final rows = <Object>[
      if (active.isNotEmpty) ...[
        '${translate('wald-ft-active')} ${active.length}',
        ...active
      ],
      if (ended.isNotEmpty) ...[
        '${translate('wald-ft-ended')} ${ended.length}',
        ...ended
      ],
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(children: [
          Container(
            decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(7),
                color: WaldPalette.neutral100),
            child: waldIconBox(LucideIcons.history300,
                box: 28, size: WaldSize.iconSm, color: WaldPalette.neutral900),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: Text(translate('wald-ft-history'),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                    fontSize: 14,
                    fontWeight: FontWeight.w600,
                    color: WaldPalette.neutral900)),
          ),
          WaldFileToolButton(
              tooltip: 'wald-ft-clear',
              icon: waldIcon(Icons.delete_outline),
              onPressed: ended.isEmpty ? null : onClear),
          const SizedBox(width: 4),
          WaldFileToolButton(
              tooltip: 'Close',
              icon: waldIcon(Icons.close),
              onPressed: onClose),
        ]),
        const SizedBox(height: 8),
        Expanded(
          child: Container(
            decoration: waldCardDecoration(),
            clipBehavior: Clip.antiAlias,
            child: rows.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(24),
                      child: Text(translate('wald-ft-empty'),
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                              fontSize: 13, color: WaldPalette.neutral500)),
                    ),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.only(bottom: 6),
                    itemCount: rows.length,
                    itemBuilder: (context, index) {
                      final row = rows[index];
                      return row is JobProgress
                          ? itemOf(row)
                          : Padding(
                              padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
                              child: Text('$row',
                                  style: const TextStyle(
                                      fontSize: 12,
                                      fontWeight: FontWeight.w500,
                                      color: WaldPalette.neutral500)),
                            );
                    }),
          ),
        ),
      ],
    );
  }
}
