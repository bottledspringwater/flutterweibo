# 客户端文案与语言

设置中的「应用语言」支持跟随系统、简体中文和 English。手动选择会保存到本机。跟随系统时，中文系统显示简体中文，其余语言回退为英文。

应用文案统一维护在 `lib/l10n/app_zh.arb` 和 `lib/l10n/app_en.arb`。使用 `flutter gen-l10n` 生成 `AppLocalizations`。生成文件不需要手工编辑。Flutter 自带的返回、复制等标签由框架提供。

新增文案时，用稳定的英文标识符描述用途，例如 `viewOriginal`。带变量的文案在英语模板中声明对应的占位符，例如 `count` 或 `username`。页面可以直接调用生成的 getter 或方法。需要保留 const widget 或跨网络和 UI 层传递提示时，可以使用 `Copy` 和 `CopyMessage`。同一逻辑在界面渲染时按当前语言取文案。

`legacy_copy.dart` 保留现有代码和缓存中用到的旧标签别名。新文案用资源键引用。微博正文、用户名、自定义分组名和服务端原文作为运行时数据处理。
