# Drishi Feed

Drishi Feed (formerly FeedBasket) is a self-hosted RSS reader and read-it-later app for articles, PDFs, and EPUB books. Save links from Chrome, then read and highlight in the native macOS app.

## Why Another Feed/Read-it-Later app?

Most such apps are paid; or do not support both functionalities: i.e. RSS Reader and Read it Later. Moreover, they do not let the user own the data. In the age of AI, when coding has become so simple, users shouldn't be paying for using such a simple & basic functionality.

Drishi Feed is

- Free and open source under the [MIT License](LICENSE).
- Fully self-hosted.
- You fully own the data.

Drishi Feed is part of Forty Seven Apps. On first launch, the Mac app moves its account libraries to `~/Library/Application Support/Drishi Feed` and transfers preferences to `app.drishi.feed`. Quit the earlier app before upgrading. The backend continues to use its configured database and backup locations. To upgrade the unpacked Chrome extension, rebuild in the same checkout and reload the existing extension.

## Workflow demos

These animated demos use fictional articles, feeds, and PDFs.

### Save for Later

Tag and save an article from Chrome. Open it on Mac, change the reading font and text size, and archive it when you’re done.

![Save an article from Chrome, customize the reader, and archive the article on Mac](docs/demos/save-for-later.gif)

### RSS

Subscribe to a feed from Chrome. On Mac, filter to unread, read a story, load older posts, and star a favorite.

![Subscribe to an RSS feed in Chrome, read unread stories on Mac, and load older posts](docs/demos/rss.gif)

### PDFs

Save a PDF link from Chrome or upload a file from Mac. Highlight and underline passages, search in Focus Mode, and return to your saved page or highlight.

![Save and upload PDFs, mark up passages, search in Focus Mode, and resume reading](docs/demos/pdf.gif)

## 1. Start the backend

From the repo root, copy `.env.example` to `.env` and set `ADMIN_USER` and `ADMIN_PASSWORD`. Git ignores `.env`. Set `DB_DIR`, `LOGS_DIR`, and `BACKUP_DIR` there using absolute paths. Both launch methods use those folders. The database file is `drishi-feed.sqlite`. Stop one backend before starting the other.

Use those credentials to open Admin. Create a unique reader username in the Mac app, Chrome, or Admin. Sign in with the same username in both clients. Anyone who can reach your backend and knows your username can open your library.

If you're upgrading, stop the backend before moving an existing `drishi-feed.sqlite` to `DB_DIR`. Existing installs also recognize `feedbasket.sqlite`, `feedbasket.toml`, and the earlier environment variable names. To rename an existing database, stop its backend and checkpoint its WAL before moving the file. Backup retention recognizes both filename prefixes.

### Docker

You need Docker with Compose and Python 3 on the host for the startup script.

For an existing Compose project named `feedbasket`, stop it with `docker compose -p feedbasket down` before starting the renamed project on the same mounts.

From the repo root, run:

```sh
python3 scripts/start-docker.py
```

The script creates missing folders on your machine before starting Docker. Compose mounts them at the same paths inside the container. Open Admin and sign in. [Docker Admin](http://127.0.0.1:12000/admin)

### CLI

You need Python 3.12+ and `uv`.

```sh
cd backend
cp -n drishi-feed.example.toml drishi-feed.toml
uv run --locked --env-file ../.env drishi-feed
```

The CLI creates missing folders on startup. Admin shows the backup destination and the next scheduled run. [CLI Admin](http://127.0.0.1:8787/admin)

For local development, add `--reload` to restart the backend automatically when Python source files change:

```sh
uv run --locked --env-file ../.env drishi-feed --reload
```

Prefer pip? From `backend/`, run `pip install .` in an activated virtual environment. Export the admin variables before running `drishi-feed` directly. For the optional Mozilla Readability fallback on a CLI install, run `npm ci` in `backend/` using Node.js 22.12+ LTS.

### Accounts and backups

- **Admin** lets you add accounts, manage feed jobs, and run SQLite backups. Automatic backups run at midnight in `Asia/Kolkata`. Sunday's snapshot is also copied to `weekly/`. Both `daily/` and `weekly/` retain their two newest snapshots. **Back Up Now** writes to `daily/` and leaves the next scheduled run in place.

Set `BACKUP_PREFIX` to the relative path containing `daily/` and `weekly/`. Its default is `backups/`. When the R2 connection fields are set, Drishi Feed stores backups at `s3://<bucket>/<BACKUP_PREFIX>/`. The R2 credentials need object read, write, list, and delete access to the bucket. For local storage, set `BACKUP_DESTINATION=local` and use `BACKUP_DIR` as the base folder. Local storage is also the default when the R2 connection fields are empty. A Google Drive–synced folder works as a local destination. Existing snapshots outside the new folders remain available for restore.

To restore a snapshot, download the SQLite file first if it is stored in R2. Stop the backend, move the current database and any `-wal` and `-shm` files aside, then copy the snapshot to `DB_DIR/drishi-feed.sqlite` and start the backend. The Mac app shows the backend as offline while it is stopped. After reconnecting, it reloads the restored library and its offline copies.

Existing local accounts with a unique, valid display name can sign in using that name as their username. For other existing local accounts, stop the backend and run `drishi-feed account --list`, then `drishi-feed account USERNAME --existing-id UUID` with the same backend configuration.

## 2. Build and load the Chrome extension

You need Chrome 120+ and Node.js 22 LTS with npm. Run from the repo root:

```sh
cd apps/chrome
npm ci
npm run build
```

1. Open `chrome://extensions` and turn on **Developer mode**.
2. Click **Load unpacked** and select `apps/chrome/dist`.
3. Open Drishi Feed from the toolbar and sign in with your username.

The default API URL is `http://127.0.0.1:12000`. If you used the CLI, set it to `http://127.0.0.1:8787` in the popup settings. The toolbar basket is bright blue when the backend is reachable and muted blue when it is offline. The badge shows queued saves.

Click **Add tags…** for recent tags, or type to search your tags or create a new one. When the page offers a feed, the popup shows **Save**, **Save + subscribe**, and **Subscribe**. Open a known RSS or Atom URL directly to subscribe to it.

After you rebuild an unpacked extension with `npm run build`, open the popup and click the **Update ready** arrow beside Settings to reload it. If your installed copy predates this indicator, reload Drishi Feed once from `chrome://extensions`.

## 3. Build and install the Mac app

Building the Mac app requires access to the private [drishi-ai](https://github.com/rajatjain/drishi-ai) repository. Check it out as `drishi-ai` beside `feedbasket` before building. You need macOS 14+ and the macOS SDK with Swift 6+ from Xcode or Command Line Tools. From the repo root:

```sh
./apps/macos/build-app.sh --install
open "$HOME/Applications/Drishi Feed.app"
```

Running the script without `--install` builds `apps/macos/dist/Drishi Feed.app` for direct use.

When a new build replaces the running copy in `~/Applications`, an up-arrow chip appears beside the sidebar logo. Click it to restart or keep reading and restart later.

Use the account menu to sign in or create an account with a username. Drishi Feed remembers the account for each server and reconnects automatically on launch. It keeps the server token in memory. Signing out clears the remembered account for that server.

The app defaults to port `12000`. For the CLI backend, change it to port `8787` in **Settings → Connection**. **Settings → Storage** shows how much space offline articles use and lets you clear copies by date or all at once.

In **Settings → Appearance**, choose your theme and palette, then select **Classic** or **Liquid Glass** as the interface style. Liquid Glass adds translucent navigation and controls on macOS 26+, with the reading surface kept solid. Classic is the default. Reduce Transparency and Increase Contrast automatically use solid surfaces.

Hover over an article row to mark it read or unread, archive it, or star it. When you leave a read article in the inbox, Drishi Feed moves it to **Trash** unless it’s starred. Archive articles you want to keep and star ones you want to revisit. Choose **Restore to Inbox** to bring an article back as unread. The backend permanently removes articles and their highlights after 30 days in Trash.

## Organize subscriptions

Use **+** beside **Subscriptions** in the Mac sidebar to create a category. Drag a feed onto a category to move it, or drag a category onto another to reorder them. The **…** and right-click menus also offer category actions and let you move feeds without dragging. Click a category to read its feeds together, or use **All articles** to see every subscription.

The Mac **Add** sheet and Chrome popup let you choose a category when subscribing. A feed can belong to one category, and deleting a category moves its feeds to **Uncategorized**. Categories sync through your Drishi Feed account and are separate from tags on saved articles and documents.

## Save and read documents

- **Save from macOS.** Click **+ Add** to paste a PDF or EPUB link, choose a file, or drag one into the window. Drishi Feed stores the URL for a linked document and uploads local files to Cloudflare R2. Open **Documents** in the sidebar to browse your catalog by format and resume reading. PDFs and EPUBs share tags with articles and stay in the catalog until you archive or delete them. When the sidebar is hidden, **+ Add** moves to the window toolbar.
- **Save from Chrome.** Open the Drishi Feed popup on a direct document URL and choose **Save PDF link** or **Save EPUB link**. If detection is inconclusive, open the popup’s settings and select **Save as a PDF link**.
- **Browse with the sidebar collapsed.** Click **Subscriptions** for feed articles or **Read Later** for saved articles. Their chevrons toggle feed folders and tag shortcuts. Collapse **Library** to hide Highlights, Starred, Archive, and Trash while keeping the current list open.
- **Read an EPUB.** Scroll continuously across chapters or select **Fit to Page** in the toolbar and turn pages with a swipe, mouse wheel, or the arrows. Use **Aa → Font** to keep the publisher’s font, use the default system font, or choose Georgia, Palatino, or Charter. **Aa** also controls size and alignment in reflowable books. The footer shows book progress and a stable location you can click to jump. Fit to Page also shows the page within the current chapter or section. Use the chapter list to jump between chapters and **⌘F** to search. Highlights, underlines, and your last reading position follow the text when the book reflows.
- **Navigate a PDF.** Click the current page number, enter a destination, and press Return. Press **⌘F** to see the match count and move between results. Focus Mode puts page and zoom controls in a floating bar at the bottom. Drishi Feed saves your reading position so you can resume from it.
- **Highlight or underline.** Select text and choose **Highlight** or **Underline** beside the selection. Open **Library → Highlights** to jump back to a saved passage.
- **Manage storage.** View separate article and document quotas in **Settings → Storage**. A saved link uses no R2 storage. To remove an upload from R2, move it to Trash and choose **Delete Permanently**.

## Document backend

Document links use the existing library API. Save one with `POST /api/v1/articles` and `document_type: "pdf"` or `"epub"`. The backend also recognizes URLs ending in `.pdf` or `.epub`. `GET /api/v1/links/preview?url=…` identifies direct feeds, articles with optional feed choices, PDFs, EPUBs, and unsupported files.

To enable file uploads, set `R2_ENDPOINT_URL`, `R2_BUCKET`, `R2_ACCESS_KEY_ID`, and `R2_SECRET_ACCESS_KEY` in `.env`. Use a private bucket and an R2 S3 key scoped to it with Object Read & Write permissions. `PDF_PREFIX` defaults to `pdfs/`. Both document formats use this prefix. Existing PDF object keys retain their paths.

`POST /api/v1/documents/import` accepts a raw PDF or EPUB body up to 100 MiB with `filename`, an `import_id` UUID, and optional repeated `tags` query parameters. Reuse the import ID when retrying the same file. The shared document quota is 5 GB per account, separate from the article body quota. A file in Trash counts until its R2 deletion succeeds. SQLite backups include document metadata and object keys. Back up the R2 files separately to recover files after permanent deletion.

### Ask AI on Mac

Open **Settings → AI** or click **Ask AI** (sparkles) in a reader toolbar. Choose Codex CLI or Codex App Server and sign in with `codex login` if needed. Claude Code detection is informational only.

A new chat automatically uses the full saved article, current PDF page or visible part of an EPUB. Selected text takes priority. The article comes from the local Reader copy. Click the compact title above the question to preview the source. The page follows navigation until the first question or quick action. Follow-ups keep that snapshot. Attaching another source starts a fresh chat. Opening the panel alone sends no article or page to the AI provider.

Drag the left edge of Ask AI to resize it. The app remembers your preferred width. Double-click the divider to restore automatic sizing. For PDFs, **Fit page** shows one page at a time while Ask AI is open. Closing the panel or leaving Fit page restores continuous scrolling.

Select text in a saved article, PDF or EPUB and click **Ask AI** in the floating toolbar to attach the passage without sending it. Press Return to send or Shift-Return for a new line. Three backticks open a code block where Return inserts a line break. Type three more backticks to exit or press ⌘Return to send from inside the block. Surround inline code with single backticks.

Choose **Brief** or **Detailed** beside Send or in AI Settings. The app remembers the choice for questions and summaries. Extract Text always requests the full transcription.

Attach the saved article, a PDF page or range, the current EPUB section, selected text, or a clipboard image. Article context comes from the saved Reader view. The original website is excluded. Click a source to preview it. Choose **Summarise**, **Extract Text**, or type a question and press **Return**. Click a source under an answer to return to its location. The panel overlays narrow readers.

Sending shares attached content, the question and included history with OpenAI using your ChatGPT subscription. **Stop** cancels an active request. Closing the panel preserves the session. Leaving the document cancels pending work.

Chats and attached snapshots are unencrypted local files in **AI Chats**, separate from offline copies and scoped by backend, account, library and document. Delete chats from the history menu. Encrypted PDFs use temporary sessions.

The Mac EPUB reader bundles epub.js 0.3.93 and JSZip 3.10.1 with their licenses in `Sources/DrishiFeed/EPUB/vendor`. Run `swift apps/macos/Tests/EPUBWorkflow.swift` from the repository root on macOS to exercise the reader with a local book.

The running backend documents the reader endpoints, reading position, highlights, and permanent deletion in `/docs`.

## For You on Mac

With the adjacent `drishi-ai` checkout and a signed-in Codex CLI, update an existing Docker setup from the Feed repo root.

```sh
python3 scripts/start-docker.py
../drishi-ai/scripts/worker.sh install
./apps/macos/build-app.sh --install
```

Restart the Mac app. Open **For You → Set up Profile**, enter your interests and choose **Save & Generate Recommendations**. Use the person icon in the For You toolbar to edit your profile. Opening the shelf alone never activates ranking. Saving pairs this Mac with the backend. Only the last Mac paired for an account can run its jobs. Use a trusted backend.

- **Top Picks** combines independent quality (40%) and personal relevance (60%). **Tech & AI** uses the topic classification. **Quick Reads** requires a known duration of at most five minutes at 220 words per minute.
- Picks reference unread inbox articles in active subscriptions or Read Later. An article in both appears once. Reading, starring and archiving use the usual library actions, including automatic trash for read, unstarred articles when you leave them.
- The backend schedules up to 100 candidates after a profile save or weekly review. A daily check or manual refresh evaluates up to 50 unscored or changed articles. The scheduler checks hourly. With no new candidates, refresh can finish without a Codex call.
- The worker sends preferences, article samples, recent reading history and inferred interests to Codex using your ChatGPT subscription. Recent history can include titles moved to Trash after reading. The backend stores preferences, interests, queued IDs and ratings in SQLite, including in backups.
- Ranking continues while the Mac is awake and logged in, including after closing or signing out of Feed. **Clear profile and pause recommendations** deletes the current profile, pending work and cached ratings. It invalidates late replies. In-flight requests may finish.

### Worker controls in Settings

Open **Settings → AI** to check Drishi AI Worker on this Mac. The status refreshes every five seconds while the panel is open. It describes the local process. Codex sign-in and backend availability are checked separately.

- **Running** offers **Restart Worker…**. Confirm to restart the shared worker. This can interrupt work for other apps. A claimed Feed batch may take up to five minutes to become available again.
- **Stopped** offers **Start Worker**. Feed loads the installed LaunchAgent if needed and starts it.
- **Not installed** shows the install command. Run `../drishi-ai/scripts/worker.sh install` from the Feed repository.

Starting the worker does not create a reading profile or initiate ranking by itself.

### Ranking progress and recovery

The count covers the current run across all three modes. It advances when the backend accepts a batch of up to six articles. Articles that leave the unread inbox may reduce the total. Existing picks can remain visible during a refresh.

| What For You shows | What it means |
| --- | --- |
| **Ranking articles…** | A batch is running, recently queued or waiting for a retry. The first batch starts at 0%. |
| **Waiting for worker…** | A batch has been available for more than 30 seconds without a claim. Work stays queued in SQLite and resumes automatically when the worker connects. This can also happen if the worker is busy or cannot find Codex. |
| **Ranking failed. Check Codex sign-in, then refresh.** | Three attempts failed or timed out. Check the worker and `codex login status`, then click the refresh arrow to retry the remaining queue. |
| **Articles evaluated** or **No new articles** | Processing finished. The timestamp indicates the last completed check. |

If the worker stops mid-batch, the backend holds that batch for up to five minutes from the claim before allowing a retry. Reported evaluation failures have a 30-second delay before the second attempt and 60 seconds before the third. An unreachable Feed backend produces a connection error with **Retry** instead.

The [shared Mac worker](https://github.com/rajatjain/drishi-ai#check-or-start-the-worker) starts at login and macOS restarts it after an exit. Run `launchctl print "gui/$(id -u)/app.drishi.ai.worker"` to check its state or `launchctl kickstart "gui/$(id -u)/app.drishi.ai.worker"` to start a registered worker. If the service is missing, run `../drishi-ai/scripts/worker.sh install` from the Feed repo root. Re-save your profile only if you need to pair a different Mac or restore a missing pairing. Saving starts a new ranking run.

To exercise a local worker build against a disposable backend with simulated Codex output, run the following from `backend/`.

```sh
DRISHI_TEST_WORKER=../../drishi-ai/.build/release/DrishiAIWorker uv run --locked pytest tests/test_recommendations.py
```

## Sync and logs

A new RSS subscription imports up to 10 articles dated within the past year. Use **Load older articles** to import earlier or undated posts in batches of up to 10.

Saved articles show up in the open Mac app as soon as it receives a backend update and syncs. The app catches up from its last saved position on launch or reconnect. Feed fetching still follows each feed’s schedule. Publisher jobs have a shared 60-second deadline for requests and redirects. If **Load older articles** reaches that deadline after reading some pages, it saves its progress for the next request.

- **Backend:** `drishi-feed.log` in `LOGS_DIR`. It rotates at 5 MiB and keeps three previous files.
- **Mac:** **Settings → Diagnostics** opens or copies recent logs. Files are in `~/Library/Logs/Drishi Feed`. Rotation is 1 MiB with three previous files.

## Tests

From `backend/`:

```sh
uv run --locked pytest --cov=drishi_feed
```

The suite uses temporary SQLite files and captured publisher data. Coverage excludes `auth.py`. Use `DRISHI_FEED_LIVE_TESTS=1` to include the live NASA test. The running backend also serves interactive API docs at `/docs`.

### Live Cloudflare R2 smoke test

With the R2 credentials in the repo's `.env`, run from `backend/`:

```sh
DRISHI_FEED_LIVE_R2_TESTS=1 uv run --locked --env-file ../.env pytest tests/test_live_r2.py
```

The test creates the `tests/` folder marker if needed. It uploads a generated PDF through the backend into a unique prefix under `tests/`, downloads and compares the bytes, then deletes that PDF. The folder marker remains visible in Cloudflare. The default suite uses a local object-storage endpoint.
