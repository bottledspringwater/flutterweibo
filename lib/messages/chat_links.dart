export 'chat/chat_link_parser.dart' show parseChatLinks;
export 'chat/chat_link_utils.dart'
    show
        chatLinkDedupKey,
        encodeWeiboPostSlug,
        firstSharedWeiboPost,
        isInlineChatReferenceLink,
        isWeiboShortenerUri,
        isWeiboShortenerChatUrl,
        officialWeiboChatUris,
        sharedWeiboPostId,
        sharedWeiboProfileId,
        unwrapWeiboRedirectUrl,
        weiboNativeChatPostUrl;

typedef ChatLink = ({String url, String title});
