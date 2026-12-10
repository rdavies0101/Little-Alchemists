# Publishing to the test place

Every push to `main` (so every merged pull request) builds the code with Rojo,
downloads the latest saved version of the private Roblox test place, swaps the
repo's folders into it (`ReplicatedStorage.Shared`, `ServerScriptService.Server`,
`ServerStorage.Assets`, `StarterPlayerScripts.Client`) and publishes it. The
hand-built town, terrain, lighting and everything else in the place is kept. You can then open it from the
Roblox app on your phone without opening Studio. The workflow is
`.github/workflows/publish-test-place.yml`.

Until the three secrets below are set, the workflow still builds and checks
the place but skips the upload and shows a warning.

## 1. Create the test place (once)

1. Open Roblox Studio, choose **New > Baseplate**.
2. **File > Publish to Roblox As...**, pick **Create new experience**, name it
   something like `Little Alchemists TEST`, and publish.
3. On <https://create.roblox.com/dashboard/creations>, open the new experience.
   - It starts **Private**. Leave it that way, only you (the owner) can join.
   - Under **Configure > Basic Info / Settings**, check that **Phone** and
     **Tablet** are ticked as supported devices.
4. Still on the Creations page, click the **...** on the experience card:
   - **Copy Universe ID** → this is `ROBLOX_UNIVERSE_ID`
   - **Copy Start Place ID** → this is `ROBLOX_PLACE_ID`

The experience must be owned by your own account, not a group.

## 2. Create the Open Cloud API key (minimal permissions)

1. Go to <https://create.roblox.com/dashboard/credentials> (**Open Cloud > API Keys**)
   and click **Create API Key**.
2. Name it `little-alchemists-ci`.
3. Under **Access Permissions**, choose the API system **universe-places**
   (labelled Place Publishing), click **Add experience**, pick only the TEST
   experience, and tick only the **Write** operation.
   Then add the API system **legacy-asset** (Legacy Assets) and tick
   **Manage**. CI uses it to download the saved place before merging the code
   in.
4. Under **Security**, add `0.0.0.0/0` to **Accepted IP Addresses**. GitHub's
   build machines change IP on every run, so a fixed list won't work. The key
   is still limited to writing that one test experience.
5. Optionally set an expiration date (you'll need to make a new key then).
6. **Save & Generate Key**, then **Copy Key to Clipboard**. Roblox only shows
   it once. Don't paste it anywhere except the GitHub secret below.

## 3. Add the secrets to GitHub

On <https://github.com/rdavies0101/Little-Alchemists/settings/secrets/actions>
click **New repository secret** three times:

| Name                 | Value                         |
| -------------------- | ----------------------------- |
| `ROBLOX_API_KEY`     | the key from step 2           |
| `ROBLOX_UNIVERSE_ID` | the Universe ID from step 1   |
| `ROBLOX_PLACE_ID`    | the Start Place ID from step 1 |

## 4. Try it

1. Open the **Actions** tab, pick **Publish test place**, click **Run workflow**
   on `main`.
2. When it goes green, the run summary shows the version number and a link.
3. On your phone, open `https://www.roblox.com/games/<ROBLOX_PLACE_ID>` and tap
   **Play**. It opens in the Roblox app. After the first time it also shows in
   the app under your recent experiences.

## Things to know

- Each publish starts from the **last saved** version of the place, so save in
  Studio (and close it) before merging. Unsaved Studio edits are lost. Only the
  four repo folders above are replaced; edit code in the repo, not in Studio.
- Set the repository variable `PUBLISH_TEST_PLACE` to `false` to stop publishing.
- Servers already running keep the old version. Leave and rejoin to get the
  new one, or use **Shut Down All Servers** on the experience in Creator Hub.
- The API refuses places containing unions/negates (`PartOperation`),
  `SurfaceAppearance`, `EditableImage`, `EditableMesh` or layered clothing
  wraps. Those have to be published from Studio. The current assets have none.
- Roblox allows 30 publish requests a minute per key owner. The workflow
  retries a few times if it is rate limited.

## If it fails

The failing step prints a hint. Most likely causes:

- **400 "Server is busy"**: the test place is open in Studio (or Team Create).
  Close it and re-run the workflow from the Actions tab.
- **Place download failed 401/403**: the key lacks **legacy-asset > Manage**.
- **401**: wrong key, the key lacks **universe-places > Write** for this
  experience, or the IP list doesn't include `0.0.0.0/0`.
- **403**: the experience isn't owned by the account that made the key.
- **404 / 409**: the Universe ID or Place ID is wrong or swapped.
- **Missing asset model**: a file in `assets/` didn't end up in the built place
  (check `default.project.json`).
