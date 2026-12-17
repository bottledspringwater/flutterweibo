import 'package:material_ui/material_ui.dart';

import '../l10n/app_localizations.dart';
import '../ui/app_ui.dart';
import '../ui/app_theme_data.dart' show appDividerThickness;
import 'weibo_official_filters.dart';

class OfficialFiltersSection extends StatelessWidget {
  const OfficialFiltersSection({super.key, required this.service});

  final WeiboOfficialFilters service;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) => _buildSection(context),
    );
  }

  Widget _buildSection(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    final snapshot = service.snapshot;
    final loading = service.loading;
    return AppSection(title: strings.officialFilterRules, children: [
      AppRow(
        icon: Icons.refresh,
        title: strings.refresh,
        subtitle: !service.available
            ? strings.officialSettingsSignIn
            : service.failed
                ? (snapshot == null
                    ? strings.officialSettingsUnavailable
                    : strings.officialFiltersCached)
                : null,
        onTap: service.available && !loading ? service.refresh : null,
        showChevron: false,
        trailing: loading
            ? const SizedBox(
                width: 18,
                height: 18,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : null,
      ),
      if (snapshot != null) ...[
        AppRow(
          title: strings.officialBlockedPosts(snapshot.posts.length),
          subtitle:
              snapshot.partialPosts ? strings.officialFilterPartial : null,
          onTap: snapshot.posts.isEmpty
              ? null
              : () => Navigator.of(context).push(MaterialPageRoute<void>(
                    builder: (_) => _OfficialBlockedPostsPage(service: service),
                  )),
        ),
        for (final word in snapshot.words)
          AppRow(
            title: word.text,
            subtitle: [
              if (word.inFeed)
                word.expiresAt == null
                    ? strings.officialFilterUnknownExpiry
                    : word.appliesToFeed(service.now())
                        ? strings.officialFilterActive(
                            MaterialLocalizations.of(context)
                                .formatShortDate(word.expiresAt!.toLocal()))
                        : strings.officialFilterExpired,
              if (word.interaction) strings.officialFilterInteraction,
              if (!word.inFeed && !word.interaction)
                strings.officialFilterUnknownScope,
            ].join(' · '),
          ),
        if (snapshot.words.isEmpty)
          AppRow(title: strings.officialFilterNoWords),
        AppRow(
          title: strings.officialFilterAssistant,
          subtitle: snapshot.assistants.isEmpty
              ? (snapshot.moreAssistants
                  ? strings.officialFilterUnknownAssistant
                  : strings.officialFilterNoAssistants)
              : [
                  ...snapshot.assistants.map(
                      (name) => name ?? strings.officialFilterUnknownAssistant),
                  if (snapshot.moreAssistants)
                    strings.officialFilterAssistantFirstPage,
                ].join('\n'),
        ),
      ],
    ]);
  }
}

class _OfficialBlockedPostsPage extends StatelessWidget {
  const _OfficialBlockedPostsPage({required this.service});

  final WeiboOfficialFilters service;

  @override
  Widget build(BuildContext context) {
    final strings = AppLocalizations.of(context)!;
    // Full directory is fetched during sync. This view builds saved rows lazily.
    return ListenableBuilder(
      listenable: service,
      builder: (context, _) {
        final posts = service.snapshot?.posts.values.toList() ?? const [];
        return Scaffold(
          appBar:
              AppBar(title: Text(strings.officialBlockedPosts(posts.length))),
          body: posts.isEmpty
              ? Center(child: Text(strings.officialFilterNoPosts))
              : ListView.separated(
                  padding: appPagePadding(context),
                  itemCount: posts.length,
                  separatorBuilder: (_, __) => const Divider(
                    thickness: appDividerThickness,
                    height: appDividerThickness,
                  ),
                  itemBuilder: (_, index) {
                    final post = posts[index];
                    return AppRow(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      title: post.author ?? strings.officialFilterUnknownPost,
                      subtitle: post.summary,
                    );
                  },
                ),
        );
      },
    );
  }
}
