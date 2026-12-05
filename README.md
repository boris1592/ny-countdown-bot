# New Year Countdown Bot

`.env` template:
```
TOKEN=<insert-your-token-here>
```

Build:
```sh
podman build -t ny-countdown-bot .
```

Run:
```
podman run -d --env-file .env --restart always -v ./chats.json:/bot/chats.json ny-countdown-bot
```
