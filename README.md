# Nginx Config Explorer (React)

Local React app to upload nginx config dumps (`nginx -T`) and inspect:
- `server` blocks
- `location` blocks
- `upstream` blocks

Includes keyword filtering (`server_name`, `proxy_pass`, `/api`, domains, etc.) and block type filters.

## Run

```bash
cd /home/bhas/bitbucket/nginx-config
npm install
npm run dev
```

Open `http://127.0.0.1:8080`.

## Build

```bash
npm run build
npm run preview
```

## Notes

- App is fully client-side.
- Uploaded file is processed in-browser and not sent anywhere.
