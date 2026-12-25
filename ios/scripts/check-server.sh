#!/bin/sh
# A release build without a real server would crash as soon as it opens.
[ "$CONFIGURATION" = Release ] || exit 0
case "$SUPABASE_URL" in
  https://?*) ;;
  *) echo "error: Set SUPABASE_URL to the hosted project's https address in Config/Release.xcconfig"; exit 1 ;;
esac
case "$SUPABASE_KEY" in
  sb_publishable_?*) ;;
  *) echo "error: Set SUPABASE_KEY in Config/Release.xcconfig to the publishable key (never the secret one)"; exit 1 ;;
esac
