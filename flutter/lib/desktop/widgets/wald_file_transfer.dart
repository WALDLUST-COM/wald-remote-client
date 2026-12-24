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

bool _pending(JobProgress job) =>
    job.state != JobState.done && job.state != JobState.error;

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

/// 창 아래의 전송 줄. 지금 하는 작업 하나와 남은 개수를 보이고, 누르면 전체 목록을 펼친다.
class WaldTransferBar extends StatelessWidget {
  final List<JobProgress> jobs;
  final bool expanded;
  final Widget Function(JobProgress) iconOf;
  final String Function(JobProgress) nameOf;
  final Color Function(JobProgress) colorOf;
  final Widget Function(JobProgress) actionsOf;
  final void Function(JobProgress) onResume;
  final void Function(JobProgress) onCancel;
  final VoidCallback onToggle;
  final VoidCallback onClear;

  const WaldTransferBar(
      {super.key,
      required this.jobs,
      required this.expanded,
      required this.iconOf,
      required this.nameOf,
      required this.colorOf,
      required this.actionsOf,
      required this.onResume,
      required this.onCancel,
      required this.onToggle,
      required this.onClear});

  @override
  Widget build(BuildContext context) {
    final job = waldCurrentJob(jobs);
    if (job == null) return const SizedBox.shrink();
    final pending = jobs.where(_pending).length;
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
        onTap: onToggle,
        hoverColor: WaldPalette.neutral50,
        splashColor: Colors.transparent,
        child: Container(
          height: 40,
          padding: const EdgeInsets.only(left: 12, right: 6),
          child: LayoutBuilder(
              builder: (context, constraints) => Row(children: [
                    IconTheme.merge(
                        data: const IconThemeData(size: WaldSize.iconSm),
                        child: iconOf(job)),
                    const SizedBox(width: 8),
                    // 이름은 제 너비만 쓰고 남는 자리는 진행 막대가 쓴다.
                    ConstrainedBox(
                      constraints:
                          BoxConstraints(maxWidth: constraints.maxWidth * 0.35),
                      child: Tooltip(
                        message: job.jobName,
                        waitDuration: const Duration(milliseconds: 500),
                        child: Text(nameOf(job),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                                fontSize: 13, fontWeight: FontWeight.w500)),
                      ),
                    ),
                    const SizedBox(width: 12),
                    if (job.type == JobType.transfer &&
                        job.state == JobState.inProgress)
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
                          Text(
                              '${job.percentText} · ${readableFileSize(job.speed)}/s',
                              style: const TextStyle(
                                  fontSize: 12,
                                  fontFeatures: [
                                    FontFeature.tabularFigures()
                                  ])),
                        ]),
                      )
                    else
                      Expanded(
                        child: Text(job.getStatus(),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style:
                                TextStyle(fontSize: 12, color: colorOf(job))),
                      ),
                    if (summary.isNotEmpty) ...[
                      const SizedBox(width: 10),
                      Text(summary, style: grey),
                    ],
                    const SizedBox(width: 8),
                    if (jobs.length == 1) actionsOf(job),
                    if (job.state == JobState.paused)
                      _button(Icons.play_arrow, 'Resume', () => onResume(job)),
                    Tooltip(
                      message: translate(
                          expanded ? 'wald-ft-collapse' : 'wald-ft-expand'),
                      child: waldIconBox(
                          waldIcon(
                              expanded ? Icons.expand_more : Icons.expand_less),
                          box: 28,
                          size: WaldSize.iconSm),
                    ),
                    pending > 0
                        ? _button(Icons.close, 'Cancel', () => onCancel(job))
                        : _button(Icons.close, 'Clear', onClear),
                  ])),
        ),
      ),
    );
  }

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
