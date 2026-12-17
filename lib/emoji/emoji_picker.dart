import '../l10n/app_localizations.dart';
import '../l10n/ui_text.dart';
import 'dart:async';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import 'emoji_catalog_store.dart';
import 'emoji_text.dart';
import '../ui/app_ui.dart';

String _localizeEmojiCategory(BuildContext context, String? category) {
  if (category == null) return ui(context, Copy.recent);
  final strings = AppLocalizations.of(context);
  final trimmed = category.trim();
  if (strings != null) {
    switch (trimmed) {
      case '默认':
        return strings.emojiCategoryDefault;
      case '热门':
        return strings.emojiCategoryPopular;
      case '心情':
        return strings.emojiCategoryMood;
      case '动漫':
        return strings.emojiCategoryAnime;
    }
  }
  return ui(context, trimmed);
}

class EmojiPickerButton extends StatelessWidget {
  const EmojiPickerButton({
    super.key,
    required this.controller,
    required this.onChanged,
    this.enabled = true,
    this.maxLength,
  });

  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final bool enabled;
  final int? maxLength;

  @override
  Widget build(BuildContext context) {
    final store = EmojiScope.of(context);
    if (store == null) return const SizedBox.shrink();
    return IconButton(
      tooltip: ui(context, Copy.weiboEmoji),
      icon: const Icon(Icons.sentiment_satisfied_alt_outlined),
      onPressed: enabled
          ? () {
              FocusScope.of(context).unfocus();
              showAppBottomSheet<void>(
                context,
                builder: (_) => FractionallySizedBox(
                  heightFactor: .56,
                  child: EmojiPickerPanel(
                    store: store,
                    controller: controller,
                    onChanged: onChanged,
                    maxLength: maxLength,
                  ),
                ),
              );
            }
          : null,
    );
  }
}

class EmojiPickerPanel extends StatefulWidget {
  const EmojiPickerPanel({
    super.key,
    required this.store,
    required this.controller,
    required this.onChanged,
    this.maxLength,
  });

  final EmojiCatalogStore store;
  final TextEditingController controller;
  final ValueChanged<String> onChanged;
  final int? maxLength;

  @override
  State<EmojiPickerPanel> createState() => _EmojiPickerPanelState();
}

class _EmojiPickerPanelState extends State<EmojiPickerPanel> {
  void _insert(String token, {String? activeCategory}) {
    if (!context.mounted) return;
    final current = widget.controller.value;
    final selection = current.selection;
    final valid = selection.isValid && selection.end <= current.text.length;
    final start = valid ? selection.start : current.text.length;
    final end = valid ? selection.end : start;
    final next = TextEditingValue(
      text: current.text.replaceRange(start, end, token),
      selection: TextSelection.collapsed(offset: start + token.length),
    );
    if (widget.maxLength case final limit?) {
      if (next.text.characters.length > limit) {
        showAppToast(context, ui(context, Copy.upTo0Characters, [limit]),
            tone: AppToastTone.neutral);
        return;
      }
    }
    if (!_userSelectedCategory) {
      _category = activeCategory;
      _userSelectedCategory = true;
    }
    unawaited(AppHaptics.tap(context));
    widget.controller.value = next;
    widget.onChanged(next.text);
    unawaited(widget.store.recordUse(token));
  }

  String? _category;
  bool _userSelectedCategory = false;

  @override
  void initState() {
    super.initState();
    unawaited(widget.store.initialize());
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) unawaited(widget.store.ensureDesktopFresh());
    });
  }

  @override
  Widget build(BuildContext context) => SafeArea(
        top: false,
        child: ListenableBuilder(
          listenable: widget.store,
          builder: (context, _) {
            if (!widget.store.initialized) {
              return const Center(child: CircularProgressIndicator());
            }
            final catalog = widget.store.catalog;
            final locale = Localizations.maybeLocaleOf(context);
            final groups =
                catalog.pickerGroupsFor(languageCode: locale?.languageCode);
            final recent = widget.store.recentTokens
                .where((token) => catalog.entries[token]?.visible == true)
                .toList();
            final String? selected;
            if (_userSelectedCategory) {
              if (_category == null) {
                selected = null;
              } else if (groups.containsKey(_category)) {
                selected = _category;
              } else {
                selected = recent.isNotEmpty ? null : groups.keys.firstOrNull;
              }
            } else {
              selected = recent.isNotEmpty ? null : groups.keys.firstOrNull;
            }
            final tokens = groups[selected] ?? recent;
            return Column(children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                child: Row(children: [
                  for (final category in [null, ...groups.keys])
                    Padding(
                      padding: const EdgeInsetsDirectional.only(end: 8),
                      child: AppPillButton(
                        label: Text(_localizeEmojiCategory(context, category)),
                        selected: selected == category,
                        onPressed: () => setState(() {
                          _category = category;
                          _userSelectedCategory = true;
                        }),
                      ),
                    ),
                ]),
              ),
              if (widget.store.refreshing)
                const LinearProgressIndicator(minHeight: 2),
              Expanded(
                child: tokens.isEmpty
                    ? Center(
                        child: UiText(groups.isEmpty
                            ? Copy.noEmojiAvailable
                            : Copy.emojiYouUseWillAppearHere))
                    : LayoutBuilder(
                        builder: (context, constraints) => GridView.builder(
                          key: ValueKey(selected),
                          padding: const EdgeInsets.all(8),
                          gridDelegate:
                              SliverGridDelegateWithFixedCrossAxisCount(
                            crossAxisCount:
                                math.max(1, constraints.maxWidth ~/ 48),
                            mainAxisExtent: 48,
                          ),
                          itemCount: tokens.length,
                          itemBuilder: (context, index) {
                            final token = tokens[index];
                            return SizedBox.expand(
                              child: IconButton(
                                tooltip: token,
                                onPressed: () =>
                                    _insert(token, activeCategory: selected),
                                icon: EmojiText(token,
                                    reading: false,
                                    style: const TextStyle(fontSize: 21)),
                              ),
                            );
                          },
                        ),
                      ),
              ),
            ]);
          },
        ),
      );
}
