// Runs the real @utils commands against temporary folders, with a node stand-in
// for the Neutralino runtime. Nothing here touches a launcher data folder or Wine.
import { afterEach, beforeEach, describe, expect, it, vi } from "vitest";
import { exec as execCallback } from "child_process";
import { createHash } from "crypto";
import { promises as fs } from "fs";
import { tmpdir } from "os";
import { dirname, join } from "path";
import {
  applyNeutralDriver,
  NEUTRAL_DRIVER_DISTRO_ID,
  NEUTRAL_DRIVER_SHA256,
} from "./neutral-driver";

const STOCK = "stock driver";
const PATCHED = "patched driver";
const sha256 = (text: string) =>
  createHash("sha256").update(text).digest("hex");
const EXPECTED = { stock: sha256(STOCK), patched: sha256(PATCHED) };

let wineDir: string;
let target: string;
let source: string;
let logged: string[];

function runShell(command: string) {
  return new Promise(res => {
    execCallback(command, (error, stdOut, stdErr) => {
      res({ pid: 0, exitCode: error ? error.code ?? 1 : 0, stdOut, stdErr });
    });
  });
}

const runtime = {
  os: { execCommand: runShell },
  filesystem: {
    getStats: (path: string) => fs.stat(path),
    removeFile: (path: string) => fs.unlink(path),
  },
  debug: {
    log: async (message: string) => {
      logged.push(message);
    },
  },
};

async function put(path: string, content: string) {
  await fs.mkdir(dirname(path), { recursive: true });
  await fs.writeFile(path, content);
}

const outcomes = () => logged.filter(x => x.startsWith("neutral driver:"));

async function expectStockKept(reason: RegExp) {
  expect(await fs.readFile(target, "utf8")).toBe(STOCK);
  expect(await fs.readdir(dirname(target))).toEqual(["winemac.so"]);
  expect(outcomes()).toHaveLength(1);
  expect(outcomes()[0]).toMatch(reason);
  expect(outcomes()[0]).not.toContain("\n");
}

beforeEach(async () => {
  // Spaces and parentheses, like "Application Support/Yaagl OS"
  const dataDir = await fs.mkdtemp(join(tmpdir(), "neutral driver (test) "));
  wineDir = join(dataDir, "wine");
  target = join(wineDir, "lib/wine/x86_64-unix/winemac.so");
  source = join(dataDir, "neutral-driver/winemac.so");
  logged = [];
  await put(target, STOCK);
  vi.stubGlobal("window", { NL_CWD: dataDir, NL_PATH: "." });
  vi.stubGlobal("Neutralino", {
    os: { ...runtime.os },
    filesystem: { ...runtime.filesystem },
    debug: { ...runtime.debug },
  });
});

afterEach(() => {
  vi.unstubAllGlobals();
});

function apply(distroId = NEUTRAL_DRIVER_DISTRO_ID, expected = EXPECTED) {
  return applyNeutralDriver(distroId, wineDir, expected);
}

describe("neutral driver after a Wine install", () => {
  it("installs the patched driver", async () => {
    await put(source, PATCHED);
    await apply();
    expect(await fs.readFile(target, "utf8")).toBe(PATCHED);
    expect(await fs.readFile(source, "utf8")).toBe(PATCHED);
    expect(await fs.readdir(dirname(target))).toEqual(["winemac.so"]);
    expect(outcomes()).toEqual([
      "neutral driver: installed the patched winemac.so",
    ]);
  });

  it("replaces the file by rename, so the old one is never half written", async () => {
    await put(source, PATCHED);
    const before = (await fs.stat(target)).ino;
    await apply();
    expect((await fs.stat(target)).ino).not.toBe(before);
  });

  it("does nothing for another distribution", async () => {
    await put(source, PATCHED);
    await apply("11.8-dxmt-signed-experimental");
    expect(await fs.readFile(target, "utf8")).toBe(STOCK);
    expect(logged).toEqual([]);
  });

  it("keeps an unpacked driver it does not know", async () => {
    await put(source, PATCHED);
    await apply(NEUTRAL_DRIVER_DISTRO_ID, {
      ...EXPECTED,
      stock: sha256("another build"),
    });
    await expectStockKept(/unpacked file/);
  });

  it("uses the pinned hashes unless told otherwise", async () => {
    await put(source, PATCHED);
    await applyNeutralDriver(NEUTRAL_DRIVER_DISTRO_ID, wineDir);
    await expectStockKept(/unpacked file/);
    expect(NEUTRAL_DRIVER_SHA256.stock).toMatch(/^61ab4fab[0-9a-f]{56}$/);
    expect(NEUTRAL_DRIVER_SHA256.patched).toMatch(/^912ea8e5[0-9a-f]{56}$/);
  });

  it("keeps the stock driver when there is no patched copy", async () => {
    await apply();
    await expectStockKept(/no patched copy at/);
  });

  it("keeps the stock driver when the patched copy has another hash", async () => {
    await put(source, "truncated");
    await apply();
    await expectStockKept(/unexpected hash/);
  });

  it("keeps the stock driver when copying fails", async () => {
    await fs.mkdir(source, { recursive: true });
    await apply();
    await expectStockKept(/non-zero code/);
  });

  it("keeps the stock driver when the final move fails", async () => {
    await put(source, PATCHED);
    Neutralino.os.execCommand = (command: string) =>
      command.startsWith("mv ")
        ? Promise.resolve({ pid: 0, exitCode: 1, stdOut: "", stdErr: "no" })
        : (runShell(command) as ReturnType<typeof Neutralino.os.execCommand>);
    await apply();
    await expectStockKept(/non-zero code/);
  });

  it("keeps the stock driver when the unpacked file is missing", async () => {
    await put(source, PATCHED);
    await fs.rename(target, target + ".elsewhere");
    await expect(apply()).resolves.toBeUndefined();
    await expect(fs.stat(target)).rejects.toThrow();
    expect(outcomes()).toHaveLength(1);
  });

  it("does not throw when removing the temporary file fails", async () => {
    await put(source, "truncated");
    Neutralino.filesystem.removeFile = () => Promise.reject(new Error("busy"));
    await expect(apply()).resolves.toBeUndefined();
    expect(await fs.readFile(target, "utf8")).toBe(STOCK);
    expect(outcomes()).toHaveLength(1);
  });

  it("does not throw when logging fails", async () => {
    await put(source, PATCHED);
    Neutralino.debug.log = () => Promise.reject(new Error("no log"));
    await expect(apply()).resolves.toBeUndefined();
    expect(await fs.readFile(target, "utf8")).toBe(STOCK);
  });

  const onMac = process.platform === "darwin" ? it : it.skip;
  onMac("does not carry a lock on the stored copy into wine/", async () => {
    await put(source, PATCHED);
    await runShell(`/usr/bin/chflags uchg '${source}'`);
    try {
      await apply();
      expect(await fs.readFile(target, "utf8")).toBe(PATCHED);
      await fs.writeFile(target, PATCHED); // throws if the lock came along
    } finally {
      await runShell(`/usr/bin/chflags nouchg '${source}'`);
    }
  });

  it("gates on a distribution the launcher still offers", async () => {
    const distro = await fs.readFile(join(__dirname, "distro.ts"), "utf8");
    expect(distro).toContain(`id: "${NEUTRAL_DRIVER_DISTRO_ID}"`);
  });

  it("is called by the installer after unpacking and before wineboot", async () => {
    const installer = await fs.readFile(
      join(__dirname, "wine-install-program.ts"),
      "utf8"
    );
    const call = installer.indexOf("await applyNeutralDriver(targetDistro.id,");
    expect(call).toBeGreaterThan(installer.lastIndexOf("await tar_extract("));
    expect(call).toBeLessThan(installer.indexOf('wine.exec("wineboot"'));
  });
});
