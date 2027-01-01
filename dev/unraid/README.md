# Unraid

Unraid has no container image, so this setup works from saved copies of pages on
a real server. `snapshot.js` saves the page that the browser shows, with its
styles and shadow roots. `serve.py` serves the copies with this checkout's CSS.
It was last used with Unraid 7.3.2, Chromium, Unraid Themer 2026.10.17 and the
beta of Community Applications (CA).

Get the server owner's permission first. `snapshot.js` leaves out the session
token and the license key, which Unraid keeps in a header attribute. The copies
still contain disk serial numbers, share names, MAC addresses, SSH public keys
and email addresses. They stay in the ignored `dev/artifacts/unraid/mirror/`.
Replace private values before you publish a screenshot or use `--bind 0.0.0.0`.

## Save pages

1. Start the server with the address of your Unraid server.

   ```bash
   python3 dev/unraid/serve.py --unraid https://tower.local
   ```

   Use the address exactly as the browser shows it. Other sites cannot read or
   save pages. Without `--unraid`, the server only shows saved pages.

2. In a browser on the same machine, sign in to Unraid. Then run this in the
   browser console.

   ```js
   eval(await (await fetch("http://127.0.0.1:8391/snapshot.js")).text());
   tpSnapshotAll([
     ["Dashboard", "/Dashboard"],
     ["Share", "/Shares/Share?name=appdata"],
     ["Docker", "/Docker", { wait: 16000, before: async (w) => {
       w.document.querySelector(".compose-stack-toggle-all").click(); // expand the Compose stacks
       await new Promise((done) => setTimeout(done, 8000));
     } }],
     ["AppDetails", "/Apps", { wait: 8000, before: (w) => w.document.querySelector(".ca_holder .ca_backgroundClickable").click() }],
   ]);
   ```

3. Read `tpProgress` in the console. When `left` is 0, open <http://127.0.0.1:8391/>.

`snapshot.js` only reads from Unraid. A browser accepts `http://127.0.0.1` from
an HTTPS page, but blocks a LAN address as mixed content. Files must go to the
server without a `Content-Type`. A `Blob` body sets one, and then the browser
sends a CORS preflight request that `serve.py` does not answer.

To open the copies from another machine, add `--bind 0.0.0.0`. IP addresses work
without more options. For a host name, add `--host <name>`.

Docker and Apps load their lists after the page. If a copy is empty, increase `wait`.

Do not save `/Tools/Vars`. It prints the session cookie. Settings pages can hold keys
and passwords in their fields, so clear those before you share a saved page.

Unraid puts components such as `<unraid-downgrade-os>` inside a `<p>`. When a browser
loads the saved page, it closes that `<p>` early and the component loses its
`unapi` class. The symptom is very large icons. Change the `<p>` to a `<div>`.

## Compare and check

Add `?theme=hotline&ref=origin/develop` to a page to see another theme, or the
CSS from a Git ref. Use `ref=local` to go back to the checkout. Cookies keep both
choices when you follow a link. `theme=native` removes theme.park.

`capture.mjs` takes screenshots and lists elements that still have a stock Unraid color.

```bash
PLAYWRIGHT=/path/to/node_modules/playwright node dev/unraid/capture.mjs \
  --pages Dashboard,Share --themes nord,hotline --widths 1900,375 \
  --refs origin/develop,local --audit --offline
```

`--offline` blocks app icons from outside hosts. Without it, each CA page waits
for those icons. `--hover <selector>` hovers over an element first, and
`--selector <selector>` captures one element.

Use the saved pages to find problems. Do the last check on a real server. In `Settings`
-> `Unraid Themer`, set `Theme preset` to `None (custom CSS only)` and paste the
CSS into `Custom CSS overrides`. Include both files from `css/defaults` and a theme file,
because `/css/...` imports resolve to the Unraid host. Restore the field afterwards.

## Test the install script

`css/addons/unraid/custom_theme.sh` puts the CSS files and one page file in
`/usr/local/emhttp/plugins/theme.park`. Unraid adds every page with
`Menu="Buttons"` to the `<head>`, so the script does not edit Unraid's own files.
It saves the downloaded files in `/boot/config/plugins/theme.park`. At array start
the download can fail, for example when the DNS server is a container on the same server.

To run the script without an Unraid server, set both folders:

```bash
WEBGUI=/path/to/test/emhttp FLASH=/path/to/test/boot bash css/addons/unraid/custom_theme.sh
```

To test CSS that is not released, run `themes.py` in a copy of the repository.
Then set `LOCAL_SOURCE` to the `css` folder of that copy.

`login-page/custom_login.sh` uses the same two variables. Before you sign in,
Unraid only sends the files that `auth-request.php` allows. Since Unraid 7.2 that
includes `plugins/dynamix.my.servers/unraid-components`, so the script puts the
login theme there. A symlink does not work, because the check resolves it first.
To test the login page, run Unraid's own `login.php` and `auth-request.php` from
the [webgui repository](https://github.com/unraid/webgui) in a PHP container.
Set a root password in the container, or Unraid shows the "set password" page.

The release workflow minifies `*base.css` with `minify@7.2.2`. Run that version
on `unraid-base.css` after you add new CSS syntax, and check the output.

## How the colors work

Unraid 7 sets its colors with CSS variables in `default-color-palette.css`,
`default-dynamix.css` and `themes/<base>.css`. The Compose plugin and CA
use the same variables. The first blocks in `unraid-base.css` map them to
theme.park variables. Before you write a selector for a gray element, check if a
variable controls it.

- `--tp-surface-color` is for elements that cover other content. It is a
  registered `<color>`. Some community themes set `--drop-down-menu-bg` to
  a gradient, and those get the fallback color. An unregistered variable would make their popups
  transparent.
- Use the `--transparency-dark-*` variables for cards and tables on the page.
- Some variables are set on `.Theme--black:root`, and stable CA sets its palette after
  the custom CSS. Put those in the `:root[class*="Theme--"]` block. It has a
  higher specificity.
- When you make a variable see-through, check what is behind the element. Release
  1.25.0 cleared `--dynamix-tablesorter-tbody-row-bg-color`. Expanded Compose stacks
  then showed the light `--dynamix-sb-body-bg-color` of the row behind them, and the
  text was unreadable. The saved Docker page had its stacks collapsed, so nobody saw it.
  Expand rows and open popups before you save a page.
- Plugin stylesheets load after the custom CSS. A rule with the same
  specificity needs `!important`.

Update OS, Registration, Log Viewer, the user menu and notifications are Vue
components inside `.unapi`. Their variables hold only the numbers for `hsl()`, such as
`24 100% 50%`. The theme sets them to `from <color> h s l`, which makes
`hsl(from <color> h s l)`. Their stylesheet loads last, so the block uses
`.unapi.unapi` to win.

Unraid sets `--header-text-primary` and `--header-text-secondary` only if the user
picks header colors in Display Settings, or uses the White base theme. To test the
default header, remove both from the `unraid-theme-css-vars` style in a saved page.

To find colors that the theme does not control, list the variables in the saved
stylesheets that have a fixed color, and remove the names in `unraid-base.css`. Test with
Catppuccin Latte too. Black boxes are easy to miss in a dark theme.
Hover over cards, menu items and links as well. Some of Unraid's orange colors only
show on hover.

Stable CA and the beta have different markup and variables. Check both. The
stable theming has only run on a page built from the 2026.12.29c template and
stylesheets. Nobody has checked it on a live server yet.
