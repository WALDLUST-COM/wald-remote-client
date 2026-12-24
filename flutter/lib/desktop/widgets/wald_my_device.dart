import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hbb/common.dart';
import 'package:flutter_hbb/common/widgets/wald_menu.dart';
import 'package:flutter_hbb/desktop/pages/connection_page.dart';
import 'package:flutter_hbb/desktop/pages/desktop_setting_page.dart';
import 'package:flutter_hbb/models/platform_model.dart';
import 'package:flutter_hbb/models/server_model.dart';
import 'package:provider/provider.dart';

/// Waldlust(DSK-07): 양방향 메인 화면 왼쪽 패널의 '내 기기'와 맨 아래 상태 줄.
///
/// 업스트림은 일회용 비밀번호가 늘 드러나 있고 복사가 더블클릭뿐이었다. 비밀번호는 가려 두고 눈 단추로 보며,
/// 복사 단추를 따로 둔다(더블클릭 복사도 그대로다). 받는 쪽만 있는 앱은 ID 와 비밀번호를 불러 주는 화면이라
/// 업스트림 모양(desktop_home_page.dart buildIDBoard·buildPasswordBoard)을 그대로 쓴다.
const _kPadding = 16.0;
const _kButton = 24.0;

class WaldMyDevice extends StatefulWidget {
  const WaldMyDevice({super.key});

  @override
  State<WaldMyDevice> createState() => _WaldMyDeviceState();
}

class _WaldMyDeviceState extends State<WaldMyDevice> {
  bool _showPassword = false;

  void _copy(String text) {
    Clipboard.setData(ClipboardData(text: text));
    showToast(translate('Copied'));
  }

  Widget _button(IconData icon, String tooltip, VoidCallback onPressed) =>
      Tooltip(
        message: translate(tooltip),
        waitDuration: const Duration(milliseconds: 300),
        child: InkWell(
          onTap: onPressed,
          borderRadius: BorderRadius.circular(6),
          child: waldIconBox(waldIcon(icon),
              box: _kButton,
              size: WaldSize.iconSm,
              color: WaldPalette.neutral500),
        ),
      );

  Widget _label(String key) => Text(translate(key),
      maxLines: 1,
      overflow: TextOverflow.ellipsis,
      style: TextStyle(fontSize: 12, color: WaldPalette.neutral500));

  /// 값은 자리가 모자라면 줄여서 한 줄에 다 보인다(10자 비밀번호, 10자리 ID).
  Widget _value(String text, double fontSize, VoidCallback? onCopy) => Expanded(
        child: GestureDetector(
          onDoubleTap: onCopy,
          child: Align(
            alignment: Alignment.centerLeft,
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(text,
                  maxLines: 1,
                  style: TextStyle(
                      fontSize: fontSize,
                      fontFeatures: const [FontFeature.tabularFigures()])),
            ),
          ),
        ),
      );

  Future<void> _openMenu(BuildContext button, bool canRefresh) async {
    final action = await showMenu<VoidCallback>(
      context: button,
      position: waldMenuPosition(button),
      items: [
        if (canRefresh)
          waldCheckMenuItem(
              value: () => bind.mainUpdateTemporaryPassword(),
              text: translate('Refresh Password'),
              icon: Icons.refresh,
              checked: false),
        if (!bind.isDisableSettings())
          waldCheckMenuItem(
              value: () =>
                  DesktopSettingPage.switch2page(SettingsTabKey.safety),
              text: translate('Change Password'),
              icon: Icons.edit,
              checked: false),
      ],
    );
    action?.call();
  }

  @override
  Widget build(BuildContext context) {
    final model = context.watch<ServerModel>();
    final password = model.serverPasswd.text;
    // 업스트림과 같은 조건 — 접속을 눌러 받거나 영구 비밀번호만 쓰면 일회용 비밀번호가 '-' 다.
    final hasOneTime = model.approveMode != 'click' &&
        model.verificationMethod != kUsePermanentPassword;
    return Padding(
      padding: const EdgeInsets.fromLTRB(_kPadding, 16, 10, 12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(translate('Your Desktop'),
              style:
                  const TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
          const SizedBox(height: 12),
          _label('ID'),
          const SizedBox(height: 2),
          ValueListenableBuilder<TextEditingValue>(
            valueListenable: model.serverId,
            builder: (context, id, _) => Row(children: [
              _value(id.text, 17, () => _copy(id.text)),
              const SizedBox(width: 4),
              _button(Icons.copy, 'wald-copy-id', () => _copy(id.text)),
            ]),
          ),
          const SizedBox(height: 12),
          _label('One-time Password'),
          const SizedBox(height: 2),
          Row(children: [
            _value(
                hasOneTime && !_showPassword && password.isNotEmpty
                    ? '••••••'
                    : password,
                15,
                hasOneTime ? () => _copy(password) : null),
            if (hasOneTime) ...[
              const SizedBox(width: 4),
              _button(
                  _showPassword ? Icons.visibility_off : Icons.visibility,
                  _showPassword ? 'wald-hide-password' : 'wald-show-password',
                  () => setState(() => _showPassword = !_showPassword)),
              _button(Icons.copy, 'wald-copy-password', () => _copy(password)),
            ],
            if (hasOneTime || !bind.isDisableSettings())
              Builder(
                  builder: (button) => _button(Icons.more_vert, 'More',
                      () => _openMenu(button, hasOneTime))),
          ]),
        ],
      ),
    );
  }
}

/// 왼쪽 패널 맨 아래: 접속 준비 상태와 오픈소스 고지(전에는 오른쪽 목록 아래 줄과 패널 맨 위에 있었다).
class WaldMyDeviceFooter extends StatelessWidget {
  const WaldMyDeviceFooter({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      margin: const EdgeInsets.symmetric(horizontal: _kPadding),
      padding: const EdgeInsets.only(top: 10, bottom: 12),
      decoration: BoxDecoration(
          border:
              Border(top: BorderSide(color: Theme.of(context).dividerColor))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const OnlineStatusWidget(waldPane: true),
          if (bind.isCustomClient())
            loadPowered(context,
                style: TextStyle(
                    fontSize: 10.5,
                    color: WaldPalette.neutral500,
                    decoration: TextDecoration.underline)),
        ],
      ),
    );
  }
}
