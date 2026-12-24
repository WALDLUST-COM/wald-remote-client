import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:extended_text/extended_text.dart';
import 'package:flutter_hbb/common/wald_local_open.dart';
import 'package:flutter_hbb/common/widgets/dialog.dart';
import 'package:flutter_hbb/common/widgets/wald_ab.dart';
import 'package:flutter_hbb/common/widgets/wald_menu.dart';
import 'package:flutter_hbb/desktop/widgets/dragable_divider.dart';
import 'package:percent_indicator/percent_indicator.dart';
import 'package:desktop_drop/desktop_drop.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_breadcrumb/flutter_breadcrumb.dart';
import 'package:flutter_hbb/desktop/widgets/list_search_action_listener.dart';
import 'package:flutter_hbb/desktop/widgets/tabbar_widget.dart';
import 'package:flutter_hbb/desktop/widgets/wald_file_transfer.dart';
import 'package:flutter_hbb/models/file_model.dart';
import 'package:get/get.dart';
import 'package:flutter_hbb/web/dummy.dart'
    if (dart.library.html) 'package:flutter_hbb/web/web_unique.dart';

import '../../consts.dart';
import '../../desktop/widgets/material_mod_popup_menu.dart' as mod_menu;
import '../../common.dart';
import '../../models/model.dart';
import '../../models/platform_model.dart';
import '../widgets/popup_menu.dart';

/// status of location bar
enum LocationStatus {
  /// normal bread crumb bar
  bread,

  /// show path text field
  pathLocation,

  /// show file search bar text field
  fileSearchBar
}

/// The status of currently focused scope of the mouse
enum MouseFocusScope {
  /// Mouse is in local field.
  local,

  /// Mouse is in remote field.
  remote,

  /// Mouse is not in local field, remote neither.
  none
}

// Waldlust(DSK-07): 디자인 미리보기(test/wald_preview.dart)는 연결 없이 화면만 띄운다.
@visibleForTesting
bool waldFileManagerPreview = false;

// Waldlust(DSK-07): 수정일('12-23 10:52')·크기('1023.9 KB' 약 52 + 오른쪽 여백) 칸의 처음 너비. 남는 너비는 이름 칸.
const double _kWaldModifiedColWidth = 88;
const double _kWaldSizeColWidth = 76;
// 창 가장자리·두 목록 사이의 여백.
const double _kWaldPanelMargin = 16;
const double _kWaldPanelGap = 12;
// 전송 내역을 오른쪽에 둘 수 있는 창 너비. 더 좁으면 목록 아래에 [_kWaldHistoryHeight] 높이로 둔다.
const double _kWaldHistorySideMin = 1000;
const double _kWaldHistoryHeight = 240;
// 전송 내역을 열어 두었는지('Y'). 다음에 여는 창도 따른다.
const String _kWaldHistoryOption = 'wald-ft-history';

class FileManagerPage extends StatefulWidget {
  FileManagerPage(
      {Key? key,
      required this.id,
      required this.password,
      required this.isSharedPassword,
      this.tabController,
      this.connToken,
      this.forceRelay})
      : super(key: key);
  final String id;
  final String? password;
  final bool? isSharedPassword;
  final bool? forceRelay;
  final String? connToken;
  final DesktopTabController? tabController;
  final SimpleWrapper<State<FileManagerPage>?> _lastState = SimpleWrapper(null);

  FFI get ffi => (_lastState.value! as _FileManagerPageState)._ffi;

  @override
  State<StatefulWidget> createState() {
    final state = _FileManagerPageState();
    _lastState.value = state;
    return state;
  }
}

class _FileManagerPageState extends State<FileManagerPage>
    with AutomaticKeepAliveClientMixin, WidgetsBindingObserver {
  final _mouseFocusScope = Rx<MouseFocusScope>(MouseFocusScope.none);

  final _dropMaskVisible = false.obs; // TODO impl drop mask
  final _overlayKeyState = OverlayKeyState();
  final _uniqueKey = UniqueKey();
  // Waldlust(DSK-07): 전송 내역을 열어 두었는지.
  final _historyOpen =
      (bind.mainGetLocalOption(key: _kWaldHistoryOption) == 'Y').obs;
  // Waldlust(DSK-07): 내 파일 목록에 놓은 경로로 옮길 때 쓴다(부록 A-37).
  final _localViewKey = GlobalKey<_FileManagerViewState>();

  late FFI _ffi;

  FileModel get model => _ffi.fileModel;
  JobController get jobController => model.jobController;

  @override
  void initState() {
    super.initState();
    _ffi = FFI(null);
    if (waldFileManagerPreview) {
      Get.put<FFI>(_ffi, tag: 'ft_${widget.id}');
      _ffi.dialogManager.setOverlayState(_overlayKeyState);
      return;
    }
    _ffi.start(widget.id,
        isFileTransfer: true,
        password: widget.password,
        isSharedPassword: widget.isSharedPassword,
        connToken: widget.connToken,
        forceRelay: widget.forceRelay);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _ffi.dialogManager
          .showLoading(translate('Connecting...'), onCancel: closeConnection);
    });
    Get.put<FFI>(_ffi, tag: 'ft_${widget.id}');
    WakelockManager.enable(_uniqueKey);
    if (isWeb) {
      _ffi.ffiModel.updateEventListener(_ffi.sessionId, widget.id);
    }
    debugPrint("File manager page init success with id ${widget.id}");
    _ffi.dialogManager.setOverlayState(_overlayKeyState);
    // Call onSelected in post frame callback, since we cannot guarantee that the callback will not call setState.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      widget.tabController?.onSelected?.call(widget.id);
    });
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void dispose() {
    model.close().whenComplete(() {
      _ffi.close();
      _ffi.dialogManager.dismissAll();
      WakelockManager.disable(_uniqueKey);
      Get.delete<FFI>(tag: 'ft_${widget.id}');
    });
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  bool get wantKeepAlive => true;

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    super.didChangeAppLifecycleState(state);
    if (state == AppLifecycleState.resumed) {
      jobController.jobTable.refresh();
    }
  }

  Widget willPopScope(Widget child) {
    if (isWeb) {
      return WillPopScope(
        onWillPop: () async {
          clientClose(_ffi.sessionId, _ffi);
          return false;
        },
        child: child,
      );
    } else {
      return child;
    }
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    return Overlay(key: _overlayKeyState.key, initialEntries: [
      OverlayEntry(builder: (_) {
        final lists = Row(
          children: [
            if (!isWeb)
              Expanded(
                  child: dropArea(FileManagerView(
                      model.localController, _ffi, _mouseFocusScope,
                      peerId: widget.id, key: _localViewKey))),
            Expanded(
                child: dropArea(FileManagerView(
                    model.remoteController, _ffi, _mouseFocusScope,
                    peerId: widget.id))),
          ],
        );
        return willPopScope(Scaffold(
          backgroundColor: Theme.of(context).scaffoldBackgroundColor,
          // Waldlust(DSK-07): 목록 두 개가 창을 반씩 쓰고, 전송 상태는 아래 한 줄로 보인다.
          // 전송 내역을 열면 그 줄 대신 오른쪽(좁은 창은 아래)에 전체 목록이 나온다.
          body: LayoutBuilder(builder: (context, constraints) {
            final canSide = constraints.maxWidth >= _kWaldHistorySideMin;
            return Obx(() {
              final open = _historyOpen.value;
              final side = open && canSide;
              final media = MediaQuery.of(context);
              final taken =
                  side ? WaldTransferPanel.width + _kWaldPanelMargin : 0.0;
              return Row(children: [
                Expanded(
                  child: Column(children: [
                    Expanded(
                      // 목록의 칸 너비는 창 너비로 정한다(_handleColumnPorportions). 내역이 쓰는 너비를 빼 준다.
                      child: MediaQuery(
                        data: media.copyWith(
                            size: Size(
                                media.size.width - taken, media.size.height)),
                        child: lists,
                      ),
                    ),
                    if (!side) statusList(history: open),
                  ]),
                ),
                if (side) statusList(history: true, side: true),
              ]);
            });
          }),
        ));
      })
    ]);
  }

  Widget dropArea(FileManagerView fileView) {
    return DropTarget(
        onDragDone: (detail) =>
            handleDragDone(detail, fileView.controller.isLocal),
        onDragEntered: (enter) {
          _dropMaskVisible.value = true;
        },
        onDragExited: (exit) {
          _dropMaskVisible.value = false;
        },
        child: fileView);
  }

  // Waldlust(DSK-07): 전송 내역을 열고 닫는다.
  void _setHistoryOpen(bool open) {
    _historyOpen.value = open;
    bind.mainSetLocalOption(key: _kWaldHistoryOption, value: open ? 'Y' : '');
  }

  // Waldlust(DSK-07): 하던 전송은 멈추고 '취소'로 내역에 남긴다. 끝난 항목은 내역에서 지운다(파일은 그대로다).
  void _waldCloseJob(JobProgress job) {
    if (job.type == JobType.transfer && waldJobPending(job)) {
      job
        ..err = 'cancel'
        ..recvJobRes = true
        ..state = JobState.done;
      jobController.jobTable.refresh();
    } else {
      jobController.jobTable.remove(job);
    }
    jobController.cancelJob(job.id);
  }

  /// transfer status list
  /// watch transfer status
  // Waldlust(DSK-07): [history]가 참이면 전송 내역([side]면 오른쪽, 아니면 아래), 거짓이면 아래 한 줄.
  Widget statusList({required bool history, bool side = false}) {
    // Waldlust(DSK-07, 부록 A-36): 상태색 — 오류 빨강·일시정지 주황·완료 초록(취소·건너뜀은 회색),
    // 그 밖은 아이콘 검정·글자 회색. 판정은 JobProgress.display() 와 같다.
    Color stateColor(JobProgress job, {bool text = false}) {
      switch (job.state) {
        case JobState.error:
          return WaldPalette.red600;
        case JobState.paused:
          return WaldPalette.amber600;
        case JobState.done:
          if (job.err == 'cancel' || job.err == 'skipped') {
            return WaldPalette.neutral500;
          }
          return text ? WaldPalette.green700 : WaldPalette.green600;
        default:
          return text ? WaldPalette.neutral500 : WaldPalette.neutral900;
      }
    }

    Widget getIcon(JobProgress job) {
      final color = stateColor(job);
      switch (job.type) {
        case JobType.deleteDir:
        case JobType.deleteFile:
          return Icon(waldIcon(Icons.delete_outline), color: color);
        default:
          // Waldlust(DSK-07): '<'·'>' 화살표 대신 받기·보내기 아이콘.
          return Icon(
              waldIcon(job.isRemoteToLocal ? Icons.download : Icons.upload),
              color: color);
      }
    }

    // Waldlust(DSK-07): 전체 경로 대신 마지막 이름만 보인다(툴팁은 전체 경로).
    // 원격이 Windows 면 '\' 로 나뉘어 path.basename 으로는 못 자른다.
    String displayName(JobProgress job) {
      final parts = job.jobName.split(RegExp(r'[\\/]'))
        ..removeWhere((e) => e.isEmpty);
      return parts.isEmpty ? job.jobName : parts.last;
    }

    Widget historyItem(JobProgress item) {
      final pending = waldJobPending(item);
      final status = waldJobStatus(item);
      Widget button(IconData icon, String tooltip, VoidCallback onPressed) =>
          Tooltip(
            message: translate(tooltip),
            child: InkResponse(
              onTap: onPressed,
              radius: 14,
              child: waldIconBox(waldIcon(icon),
                  box: 24,
                  size: WaldSize.iconSm,
                  color: WaldPalette.neutral500),
            ),
          );
      return Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 6, 8),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            IconTheme.merge(
                data: const IconThemeData(size: WaldSize.iconSm),
                child: getIcon(item).marginOnly(top: 2)),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Tooltip(
                    waitDuration: const Duration(milliseconds: 500),
                    message: item.jobName,
                    child: ExtendedText(
                      displayName(item),
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                          fontSize: 13, fontWeight: FontWeight.w500),
                      overflowWidget: const TextOverflowWidget(
                          child: Text("..."),
                          position: TextOverflowPosition.start),
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(children: [
                    Expanded(
                      child: Tooltip(
                        waitDuration: const Duration(milliseconds: 500),
                        message: status,
                        child: Text(status,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 12,
                                color: stateColor(item, text: true))),
                      ),
                    ),
                    if (!pending)
                      Text(waldFileTime(item.time),
                          style: const TextStyle(
                              fontSize: 12, color: WaldPalette.neutral500)),
                  ]),
                  if (item.type == JobType.transfer &&
                      item.state == JobState.inProgress)
                    LinearPercentIndicator(
                      animateFromLastPercent: true,
                      padding: EdgeInsets.zero,
                      trailing: SizedBox(
                        width: 40,
                        child: Text(
                          item.percentText,
                          textAlign: TextAlign.right,
                          style: const TextStyle(
                            fontSize: WaldSize.smallFont,
                            color: WaldPalette.neutral600,
                            fontFeatures: [FontFeature.tabularFigures()],
                          ),
                        ),
                      ),
                      barRadius: const Radius.circular(3),
                      percent: item.percent.clamp(0.0, 1.0),
                      progressColor: WaldPalette.neutral900,
                      backgroundColor: WaldPalette.neutral200,
                      lineHeight: 5,
                    ).paddingOnly(top: 6),
                  _waldReceivedActions(item, top: 6),
                ],
              ),
            ),
            const SizedBox(width: 4),
            if (item.state == JobState.paused)
              button(Icons.play_arrow, 'Resume',
                  () => jobController.resumeJob(item.id)),
            button(Icons.close, pending ? 'Cancel' : 'wald-ft-remove',
                () => _waldCloseJob(item)),
          ],
        ),
      );
    }

    if (history) {
      return Container(
        width: side ? WaldTransferPanel.width + _kWaldPanelMargin : null,
        height: side ? null : _kWaldHistoryHeight,
        padding: side
            ? const EdgeInsets.fromLTRB(0, 14, _kWaldPanelMargin, 12)
            : const EdgeInsets.fromLTRB(
                _kWaldPanelMargin, 0, _kWaldPanelMargin, 12),
        child: Obx(() => WaldTransferPanel(
              jobs: jobController.jobTable.toList(),
              itemOf: historyItem,
              onClear: () {
                for (final job in waldEndedJobs(jobController.jobTable)) {
                  _waldCloseJob(job);
                }
              },
              onClose: () => _setHistoryOpen(false),
            )),
      );
    }

    return Padding(
      padding: const EdgeInsets.fromLTRB(
          _kWaldPanelMargin, 0, _kWaldPanelMargin, _kWaldPanelMargin),
      child: Obx(() => WaldTransferBar(
            jobs: jobController.jobTable.toList(),
            iconOf: getIcon,
            nameOf: displayName,
            colorOf: (job) => stateColor(job, text: true),
            actionsOf: _waldReceivedActions,
            onOpenHistory: () => _setHistoryOpen(true),
            onResume: (job) => jobController.resumeJob(job.id),
            onCancel: _waldCloseJob,
          )),
    );
  }

  /// Waldlust(DSK-08): 받기가 끝난 항목의 [파일 열기]·[폴더 열기].
  /// 실행 파일과 폴더는 [폴더 열기]만 둔다(명세 Q-16 (c)).
  Widget _waldReceivedActions(JobProgress job, {double top = 0}) {
    if (isWeb ||
        job.type != JobType.transfer ||
        !job.isRemoteToLocal ||
        job.state != JobState.done ||
        job.err == 'cancel' ||
        job.to.isEmpty) {
      return const SizedBox.shrink();
    }
    final type = FileSystemEntity.typeSync(job.to);
    if (type == FileSystemEntityType.notFound) {
      return const SizedBox.shrink();
    }
    final canOpen =
        type == FileSystemEntityType.file && !waldIsExecutable(job.to);
    Widget button(IconData icon, String label, VoidCallback onPressed) =>
        OutlinedButton.icon(
          onPressed: onPressed,
          style: ButtonStyle(
            padding: const WidgetStatePropertyAll(
                EdgeInsets.symmetric(horizontal: 10)),
            minimumSize: const WidgetStatePropertyAll(Size(0, 26)),
            iconSize: const WidgetStatePropertyAll(14),
            textStyle: WidgetStatePropertyAll(TextStyle(
                fontFamily: waldFontFamily,
                fontSize: WaldSize.smallFont,
                fontWeight: FontWeight.w500)),
          ),
          icon: Icon(waldIcon(icon)),
          label: Text(translate(label),
              strutStyle: waldButtonStrut(WaldSize.smallFont)),
        );
    return Wrap(
      spacing: 6,
      runSpacing: 6,
      children: [
        if (canOpen)
          button(Icons.launch_outlined, 'Open file',
              () => waldOpenLocalFile(job.to)),
        button(Icons.folder_open, 'Open folder',
            () => waldRevealLocalPath(job.to)),
      ],
    ).marginOnly(top: top);
  }

  void handleDragDone(DropDoneDetails details, bool isLocal) {
    if (isLocal) {
      // Waldlust(DSK-07): 내 파일 목록에 놓으면 그 경로로 옮긴다(부록 A-37).
      _localViewKey.currentState?.waldOpenDropped(details);
      return;
    }
    // Waldlust(DSK-07): 원격 목록에 놓은 내 파일(Finder·탐색기에서 끌어 온 것)은 확인 창을 거쳐
    // 원격의 지금 폴더로 보낸다. 2026-10-16 오전송 우려로 막았다가(부록 A-37) 2026-11-26 사용자
    // 결정으로 확인 창을 붙여 되살렸다. 업스트림은 원격 쪽 항목으로 만들어 그 경로를 원격에서
    // 받아 왔다(0c5d7027f).
    _waldSendDropped(details);
  }

  Future<void> _waldSendDropped(DropDoneDetails details) async {
    final items = SelectedItems(isLocal: true);
    for (var file in details.files) {
      final type = FileSystemEntity.typeSync(file.path);
      if (type == FileSystemEntityType.notFound) continue;
      items.add(Entry()
        ..path = file.path
        ..name = file.name
        ..size = type == FileSystemEntityType.directory
            ? 0
            : File(file.path).lengthSync());
    }
    if (items.items.isEmpty) return;
    final otherSideData = model.remoteController.directoryData();
    final toPath = otherSideData.directory.path;
    if (toPath.isEmpty) return;
    final ok = await _waldConfirmSend(items.items.length, toPath);
    if (ok != true) return;
    model.localController.sendFiles(items, otherSideData);
  }

  Future<bool?> _waldConfirmSend(int count, String toPath) {
    return _ffi.dialogManager.show<bool>(
        (setState, Function(bool v) close, context) {
      cancel() => close(false);
      submit() => close(true);
      return CustomAlertDialog(
        contentBoxConstraints: BoxConstraints(minWidth: 400, maxWidth: 400),
        content: waldDialogHeader(
            badge: waldDialogBadge(waldIcon(Icons.upload_rounded))
                .marginOnly(right: 14),
            // 번역 함수가 '{N}' 의 N 을 번역문의 '{}' 에 넣는다(src/lang.rs extract_placeholder).
            title: translate('Send {$count} item(s) to remote?'),
            text: toPath),
        actions: [
          dialogButton(
            'Cancel',
            icon: Icon(waldIcon(Icons.close_rounded)),
            onPressed: cancel,
            isOutline: true,
          ),
          dialogButton('Send', onPressed: submit),
        ],
        onSubmit: submit,
        onCancel: cancel,
      );
    }, useAnimation: false);
  }
}

class FileManagerView extends StatefulWidget {
  final FileController controller;
  final FFI _ffi;
  final Rx<MouseFocusScope> _mouseFocusScope;
  final String peerId;

  FileManagerView(this.controller, this._ffi, this._mouseFocusScope,
      {super.key, required this.peerId});

  @override
  State<StatefulWidget> createState() => _FileManagerViewState();
}

class _FileManagerViewState extends State<FileManagerView> {
  final _locationStatus = LocationStatus.bread.obs;
  final _locationNode = FocusNode();
  final _locationBarKey = GlobalKey();
  final _searchText = "".obs;
  final _breadCrumbScroller = ScrollController();
  final _keyboardNode = FocusNode();
  final _listSearchBuffer = TimeoutStringBuffer();
  final _nameColWidth = 0.0.obs;
  final _modifiedColWidth = 0.0.obs;
  final _sizeColWidth = 0.0.obs;
  final _fileListScrollController = ScrollController();
  final _globalHeaderKey = GlobalKey();

  /// [_lastClickTime], [_lastClickEntry] help to handle double click
  var _lastClickTime =
      DateTime.now().millisecondsSinceEpoch - bind.getDoubleClickTime() - 1000;
  Entry? _lastClickEntry;

  double? _windowWidthPrev;
  double _fileTransferMinimumWidth = 0.0;

  FileController get controller => widget.controller;
  bool get isLocal => widget.controller.isLocal;
  FFI get _ffi => widget._ffi;
  SelectedItems get selectedItems => controller.selectedItems;

  @override
  void initState() {
    super.initState();
    // register location listener
    _locationNode.addListener(onLocationFocusChanged);
    controller.directory.listen((e) => breadCrumbScrollToEnd());
  }

  @override
  void dispose() {
    _locationNode.removeListener(onLocationFocusChanged);
    _locationNode.dispose();
    _keyboardNode.dispose();
    _breadCrumbScroller.dispose();
    _fileListScrollController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _handleColumnPorportions();
    // 두 목록 사이는 [_kWaldPanelGap] 하나, 창 가장자리는 [_kWaldPanelMargin].
    final left = isLocal || isWeb ? _kWaldPanelMargin : _kWaldPanelGap / 2;
    final right = isLocal ? _kWaldPanelGap / 2 : _kWaldPanelMargin;
    return Container(
      padding: EdgeInsets.fromLTRB(left, 14, right, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          headTools(),
          Expanded(
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                    child: MouseRegion(
                  onEnter: (evt) {
                    widget._mouseFocusScope.value = isLocal
                        ? MouseFocusScope.local
                        : MouseFocusScope.remote;
                    _keyboardNode.requestFocus();
                  },
                  onExit: (evt) =>
                      widget._mouseFocusScope.value = MouseFocusScope.none,
                  child: _buildFileList(context, _fileListScrollController),
                ))
              ],
            ),
          ),
        ],
      ),
    );
  }

  // Waldlust(DSK-07, 부록 A-36): 이름 칸을 가장 넓게. 수정일·크기 칸은 글자가 들어가는 너비로 두고 남는 너비를
  // 이름 칸에 준다. 창 너비가 바뀌면 목록 너비가 바뀐 만큼 이름 칸만 늘고 준다(전에는 세 칸 모두 창 너비 × 0.115 에서
  // 시작해 창 너비 비율로 늘고 줄었다).
  void _handleColumnPorportions() {
    final windowWidthNow = MediaQuery.of(context).size.width;
    final listShare = isWeb ? 1.0 : 0.5;
    if (_windowWidthPrev == null) {
      _windowWidthPrev = windowWidthNow;
      final defaultColumnWidth = windowWidthNow * 0.115;
      _fileTransferMinimumWidth = defaultColumnWidth / 3;
      // 목록 너비 = 패널 너비 − 바깥 여백(16 + 사이 6) − 카드 테두리·안쪽 1(양쪽) − 칸 사이 2 × 2.
      final listWidth = windowWidthNow * listShare -
          (_kWaldPanelMargin + (isWeb ? _kWaldPanelMargin : _kWaldPanelGap / 2)) -
          8;
      _modifiedColWidth.value = _kWaldModifiedColWidth;
      _sizeColWidth.value = _kWaldSizeColWidth;
      _nameColWidth.value = max(_fileTransferMinimumWidth,
          listWidth - _kWaldModifiedColWidth - _kWaldSizeColWidth);
    }

    if (_windowWidthPrev != windowWidthNow) {
      final delta = (windowWidthNow - _windowWidthPrev!) * listShare;
      _windowWidthPrev = windowWidthNow;
      _nameColWidth.value =
          max(_fileTransferMinimumWidth, _nameColWidth.value + delta);
    }
  }

  void onLocationFocusChanged() {
    debugPrint("focus changed on local");
    if (_locationNode.hasFocus) {
      // ignore
    } else {
      // lost focus, change to bread
      if (_locationStatus.value != LocationStatus.fileSearchBar) {
        _locationStatus.value = LocationStatus.bread;
      }
    }
  }

  // Waldlust(DSK-07): 제목 줄(기기 이름·보내기 버튼)과 도구 한 줄. 전에는 도구가 세 줄이라 목록이 창 가운데서 시작했다.
  // 자주 쓰지 않는 새로 고침·폴더 만들기·삭제는 ⋮ 메뉴로 옮겼다.
  Widget headTools() {
    var uploadButtonTapPosition = RelativeRect.fill;
    RxBool isUploadFolder =
        (bind.mainGetLocalOption(key: 'upload-folder-button') == 'Y').obs;
    return Column(
      children: [
        Row(
          children: [
            // Waldlust(DSK-07 — 부록 A-80): 주소록과 같은 OS 연한 바탕 + 진한 OS 색 로고.
            FutureBuilder<String>(
                future: bind.sessionGetPlatform(
                    sessionId: _ffi.sessionId, isRemote: !isLocal),
                builder: (context, snapshot) {
                  final platform = snapshot.data ?? '';
                  return Container(
                      width: 28,
                      height: 28,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(7),
                        color: waldPlatformAvatarBg(platform),
                      ),
                      child: snapshot.hasData && platform.isNotEmpty
                          ? waldPlatformIcon(platform, size: 18)
                          : const SizedBox.square(
                              dimension: 14,
                              child: CircularProgressIndicator(
                                strokeWidth: 2,
                                color: WaldPalette.neutral500,
                              )));
                }),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                  isLocal
                      ? translate('wald-ft-local')
                      : waldPeerTitle(widget.peerId),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                      color: WaldPalette.neutral900)),
            ),
            const SizedBox(width: 8),
            if (isWeb)
              Obx(() => ElevatedButton.icon(
                    style: ButtonStyle(
                      padding: MaterialStateProperty.all<EdgeInsetsGeometry>(
                          isLocal
                              ? EdgeInsets.only(left: 10)
                              : EdgeInsets.only(right: 10)),
                      backgroundColor: MaterialStateProperty.all(
                        selectedItems.items.isEmpty
                            ? MyTheme.accent80
                            : MyTheme.accent,
                      ),
                    ),
                    onPressed: () =>
                        {webselectFiles(is_folder: isUploadFolder.value)},
                    label: InkWell(
                      hoverColor: Colors.transparent,
                      splashColor: Colors.transparent,
                      highlightColor: Colors.transparent,
                      focusColor: Colors.transparent,
                      onTapDown: (e) {
                        final x = e.globalPosition.dx;
                        final y = e.globalPosition.dy;
                        uploadButtonTapPosition =
                            RelativeRect.fromLTRB(x, y, x, y);
                      },
                      onTap: () async {
                        final value = await showMenu<bool>(
                            context: context,
                            position: uploadButtonTapPosition,
                            items: [
                              PopupMenuItem<bool>(
                                value: false,
                                child: Text(translate('Upload files')),
                              ),
                              PopupMenuItem<bool>(
                                value: true,
                                child: Text(translate('Upload folder')),
                              ),
                            ]);
                        if (value != null) {
                          isUploadFolder.value = value;
                          bind.mainSetLocalOption(
                              key: 'upload-folder-button',
                              value: value ? 'Y' : '');
                          webselectFiles(is_folder: value);
                        }
                      },
                      child: Icon(waldIcon(Icons.arrow_drop_down)),
                    ),
                    icon: Text(
                      translate(isUploadFolder.isTrue
                          ? 'Upload folder'
                          : 'Upload files'),
                      textAlign: TextAlign.right,
                      style: TextStyle(
                        color: Colors.white,
                      ),
                    ).marginOnly(left: 8),
                  )).marginOnly(left: 16),
            Obx(() {
              final count = selectedItems.items.where((e) => !e.isDrive).length;
              return WaldSendButton(
                isLocal: isLocal,
                count: count,
                onPressed: () {
                  final otherSideData = controller.getOtherSideDirectoryData();
                  controller.sendFiles(selectedItems, otherSideData);
                  selectedItems.clear();
                },
              );
            }),
          ],
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            WaldFileToolButton(
              tooltip: 'Parent directory',
              icon: LucideIcons.arrowUp300,
              onPressed: () {
                selectedItems.clear();
                controller.goToParentDirectory();
              },
            ),
            const SizedBox(width: 5),
            WaldFileToolButton(
              tooltip: 'Home',
              icon: waldIcon(Icons.home),
              onPressed: () => controller.goToHomeDirectory(),
            ),
            const SizedBox(width: 5),
            Expanded(
              child: GestureDetector(
                onTap: () {
                  _locationStatus.value =
                      _locationStatus.value == LocationStatus.bread
                          ? LocationStatus.pathLocation
                          : LocationStatus.bread;
                  Future.delayed(Duration.zero, () {
                    if (_locationStatus.value == LocationStatus.pathLocation) {
                      _locationNode.requestFocus();
                    }
                  });
                },
                child: Container(
                  height: WaldFileToolButton.size,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(
                    color: WaldPalette.neutral100,
                    borderRadius: BorderRadius.circular(7),
                  ),
                  child: Obx(() => _locationStatus.value == LocationStatus.bread
                      ? buildBread()
                      : buildPathLocation()),
                ),
              ),
            ),
            const SizedBox(width: 5),
            Obx(() {
              switch (_locationStatus.value) {
                case LocationStatus.bread:
                  return WaldFileToolButton(
                    tooltip: 'Search',
                    icon: LucideIcons.search300,
                    onPressed: () {
                      _locationStatus.value = LocationStatus.fileSearchBar;
                      Future.delayed(
                          Duration.zero, () => _locationNode.requestFocus());
                    },
                  );
                case LocationStatus.pathLocation:
                  return WaldFileToolButton(
                      tooltip: '', icon: waldIcon(Icons.close), onPressed: null);
                case LocationStatus.fileSearchBar:
                  return WaldFileToolButton(
                    tooltip: 'Clear',
                    icon: waldIcon(Icons.close),
                    onPressed: () {
                      onSearchText("", isLocal);
                      _locationStatus.value = LocationStatus.bread;
                    },
                  );
              }
            }),
            const SizedBox(width: 5),
            menu(),
          ],
        ),
      ],
    );
  }

  void _createFolder() {
    final name = TextEditingController();
    String? errorText;
    _ffi.dialogManager.show((setState, close, context) {
      name.addListener(() {
        if (errorText != null) {
          setState(() {
            errorText = null;
          });
        }
      });
      submit() {
        if (name.value.text.isNotEmpty) {
          if (!PathUtil.validName(name.value.text,
              controller.options.value.isWindows)) {
            setState(() {
              errorText = translate("Invalid folder name");
            });
            return;
          }
          controller.createDir(PathUtil.join(
            controller.directory.value.path,
            name.value.text,
            controller.options.value.isWindows,
          ));
          close();
        }
      }

      cancel() => close(false);
      return CustomAlertDialog(
        title: Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            waldSvg("assets/folder_new.svg",
                color: MyTheme.accent),
            Text(
              translate("Create Folder"),
            ).paddingOnly(
              left: 10,
            ),
          ],
        ),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextFormField(
              decoration: InputDecoration(
                labelText: translate(
                  "Please enter the folder name",
                ),
                errorText: errorText,
              ),
              controller: name,
              autofocus: true,
            ).workaroundFreezeLinuxMint(),
          ],
        ),
        actions: [
          dialogButton(
            "Cancel",
            icon: Icon(waldIcon(Icons.close_rounded)),
            onPressed: cancel,
            isOutline: true,
          ),
          dialogButton(
            "Ok",
            icon: Icon(waldIcon(Icons.done_rounded)),
            onPressed: submit,
          ),
        ],
        onSubmit: submit,
        onCancel: cancel,
      );
    });
  }

  Widget menu() {
    // 고른 것이 없으면 '삭제'는 흐리게 둔다.
    final canDelete = SelectedItems.valid(selectedItems.items).obs;
    button(String text, VoidCallback proc, {RxBool? enabled}) =>
        MenuEntryButton<String>(
            childBuilder: (style) => Text(translate(text), style: style),
            proc: proc,
            enabled: enabled,
            padding: kDesktopMenuPadding,
            dismissOnClicked: true);
    final List<MenuEntryBase<String>> items = [
      button('Back', () {
        selectedItems.clear();
        controller.goBack();
      }),
      button('Refresh', () => controller.refresh()),
      MenuEntryDivider(),
      button('Create Folder', _createFolder),
      button('Delete', () async {
        await controller.removeAction(selectedItems);
        selectedItems.clear();
      }, enabled: canDelete),
      MenuEntryDivider(),
      button(
          'Select All',
          () => setState(() =>
              selectedItems.selectAll(controller.directory.value.entries))),
      button('Unselect All', () => selectedItems.clear()),
      MenuEntrySwitch<String>(
        switchType: SwitchType.scheckbox,
        text: translate("Show Hidden Files"),
        getter: () async {
          return controller.options.value.showHidden;
        },
        setter: (bool v) async {
          controller.toggleShowHidden();
        },
        padding: kDesktopMenuPadding,
        dismissOnClicked: true,
      ),
    ];

    return Builder(
      builder: (context) => WaldFileToolButton(
        tooltip: 'More',
        icon: waldIcon(Icons.more_vert),
        onPressed: () {
          canDelete.value = SelectedItems.valid(selectedItems.items);
          waldShowModMenu(
              context,
              items
                  .map((e) => e.build(
                      context,
                      MenuConfig(
                          commonColor: CustomPopupMenuTheme.commonColor,
                          height: CustomPopupMenuTheme.height,
                          dividerHeight: CustomPopupMenuTheme.dividerHeight)))
                  .expand((i) => i)
                  .toList());
        },
      ),
    );
  }

  Widget _buildFileList(
      BuildContext context, ScrollController scrollController) {
    final fd = controller.directory.value;
    final entries = fd.entries;
    Rx<Entry?> rightClickEntry = Rx(null);

    return ListSearchActionListener(
      node: _keyboardNode,
      buffer: _listSearchBuffer,
      onNext: (buffer) {
        debugPrint("searching next for $buffer");
        assert(buffer.length == 1);
        assert(selectedItems.items.length <= 1);
        var skipCount = 0;
        if (selectedItems.items.isNotEmpty) {
          final index = entries.indexOf(selectedItems.items.first);
          if (index < 0) {
            return;
          }
          skipCount = index + 1;
        }
        var searchResult = entries
            .skip(skipCount)
            .where((element) => element.name.toLowerCase().startsWith(buffer));
        if (searchResult.isEmpty) {
          // cannot find next, lets restart search from head
          debugPrint("restart search from head");
          searchResult = entries.where(
              (element) => element.name.toLowerCase().startsWith(buffer));
        }
        if (searchResult.isEmpty) {
          selectedItems.clear();
          return;
        }
        _jumpToEntry(isLocal, searchResult.first, scrollController,
            kDesktopFileTransferRowHeight);
      },
      onSearch: (buffer) {
        debugPrint("searching for $buffer");
        final selectedEntries = selectedItems;
        final searchResult = entries
            .where((element) => element.name.toLowerCase().startsWith(buffer));
        selectedEntries.clear();
        if (searchResult.isEmpty) {
          selectedItems.clear();
          return;
        }
        _jumpToEntry(isLocal, searchResult.first, scrollController,
            kDesktopFileTransferRowHeight);
      },
      child: Obx(() {
        final entries = controller.directory.value.entries;
        final filteredEntries = _searchText.isNotEmpty
            ? entries.where((element) {
                return element.name.contains(_searchText.value);
              }).toList(growable: false)
            : entries;
        final rows = filteredEntries.map((entry) {
          final sizeStr =
              entry.isFile ? readableFileSize(entry.size.toDouble()) : "";
          final lastModifiedStr = entry.isDrive
              ? " "
              : entry.lastModified().toString().replaceAll(".000", "");
          // Waldlust(DSK-07): 목록에는 '오늘 09:12'·'12-23 10:52'처럼 짧게, 초까지는 툴팁으로.
          final modifiedStr =
              entry.isDrive ? " " : waldFileTime(entry.lastModified());
          var secondaryPosition = RelativeRect.fromLTRB(0, 0, 0, 0);
          onTap() {
            final items = selectedItems;
            // handle double click
            if (_checkDoubleClick(entry)) {
              // Waldlust(DSK-08): 내 PC 파일은 OS 기본 앱으로 연다(실행 파일은 폴더에서 보기 — Q-16 (c)).
              // 원격 파일은 아무것도 하지 않는다. 업스트림은 파일에도 openDirectory 를 불러 조용히 실패했다.
              if (entry.isFile) {
                if (isLocal) waldOpenLocalFile(entry.path);
                return;
              }
              controller.openDirectory(entry.path);
              items.clear();
              return;
            }
            _onSelectedChanged(items, filteredEntries, entry, isLocal);
          }

          onSecondaryTap() {
            final items = [
              if (!entry.isDrive &&
                  versionCmp(_ffi.ffiModel.pi.version, "1.3.0") >= 0)
                mod_menu.PopupMenuItem(
                  child: Text(translate("Rename")),
                  height: CustomPopupMenuTheme.height,
                  onTap: () {
                    controller.renameAction(entry, isLocal);
                  },
                ),
              // Waldlust(DSK-08): 내 PC 항목은 든 폴더를 열고 그 항목을 선택한다(Finder·탐색기).
              if (isLocal && !entry.isDrive)
                mod_menu.PopupMenuItem(
                  child: Text(translate(Platform.isMacOS
                      ? 'Show in Finder'
                      : Platform.isWindows
                          ? 'Show in Explorer'
                          : 'Open folder')),
                  height: CustomPopupMenuTheme.height,
                  onTap: () => waldRevealLocalPath(entry.path),
                ),
            ];
            if (items.isNotEmpty) {
              rightClickEntry.value = entry;
              final future = mod_menu.showMenu(
                context: context,
                position: secondaryPosition,
                items: items,
              );
              future.then((value) {
                rightClickEntry.value = null;
              });
              future.onError((error, stackTrace) {
                rightClickEntry.value = null;
              });
            }
          }

          onSecondaryTapDown(details) {
            secondaryPosition = RelativeRect.fromLTRB(
                details.globalPosition.dx,
                details.globalPosition.dy,
                details.globalPosition.dx,
                details.globalPosition.dy);
          }

          return _WaldHoverRow(
            builder: (hovered) => Obx(() => Container(
                // Waldlust(DSK-07, 부록 A-36): 어드민 표 행 — 흰 바탕 + 아래 n100 구분선(행 사이 1px 틈 없앰),
                // 마우스 올림 n100, 선택 n200 + 진한 글자(부록 A-27 의 n300 은 n100 행 바탕 기준이었다).
                // 우클릭 테두리는 그대로다(고르지 않은 테두리에는 둥글기를 줄 수 없어 그때만 둥글기 5).
                decoration: BoxDecoration(
                  color: selectedItems.items.contains(entry)
                      ? WaldPalette.neutral200
                      : hovered
                          ? WaldPalette.neutral100
                          : WaldPalette.white,
                  borderRadius: rightClickEntry.value == entry
                      ? BorderRadius.all(
                          Radius.circular(5.0),
                        )
                      : null,
                  border: rightClickEntry.value == entry
                      ? Border.all(
                          color: MyTheme.button,
                          width: 1.0,
                        )
                      : const Border(
                          bottom: BorderSide(color: WaldPalette.neutral100)),
                ),
                key: ValueKey(entry.name),
                height: kDesktopFileTransferRowHeight,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.spaceAround,
                  children: [
                    Expanded(
                      child: InkWell(
                        child: Row(
                          children: [
                            GestureDetector(
                              child: Obx(
                                () => Container(
                                    width: _nameColWidth.value,
                                    child: Tooltip(
                                      waitDuration: Duration(milliseconds: 500),
                                      message: entry.name,
                                      child: Row(children: [
                                        // Waldlust(DSK-07, 부록 A-36): 드라이브·폴더·파일 종류 아이콘 —
                                        // 폴더만 주황, 드라이브 n600, 파일 n500.
                                        waldIconBox(
                                            waldFileEntryIcon(entry.name,
                                                isDir: !entry.isFile,
                                                isDrive: entry.isDrive),
                                            color: entry.isDrive
                                                ? WaldPalette.neutral600
                                                : entry.isFile
                                                    ? WaldPalette.neutral500
                                                    : WaldPalette.amber500),
                                        Expanded(
                                            child: Text(entry.name.nonBreaking,
                                                overflow:
                                                    TextOverflow.ellipsis))
                                      ]),
                                    )),
                              ),
                              onTap: onTap,
                              onSecondaryTap: onSecondaryTap,
                              onSecondaryTapDown: onSecondaryTapDown,
                            ),
                            SizedBox(
                              width: 2.0,
                            ),
                            GestureDetector(
                              child: Obx(
                                () => SizedBox(
                                  width: _modifiedColWidth.value,
                                  child: Tooltip(
                                      waitDuration: Duration(milliseconds: 500),
                                      message: lastModifiedStr,
                                      // Waldlust(DSK-07, 부록 A-36): n400 → n500(선택 n600), 숫자 고정폭.
                                      child: Text(
                                        modifiedStr,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          fontSize: 12,
                                          color: selectedItems.items
                                                  .contains(entry)
                                              ? WaldPalette.neutral600
                                              : WaldPalette.neutral500,
                                          fontFeatures: const [
                                            FontFeature.tabularFigures()
                                          ],
                                        ),
                                      ).marginOnly(left: 4)),
                                ),
                              ),
                              onTap: onTap,
                              onSecondaryTap: onSecondaryTap,
                              onSecondaryTapDown: onSecondaryTapDown,
                            ),
                            // Divider from header.
                            SizedBox(
                              width: 2.0,
                            ),
                            Expanded(
                              // width: 100,
                              child: GestureDetector(
                                child: Tooltip(
                                  waitDuration: Duration(milliseconds: 500),
                                  message: sizeStr,
                                  // Waldlust(DSK-07, 부록 A-36): 10 → 12, n400 → n500(선택 n600),
                                  // 오른쪽 정렬·숫자 고정폭.
                                  child: Text(
                                    sizeStr,
                                    overflow: TextOverflow.ellipsis,
                                    textAlign: TextAlign.right,
                                    style: TextStyle(
                                        fontSize: 12,
                                        color:
                                            selectedItems.items.contains(entry)
                                                ? WaldPalette.neutral600
                                                : WaldPalette.neutral500,
                                        fontFeatures: const [
                                          FontFeature.tabularFigures()
                                        ]),
                                  ).marginOnly(right: 8),
                                ),
                                onTap: onTap,
                                onSecondaryTap: onSecondaryTap,
                                onSecondaryTapDown: onSecondaryTapDown,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ))),
          );
        }).toList(growable: false);

        // Waldlust(DSK-07, 부록 A-36): 목록을 어드민 표 카드(흰 바탕·n200 테두리·둥글기 12)로 감싼다.
        // 테두리 안쪽 1px 에 둥글게 잘라 머리줄 바탕이 테두리를 덮지 않게 한다.
        return Container(
          margin: const EdgeInsets.only(top: 8),
          padding: const EdgeInsets.all(1),
          decoration: waldCardDecoration(),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(WaldSize.cardRadius - 1),
            child: Column(
              children: [
                // Header
                Row(
                  children: [
                    Expanded(child: _buildFileBrowserHeader(context)),
                  ],
                ),
                // Body
                Expanded(
                  child: ListView.builder(
                    controller: scrollController,
                    itemExtent: kDesktopFileTransferRowHeight,
                    itemBuilder: (context, index) {
                      return rows[index];
                    },
                    itemCount: rows.length,
                  ),
                ),
              ],
            ),
          ),
        );
      }),
    );
  }

  onSearchText(String searchText, bool isLocal) {
    selectedItems.clear();
    _searchText.value = searchText;
  }

  void _jumpToEntry(bool isLocal, Entry entry,
      ScrollController scrollController, double rowHeight) {
    final entries = controller.directory.value.entries;
    final index = entries.indexOf(entry);
    if (index == -1) {
      debugPrint("entry is not valid: ${entry.path}");
    }
    final selectedEntries = selectedItems;
    final searchResult = entries.where((element) => element == entry);
    selectedEntries.clear();
    if (searchResult.isEmpty) {
      return;
    }
    final offset = min(
        max(scrollController.position.minScrollExtent,
            entries.indexOf(searchResult.first) * rowHeight),
        scrollController.position.maxScrollExtent);
    scrollController.jumpTo(offset);
    selectedEntries.add(searchResult.first);
    debugPrint("focused on ${searchResult.first.name}");
  }

  /// Waldlust(DSK-07): 내 파일 목록에 끌어 놓은 폴더로 들어간다. 파일이면 든 폴더를
  /// 열고 놓은 파일을 선택한다(부록 A-37). 여러 개면 첫 항목 기준.
  Future<void> waldOpenDropped(DropDoneDetails details) async {
    if (details.files.isEmpty) return;
    final first = details.files.first.path;
    final type = FileSystemEntity.typeSync(first);
    if (type == FileSystemEntityType.notFound) return;
    if (type == FileSystemEntityType.directory) {
      selectedItems.clear();
      await controller.openDirectory(first);
      return;
    }
    final isWindows = controller.options.value.isWindows;
    final dir = PathUtil.dirname(first, isWindows);
    if (!await controller.openDirectory(dir)) return;
    final names = details.files
        .where((f) => PathUtil.dirname(f.path, isWindows) == dir)
        .map((f) => f.name)
        .toSet();
    final dropped = controller.directory.value.entries
        .where((e) => names.contains(e.name))
        .toList();
    selectedItems.clear();
    if (dropped.isEmpty) return;
    // 새 목록이 그려진 뒤에야 스크롤 범위가 맞다.
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !_fileListScrollController.hasClients) return;
      _jumpToEntry(isLocal, dropped.first, _fileListScrollController,
          kDesktopFileTransferRowHeight);
      dropped.skip(1).forEach(selectedItems.add);
      setState(() {});
    });
  }

  void _onSelectedChanged(SelectedItems selectedItems, List<Entry> entries,
      Entry entry, bool isLocal) {
    final isCtrlDown = RawKeyboard.instance.keysPressed
            .contains(LogicalKeyboardKey.controlLeft) ||
        RawKeyboard.instance.keysPressed
            .contains(LogicalKeyboardKey.controlRight);
    final isShiftDown = RawKeyboard.instance.keysPressed
            .contains(LogicalKeyboardKey.shiftLeft) ||
        RawKeyboard.instance.keysPressed
            .contains(LogicalKeyboardKey.shiftRight);
    if (isCtrlDown) {
      if (selectedItems.items.contains(entry)) {
        selectedItems.remove(entry);
      } else {
        selectedItems.add(entry);
      }
    } else if (isShiftDown) {
      final List<int> indexGroup = [];
      for (var selected in selectedItems.items) {
        indexGroup.add(entries.indexOf(selected));
      }
      indexGroup.add(entries.indexOf(entry));
      indexGroup.removeWhere((e) => e == -1);
      final maxIndex = indexGroup.reduce(max);
      final minIndex = indexGroup.reduce(min);
      selectedItems.clear();
      entries
          .getRange(minIndex, maxIndex + 1)
          .forEach((e) => selectedItems.add(e));
    } else {
      selectedItems.clear();
      selectedItems.add(entry);
    }
    setState(() {});
  }

  bool _checkDoubleClick(Entry entry) {
    final current = DateTime.now().millisecondsSinceEpoch;
    final elapsed = current - _lastClickTime;
    _lastClickTime = current;
    if (_lastClickEntry == entry) {
      if (elapsed < bind.getDoubleClickTime()) {
        return true;
      }
    } else {
      _lastClickEntry = entry;
    }
    return false;
  }

  void _onDrag(double dx, RxDouble column1, RxDouble column2) {
    if (column1.value + dx <= _fileTransferMinimumWidth ||
        column2.value - dx <= _fileTransferMinimumWidth) {
      return;
    }
    column1.value += dx;
    column2.value -= dx;
    column1.value = max(_fileTransferMinimumWidth, column1.value);
    column2.value = max(_fileTransferMinimumWidth, column2.value);
  }

  Widget _buildFileBrowserHeader(BuildContext context) {
    final padding = EdgeInsets.all(1.0);
    // Waldlust(DSK-07, 부록 A-36): 어드민 표 머리 — n50 바탕 + 아래 n200 선.
    return Container(
      key: _globalHeaderKey,
      height: kDesktopFileTransferHeaderHeight,
      decoration: const BoxDecoration(
        color: WaldPalette.neutral50,
        border: Border(bottom: BorderSide(color: WaldPalette.neutral200)),
      ),
      child: Row(
        children: [
          Obx(
            () => headerItemFunc(
                _nameColWidth.value, SortBy.name, translate("Name")),
          ),
          DraggableDivider(
            axis: Axis.vertical,
            onPointerMove: (dx) =>
                _onDrag(dx, _nameColWidth, _modifiedColWidth),
            padding: padding,
          ),
          Obx(
            () => headerItemFunc(_modifiedColWidth.value, SortBy.modified,
                translate("Modified")),
          ),
          DraggableDivider(
              axis: Axis.vertical,
              onPointerMove: (dx) =>
                  _onDrag(dx, _modifiedColWidth, _sizeColWidth),
              padding: padding),
          Expanded(
              child: headerItemFunc(
                  _sizeColWidth.value, SortBy.size, translate("Size"),
                  alignEnd: true))
        ],
      ),
    );
  }

  Widget headerItemFunc(double? width, SortBy sortBy, String name,
      {bool alignEnd = false}) {
    // Waldlust(DSK-07, 부록 A-36): 머리 글자 12·w500·n500(본문과 구분), [alignEnd] 는 오른쪽 정렬(크기).
    final headerTextStyle =
        (Theme.of(context).dataTableTheme.headingTextStyle ?? TextStyle())
            .copyWith(
                fontSize: WaldSize.smallFont,
                fontWeight: FontWeight.w500,
                color: WaldPalette.neutral500);
    return ObxValue<Rx<bool?>>(
        (ascending) => InkWell(
              onTap: () {
                if (ascending.value == null) {
                  ascending.value = true;
                } else {
                  ascending.value = !ascending.value!;
                }
                controller.changeSortStyle(sortBy,
                    isLocal: isLocal, ascending: ascending.value!);
              },
              child: SizedBox(
                width: width,
                height: kDesktopFileTransferHeaderHeight,
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        name,
                        style: headerTextStyle,
                        overflow: TextOverflow.ellipsis,
                        textAlign: alignEnd ? TextAlign.right : null,
                      ).marginOnly(left: 4, right: alignEnd ? 8 : 0),
                    ),
                    ascending.value != null
                        ? Icon(
                            ascending.value!
                                ? waldIcon(Icons.keyboard_arrow_up_rounded)
                                : waldIcon(Icons.keyboard_arrow_down_rounded),
                            size: WaldSize.iconSm,
                            color: WaldPalette.neutral500,
                          )
                        : SizedBox()
                  ],
                ),
              ),
            ), () {
      if (controller.sortBy.value == sortBy) {
        return controller.sortAscending.obs;
      } else {
        return Rx<bool?>(null);
      }
    }());
  }

  Widget buildBread() {
    final items = getPathBreadCrumbItems(isLocal, (list) {
      var path = "";
      for (var item in list) {
        path = PathUtil.join(path, item, controller.options.value.isWindows);
      }
      controller.openDirectory(path);
    });

    return items.isEmpty
        ? Offstage()
        : Row(
            key: _locationBarKey,
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
                Expanded(
                  child: Listener(
                    // handle mouse wheel
                    onPointerSignal: (e) {
                      if (e is PointerScrollEvent) {
                        final sc = _breadCrumbScroller;
                        final scale = isWindows ? 2 : 4;
                        sc.jumpTo(sc.offset + e.scrollDelta.dy / scale);
                      }
                    },
                    child: BreadCrumb(
                      items: items,
                      // Waldlust(DSK-07, 부록 A-36): 구분 화살표 14·n400.
                      divider: Icon(
                          waldIcon(Icons.keyboard_arrow_right_rounded),
                          size: 14,
                          color: WaldPalette.neutral400),
                      overflow: ScrollableOverflow(
                        controller: _breadCrumbScroller,
                      ),
                    ),
                  ),
                ),
                ActionIcon(
                  message: "",
                  icon: waldIcon(Icons.keyboard_arrow_down_rounded),
                  onTap: () async {
                    final renderBox = _locationBarKey.currentContext
                        ?.findRenderObject() as RenderBox;
                    _locationBarKey.currentContext?.size;

                    final size = renderBox.size;
                    final offset = renderBox.localToGlobal(Offset.zero);

                    final x = offset.dx;
                    final y = offset.dy + size.height + 1;

                    final isPeerWindows = controller.options.value.isWindows;
                    final List<MenuEntryBase> menuItems = [
                      MenuEntryButton(
                          childBuilder: (TextStyle? style) => isPeerWindows
                              ? buildWindowsThisPC(context, style)
                              : Text(
                                  '/',
                                  style: style,
                                ),
                          proc: () {
                            controller.openDirectory('/');
                          },
                          dismissOnClicked: true),
                      MenuEntryDivider()
                    ];
                    if (isPeerWindows) {
                      var loadingTag = "";
                      if (!isLocal) {
                        loadingTag = _ffi.dialogManager.showLoading("Waiting");
                      }
                      try {
                        final showHidden = controller.options.value.showHidden;
                        final fd = await controller.fileFetcher
                            .fetchDirectory("/", isLocal, showHidden);
                        for (var entry in fd.entries) {
                          menuItems.add(MenuEntryButton(
                              childBuilder: (TextStyle? style) =>
                                  Row(children: [
                                    // Waldlust(DSK-07, 부록 A-36): 목록과 같은 드라이브 아이콘.
                                    Icon(waldFileEntryIcon('', isDrive: true),
                                        size: WaldSize.icon,
                                        color: WaldPalette.neutral600),
                                    SizedBox(width: 10),
                                    Text(
                                      entry.name,
                                      style: style,
                                    )
                                  ]),
                              proc: () {
                                controller.openDirectory('${entry.name}\\');
                              },
                              dismissOnClicked: true));
                        }
                        menuItems.add(MenuEntryDivider());
                      } catch (e) {
                        debugPrint("buildBread fetchDirectory err=$e");
                      } finally {
                        if (!isLocal) {
                          _ffi.dialogManager.dismissByTag(loadingTag);
                        }
                      }
                    }
                    mod_menu.showMenu(
                        context: context,
                        position: RelativeRect.fromLTRB(x, y, x, y),
                        elevation: 4,
                        items: menuItems
                            .map((e) => e.build(
                                context,
                                MenuConfig(
                                    commonColor:
                                        CustomPopupMenuTheme.commonColor,
                                    height: CustomPopupMenuTheme.height,
                                    dividerHeight:
                                        CustomPopupMenuTheme.dividerHeight,
                                    boxWidth: size.width)))
                            .expand((i) => i)
                            .toList());
                  },
                  iconSize: WaldSize.iconSm,
                  boxSize: 22,
                )
              ]);
  }

  List<BreadCrumbItem> getPathBreadCrumbItems(
      bool isLocal, void Function(List<String>) onPressed) {
    final path = controller.directory.value.path;
    final breadCrumbList = List<BreadCrumbItem>.empty(growable: true);
    final isWindows = controller.options.value.isWindows;
    if (isWindows && path == '/') {
      breadCrumbList.add(BreadCrumbItem(
          content: TextButton(
                  child: buildWindowsThisPC(context, _kWaldPathCurrentStyle),
                  style: ButtonStyle(
                      minimumSize: MaterialStateProperty.all(Size(0, 0))),
                  onPressed: () => onPressed(['/']))
              .marginSymmetric(horizontal: 4)));
    } else {
      final list = PathUtil.split(path, isWindows);
      breadCrumbList.addAll(
        list.asMap().entries.map(
              (e) => BreadCrumbItem(
                content: TextButton(
                  // Waldlust(DSK-07, 부록 A-36): 현재 폴더(마지막 조각)만 진하게, 앞 조각은 회색. 더 많이
                  // 보이게 글자 14 → 12, 조각 좌우 여백 8 → 4·바깥 4 → 2.
                  child: Text(e.value,
                      style: e.key == list.length - 1
                          ? _kWaldPathCurrentStyle
                          : _kWaldPathStyle),
                  style: ButtonStyle(
                    minimumSize: MaterialStateProperty.all(
                      Size(0, 0),
                    ),
                    padding: const WidgetStatePropertyAll(
                        EdgeInsets.symmetric(horizontal: 4, vertical: 5)),
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                  ),
                  onPressed: () => onPressed(
                    list.sublist(0, e.key + 1),
                  ),
                ).marginSymmetric(horizontal: 2),
              ),
            ),
      );
    }
    return breadCrumbList;
  }

  breadCrumbScrollToEnd() {
    Future.delayed(Duration(milliseconds: 200), () {
      if (_breadCrumbScroller.hasClients) {
        _breadCrumbScroller.animateTo(
            _breadCrumbScroller.position.maxScrollExtent,
            duration: Duration(milliseconds: 200),
            curve: Curves.fastLinearToSlowEaseIn);
      }
    });
  }

  Widget buildPathLocation() {
    final text = _locationStatus.value == LocationStatus.pathLocation
        ? controller.directory.value.path
        : _searchText.value;
    final textController = TextEditingController(text: text)
      ..selection = TextSelection.collapsed(offset: text.length);
    return Row(
      children: [
        waldIconBox(
            _locationStatus.value == LocationStatus.pathLocation
                ? waldIcon(Icons.folder_outlined)
                : LucideIcons.search300,
            box: 24,
            size: WaldSize.iconSm,
            color: WaldPalette.neutral500),
        Expanded(
          child: TextField(
            focusNode: _locationNode,
            // Waldlust(DSK-07, 부록 A-36): 경로 막대와 같은 12.
            style: const TextStyle(fontSize: WaldSize.smallFont),
            decoration: InputDecoration(
              border: InputBorder.none,
              enabledBorder: InputBorder.none,
              focusedBorder: InputBorder.none,
              isDense: true,
              contentPadding:
                  const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            ),
            controller: textController,
            onSubmitted: (path) {
              controller.openDirectory(path);
            },
            onChanged: _locationStatus.value == LocationStatus.fileSearchBar
                ? (searchText) => onSearchText(searchText, isLocal)
                : null,
          ).workaroundFreezeLinuxMint(),
        )
      ],
    );
  }

  // openDirectory(String path, {bool isLocal = false}) {
  //   model.openDirectory(path, isLocal: isLocal);
  // }
}

Widget buildWindowsThisPC(BuildContext context, [TextStyle? textStyle]) {
  final color = Theme.of(context).iconTheme.color?.withOpacity(0.7);
  return Row(children: [
    Icon(waldIcon(Icons.computer), size: 20, color: color),
    SizedBox(width: 10),
    Text(translate('This PC'), style: textStyle)
  ]);
}

// Waldlust(DSK-07, 부록 A-36): 경로 막대 글자 — 앞 조각 n500, 현재 폴더 굵게 n900.
const _kWaldPathStyle =
    TextStyle(fontSize: WaldSize.smallFont, color: WaldPalette.neutral500);
const _kWaldPathCurrentStyle = TextStyle(
    fontSize: WaldSize.smallFont,
    fontWeight: FontWeight.w600,
    color: WaldPalette.neutral900);

/// Waldlust(DSK-07, 부록 A-36): 파일 목록 행의 마우스 올림 표시. 탭·우클릭은 행 안의 GestureDetector 가 그대로 받는다.
class _WaldHoverRow extends StatefulWidget {
  final Widget Function(bool hovered) builder;

  const _WaldHoverRow({Key? key, required this.builder}) : super(key: key);

  @override
  State<_WaldHoverRow> createState() => _WaldHoverRowState();
}

class _WaldHoverRowState extends State<_WaldHoverRow> {
  bool _hovered = false;

  @override
  Widget build(BuildContext context) => MouseRegion(
        onEnter: (_) => setState(() => _hovered = true),
        onExit: (_) => setState(() => _hovered = false),
        child: widget.builder(_hovered),
      );
}
