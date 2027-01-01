# Ticky

<img src="Ticky-Checklist.png" width="72" alt="Ticky logo">

A small SwiftUI menu bar app for Apple silicon Macs running macOS 14 or later.

- **Today** — Add tasks, set priorities and move unfinished work to tomorrow.
- **Calendar** — Browse tasks and meetings by date. Choose your synced Google calendars in the app.
- **Prompts** — Search saved prompts, star favorites and copy the full text with one click.

## Install from source

1. [Download Ticky as a ZIP](https://github.com/thisisvaishnav/Ticky/archive/refs/heads/main.zip) and extract it. You can also use **Code → Download ZIP** on the repository page.
2. Open Terminal, type `cd ` followed by a space, drag the extracted folder into Terminal and press Return.
3. Review the installer, then run `bash Install.command`. If prompted, install Apple Command Line Tools and run the command again.

Ticky builds locally and opens from `~/Applications/Ticky.app`. Click the blue checklist in the menu bar. Quit Ticky before updating. The installer backs up the previous app and saved items in your Applications folder.

## Calendar and privacy

Enable Google Calendars in System Settings → Internet Accounts. Open Ticky → Calendar → Calendars, grant calendar access and select your calendars. Ticky reads events through Apple Calendar. Sync timing depends on macOS.

Tasks and prompts are stored in plain text at `~/Library/Application Support/Ticky/items.json`. Trash and backups can retain deleted items. Avoid saving secrets.
