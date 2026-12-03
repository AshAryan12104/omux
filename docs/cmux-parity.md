# cmux feature comparison

The comparison uses the installed cmux 0.65.2 command help and menu labels, the supplied recording, and cmux’s published documentation. Omux keeps its native macOS interface and uses SwiftTerm for terminal rendering.

| Area | Available in Omux | Remaining |
| --- | --- | --- |
| Toolbar and sidebar | Workspace creation, directory inheritance, navigation and drag ordering, grouping, search, attention view, and a local CLI for sidebar status, progress and logs | A third-party sidebar view API |
| Workspace recovery | Live shell reattachment, searchable Recently Closed, templates and resume by ID for Codex, Claude Code, OpenCode, Pi and Amp | Other agent providers |
| Pane and tab toolbar | Four split directions, pane focus and resize, tab moves, drag-to-split, zoom, 27 customizable commands and two-step chords | Per-context bindings and direct cmux shortcut configuration import |
| Terminal appearance and input | Monochrome app chrome, ANSI and true color, Apple Terminal, Ghostty and iTerm2 appearance imports, per-workspace font and scrollback, terminal search and local image drops | External profile behavior and startup commands |
| Files and Git | Local and SSH file browsing and editing, diffs, local review history, and GitHub review-level comments with editable preview | Inline hosted review comments and approval actions |
| Browser | Google search, Open in Chrome, profiles, private tabs, bookmarks, page source, screenshots, Safari Web Inspector, DOM inspection and per-site cookie-file import | Direct import from a Chrome profile database |
| Notifications | Terminal alerts, structured status, OSC 133 prompt markers, and opt-in agent hooks with a CLI installer for a caller-selected Codex or Claude JSON settings file | Lifecycle adapters for other agents |
| Automation | Local workspace and terminal operations, lifecycle events, browser navigation and local-page inspection, click and fill, sidebar metadata and ping | Full cmux CLI and RPC compatibility |
| Remote access | Omnix phone access, SSH and SFTP, loopback port forwarding, and native tmux pane mirroring for local and SSH workspaces with split, zoom, focus and resize | Advanced tmux control-mode features and deployment of the deferred [Omnix cloud workspace design](omnix-cloud-workspaces.md) |

The recording’s file chooser and side chats belong to the Codex terminal UI. They are outside the Omux feature list. [Codex sidebar source](https://github.com/openai/codex/blob/main/codex-rs/tui/src/sidebar_chooser.rs)

[cmux shortcuts](https://cmux.com/docs/keyboard-shortcuts) · [cmux command reference](https://cmux.com/docs/api) · [cmux session restoration](https://cmux.com/docs/session-restore) · [cmux browser controls](https://cmux.com/docs/browser-automation) · [cmux SSH](https://cmux.com/docs/ssh)
