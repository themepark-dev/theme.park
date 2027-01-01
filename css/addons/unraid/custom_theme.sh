#!/bin/bash
THEME="nord"
DOMAIN="theme-park.dev"
SCHEME="https"
LOCAL_SOURCE=""
DISABLE_THEME="false"

## FAQ

  # This script installs a theme.park theme in the Unraid webGUI (Unraid 7 or newer).
  # Run it with the "User Scripts" plugin and set the schedule to "At Startup of Array".
  # Unraid loads the webGUI into RAM at boot, so the theme is gone after a reboot until the script runs again.

  # THEME is the theme name in lowercase. To change the theme, edit THEME and run the script again.

  # The script downloads the CSS files from DOMAIN, and the browser loads them from your server. Each run gets
  # the latest version. A copy stays on the boot drive, and the script uses it when the download fails.

  # DOMAIN can be your own domain or GitHub Pages (user.github.io). Do not include the scheme.

  # LOCAL_SOURCE copies the CSS files from a folder on your server and downloads nothing. Set it to the "css" folder
  # of the "live" branch, such as "/mnt/user/appdata/theme.park-live/css". Leave it empty to download the files.

  # To remove the theme, set DISABLE_THEME to "true" and run the script.

PLUGIN_FOLDER="${WEBGUI:-/usr/local/emhttp}/plugins/theme.park"
SAVED_FOLDER="${FLASH:-/boot}/config/plugins/theme.park"

if [ "${DISABLE_THEME}" = "true" ]; then
  rm -rf "${PLUGIN_FOLDER}" "${SAVED_FOLDER}"
  echo "Theme removed. Reload the webGUI."
  exit 0
fi

# Unraid runs the page file as PHP, so only allow characters that a theme name needs.
if [[ ! "${THEME}" =~ ^[a-z0-9-]+$ ]]; then
  echo "THEME must be a theme name in lowercase, such as nord. Current value: ${THEME}"
  exit 1
fi
if [[ ! "${SCHEME}" =~ ^https?$ || ! "${DOMAIN}" =~ ^[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._-]+)*$ ]]; then
  echo "SCHEME must be http or https, and DOMAIN must not include it. Current value: ${SCHEME}://${DOMAIN}"
  exit 1
fi
case "${DOMAIN}" in
  *github.io) DOMAIN="${DOMAIN}/theme.park" ;;
esac

NEW_FOLDER="$(mktemp -d)"
trap 'rm -rf "${NEW_FOLDER}"' EXIT

# Get one file, then every /css file that it loads.
get_file() {
  local file="$1" target="${NEW_FOLDER}/css/$1" next
  [ -f "${target}" ] && return 0
  mkdir -p "$(dirname "${target}")"
  if [ -n "${LOCAL_SOURCE}" ]; then
    cp "${LOCAL_SOURCE}/${file}" "${target}" || return 1
  else
    curl -fsSL --connect-timeout 10 --max-time 60 --retry 2 -o "${target}" "${SCHEME}://${DOMAIN}/css/${file}" || return 1
  fi
  [[ "${file}" == *.css ]] || return 0
  # Some servers send an HTML page with status 200 for a missing file.
  if grep -qi "<html" "${target}"; then
    echo "Not a CSS file: ${file}"
    return 1
  fi
  while read -r next; do
    [[ "${next}" == *..* ]] && continue
    get_file "${next}" || return 1
  done < <(grep -oE "url\([\"']?(/[A-Za-z0-9._-]+)*/css/[A-Za-z0-9._/-]+\.(css|png|jpe?g|gif|webp|svg|woff2?)" "${target}" | sed -E "s@^.*/css/@@" | sort -u)
}

if get_file "base/unraid/${THEME}.css"; then
  # Unraid boots from this drive, so only write to it when the files changed.
  if [ -z "${LOCAL_SOURCE}" ] && ! diff -rq "${NEW_FOLDER}/css" "${SAVED_FOLDER}/css" >/dev/null 2>&1; then
    rm -rf "${SAVED_FOLDER}"
    mkdir -p "${SAVED_FOLDER}"
    cp -R "${NEW_FOLDER}/css" "${SAVED_FOLDER}/"
  fi
elif [ -z "${LOCAL_SOURCE}" ] && [ -f "${SAVED_FOLDER}/css/base/unraid/${THEME}.css" ]; then
  echo "Download failed. Using the saved copy."
  rm -rf "${NEW_FOLDER}/css"
  cp -R "${SAVED_FOLDER}/css" "${NEW_FOLDER}/"
else
  echo "Could not get the ${THEME} theme from ${LOCAL_SOURCE:-${SCHEME}://${DOMAIN}}. Nothing changed."
  exit 1
fi

# The CSS files load each other from /css, which Unraid does not have.
find "${NEW_FOLDER}/css" -name "*.css" -exec sed -i -E "s@url\(([\"']?)(/[A-Za-z0-9._-]+)*/css/@url(\1/plugins/theme.park/css/@g" {} +

# Unraid adds every page with Menu="Buttons" to the <head>. Link stops it from adding a button to the menu.
cat > "${NEW_FOLDER}/ThemePark.page" <<EOF
Menu="Buttons:200"
Link="nav-user"
---
<link rel="stylesheet" href="/plugins/theme.park/css/base/unraid/${THEME}.css?v=$(date +%s)">
EOF

rm -rf "${PLUGIN_FOLDER}"
mkdir -p "${PLUGIN_FOLDER}"
cp -R "${NEW_FOLDER}/." "${PLUGIN_FOLDER}/"
chmod -R a+rX "${PLUGIN_FOLDER}"

echo "Installed the ${THEME} theme. Reload the webGUI to see it."
