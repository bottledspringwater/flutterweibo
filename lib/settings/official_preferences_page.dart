import 'dart:async';
import 'package:material_ui/material_ui.dart';
import 'official_preferences.dart';
import 'official_preferences_settings.dart';

String _text(BuildContext context, String zh, String en) =>
    Localizations.localeOf(context).languageCode == 'zh' ? zh : en;
String _plain(String value) => value
    .replaceAll(RegExp(r'<[^>]*>'), '')
    .replaceAll('&nbsp;', ' ')
    .replaceAll('&amp;', '&')
    .trim();

/// Read-only official values. This page does not change posting permissions,
/// local filtering, website appearance or the bytes of uploaded images.
class OfficialPreferencesPage extends StatefulWidget {
  const OfficialPreferencesPage({super.key, required this.settings});
  final OfficialPreferencesSettings settings;
  @override
  State<OfficialPreferencesPage> createState() =>
      _OfficialPreferencesPageState();
}

class _OfficialPreferencesPageState extends State<OfficialPreferencesPage> {
  @override
  void initState() {
    super.initState();
    unawaited(widget.settings.refresh());
  }

  @override
  Widget build(BuildContext context) => Scaffold(
      appBar: AppBar(
          title:
              Text(_text(context, '官方隐私与水印', 'Official privacy & watermarks')),
          actions: [
            ListenableBuilder(
                listenable: widget.settings,
                builder: (context, _) => IconButton(
                    tooltip: _text(context, '刷新', 'Refresh'),
                    onPressed: widget.settings.loading ||
                            widget.settings.owner() == null
                        ? null
                        : () => unawaited(widget.settings.refresh(force: true)),
                    icon: const Icon(Icons.refresh)))
          ]),
      body: SafeArea(
          child: SingleChildScrollView(
              child: OfficialPreferencesSection(settings: widget.settings))));
}

class OfficialPreferencesSection extends StatelessWidget {
  const OfficialPreferencesSection({super.key, required this.settings});
  final OfficialPreferencesSettings settings;
  @override
  Widget build(BuildContext context) => ListenableBuilder(
      listenable: settings,
      builder: (context, _) {
        final prefs = settings.preferences;
        final unknown = _text(context, '未知', 'Unknown');
        String enabled(bool? value) => value == null
            ? unknown
            : value
                ? _text(context, '开启', 'On')
                : _text(context, '关闭', 'Off');
        Widget heading(String zh, String en) => Padding(
            padding: const EdgeInsets.fromLTRB(16, 20, 16, 8),
            child: Text(_text(context, zh, en),
                style: Theme.of(context).textTheme.titleMedium));
        Widget note(String text) => Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
            child: Text(text, style: Theme.of(context).textTheme.bodySmall));
        return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          note(_text(context, '只读同步官网设置。', 'Read-only settings from Weibo.')),
          if (settings.loading) const LinearProgressIndicator(),
          if (settings.owner() == null)
            note(_text(context, '请先登录微博。', 'Sign in to Weibo first.')),
          if (settings.failed)
            note(prefs == null
                ? _text(context, '暂时无法读取，请重试。',
                    'Could not load settings. Try again.')
                : _text(context, '刷新失败，显示上次记录。',
                    'Refresh failed. Showing saved settings.')),
          if (settings.checkedAt case final time?)
            note(
                '${_text(context, '读取时间', 'Last checked')}: ${MaterialLocalizations.of(context).formatCompactDate(time.toLocal())} '
                '${TimeOfDay.fromDateTime(time.toLocal()).format(context)}'
                '${settings.stale || settings.expired ? _text(context, ' · 旧记录', ' · Saved copy') : ''}'),
          if (prefs != null) ...[
            heading('隐私', 'Privacy'),
            if (prefs.privacy.items.isEmpty)
              note(_text(context, '暂无可用摘要。', 'No summary is available.')),
            for (final item in prefs.privacy.items)
              _privacyItem(context, item, unknown, enabled),
            heading('水印', 'Watermarks'),
            ListTile(
                title: Text(_text(context, '图片水印', 'Image watermark')),
                subtitle: Text(enabled(prefs.watermark.imageEnabled))),
            if (prefs.watermark.imageEnabled != false)
              ListTile(
                  title: Text(
                      _text(context, '图片水印位置', 'Image watermark position')),
                  subtitle: Text(switch (prefs.watermark.position) {
                    1 => _text(context, '底部居右', 'Bottom right'),
                    2 => _text(context, '底部居中', 'Bottom center'),
                    3 => _text(context, '图片中心', 'Center'),
                    _ => unknown,
                  })),
            ListTile(
                title: Text(_text(context, '视频水印', 'Video watermark')),
                subtitle: Text(enabled(prefs.watermark.videoEnabled))),
            note(_text(context, '以上为官网偏好，尚未确认本客户端发布时的实际水印效果。',
                'These are website preferences. Watermarks on app uploads are not yet confirmed.')),
          ],
        ]);
      });

  Widget _privacyItem(BuildContext context, OfficialPrivacyItem item,
      String unknown, String Function(bool?) enabled) {
    final value = item.type == 'switch'
        ? enabled(item.switchValue)
        : item.currentLabel ?? unknown;
    final desc = _plain(item.description);
    final options = item.options.map((option) => option.label).join('、');
    return ListTile(
        title: Text(_plain(item.title)),
        subtitle: Text([
          value,
          if (desc.isNotEmpty) desc,
          if (options.isNotEmpty)
            '${_text(context, '可用选项', 'Available choices')}: $options',
          if (item.disabled)
            _text(context, '此账号暂不可修改', 'Changes unavailable for this account'),
        ].join('\n')));
  }
}
