#!/usr/bin/env node
// Reproducible A4 WebGPU verification runner for headless Chromium/Edge.
// Build first:
//   moon build tools/arch_a4_webgpu_runner --target js --release
// Then:
//   node tools/run_arch_a4_webgpu_edge.mjs --require-webgpu
// The script loads the MoonBit-generated JS module in a real browser page,
// waits for the asynchronous WebGPU/zero-copy report and prints it. If no
// browser/WebGPU adapter is available it prints the explicit report/reason;
// pass --require-webgpu to fail in that case.

import { spawn } from "node:child_process";
import { setTimeout as sleep } from "node:timers/promises";
import { mkdtemp, readFile, writeFile, rm, mkdir, access } from "node:fs/promises";
import { tmpdir } from "node:os";
import path from "node:path";
import net from "node:net";
import { fileURLToPath, pathToFileURL } from "node:url";

const __dirname = path.dirname(fileURLToPath(import.meta.url));
const root = path.resolve(__dirname, "..");
const args = process.argv.slice(2);
const requireWebGpu = args.includes("--require-webgpu");
const runnerArg = args.find((a) => a.startsWith("--runner="));
const runnerPath = runnerArg
  ? path.resolve(root, runnerArg.slice("--runner=".length))
  : path.join(root, "_build/js/release/build/tools/arch_a4_webgpu_runner/arch_a4_webgpu_runner.js");

function findBrowser() {
  const candidates = [
    process.env.A4_EDGE_PATH,
    "C:/Program Files (x86)/Microsoft/Edge/Application/msedge.exe",
    "C:/Program Files/Microsoft/Edge/Application/msedge.exe",
    "C:/Program Files/Google/Chrome/Application/chrome.exe",
    "C:/Program Files (x86)/Google/Chrome/Application/chrome.exe",
    "/usr/bin/google-chrome",
    "/usr/bin/chromium",
    "/usr/bin/chromium-browser",
    "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome",
  ].filter(Boolean);
  for (const candidate of candidates) {
    try {
      if (candidate && path.isAbsolute(candidate)) return candidate;
    } catch (_e) {}
  }
  return null;
}

async function exists(file) {
  try {
    await access(file);
    return true;
  } catch (_e) {
    return false;
  }
}

async function freePort() {
  return await new Promise((resolve, reject) => {
    const server = net.createServer();
    server.on("error", reject);
    server.listen(0, "127.0.0.1", () => {
      const address = server.address();
      const port = address && typeof address === "object" ? address.port : 0;
      server.close(() => resolve(port));
    });
  });
}

const browser = findBrowser();
if (!browser) {
  console.error("A4_WEBGPU_BLOCKED: no Chromium/Edge executable found (set A4_EDGE_PATH)");
  process.exit(requireWebGpu ? 3 : 0);
}
if (!(await exists(browser))) {
  console.error(`A4_WEBGPU_BLOCKED: browser executable not found: ${browser}`);
  process.exit(requireWebGpu ? 3 : 0);
}
if (!(await exists(runnerPath))) {
  console.error(`A4 runner JS not found: ${runnerPath}`);
  console.error("Build it first: moon build tools/arch_a4_webgpu_runner --target js --release");
  process.exit(2);
}

const temp = await mkdtemp(path.join(tmpdir(), "a4-webgpu-"));
const profile = path.join(temp, "profile");
let child = null;
let ws = null;
let exitCode = 0;
try {
  await mkdir(profile, { recursive: true });
  await writeFile(path.join(temp, "runner.js"), await readFile(runnerPath));
  const html =
    "<!DOCTYPE html><html><body><pre id='out'>pending</pre>" +
    "<script>" +
    "window.addEventListener('error', function (e) {" +
    "  var el = document.getElementById('out');" +
    "  if (el) el.textContent = 'A4_RUNNER_ERROR: ' + String((e && e.message) || e);" +
    "});" +
    "window.addEventListener('unhandledrejection', function (e) {" +
    "  var el = document.getElementById('out');" +
    "  var r = e && e.reason;" +
    "  if (el) el.textContent = 'A4_RUNNER_REJECTION: ' + String((r && (r.stack || r.message)) || r);" +
    "});" +
    "</script>" +
    "<script src='runner.js'></script></body></html>";
  await writeFile(path.join(temp, "index.html"), html, "utf8");
  const url = pathToFileURL(path.join(temp, "index.html")).href;
  const port = await freePort();
  child = spawn(browser, [
    "--headless=new",
    "--no-sandbox",
    "--enable-unsafe-webgpu",
    "--allow-file-access-from-files",
    `--remote-debugging-port=${port}`,
    `--user-data-dir=${profile}`,
    url,
  ], { stdio: "ignore" });

  let target = null;
  for (let attempt = 0; attempt < 120; attempt += 1) {
    await sleep(100);
    try {
      const reply = await fetch(`http://127.0.0.1:${port}/json`);
      const list = await reply.json();
      target = list.find((entry) => entry.type === "page" && entry.webSocketDebuggerUrl);
      if (target) break;
    } catch (_e) {}
  }
  if (!target) {
    console.error("A4_WEBGPU_BLOCKED: could not attach to headless browser DevTools target");
    process.exitCode = requireWebGpu ? 3 : 0;
  } else {
    ws = new WebSocket(target.webSocketDebuggerUrl);
    let nextId = 1;
    const pending = new Map();
    ws.addEventListener("message", (event) => {
      const message = JSON.parse(event.data);
      if (message.id && pending.has(message.id)) {
        pending.get(message.id)(message);
        pending.delete(message.id);
      }
    });
    await new Promise((resolve, reject) => {
      ws.onopen = resolve;
      ws.onerror = reject;
    });
    const send = (method, params) => {
      const id = nextId++;
      ws.send(JSON.stringify({ id, method, params: params || {} }));
      return new Promise((resolve) => pending.set(id, resolve));
    };
    let text = "pending";
    for (let attempt = 0; attempt < 600; attempt += 1) {
      await sleep(100);
      const reply = await send("Runtime.evaluate", {
        expression: "document.getElementById('out') ? document.getElementById('out').textContent : 'NO_OUT'",
        returnByValue: true,
      });
      text = reply && reply.result && reply.result.result ? reply.result.result.value : "EVAL_ERROR";
      if (text && text !== "pending") break;
    }
    console.log(text);
    if (text && text.startsWith("{")) {
      try {
        const report = JSON.parse(text);
        const caps = report.capabilities || {};
        const problems = [];
        if (!caps.available) {
          if (requireWebGpu) problems.push(`WebGPU unavailable: ${caps.reason || "unknown reason"}`);
        } else {
          for (const key of ["spmv", "dot", "norm2", "axpy", "jacobi_apply", "polynomial_apply"]) {
            const entry = report[key] || {};
            if (!entry.device_used || !entry.consistent || entry.fallback_used) {
              problems.push(`${key} did not run consistently on WebGPU`);
            }
          }
          const mismatch = report.mismatch_fallback || {};
          if (mismatch.fallback_used !== true || mismatch.consistent !== false) {
            problems.push("strict-tolerance mismatch fallback was not triggered");
          }
          const zc = report.zero_copy_js || {};
          if (zc.csr_copy_count !== 0 || zc.vector_copy_count !== 0 ||
              zc.spmv_total_copy_count !== 0 || zc.spmv_consistent !== true) {
            problems.push("aligned JS zero-copy SpMV did not report zero copies/consistency");
          }
          if (zc.misaligned_copy_count !== 1 || zc.misaligned_zero_copy !== false) {
            problems.push("misaligned JS vector did not take single-copy aligned fallback");
          }
          const ilu = report.ilu0_apply_fallback || {};
          if (ilu.fallback_used !== true || !String(ilu.fallback_reason || "").includes("unsupported")) {
            problems.push("unsupported preconditioner fallback was not explicit");
          }
          const small = report.small_matrix_fallback || {};
          if (small.fallback_used !== true || !String(small.fallback_reason || "").includes("threshold")) {
            problems.push("small-matrix threshold fallback was not explicit");
          }
        }
        if (problems.length > 0) {
          for (const problem of problems) console.error(`A4_WEBGPU_CHECK_FAILED: ${problem}`);
          process.exitCode = 1;
        }
      } catch (error) {
        console.error(`A4_WEBGPU_CHECK_FAILED: malformed report JSON: ${error}`);
        process.exitCode = 1;
      }
    } else {
      console.error(`A4_WEBGPU_CHECK_FAILED: runner produced no report: ${text}`);
      process.exitCode = 1;
    }
    await send("Browser.close");
    await sleep(200);
  }
} catch (error) {
  console.error(`A4_WEBGPU_BLOCKED: ${error && error.stack || error}`);
  exitCode = requireWebGpu ? 3 : 0;
  process.exitCode = exitCode;
} finally {
  if (ws) {
    try { ws.close(); } catch (_e) {}
  }
  if (child) {
    try { child.kill(); } catch (_e) {}
  }
  await sleep(200);
  try { await rm(temp, { recursive: true, force: true }); } catch (_e) {}
}
if (typeof process.exitCode !== "number") process.exitCode = 0;
