import 'package:material_ui/material_ui.dart';

import '../emoji/safe_emoji_text.dart';
import '../l10n/app_localizations.dart';
import 'user_identity.dart';
import 'identity_display_settings.dart';

/// Keeps names and account marks on one baseline without reserving empty space.
class UserName extends StatelessWidget {
  const UserName(
      {super.key,
      required this.name,
      this.identity = const UserIdentity(),
      this.style,
      this.includeMembership = true});
  final String name;
  final UserIdentity identity;
  final TextStyle? style;
  final bool includeMembership;

  @override
  Widget build(BuildContext context) {
    if (!includeMembership) return _buildName(context, false);
    final settings = IdentityDisplayScope.of(context);
    return ListenableBuilder(
        listenable: settings,
        builder: (context, _) => _buildName(context, settings.showMembership));
  }

  Widget _buildName(BuildContext context, bool showMembership) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
    final height = 14 * scale.clamp(1.0, 1.5);
    final member = showMembership ? identity.membership : null;
    final verification = identity.verification;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      Flexible(
          child: SafeEmojiText(name,
              style: style, maxLines: 1, overflow: TextOverflow.ellipsis)),
      if (verification != null) ...[
        const SizedBox(width: 4),
        Tooltip(
          message: verification == Verification.inactive
              ? strings.identityInactive
              : strings.identityVerified,
          child: ExcludeSemantics(
              child: Container(
            width: height,
            height: height,
            alignment: Alignment.center,
            decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: switch (verification) {
                  Verification.organization => const Color(0xff2086db),
                  Verification.red => const Color(0xffdf334b),
                  Verification.inactive ||
                  Verification.generic =>
                    Theme.of(context).colorScheme.outline,
                  _ => const Color(0xffe99612),
                }),
            child: Text('V',
                textScaler: TextScaler.noScaling,
                style: TextStyle(
                    color: Colors.white,
                    fontSize: height * .75,
                    fontWeight: FontWeight.w800)),
          )),
        ),
      ],
      if (member != null) ...[
        const SizedBox(width: 4),
        Tooltip(
            message: switch (member) {
              Membership.vip => strings.identityVipLevel(identity.rank!),
              Membership.svip => strings.identitySvipLevel(identity.rank!),
              Membership.member => strings.identityMember,
            },
            child:
                ExcludeSemantics(child: _membership(context, member, height))),
      ],
    ]);
  }

  Widget _membership(BuildContext context, Membership member, double height) {
    final strings = AppLocalizations.of(context) ??
        lookupAppLocalizations(const Locale('zh'));
    Widget fallback() => Text(
        switch (member) {
          Membership.svip => strings.identitySvipLevel(identity.rank!),
          Membership.vip => strings.identityVipLevel(identity.rank!),
          Membership.member => strings.identityMember,
        },
        textScaler: TextScaler.noScaling,
        style: TextStyle(
            fontSize: height * .65,
            fontWeight: FontWeight.w700,
            color: Theme.of(context).colorScheme.onSurfaceVariant));
    if (member == Membership.member) return fallback();
    final dark = Theme.of(context).brightness == Brightness.dark;
    final svip = member == Membership.svip;
    final color = svip
        ? (dark ? const Color(0xffB84A4A) : const Color(0xffC45151))
        : (dark ? const Color(0xffB89032) : const Color(0xffC79C35));
    return Container(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
        decoration:
            BoxDecoration(color: color, borderRadius: BorderRadius.circular(3)),
        child: Text(svip ? 'SVIP' : 'VIP',
            textScaler: TextScaler.noScaling,
            style: const TextStyle(
                color: Colors.white,
                fontSize: 9.5,
                height: 1.1,
                fontWeight: FontWeight.w700)));
  }
}
