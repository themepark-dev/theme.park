#!/bin/bash
TYPE="retro-terminal"
THEME="green.css"
DOMAIN="theme-park.dev"
SCHEME="https"
LOCAL_SOURCE=""
ADD_JS="true"
JS="custom_text_header.js"
DISABLE_THEME="false"

## FAQ

  # This script adds a theme to the Unraid login page.
  # Run it with the "User Scripts" plugin and set the schedule to "At Startup of Array".
  # Unraid loads the webGUI into RAM at boot, so the theme is gone after a reboot until the script runs again.

  # To change the theme, edit the variables and run the script again.

  # On Unraid 7.2 or newer, the script downloads the files and the browser loads them from your server. A copy stays
  # on the boot drive, without the videos, and the script uses it when the download fails.
  # Older versions block local files before you sign in, so there the login page loads the theme from DOMAIN.

  # DOMAIN can be your own domain or GitHub Pages (user.github.io). Do not include the scheme.

  # LOCAL_SOURCE copies the theme.park files from a folder on your server. Set it to the "css" folder of the
  # theme.park repository, such as "/mnt/user/appdata/theme.park-live/css". Fonts from other sites are still downloaded.

  # To remove the theme, set DISABLE_THEME to "true" and run the script.

WEBGUI="${WEBGUI:-/usr/local/emhttp}"
LOGIN_PAGE="${WEBGUI}/plugins/dynamix/include/.login.php"
# Unraid only sends files from unraid-components to a browser that is not signed in.
PUBLIC_URL="/plugins/dynamix.my.servers/unraid-components/theme.park"
PUBLIC_FOLDER="${WEBGUI}${PUBLIC_URL}"
SAVED_FOLDER="${FLASH:-/boot}/config/plugins/theme.park.login"

if [ ! -f "${LOGIN_PAGE}" ]; then
  echo "Login page not found: ${LOGIN_PAGE}"
  exit 1
fi

remove_theme() {
  sed -i -e "/data-tp=/d" -e "/\/css\/addons\/unraid\/login-page\//d" "${LOGIN_PAGE}"
}

if [ "${DISABLE_THEME}" = "true" ]; then
  remove_theme
  rm -rf "${PUBLIC_FOLDER}" "${SAVED_FOLDER}"
  echo "Login theme removed."
  exit 0
fi

DOMAIN="${DOMAIN//\\/}" # older versions of this script needed \/ in a subfolder
for value in "${TYPE}" "${THEME}" "${JS}"; do
  if [[ ! "${value}" =~ ^[A-Za-z0-9._-]+$ ]]; then
    echo "TYPE, THEME and JS can only contain letters, digits, dots, dashes and underscores. Current value: ${value}"
    exit 1
  fi
done
if [[ ! "${SCHEME}" =~ ^https?$ || ! "${DOMAIN}" =~ ^[A-Za-z0-9.-]+(:[0-9]+)?(/[A-Za-z0-9._-]+)*$ ]]; then
  echo "SCHEME must be http or https, and DOMAIN must not include it. Current value: ${SCHEME}://${DOMAIN}"
  exit 1
fi
case "${DOMAIN}" in
  *github.io) DOMAIN="${DOMAIN}/theme.park" ;;
esac

CSS_URL="${SCHEME}://${DOMAIN}/css"
THEME_URL="${CSS_URL}/addons/unraid/login-page/${TYPE}/${THEME}"
BASE_URL="${CSS_URL}/addons/unraid/login-page/${TYPE}/${TYPE}-base.css"
JS_URL="${CSS_URL}/addons/unraid/login-page/${TYPE}/js/${JS}"

# All files go in one folder, so give each URL its own file name.
file_name() {
  local name
  name="$(basename "${1%%\?*}" | tr -cd 'A-Za-z0-9._-')"
  [[ "$1" == *googleapis.com/css* ]] && name="font.css"
  echo "$(printf '%s' "$1" | md5sum | cut -c1-8)-${name}"
}

# Turn a link in a file into a full URL. $1 is the link, $2 is the URL of the file.
full_url() {
  local link="${1//\\/}"
  case "${link}" in
    *theme-park.dev/css/*) echo "${CSS_URL}/${link##*theme-park.dev/css/}" ;;
    http://* | https://*) echo "${link}" ;;
    //*) echo "https:${link}" ;;
    /*)
      if [[ "$2" == "${CSS_URL}"/* && "${link}" == */css/* ]]; then
        echo "${CSS_URL}/${link#*/css/}"
      else
        echo "$(cut -d/ -f1-3 <<<"$2")${link}"
      fi
      ;;
    *) echo "${2%/*}/${link}" ;;
  esac
}

# Get a file and the files that it links to, and change the links to the local files.
# Returns 2 if the file does not exist, and 1 for other errors such as no network.
get_file() {
  local url="$1" target file content link full new quote status redirects="=http,https"
  target="${NEW_FOLDER}/$(file_name "${url}")"
  [ -f "${target}" ] && return 0
  # Unraid runs PHP files in this folder as root, so only get static files.
  if [[ ! "${target,,}" =~ \.(css|js|png|jpe?g|gif|webp|svg|ico|woff2?|ttf|otf|eot|mp4|webm)$ ]]; then
    echo "File type not allowed: ${url}"
    return 2
  fi
  if [ -n "${LOCAL_SOURCE}" ] && [[ "${url}" == "${CSS_URL}"/* ]]; then
    file="${url#"${CSS_URL}/"}"
    [ -f "${LOCAL_SOURCE}/${file%%\?*}" ] || return 2
    cp "${LOCAL_SOURCE}/${file%%\?*}" "${target}" || return 1
  else
    [[ "${url}" == https:* ]] && redirects="=https"
    curl -fsL --proto-redir "${redirects}" --connect-timeout 10 --max-time 300 --retry 2 -o "${target}" "${url}"
    status=$?
    if [ "${status}" -ne 0 ]; then
      rm -f "${target}"
      [ "${status}" -eq 22 ] && return 2 # the server answered with an error, such as 404
      return 1
    fi
  fi
  [[ "${target}" == *.css || "${target}" == *.js ]] || return 0

  content="$(<"${target}")"
  if [[ "${target}" == *.js ]]; then
    while read -r link; do
      full="$(full_url "${link}" "${url}")"
      get_file "${full}" || return 1
      content="${content//"${link}"/"${PUBLIC_URL}/$(file_name "${full}")"}"
    done < <(grep -oE "https?:[\\/]+[^\"' ]+\.(mp4|webm|png|jpe?g|gif)" "${target}" | sort -u)
  else
    while read -r link; do
      full="$(full_url "${link}" "${url}")"
      get_file "${full}"
      status=$?
      if [ "${status}" -eq 0 ]; then
        new="$(file_name "${full}")"
      elif [[ "${full}" == "${CSS_URL}"/* && ( "${status}" -eq 1 || "${full}" == *.css* ) ]]; then
        return 1
      else
        # The theme still works without an image, or a font from another site.
        echo "Could not get ${full}. Continuing without it."
        new="${full}"
      fi
      for quote in "" "'" '"'; do
        content="${content//"(${quote}${link}${quote})"/"(${quote}${new}${quote})"}"
        [ -n "${quote}" ] || continue
        content="${content//"@import ${quote}${link}${quote}"/"@import ${quote}${new}${quote}"}"
        content="${content//"@import${quote}${link}${quote}"/"@import ${quote}${new}${quote}"}"
      done
    done < <(grep -oE "url\([^)]+|@import *[\"'][^\"']+" "${target}" | sed -E "s/^(url\(|@import *)[\"']?//; s/[\"']$//" | grep -vE "^(data:|#|$)" | sort -u)
  fi
  printf '%s\n' "${content}" >"${target}"
}

get_theme() {
  get_file "${THEME_URL}" && get_file "${BASE_URL}" || return 1
  [ "${ADD_JS}" != "true" ] || get_file "${JS_URL}"
}

if grep -q "unraid-components" "${WEBGUI}/auth-request.php"; then
  NEW_FOLDER="$(mktemp -d)"
  trap 'rm -rf "${NEW_FOLDER}"' EXIT
  if get_theme; then
    # Unraid boots from this drive, so only write to it when the files changed.
    if ! diff -rq -x "*.mp4" "${NEW_FOLDER}" "${SAVED_FOLDER}" >/dev/null 2>&1; then
      rm -rf "${SAVED_FOLDER}"
      mkdir -p "${SAVED_FOLDER}"
      find "${NEW_FOLDER}" -type f ! -name "*.mp4" -exec cp {} "${SAVED_FOLDER}/" \;
    fi
  elif [ -f "${SAVED_FOLDER}/$(file_name "${THEME_URL}")" ]; then
    echo "Could not get all files. Using the saved copy."
    rm -rf "${NEW_FOLDER:?}"/*
    cp "${SAVED_FOLDER}"/* "${NEW_FOLDER}/"
  else
    echo "Could not get ${TYPE}/${THEME} from ${LOCAL_SOURCE:-${SCHEME}://${DOMAIN}}. Nothing changed."
    exit 1
  fi
  rm -rf "${PUBLIC_FOLDER}"
  mkdir -p "${PUBLIC_FOLDER}"
  cp "${NEW_FOLDER}"/* "${PUBLIC_FOLDER}/"
  chmod -R a+rX "${PUBLIC_FOLDER}"
  version="?v=$(date +%s)"
  THEME_URL="${PUBLIC_URL}/$(file_name "${THEME_URL}")${version}"
  BASE_URL="${PUBLIC_URL}/$(file_name "${BASE_URL}")${version}"
  JS_URL="${PUBLIC_URL}/$(file_name "${JS_URL}")${version}"
else
  echo "This Unraid version blocks local files on the login page. Loading the theme from ${DOMAIN}."
fi

remove_theme
sed -i -e "\@<style>@i\    <link data-tp='theme' rel='stylesheet' href='${THEME_URL}'>" \
  -e "\@<style>@i\    <link data-tp='base' rel='stylesheet' href='${BASE_URL}'>" "${LOGIN_PAGE}"
if [ "${ADD_JS}" = "true" ]; then
  sed -i -e "\@</body>@i\    <script data-tp='js' src='${JS_URL}'></script>" "${LOGIN_PAGE}"
fi
echo "Login theme set to ${TYPE}/${THEME}."
