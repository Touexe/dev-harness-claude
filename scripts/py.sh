# Sourced by the harness scripts and hooks: sets PY to a working Python 3.9+ in UTF-8 mode.
# On Windows, `python3` is often only the Microsoft Store placeholder, and Python there does not read files as UTF-8 by default.
PY=""
case "$(command -v python3 2>/dev/null)" in
  ""|*WindowsApps*)
    for _c in python3 python "py -3"; do
      if $_c -I -c 'import sys; sys.exit(sys.version_info < (3, 9))' >/dev/null 2>&1; then PY="$_c -X utf8"; break; fi
    done ;;
  *) PY="python3 -X utf8" ;;
esac
if [ -z "$PY" ]; then
  echo "harness: Python 3.9 or newer not found, so this check did not run. Install it from python.org." >&2
  exit 1
fi
