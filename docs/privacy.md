# Privacy and permissions

[Back to the README](../README.md)

ProfileSlide stores its data locally and makes no network requests of its own. Opening a URL loads the page in the selected Chrome profile. Choosing Search Google opens a Google search in Chrome. Local results do not use a search service.

- **Accessibility** lets ProfileSlide read Chrome’s window titles and tab controls, position the dots, and focus windows. A system-wide event tap checks scroll, mouse and keyboard events for gestures, shortcuts and tab locks. Typed text filters local results while the Command Bar is visible. Command-V pastes into the query.
- **Automation** lets ProfileSlide ask Chrome for window metadata and read tab titles and URLs for the Command Bar, the current-site rule, Last Session, Save Now, Use Current Tabs, Sleep, restore verification and Move. Selecting a live result changes the active tab in that window. The Command Bar discards tab results when dismissed. Move checks both profiles. Sleep (including optional automatic sleep) and Move can also ask Chrome to close verified windows or tabs. The app skips Incognito windows when requesting tabs.
- Profile names and theme colors come from Chrome’s Local State and Preferences files, and from the installed theme’s manifest. **Install Theme** writes a theme folder, copies its path to the clipboard and opens Chrome’s Extensions page. Choosing **Add Top Site** reads that profile’s Top Sites and History databases.
- Under `~/Library/Application Support/ProfileSlide/`, `config.json` stores preferences, shortcut bindings and fixed pages. `routes.json` stores your routing rules and fallback. `sessions.json` stores full URLs, save times, restore status and up to five earlier snapshots per profile. URLs remain after a restore and can include private paths and query strings. Routine logs omit profile names, page titles, URLs, pointer coordinates and typed queries.
