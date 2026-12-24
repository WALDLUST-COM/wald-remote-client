import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/desktop/widgets/material_mod_popup_menu.dart'
    as mod_menu;

/// Waldlust(DSK-07): 팝업 메뉴를 누른 지점이 아니라 버튼에 맞춰 연다.
///
/// 업스트림은 마우스를 누른 지점에서 메뉴를 열어 버튼이 메뉴에 가리고, 창 오른쪽 끝에서는 메뉴 테두리가 잘렸다.
/// 버튼 아래로 [gap] 만큼 띄우고 오른쪽을 맞춘다(왼쪽에 메뉴가 들어갈 자리가 없으면 왼쪽). 아래에 자리가 없으면 위로 연다.
const _kGap = 4.0;
const _kMenuMaxWidth = 280.0; // 메뉴 최대 너비(위와 같은 파일)
const _kMenuPadding = 8.0; // 메뉴 안 위·아래 여백(material_mod_popup_menu.dart)

/// [menuHeight] 를 주면 아래에 다 들어가지 않을 때 버튼 위로 연다.
RelativeRect waldMenuPosition(BuildContext button,
    {double gap = _kGap, double? menuHeight}) {
  final box = button.findRenderObject() as RenderBox;
  // showMenu 는 Navigator 의 오버레이를 기준으로 연다. 파일 전송 창처럼 안에 다른 Overlay 가 있으면 Overlay.of 와 다르다.
  final overlay = (Navigator.of(button).overlay ?? Overlay.of(button))
      .context
      .findRenderObject() as RenderBox;
  final rect = box.localToGlobal(Offset.zero, ancestor: overlay) & box.size;
  return waldMenuRect(rect, overlay.size, gap: gap, menuHeight: menuHeight);
}

/// 위치 계산만 따로 둔다(시험: test/wald_ui_test.dart).
RelativeRect waldMenuRect(Rect button, Size overlay,
    {double gap = _kGap, double? menuHeight}) {
  var top = button.bottom + gap;
  if (menuHeight != null &&
      top + menuHeight > overlay.height - _kMenuPadding &&
      button.top - gap - menuHeight >= _kMenuPadding) {
    top = button.top - gap - menuHeight;
  }
  final alignRight = button.right >= _kMenuMaxWidth + _kMenuPadding;
  // showMenu 는 left > right 이면 메뉴 오른쪽 끝을 right 에, 아니면 왼쪽 끝을 left 에 맞춘다.
  return RelativeRect.fromLTRB(
    alignRight
        ? max(button.left, overlay.width - button.right + 1)
        : button.left,
    top,
    alignRight ? overlay.width - button.right : overlay.width,
    0,
  );
}

/// 업스트림 메뉴 항목(`MenuEntryBase.build`)을 버튼에 맞춰 연다.
Future<T?> waldShowModMenu<T>(
    BuildContext button, List<mod_menu.PopupMenuEntry<T>> items) {
  final height =
      items.fold(_kMenuPadding * 2, (double h, item) => h + item.height);
  return mod_menu.showMenu<T>(
    context: button,
    position: waldMenuPosition(button, menuHeight: height),
    items: items,
    elevation: 8,
  );
}

/// 이름과 선택 표시(✓)가 있는 메뉴 한 줄 — 보기·정렬 메뉴.
PopupMenuItem<T> waldCheckMenuItem<T>(
    {required T value,
    required String text,
    required bool checked,
    IconData? icon,
    bool enabled = true}) {
  return PopupMenuItem<T>(
    value: value,
    enabled: enabled,
    height: 34,
    padding: const EdgeInsets.symmetric(horizontal: 14),
    child: Row(children: [
      if (icon != null) ...[
        Icon(waldIcon(icon), size: WaldSize.icon),
        const SizedBox(width: 10),
      ],
      Expanded(child: Text(text, style: const TextStyle(fontSize: 13))),
      const SizedBox(width: 16),
      SizedBox(
          width: WaldSize.iconSm,
          child: checked
              ? Icon(waldIcon(Icons.check), size: WaldSize.iconSm)
              : null),
    ]),
  );
}
