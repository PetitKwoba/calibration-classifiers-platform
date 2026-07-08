import path from "node:path";

export default {
  resolve: {
    alias: {
      "lodash/isEqualWith": path.resolve(
        "node_modules/lodash/isEqualWith.js",
      ),
    },
  },
  server: {
    port: 5173,
    proxy: {
      "/api": "http://127.0.0.1:8080",
    },
  },
  test: {
    include: ["src/**/*.test.tsx", "src/**/*.test.ts"],
    exclude: ["e2e/**", "dist/**"],
    pool: "threads",
    fileParallelism: false,
    poolOptions: {
      threads: {
        singleThread: true,
        isolate: false,
        maxThreads: 1,
      },
    },
    environment: "jsdom",
    setupFiles: "./src/test/setup.ts",
    coverage: {
      provider: "v8",
      reporter: ["text", "html"],
      thresholds: {
        lines: 80,
        functions: 80,
        statements: 80,
        branches: 70,
      },
    },
  },
};
