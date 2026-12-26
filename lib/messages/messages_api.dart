/// Facade for the notification/message API. Implementation lives in `api/`.
export 'api/message_diagnostics.dart' show messageResponseShape;
export 'api/message_models.dart'
    show
        CommentCategory,
        CommentCategoryLabel,
        MentionCategory,
        MentionCategoryLabel,
        MessageEntry,
        MessageKind,
        MessageKindLabel,
        MessagePage;
export 'api/messages_client.dart' show MessagesApi;
