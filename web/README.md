# Safar for the web

The React client shares FastAPI accounts, plans, expenses and media with the Flutter app. The website does not need a USB device.

## Start in Windows Command Prompt

Run one backend only. Skip this command if the cloud server is already running on port 8000.

```cmd
cd /d D:\PBL\SAFAR\backend
run-supabase.cmd
```

In a second terminal, run the following. On a fresh checkout, run `npm ci` in the web folder first.

```cmd
cd /d D:\PBL\SAFAR\web
npm run dev
```

Open the URL printed by Vite. Use your existing SAFAR email and password. Registration creates a real backend account. The session token, theme and saved destinations are kept in the browser. The sign-out button is on My profile.

## Configuration

Vite forwards `/api/*` to FastAPI with the prefix removed. It forwards `/uploads/*` unchanged. Both default to http://127.0.0.1:8000. Set the server-side environment variable `SAFAR_BACKEND` before starting Vite to change the origin. Keep database credentials, service keys and AI keys in the backend. Check `/api/health` on the website to see which storage and database are in use.

For a production deployment, serve the built `dist` directory over HTTPS with the same two reverse proxy rules and an index.html fallback for client routes. Use a secure context for location, clipboard and camera support. The Vite development server is for local use.

## Checks

- `npm test` runs the React workflows. With the sibling backend virtual environment installed, it also renders trip screens with FastAPI responses from an isolated temporary SQLite database. These tests never use the cloud project.
- `npm run build` type-checks the client and bundles it for deployment.
- `npm run preview` serves the production bundle locally.

## Browser behaviour

Chat, check-ins, notifications and live trips refresh periodically. Review uploads in Photos to choose who can see each image. Personal Yaadein albums include photos shared with you. Prepare PDF exports only photos approved for export. A check-in can notify trip members. Sending an SMS or WhatsApp message requires completing the action in the messaging app. Available phone, sharing, navigation and ride apps depend on the device.

The homepage uses locally bundled AI-generated destination illustrations. Trip images, AI responses, weather and recommendations come from the existing services.
