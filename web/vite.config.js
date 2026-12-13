import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

// GitHub Pages がリポジトリ直下を配信するため、成果物は親（リポジトリルート）へ出す。
// 相対パス（base "./"）で /MusicLedger/ 配下でも動くようにする。
export default defineConfig({
  base: "./",
  plugins: [react()],
  build: {
    outDir: "..",
    emptyOutDir: false,
    assetsDir: "assets"
  }
});
