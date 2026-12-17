import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
const target = process.env.SAFAR_BACKEND || "http://127.0.0.1:8000";
const proxy = {
  "/api": { target, ws: true, changeOrigin: true, rewrite: (path: string) => path.slice(4) },
  "/uploads": { target, changeOrigin: true },
};
export default defineConfig({ plugins: [react()], server: { proxy }, preview: { proxy } });
