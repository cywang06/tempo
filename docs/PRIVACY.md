# Data and privacy

Tempo stores Todos, scheduled blocks, Actual entries, and active-session checkpoints in `~/Library/Application Support/Tempo/records.json`. A previous copy and recovery files may be alongside it. A signed widget reads a limited snapshot in the host’s App Group. The main app owns writes to the authoritative store. Widget timelines can display schedule and Todo text on the desktop.

Apple Calendar import uses macOS Calendar permission. Tempo previews the selected calendars and date range and writes selected copies to its own store. It does not sync changes back to Apple Calendar. The release source contains no Tempo backend, telemetry uploader, or cloud sync service. The app uses macOS services for Calendar and widgets.

Use **Backup → Export Backup** to save a separate copy. **Restore Backup** replaces current Tempo records after confirmation and retains a recovery copy. Keep exported backups private. For support, reproduce issues with synthetic records and check logs or screenshots before sharing them.
