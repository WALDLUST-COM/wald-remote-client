import 'package:flutter/material.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/toolbar.dart';

/// Waldlust(DSK-07): 원격 화면 툴바와 그 메뉴의 모양.
///
/// 버튼마다 어두운 알약을 깔던 것을 흰 막대 하나로 바꿨다. 평소 버튼은 바탕이 없고 켜진 것(고정·모바일·지금 보는
/// 모니터)만 검정이라, 무엇이 켜져 있는지 바로 보인다. 손잡이·전체 화면·접기도 막대 안에 넣어 원격 화면을
/// 가리는 높이가 약 84px 에서 56px 로 줄었다. 버튼 동작과 순서는 remote_toolbar.dart 에 있다.
class WaldToolbar {
  WaldToolbar._();

  static const active = WaldPalette.neutral900;
  static const activeHover = WaldPalette.neutral700;
  static const idle = Colors.transparent;

  /// 마우스를 올렸거나 메뉴가 열린 버튼.
  static const idleHover = Color(0xFFEDEDED);

  static const barRadius = 10.0;
  static const menuRadius = 10.0;
  static const _buttonRadius = 7.0;
  static const _menuPadding = 6.0;
  static const _menuLine = Color(0xFFEDEDED);

  /// 버튼 바깥 여백. 막대 높이 = 버튼 46 + 위아래 여백 4 + 테두리 1.
  static const hMargin = 1.0;
  static const vMargin = 4.0;

  /// 아이콘 상자. 모니터 그림도 이 높이에 맞춘다.
  static const iconBox = 20.0;
  static const _height = 46.0;
  static const _minWidth = 44.0;
  static const _bare = 36.0; // 이름 없는 버튼(세로 툴바, 모니터 바로 고르기)
  static const _labelGap = 2.0;
  static const _labelLine = 14.0;
  static const _menuMark = 10.0;

  /// 바탕색 위의 글자·아이콘 색.
  static Color on(Color background) =>
      background.opacity > 0.5 && background.computeLuminance() < 0.4
          ? WaldPalette.white
          : WaldPalette.neutral900;

  static final _labelStyle = TextStyle(
    fontFamily: waldFontFamily,
    fontSize: 11,
    height: _labelLine / 11,
    leadingDistribution: TextLeadingDistribution.even,
  );

  /// 버튼 크기. 세로로 붙인 툴바에서는 이름을 빼고 아이콘만 보인다.
  static Size buttonSize(BuildContext context,
      {String? label, double? iconWidth}) {
    final horizontal = WaldToolbarLabels.of(context);
    final icon = iconWidth ?? iconBox;
    if (label == null || !horizontal) {
      final width = icon + 10 < _bare ? _bare : icon + 10;
      return Size(width, horizontal ? _height : _bare);
    }
    final painter = TextPainter(
      text: TextSpan(text: translate(label), style: _labelStyle),
      textDirection: TextDirection.ltr,
      textScaler: MediaQuery.textScalerOf(context),
      maxLines: 1,
    )..layout();
    final text = painter.width.ceilToDouble();
    painter.dispose();
    // 넓은 그림(모니터)은 오른쪽 위 ▾ 와 겹치지 않게 양옆을 더 둔다.
    final face = iconWidth == null ? icon : icon + _menuMark + 2;
    final width = (text > face ? text : face) + 12;
    return Size(width < _minWidth ? _minWidth : width, _height);
  }

  /// 버튼 한 개의 모양 — 아이콘 아래 이름, 메뉴가 있으면 오른쪽 위에 ▾.
  static Widget face(BuildContext context,
      {required Size size,
      required Widget icon,
      required Color background,
      String? label,
      Color? foreground,
      bool hasMenu = false}) {
    final color = foreground ?? on(background);
    final showLabel = label != null && WaldToolbarLabels.of(context);
    return Material(
      type: MaterialType.transparency,
      child: Ink(
        width: size.width,
        height: size.height,
        decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(_buttonRadius),
            color: background),
        child: IconTheme.merge(
          data: IconThemeData(color: color),
          child: Stack(alignment: Alignment.center, children: [
            Column(mainAxisSize: MainAxisSize.min, children: [
              icon,
              if (showLabel) ...[
                const SizedBox(height: _labelGap),
                Text(translate(label),
                    maxLines: 1,
                    softWrap: false,
                    style: _labelStyle.copyWith(color: color)),
              ],
            ]),
            if (hasMenu)
              Positioned(
                top: showLabel ? 7 : 3,
                right: 2,
                child: Icon(waldIcon(Icons.expand_more),
                    size: _menuMark, color: color.withOpacity(0.55)),
              ),
          ]),
        ),
      ),
    );
  }

  /// 버튼 묶음 사이의 줄.
  static Widget divider(bool horizontal) => Container(
        width: horizontal ? 1 : null,
        height: horizontal ? null : 1,
        constraints: horizontal
            ? const BoxConstraints.tightFor(height: 32)
            : const BoxConstraints.tightFor(width: 26),
        margin: horizontal
            ? const EdgeInsets.symmetric(horizontal: 4)
            : const EdgeInsets.symmetric(vertical: 4),
        color: WaldPalette.neutral200,
      );

  /// 가로 툴바의 메뉴는 막대에서 6px 띄워 연다. 버튼 이름을 덮지 않는다.
  static Offset menuOffset(BuildContext context) =>
      Offset(0, WaldToolbarLabels.of(context) ? vMargin + 1 + 6 : 4);

  static MenuStyle menuStyle({double minWidth = 222}) => MenuStyle(
        backgroundColor: const WidgetStatePropertyAll(WaldPalette.white),
        elevation: const WidgetStatePropertyAll(6),
        shadowColor: const WidgetStatePropertyAll(Colors.black54),
        minimumSize: WidgetStatePropertyAll(Size(minWidth, 0)),
        side: const WidgetStatePropertyAll(
            BorderSide(color: WaldPalette.neutral200)),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(menuRadius))),
        // 데스크탑 밀도(compact)에서는 Flutter 가 메뉴 위아래 여백에서 8 을 뺀다. 보이는 여백은 사방 6 이다.
        padding: const WidgetStatePropertyAll(
            EdgeInsets.fromLTRB(_menuPadding, 14, _menuPadding, 14)),
      );

  /// 메뉴 한 줄(높이 32, 글자 13).
  static ButtonStyle menuItemStyle() => ButtonStyle(
        visualDensity: VisualDensity.standard,
        minimumSize: const WidgetStatePropertyAll(Size(64, 32)),
        padding: const WidgetStatePropertyAll(
            EdgeInsets.symmetric(horizontal: _menuPadding + 2)),
        textStyle: WidgetStatePropertyAll(TextStyle(
            fontFamily: waldFontFamily,
            fontSize: 13,
            fontWeight: FontWeight.normal)),
        foregroundColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.disabled)
                ? WaldPalette.neutral400
                : WaldPalette.neutral900),
        // 하위 메뉴 화살표 색. 줄 앞 아이콘과 ✓ 는 따로 정한다.
        iconColor: const WidgetStatePropertyAll(WaldPalette.neutral500),
        overlayColor: WidgetStateProperty.resolveWith((states) =>
            states.contains(WidgetState.hovered) ||
                    states.contains(WidgetState.focused) ||
                    states.contains(WidgetState.pressed)
                ? const Color(0xFFF0F0F0)
                : null),
        shape: WidgetStatePropertyAll(
            RoundedRectangleBorder(borderRadius: BorderRadius.circular(6))),
      );

  static const menuDivider = DividerThemeData(
      space: 11, thickness: 1, indent: 8, endIndent: 8, color: _menuLine);

  /// 메뉴 안 묶음 제목.
  static Widget menuTitle(String key) => SizedBox(
        width: double.infinity,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(8, 8, 8, 3),
          child: Text(translate(key),
              style: TextStyle(
                  fontFamily: waldFontFamily,
                  fontSize: 11,
                  fontWeight: FontWeight.w600,
                  color: WaldPalette.neutral500)),
        ),
      );

  /// 메뉴 줄 왼쪽의 아이콘 자리. 아이콘이 없어도 비워 둬 글자 시작 위치를 맞춘다.
  static Widget menuLeading({IconData? icon, bool enabled = true}) =>
      _menuIcon(icon, enabled);

  /// 켜졌거나 고른 줄의 오른쪽 ✓. 꺼져 있어도 자리를 두어 메뉴 폭이 바뀌지 않는다.
  static Widget menuCheck(bool on, {bool enabled = true}) =>
      _menuIcon(on ? waldIcon(Icons.check) : null, enabled);

  static Widget _menuIcon(IconData? icon, bool enabled) => SizedBox.square(
      dimension: WaldSize.iconSm,
      child: icon == null
          ? null
          : Icon(icon,
              size: WaldSize.iconSm,
              color: enabled ? WaldPalette.neutral900 : WaldPalette.neutral400));

  /// 하위 메뉴 줄 오른쪽의 현재 값.
  static Widget? menuValue(Widget? value) => value == null
      ? null
      : DefaultTextStyle(
          style: TextStyle(
              fontFamily: waldFontFamily,
              fontSize: 12,
              color: WaldPalette.neutral500),
          child: value);
}

/// 툴바가 가로(위·아래)인지. 세로(좌·우)면 이름을 빼고 아이콘만 보인다 — 길이가 너무 길어지고 모니터 그림이
/// 돌아가 있다.
class WaldToolbarLabels extends InheritedWidget {
  const WaldToolbarLabels({super.key, required this.show, required super.child});

  final bool show;

  static bool of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<WaldToolbarLabels>()?.show ??
      false;

  @override
  bool updateShouldNotify(WaldToolbarLabels oldWidget) =>
      oldWidget.show != show;
}

/// 제어 메뉴 순서 — 자주 쓰는 '화면 새로 고침'·'스크린샷'(아이콘이 있는 항목)을 맨 위 묶음으로 올린다.
List<TTextMenu> waldSortControls(List<TTextMenu> items) {
  final groups = <List<TTextMenu>>[
    items.where((e) => e.icon != null).toList(),
    []
  ];
  for (final e in items.where((e) => e.icon == null)) {
    e.divider ? groups.add([]) : groups.last.add(e);
  }
  final result = <TTextMenu>[];
  for (final group in groups.where((g) => g.isNotEmpty)) {
    if (result.isNotEmpty) {
      result.add(TTextMenu(
          child: const Offstage(), onPressed: () {}, divider: true));
    }
    result.addAll(group);
  }
  return result;
}
