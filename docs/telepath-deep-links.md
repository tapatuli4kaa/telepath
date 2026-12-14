# telepath deep links

every page of telepath's settings and every setting on them has a `tp://` link. a link opens telepath's settings on the
active account (the pages before its page included, so back leads where it would). a page link opens the page; a
setting link opens its page scrolled to the setting, and the setting's row blinks. a link never changes a setting.
links work from outside the app and when tapped in a chat. a setting that its page hides at the moment (a switch it
depends on is off) opens the page without a blink.

the list is checked against the code by `build-system/Make/tests/test_telepath_deep_links.py`
(`python3 -m unittest discover -s build-system/Make/tests`): add a row's link here when you add one there.

## telepath's settings

- `tp://settings`

## accounts

- `tp://settings/accounts`
- `tp://settings/accounts/unlimited-accounts`
- `tp://settings/accounts/notifications`
- `tp://settings/accounts/show-ids`
- `tp://settings/accounts/show-data-center`
- `tp://settings/accounts/data-center-with-id`
- `tp://settings/accounts/mutual-contact`
- `tp://settings/accounts/join-dates`
- `tp://settings/accounts/my-profile-hide-phone`
- `tp://settings/accounts/my-profile-hide-id`
- `tp://settings/accounts/my-profile-hide-usernames`
- `tp://settings/accounts/my-profile-hide-balance`
- `tp://settings/accounts/other-profiles-hide-phone`
- `tp://settings/accounts/other-profiles-hide-id`
- `tp://settings/accounts/other-profiles-hide-usernames`
- `tp://settings/accounts/other-profiles-hide-balance`

## accounts ▸ notifications per account

- `tp://settings/account-notifications`

## messages

- `tp://settings/messages`
- `tp://settings/messages/seconds`
- `tp://settings/messages/forward-dates`

## appearance

- `tp://settings/appearance`
- `tp://settings/appearance/tabs`
- `tp://settings/appearance/show-contacts-tab`
- `tp://settings/appearance/show-calls-tab`
- `tp://settings/appearance/show-news-tab`
- `tp://settings/appearance/show-tab-names`
- `tp://settings/appearance/wide-tab-bar`
- `tp://settings/appearance/tab-badges`
- `tp://settings/appearance/folders`
- `tp://settings/appearance/folders-at-bottom`
- `tp://settings/appearance/hide-all-chats`
- `tp://settings/appearance/smaller-folder-spacing`
- `tp://settings/appearance/all-chats-title`
- `tp://settings/appearance/open-last-folder`
- `tp://settings/appearance/folder-badge`
- `tp://settings/appearance/hide-reactions`
- `tp://settings/appearance/double-tap-reactions`
- `tp://settings/appearance/triple-tap-reactions`
- `tp://settings/appearance/triple-tap-reaction`
- `tp://settings/appearance/quick-reactions`
- `tp://settings/appearance/hide-suggested-reactions`
- `tp://settings/appearance/server-suggested-reactions`
- `tp://settings/appearance/gallery-camera`
- `tp://settings/appearance/gallery-camera-preview`
- `tp://settings/appearance/disable-ads`
- `tp://settings/appearance/disable-proxy-sponsor`
- `tp://settings/appearance/fix-invisible-name`
- `tp://settings/appearance/stickers`
- `tp://settings/appearance/chat-snowfall`
- `tp://settings/appearance/chats`
- `tp://settings/appearance/settings-menu`
- `tp://settings/appearance/show-badges`
- `tp://settings/appearance/badge-particles`
- `tp://settings/appearance/my-badges`

## appearance ▸ chats & channels

- `tp://settings/chats`
- `tp://settings/chats/swipe-options`
- `tp://settings/chats/swipe-to-delete`
- `tp://settings/chats/compact-chat-list`
- `tp://settings/chats/unlimited-pinned-chats`
- `tp://settings/chats/disable-welcome-message`
- `tp://settings/chats/disable-join-message`
- `tp://settings/chats/disable-similar-channels`
- `tp://settings/chats/pull-to-next-channel`
- `tp://settings/chats/pull-to-next-topic`
- `tp://settings/chats/disable-custom-background`
- `tp://settings/chats/avatar-online-indicator`

## appearance ▸ stickers, emoji & keyboard

- `tp://settings/stickers`
- `tp://settings/stickers/attach-button`
- `tp://settings/stickers/commands-button`
- `tp://settings/stickers/timer-button`
- `tp://settings/stickers/emoji-button`
- `tp://settings/stickers/gift-button`
- `tp://settings/stickers/ai-editor-button`
- `tp://settings/stickers/article-button`
- `tp://settings/stickers/send-as-button`
- `tp://settings/stickers/sticker-size`
- `tp://settings/stickers/sticker-timestamp`
- `tp://settings/stickers/recording-button`
- `tp://settings/stickers/confirm-before-sending`
- `tp://settings/stickers/emoji-tab-first`
- `tp://settings/stickers/standard-emojis-first`

## appearance ▸ settings menu

- `tp://settings/settings-menu`
- `tp://settings/settings-menu/qr-code`
- `tp://settings/settings-menu/search`
- `tp://settings/settings-menu/edit-profile`
- `tp://settings/settings-menu/emoji-status`
- `tp://settings/settings-menu/profile-color`
- `tp://settings/settings-menu/avatar`
- `tp://settings/settings-menu/username`
- `tp://settings/settings-menu/my-profile`
- `tp://settings/settings-menu/money`
- `tp://settings/settings-menu/proxy`
- `tp://settings/settings-menu/saved-messages`
- `tp://settings/settings-menu/recent-calls`
- `tp://settings/settings-menu/contacts`
- `tp://settings/settings-menu/devices`
- `tp://settings/settings-menu/chat-folders`
- `tp://settings/settings-menu/notifications`
- `tp://settings/settings-menu/privacy`
- `tp://settings/settings-menu/data-and-storage`
- `tp://settings/settings-menu/appearance`
- `tp://settings/settings-menu/power-saving`
- `tp://settings/settings-menu/language`
- `tp://settings/settings-menu/premium`
- `tp://settings/settings-menu/stars`
- `tp://settings/settings-menu/ton`
- `tp://settings/settings-menu/business`
- `tp://settings/settings-menu/send-gift`
- `tp://settings/settings-menu/passport`
- `tp://settings/settings-menu/watch`
- `tp://settings/settings-menu/support`
- `tp://settings/settings-menu/faq`
- `tp://settings/settings-menu/tips`
- `tp://settings/settings-menu/folders-unread`
- `tp://settings/settings-menu/folders-personal`
- `tp://settings/settings-menu/profile-descriptions`

## appearance ▸ my badges

- `tp://settings/my-badges`

## settings

- `tp://settings/settings`
- `tp://settings/settings/profiles`
- `tp://settings/settings/menu-language`
- `tp://settings/settings/lowercase-interface`
- `tp://settings/settings/show-touches`
- `tp://settings/settings/crash-logs`
- `tp://settings/settings/reload-badges`

## settings ▸ settings profiles

- `tp://settings/profiles`

## settings ▸ crash logs

- `tp://settings/crash-logs`
