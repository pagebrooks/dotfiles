#!/bin/bash
# Status bar: the temperature outside, from wttr.in, cached for 15 minutes.
# Where "outside" is belongs to the machine, not to this repo: the first line of ~/.config/weather-location
# (anything wttr.in accepts: "Town, ST", an airport code, "lat,long"). Without that file wttr.in goes by
# the machine's IP address.
loc_file="${XDG_CONFIG_HOME:-$HOME/.config}/weather-location"
loc=
[ -r "$loc_file" ] && IFS= read -r loc <"$loc_file"
loc=${loc// /+}

cache="${XDG_RUNTIME_DIR:-/tmp}/tmux-weather"
max_age=900 # 15 minutes

# a location changed since the last fetch makes the cache wrong, not just old
if [ -f "$cache" ] && ! [ "$loc_file" -nt "$cache" ]; then
  age=$(( $(date +%s) - $(stat -c %Y "$cache") ))
  if [ "$age" -lt "$max_age" ]; then
    cat "$cache"
    exit 0
  elif [ "$age" -gt 3600 ]; then
    rm -f "$cache"
  fi
fi

temp=$(curl -s --max-time 5 "https://wttr.in/$loc?format=%t&u" 2>/dev/null)
if [ -n "$temp" ] && echo "$temp" | grep -q 'F'; then
  temp=$(echo "$temp" | sed 's/^+//')
  echo "$temp" > "$cache"
  cat "$cache"
fi
