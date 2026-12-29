"""Prints a sample playlist with channels named after today's real games. The stream is Apple's public test video."""
import datetime, json, urllib.request
VIDEO = "https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_ts/master.m3u8"
names = [("US| ESPN FHD", "US | SPORTS"), ("US: NBA TV HD", "US | SPORTS"), ("UK| SPORTS MAIN EVENT 4K", "UK | SPORTS"), ("FR| INFO HD", "FR | NEWS"),
         ("UK| SKY SPORTS PREMIER LEAGUE FHD", "UK | SPORTS"), ("UK| SKY SPORTS F1 HD", "UK | SPORTS"), ("UK| TNT SPORTS 1 FHD", "UK | SPORTS"), ("CA| TSN 1 HD", "CA | SPORTS"),
         ("US| NBC HD", "US | GENERAL"), ("US| FOX FHD", "US | GENERAL"), ("US| NHL NETWORK HD", "US | SPORTS"), ("SKY SPORTS MAIN EVENT", "24/7"), ("CINEMA 1", "24/7")]
day = datetime.datetime.now(datetime.timezone.utc) - datetime.timedelta(hours=5)
for path in ("soccer/all", "basketball/nba", "hockey/nhl", "football/nfl"):
    try:
        url = f"https://site.api.espn.com/apis/site/v2/sports/{path}/scoreboard?dates={day:%Y%m%d}"
        for i, e in enumerate(json.load(urllib.request.urlopen(url, timeout=20))["events"][:12]):
            a, b = (c["team"]["displayName"] for c in e["competitions"][0]["competitors"])
            names.append((f"{'UK' if i % 2 else 'US'}| EVENT {i + 1:02}: {a} v {b} FHD", "LIVE EVENTS"))
    except Exception as x:
        print("#", path, x)
print("#EXTM3U")
for n, g in names:
    print(f'#EXTINF:-1 group-title="{g}",{n}\n{VIDEO}')
