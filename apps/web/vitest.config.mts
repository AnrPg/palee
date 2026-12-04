import path from "node:path";
import { defineConfig } from "vitest/config";

export default defineConfig({
  test: {
    environment: "jsdom",
    globals: true,
    setupFiles: ["./vitest.setup.ts"],
    css: false,
    // The Gitea runner runs ~590 files on a loaded machine: a test that takes
    // 1 s here can take 5 s there. 20 s per test keeps those from failing as
    // timeouts; a real hang still fails, just later.
    testTimeout: 20_000,
    exclude: ["e2e/**", "node_modules/**", ".next/**", "dist/**"],
  },
  resolve: {
    alias: {
      "@": path.resolve(import.meta.dirname, "src"),
    },
  },
});
