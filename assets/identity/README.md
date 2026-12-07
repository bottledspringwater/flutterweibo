# Account identity resources

Source: official mobile Weibo header component, observed in Codex browser on 2026-11-28.

- Script: https://h5.sinaimg.cn/m/weibo-lite/js/collect-main-page-profile-statusLite.e90e10b5.js
- Images: https://h5.sinaimg.cn/upload/108/1866/2022/11/02/{vip|svip}_{1..7}.png
- Original PNG bytes retained. VIP images are 42×42; SVIP images are 54×42.
- Website condition: mbtype > 2 and nonzero mbrank; svip == 1 selects SVIP.
- Only account membership marks are bundled. Activity badges and stickers are excluded.
- Other valid ranks use localized text. Unknown membership subtypes use a generic member label.
- Verification uses local V marks based on verified/type/ext; no unverified club/activity marks.
