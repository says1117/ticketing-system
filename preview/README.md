# Ticketing preview

This Flutter web app runs the Ticketing page with lsicompapp's dark theme
and in-memory sample data. It never touches Firebase.

From this folder, run:

```bash
flutter run -d chrome
```

Use the **Signed in as** menu to try the admin and scholar views. The sample
data lives in `sampleStore()` in `lib/main.dart`. Restart the app to reset it.

Or build it once and serve it:

```bash
flutter build web
cd build/web && python3 -m http.server 8078 --bind 127.0.0.1
```

Then open http://127.0.0.1:8078. After a rebuild, hard-reload the page
(Cmd+Shift+R) so the browser doesn't show the old build.
