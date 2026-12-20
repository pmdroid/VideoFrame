set -eu
dir=$(mktemp -d)
swiftc -module-cache-path "$dir/modules" Frame/Library.swift Frame/Receiver.swift Tests/main.swift -o "$dir/server"
cp Frame/index.html "$dir"
ffmpeg -loglevel error -f lavfi -i testsrc2=size=640x360:rate=24 -f lavfi -i sine=frequency=440 -t 3 -c:a aac -c:v libx264 "$dir/test.mp4"
"$dir/server" "$dir/cache" "$dir/test.mp4" > "$dir/address" &
pid=$!
trap 'kill "$pid" || true' EXIT
for attempt in {1..100}; do
    if test -s "$dir/address"; then break; fi
    kill -0 "$pid"
    sleep 0.1
done
read -r url pin < "$dir/address"
echo "$url"
curl -fsS "$url" | grep -q 'Send to TV'
post() {
    actual=$(curl -sS -o "$dir/result" -w '%{http_code}' -H "X-Frame-Code: $2" --data-binary "@$3" "$url/video.mp4")
    echo "$actual $(cat "$dir/result")"
    test "$actual" = "$1"
}
post 403 wrong Frame/index.html
post 415 "$pin" Frame/index.html
post 201 "$pin" "$dir/test.mp4"
post 201 "$pin" "$dir/test.mp4"
curl -s -H "X-Frame-Code: $pin" -H 'Content-Length: 100000' --data bad --max-time 1 "$url/video.mov" || true
sleep 1
test "$(find "$dir/cache" -type f | wc -l)" -eq 2
for file in "$dir"/cache/*; do cmp "$file" "$dir/test.mp4"; done
for i in 1 2 3 4; do post 403 wrong Frame/index.html; done
post 429 "$pin" Frame/index.html
