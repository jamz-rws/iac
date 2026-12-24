# Create the quark CNAME through Porkbun's API unless it exists. The keys are in
# ddclient's format, lines of apikey=... and secretapikey=...
key() {
  local line pattern="(^|[^a-z])$1=['\"]?([^],'\"[:space:]\\\\]+)"
  while IFS= read -r line || [ -n "$line" ]; do
    if [[ "$line" =~ $pattern ]]; then
      printf '%s' "${BASH_REMATCH[2]}"
      return
    fi
  done <"$CREDENTIALS_DIRECTORY/keys"
  echo "no $1 in the ddclient secret" >&2
  return 1
}
API_KEY="$(key apikey)"
SECRET_KEY="$(key secretapikey)"
export API_KEY SECRET_KEY

# The keys travel on stdin, so they never show in the process list.
call() {
  jq -n --arg domain "$DOMAIN" "{apikey: env.API_KEY, secretapikey: env.SECRET_KEY} + $2" |
    curl -sS --fail --max-time 30 --json @- "${API:-https://api.porkbun.com/api/json/v3}/dns/$1"
}
records="$(call "retrieveByNameType/$DOMAIN/CNAME/quark" '{}')"
jq -e '.status == "SUCCESS"' <<<"$records" >/dev/null
if jq -e '.records | length > 0' <<<"$records" >/dev/null; then
  echo "quark.$DOMAIN already exists"
  exit 0
fi
created="$(call "create/$DOMAIN" '{name: "quark", type: "CNAME", content: $domain}')"
jq -e '.status == "SUCCESS"' <<<"$created" >/dev/null
echo "created quark.$DOMAIN"
